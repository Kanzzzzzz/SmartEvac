import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// The Android notification channel alerts use. High importance, so a
/// notification pops up on screen (heads-up) instead of waiting in the shade.
/// The name matches the manifest's default FCM channel.
const String kAlertsChannelId = 'alerts';

/// Shows a notification on this phone, for a push that arrives while the app is
/// open (the system shows the ones that arrive while it is not). An interface
/// so the push logic can be tested.
abstract class AlertNotifier {
  /// Creates the `alerts` channel and starts listening for taps on what [show]
  /// posted. [onTap] runs when one is tapped.
  Future<void> initialize({required void Function() onTap});

  Future<void> show({required String title, required String body});
}

/// [AlertNotifier] over `flutter_local_notifications`.
class LocalAlertNotifier implements AlertNotifier {
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  int _nextId = 0;

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    kAlertsChannelId,
    'Alerts',
    description: 'Warnings from the Janiuay MDRRMO',
    importance: Importance.high,
  );

  @override
  Future<void> initialize({required void Function() onTap}) async {
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (_) => onTap(),
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_channel);
  }

  @override
  Future<void> show({required String title, required String body}) {
    return _plugin.show(
      _nextId++,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _channel.id,
          _channel.name,
          channelDescription: _channel.description,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }
}
