// Fakes for the push tests: a messaging client, a local notifier, the network
// and the phone's notification permission, all driven by the test.
import 'dart:async';

import 'package:evacuation_app/data/push/alert_notifier.dart';
import 'package:evacuation_app/data/push/connectivity_monitor.dart';
import 'package:evacuation_app/data/push/push_messaging.dart';
import 'package:evacuation_app/domain/services/notification_permission.dart';
import 'package:evacuation_app/presentation/state/push_provider.dart';

/// Records every topic call and lets a test deliver messages.
class FakePushMessaging implements PushMessaging {
  /// Throws from [initialize] (no Firebase in this build).
  Object? initializeFails;

  /// Never answers [initialize] while set (a hung start).
  bool hangInitialize = false;

  /// Fail the next topic calls with this, one per call; null lets one through.
  final List<Object?> topicFailures = [];

  /// When set, topic calls wait on it (a slow network).
  Completer<void>? topicHold;

  final List<String> subscribed = [];
  final List<String> unsubscribed = [];
  final List<String> calls = []; // 'subscribe alerts', 'unsubscribe alerts'
  int initializeCalls = 0;

  PushMessage? launchMessage;

  final _foreground = StreamController<PushMessage>.broadcast();
  final _opened = StreamController<PushMessage>.broadcast();

  /// The topics the phone is subscribed to right now.
  Set<String> _current = {};
  Set<String> get current => _current;

  @override
  Future<void> initialize() async {
    initializeCalls++;
    if (hangInitialize) await Completer<void>().future;
    if (initializeFails != null) throw initializeFails!;
  }

  Future<void> _topicCall(String what, String topic, void Function() apply) async {
    calls.add('$what $topic');
    if (topicHold != null) await topicHold!.future;
    if (topicFailures.isNotEmpty) {
      final failure = topicFailures.removeAt(0);
      if (failure != null) throw failure;
    }
    apply();
  }

  @override
  Future<void> subscribeToTopic(String topic) => _topicCall('subscribe', topic, () {
        subscribed.add(topic);
        _current = {..._current, topic};
      });

  @override
  Future<void> unsubscribeFromTopic(String topic) =>
      _topicCall('unsubscribe', topic, () {
        unsubscribed.add(topic);
        _current = {..._current}..remove(topic);
      });

  @override
  Stream<PushMessage> get onMessage => _foreground.stream;

  @override
  Stream<PushMessage> get onOpened => _opened.stream;

  @override
  Future<PushMessage?> initialMessage() async => launchMessage;

  void deliverForeground(PushMessage message) => _foreground.add(message);
  void deliverOpened(PushMessage message) => _opened.add(message);
}

class FakeAlertNotifier implements AlertNotifier {
  final List<({String title, String body})> shown = [];
  bool initialized = false;
  Object? initializeFails;
  void Function()? onTap;

  @override
  Future<void> initialize({required void Function() onTap}) async {
    if (initializeFails != null) throw initializeFails!;
    initialized = true;
    this.onTap = onTap;
  }

  @override
  Future<void> show({required String title, required String body}) async {
    shown.add((title: title, body: body));
  }
}

class FakeConnectivity implements ConnectivityMonitor {
  FakeConnectivity({this.online = true});

  bool online;
  final _changes = StreamController<bool>.broadcast();

  @override
  Future<bool> isOnline() async => online;

  @override
  Stream<bool> get changes => _changes.stream;

  /// The network comes or goes.
  void set(bool value) {
    online = value;
    _changes.add(value);
  }
}

/// A [PushProvider] over fakes, with handles to everything it talks to.
class PushBed {
  PushBed({
    NotificationAccess access = NotificationAccess.granted,
    bool online = true,
    String topic = 'alerts',
    Duration startTimeout = const Duration(seconds: 10),
  })  : permission = FakeNotificationPermission(access),
        connectivity = FakeConnectivity(online: online) {
    push = PushProvider(
      messaging: messaging,
      notifier: notifier,
      connectivity: connectivity,
      permission: permission,
      pull: () async {
        pulls++;
        if (failPull) throw StateError('offline');
      },
      topic: topic,
      startTimeout: startTimeout,
    );
  }

  final FakePushMessaging messaging = FakePushMessaging();
  final FakeAlertNotifier notifier = FakeAlertNotifier();
  final FakeConnectivity connectivity;
  final FakeNotificationPermission permission;
  late final PushProvider push;
  int pulls = 0;

  /// Makes the pull a push triggers fail.
  bool failPull = false;
}

/// The phone's notification permission, driven by a test. Granted by default,
/// so screens that are not about the prompt never show it.
class FakeNotificationPermission implements NotificationPermission {
  FakeNotificationPermission([this.access = NotificationAccess.granted]);

  NotificationAccess access;

  /// What [request] leaves the permission at (the resident's answer).
  NotificationAccess answer = NotificationAccess.granted;

  int requests = 0;
  int settingsOpened = 0;

  @override
  Future<NotificationAccess> status() async => access;

  @override
  Future<NotificationAccess> request() async {
    requests++;
    return access = answer;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;
}
