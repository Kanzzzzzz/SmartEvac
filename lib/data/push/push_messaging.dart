import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

/// A push message as far as this app cares: the text the notification carries.
/// Nothing in it is ever shown as the alert itself; the banner and screens read
/// only synced data. A push just says "something changed, pull".
class PushMessage {
  const PushMessage({this.title, this.body});

  final String? title;
  final String? body;
}

/// The phone's push client (Firebase Cloud Messaging), as an interface so the
/// push logic can be tested with a fake.
abstract class PushMessaging {
  /// Starts the client. Throws when push cannot work in this build (no
  /// `google-services.json`, no Google Play services, ...).
  Future<void> initialize();

  Future<void> subscribeToTopic(String topic);
  Future<void> unsubscribeFromTopic(String topic);

  /// Messages that arrive while the app is open in the foreground.
  Stream<PushMessage> get onMessage;

  /// A notification the system showed (app in the background) was tapped.
  Stream<PushMessage> get onOpened;

  /// The notification whose tap started the app from closed, if any.
  Future<PushMessage?> initialMessage();
}

/// [PushMessaging] over `firebase_messaging`.
///
/// Messages should be sent with a `notification` payload and Android channel
/// `alerts`, so the system shows them when the app is in the background or
/// closed.
class FirebasePushMessaging implements PushMessaging {
  @override
  Future<void> initialize() async {
    await Firebase.initializeApp();
  }

  @override
  Future<void> subscribeToTopic(String topic) =>
      FirebaseMessaging.instance.subscribeToTopic(topic);

  @override
  Future<void> unsubscribeFromTopic(String topic) =>
      FirebaseMessaging.instance.unsubscribeFromTopic(topic);

  @override
  Stream<PushMessage> get onMessage =>
      FirebaseMessaging.onMessage.map(_convert);

  @override
  Stream<PushMessage> get onOpened =>
      FirebaseMessaging.onMessageOpenedApp.map(_convert);

  @override
  Future<PushMessage?> initialMessage() async {
    final message = await FirebaseMessaging.instance.getInitialMessage();
    return message == null ? null : _convert(message);
  }

  static PushMessage _convert(RemoteMessage m) =>
      PushMessage(title: m.notification?.title, body: m.notification?.body);
}
