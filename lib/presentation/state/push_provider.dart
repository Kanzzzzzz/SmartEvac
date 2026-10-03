import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/supabase_config.dart';
import '../../data/push/alert_notifier.dart';
import '../../data/push/connectivity_monitor.dart';
import '../../data/push/push_messaging.dart';
import '../../domain/services/notification_permission.dart';

/// Alert notifications: the phone listens on one push topic and, when the
/// MDRRMO sends an alert, pulls the shared data.
///
/// * A push never carries the alert itself. The banner and every screen read
///   only what [SyncProvider] synced; a message just shows its notification
///   and starts a pull.
/// * While the app is open a message is shown here as a heads-up notification;
///   when it is in the background or closed the system shows it, and tapping it
///   opens the app, which pulls.
/// * Subscribing needs the permission, the "Alert notifications" switch on and
///   a connection. It is retried quietly at launch, when the app resumes and
///   when a connection returns. Nothing is ever shown for a failure.
/// * Any failure to start (no Firebase file in this build, no Play services)
///   only turns push off: [isAvailable] stays false and Settings says so.
class PushProvider extends ChangeNotifier with WidgetsBindingObserver {
  PushProvider({
    required PushMessaging messaging,
    required AlertNotifier notifier,
    required ConnectivityMonitor connectivity,
    required NotificationPermission permission,
    required Future<void> Function() pull,
    String topic = SupabaseConfig.defaultPushTopic,
    this.startTimeout = const Duration(seconds: 10),
    this.subscribeTimeout = const Duration(seconds: 20),
  })  : _messaging = messaging,
        _notifier = notifier,
        _connectivity = connectivity,
        _permission = permission,
        _pull = pull,
        _topic = topic;

  /// The preference behind the "Alert notifications" switch (default on).
  static const String enabledKey = 'alert_notifications_enabled';

  /// The topic this phone last subscribed to, so a changed topic or a switch
  /// turned off can unsubscribe the right one.
  static const String subscribedKey = 'push_subscribed_topic';

  final PushMessaging _messaging;
  final AlertNotifier _notifier;
  final ConnectivityMonitor _connectivity;
  final NotificationPermission _permission;
  final Future<void> Function() _pull;
  final String _topic;
  final Duration startTimeout;
  final Duration subscribeTimeout;

  final Completer<void> _ready = Completer<void>();
  final List<StreamSubscription<Object?>> _listeners = [];

  bool _started = false;
  bool _available = false;
  bool _enabled = true;
  NotificationAccess _access = NotificationAccess.granted;
  String? _subscribedTopic;
  bool _reconciling = false;
  bool _reconcileAgain = false;
  bool _disposed = false;

  /// Completes when the start-up attempt is over, whichever way it went.
  Future<void> get ready => _ready.future;
  bool get isReady => _ready.isCompleted;

  /// False when push cannot work in this build. Meaningful once [isReady].
  bool get isAvailable => _available;

  /// The "Alert notifications" switch.
  bool get enabled => _enabled;

  /// Whether the phone lets this app show notifications.
  NotificationAccess get access => _access;

  /// True once the phone is subscribed to the alerts topic.
  bool get isSubscribed => _subscribedTopic == _topic;

  /// Starts push without blocking anything and without ever throwing.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      await _start();
    } catch (e) {
      debugPrint('Push is off: $e');
      _available = false;
    } finally {
      if (!_ready.isCompleted) _ready.complete();
      _notify();
    }
  }

  Future<void> _start() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(enabledKey) ?? true;
      _subscribedTopic = prefs.getString(subscribedKey);
    } catch (e) {
      debugPrint('Could not read the push preferences: $e');
    }

    // The channel exists before any push can arrive; failing only means no
    // heads-up while the app is open.
    try {
      await _notifier.initialize(onTap: _pullQuietly);
    } catch (e) {
      debugPrint('Local notifications are not available: $e');
    }

    try {
      await _messaging.initialize().timeout(startTimeout);
      _available = true;
    } catch (e) {
      debugPrint('Push is off in this build: $e');
      return;
    }

    _listeners
      ..add(_messaging.onMessage.listen(_onForeground, onError: _ignore))
      ..add(_messaging.onOpened.listen((_) => _pullQuietly(), onError: _ignore))
      ..add(_connectivity.changes.listen((online) {
        if (online) unawaited(_reconcile());
      }, onError: _ignore));
    WidgetsBinding.instance.addObserver(this);

    unawaited(_pullForLaunchTap());

    // Ready as soon as it is known whether push works and what the phone
    // allows; subscribing (which may wait on the network) comes after, so
    // Settings and the permission prompt never wait for it.
    await _readPermission();
    if (!_ready.isCompleted) _ready.complete();
    await _reconcile();
  }

  Future<void> _readPermission() async {
    try {
      _access = await _permission.status();
    } catch (e) {
      debugPrint('Could not read the notification permission: $e');
    }
    _notify();
  }

  /// Opening the app by tapping a notification pulls (a pull started before the
  /// road graph loaded is a no-op; the launch pull covers that case).
  Future<void> _pullForLaunchTap() async {
    try {
      if (await _messaging.initialMessage() != null) _pullQuietly();
    } catch (e) {
      debugPrint('Could not read the launch notification: $e');
    }
  }

  /// Reads the phone's permission and subscribes or unsubscribes to match.
  Future<void> refresh() async {
    if (!_available) return;
    await _readPermission();
    await _reconcile();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the phone's settings, or after a long time away: re-read the
    // permission and retry anything that failed.
    if (state == AppLifecycleState.resumed) unawaited(refresh());
  }

  /// The "Alert notifications" switch. Off unsubscribes, on subscribes again.
  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    _notify();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(enabledKey, value);
    } catch (e) {
      debugPrint('Could not save the alert notification setting: $e');
    }
    await _reconcile();
  }

  /// Shows the system's own question where there is one.
  Future<void> requestPermission() async {
    try {
      await _permission.request();
    } catch (e) {
      debugPrint('Notification permission request failed: $e');
    }
    await refresh();
  }

  /// Opens this app's page in the phone's settings.
  Future<void> openSystemSettings() => _permission.openSettings();

  void _onForeground(PushMessage message) {
    if (!_enabled) return;
    unawaited(_notifier
        .show(
          title: _nonEmpty(message.title) ?? 'Alert from MDRRMO',
          body: _nonEmpty(message.body) ??
              'Open SmartEvac to see the latest alert.',
        )
        .catchError(_ignore));
    _pullQuietly();
  }

  static String? _nonEmpty(String? text) {
    final trimmed = text?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  void _pullQuietly() {
    unawaited(_pull().catchError((Object e) {
      debugPrint('Pull after a push failed: $e');
    }));
  }

  /// Brings the subscription in line with the switch and the permission. One
  /// run at a time; a request that arrives during a run triggers one more.
  Future<void> _reconcile() async {
    if (!_available) return;
    if (_reconciling) {
      _reconcileAgain = true;
      return;
    }
    _reconciling = true;
    try {
      do {
        _reconcileAgain = false;
        await _reconcileOnce();
      } while (_reconcileAgain);
    } finally {
      _reconciling = false;
    }
  }

  Future<void> _reconcileOnce() async {
    final current = _subscribedTopic;

    if (!_enabled) {
      if (current == null) return;
      if (!await _connectivity.isOnline()) return; // retried when it returns
      if (await _attempt(() => _messaging.unsubscribeFromTopic(current))) {
        await _remember(null);
      }
      return;
    }

    if (_access != NotificationAccess.granted || current == _topic) return;
    if (!await _connectivity.isOnline()) return;
    if (!await _attempt(() => _messaging.subscribeToTopic(_topic))) return;
    await _remember(_topic);
    if (current != null) {
      // The topic changed in the configuration: leave the old one, best effort.
      await _attempt(() => _messaging.unsubscribeFromTopic(current));
    }
  }

  /// Runs a topic call; a failure is only logged, never shown.
  Future<bool> _attempt(Future<void> Function() call) async {
    try {
      await call().timeout(subscribeTimeout);
      return true;
    } catch (e) {
      debugPrint('Push topic call failed, will retry: $e');
      return false;
    }
  }

  Future<void> _remember(String? topic) async {
    _subscribedTopic = topic;
    try {
      final prefs = await SharedPreferences.getInstance();
      topic == null
          ? await prefs.remove(subscribedKey)
          : await prefs.setString(subscribedKey, topic);
    } catch (e) {
      debugPrint('Could not save the push subscription: $e');
    }
    _notify();
  }

  void _ignore(Object error, [StackTrace? stackTrace]) {
    debugPrint('Push: $error');
  }

  @override
  void dispose() {
    _disposed = true;
    for (final l in _listeners) {
      unawaited(l.cancel());
    }
    _listeners.clear();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}
