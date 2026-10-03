import 'dart:async';

import 'package:evacuation_app/data/push/push_messaging.dart';
import 'package:evacuation_app/domain/services/notification_permission.dart';
import 'package:evacuation_app/presentation/state/push_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/push_fakes.dart';

/// Alert notifications with a fake messaging client: the permission states, the
/// topic subscription (online, offline, retried), the switch, a build without
/// Firebase, and what a message does (show a notification, pull, nothing more).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> settle() => pumpEventQueue();

  group('permission', () {
    test('allowed and online: subscribes to alerts, once', () async {
      final bed = PushBed();
      await bed.push.start();

      expect(bed.push.isReady, isTrue);
      expect(bed.push.isAvailable, isTrue);
      expect(bed.messaging.calls, ['subscribe alerts']);
      expect(bed.push.isSubscribed, isTrue);
      expect((await SharedPreferences.getInstance()).getString(PushProvider.subscribedKey),
          'alerts');

      await bed.push.refresh(); // launch, resume, connectivity: nothing again
      expect(bed.messaging.calls, ['subscribe alerts']);
      bed.push.dispose();
    });

    test('a phone already subscribed does not subscribe again at launch',
        () async {
      SharedPreferences.setMockInitialValues(
          {PushProvider.subscribedKey: 'alerts'});
      final bed = PushBed();
      await bed.push.start();
      expect(bed.messaging.calls, isEmpty);
      expect(bed.push.isSubscribed, isTrue);
      bed.push.dispose();
    });

    test('not allowed: no subscription until the resident allows it',
        () async {
      final bed = PushBed(access: NotificationAccess.denied);
      await bed.push.start();
      expect(bed.push.access, NotificationAccess.denied);
      expect(bed.messaging.calls, isEmpty);

      await bed.push.requestPermission(); // the system question, answered yes
      expect(bed.permission.requests, 1);
      expect(bed.push.access, NotificationAccess.granted);
      expect(bed.messaging.calls, ['subscribe alerts']);
      bed.push.dispose();
    });

    test('refused at the system question: still no subscription', () async {
      final bed = PushBed(access: NotificationAccess.denied);
      bed.permission.answer = NotificationAccess.denied;
      await bed.push.start();
      await bed.push.requestPermission();
      expect(bed.push.access, NotificationAccess.denied);
      expect(bed.messaging.calls, isEmpty);
      bed.push.dispose();
    });

    test("blocked: Settings opens the phone's settings; coming back allowed "
        'subscribes', () async {
      final bed = PushBed(access: NotificationAccess.blocked);
      await bed.push.start();
      expect(bed.push.access, NotificationAccess.blocked);

      await bed.push.openSystemSettings();
      expect(bed.permission.settingsOpened, 1);
      expect(bed.messaging.calls, isEmpty);

      bed.permission.access = NotificationAccess.granted; // done in Settings
      bed.push.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await settle();
      expect(bed.messaging.calls, ['subscribe alerts']);
      bed.push.dispose();
    });
  });

  group('connection', () {
    test('Settings and the prompt do not wait for a slow subscribe',
        () async {
      final bed = PushBed();
      bed.messaging.topicHold = Completer<void>();
      final started = bed.push.start();

      await bed.push.ready; // completes although the subscribe is stuck
      expect(bed.push.isAvailable, isTrue);
      expect(bed.push.access, NotificationAccess.granted);
      expect(bed.push.isSubscribed, isFalse);

      bed.messaging.topicHold!.complete();
      await started;
      expect(bed.push.isSubscribed, isTrue);
      bed.push.dispose();
    });

    test('offline at launch: subscribes when the connection returns',
        () async {
      final bed = PushBed(online: false);
      await bed.push.start();
      expect(bed.messaging.calls, isEmpty);
      expect(bed.push.isSubscribed, isFalse);

      bed.connectivity.set(true);
      await settle();
      expect(bed.messaging.calls, ['subscribe alerts']);
      expect(bed.push.isSubscribed, isTrue);
      bed.push.dispose();
    });

    test('going offline does nothing', () async {
      final bed = PushBed();
      await bed.push.start();
      bed.connectivity.set(false);
      await settle();
      expect(bed.messaging.calls, ['subscribe alerts']);
      bed.push.dispose();
    });

    test('a failed subscribe is quiet and tried again at the next trigger',
        () async {
      final bed = PushBed();
      bed.messaging.topicFailures.add(StateError('SERVICE_NOT_AVAILABLE'));
      await bed.push.start(); // does not throw

      expect(bed.push.isSubscribed, isFalse);
      expect(bed.messaging.calls, ['subscribe alerts']);

      bed.push.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await settle();
      expect(bed.messaging.calls, ['subscribe alerts', 'subscribe alerts']);
      expect(bed.push.isSubscribed, isTrue);
      bed.push.dispose();
    });
  });

  group('topic', () {
    test('the configured topic is used', () async {
      final bed = PushBed(topic: 'janiuay-alerts');
      await bed.push.start();
      expect(bed.messaging.calls, ['subscribe janiuay-alerts']);
      bed.push.dispose();
    });

    test('a changed topic leaves the old one', () async {
      SharedPreferences.setMockInitialValues(
          {PushProvider.subscribedKey: 'alerts'});
      final bed = PushBed(topic: 'alerts-v2');
      await bed.push.start();
      expect(bed.messaging.calls,
          ['subscribe alerts-v2', 'unsubscribe alerts']);
      expect(bed.messaging.current, {'alerts-v2'});
      bed.push.dispose();
    });
  });

  group('the Alert notifications switch', () {
    test('off unsubscribes, on subscribes again, and it is remembered',
        () async {
      final bed = PushBed();
      await bed.push.start();
      expect(bed.messaging.current, {'alerts'});

      await bed.push.setEnabled(false);
      expect(bed.push.enabled, isFalse);
      expect(bed.messaging.current, isEmpty);
      expect(bed.push.isSubscribed, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(PushProvider.enabledKey), isFalse);
      expect(prefs.getString(PushProvider.subscribedKey), isNull);

      // A restart keeps it off and does not subscribe.
      final restarted = PushBed();
      await restarted.push.start();
      expect(restarted.push.enabled, isFalse);
      expect(restarted.messaging.calls, isEmpty);

      await bed.push.setEnabled(true);
      expect(bed.messaging.current, {'alerts'});
      expect(bed.messaging.calls,
          ['subscribe alerts', 'unsubscribe alerts', 'subscribe alerts']);
      bed.push.dispose();
      restarted.push.dispose();
    });

    test('switched off while offline: unsubscribes when the connection '
        'returns', () async {
      final bed = PushBed();
      await bed.push.start();
      bed.connectivity.set(false);

      await bed.push.setEnabled(false);
      expect(bed.messaging.current, {'alerts'}, reason: 'cannot reach it yet');

      bed.connectivity.set(true);
      await settle();
      expect(bed.messaging.current, isEmpty);
      bed.push.dispose();
    });

    test('off while not allowed does nothing to the topic', () async {
      final bed = PushBed(access: NotificationAccess.denied);
      await bed.push.start();
      await bed.push.setEnabled(false);
      await bed.push.setEnabled(true);
      expect(bed.messaging.calls, isEmpty);
      bed.push.dispose();
    });
  });

  group('a build without push', () {
    test('a failing Firebase only turns push off', () async {
      final bed = PushBed();
      bed.messaging.initializeFails = StateError('no google-services.json');
      await bed.push.start(); // never throws

      expect(bed.push.isReady, isTrue);
      expect(bed.push.isAvailable, isFalse);
      await bed.push.refresh();
      await bed.push.setEnabled(false);
      await bed.push.setEnabled(true);
      expect(bed.messaging.calls, isEmpty);
      bed.push.dispose();
    });

    test('a hung start is given up after the timeout', () async {
      final bed =
          PushBed(startTimeout: const Duration(milliseconds: 50));
      bed.messaging.hangInitialize = true;
      await bed.push.start();
      expect(bed.push.isReady, isTrue);
      expect(bed.push.isAvailable, isFalse);
      bed.push.dispose();
    });

    test('local notifications failing does not stop push', () async {
      final bed = PushBed();
      bed.notifier.initializeFails = StateError('no plugin');
      await bed.push.start();
      expect(bed.push.isAvailable, isTrue);
      expect(bed.messaging.calls, ['subscribe alerts']);
      bed.push.dispose();
    });

    test('start can be called again without effect', () async {
      final bed = PushBed();
      await bed.push.start();
      await bed.push.start();
      expect(bed.messaging.initializeCalls, 1);
      bed.push.dispose();
    });
  });

  group('messages', () {
    test('in the foreground: a heads-up notification and a pull', () async {
      final bed = PushBed();
      await bed.push.start();

      bed.messaging.deliverForeground(const PushMessage(
          title: 'Typhoon warning', body: 'Signal No. 2 over Janiuay'));
      await settle();

      expect(bed.notifier.shown.single.title, 'Typhoon warning');
      expect(bed.notifier.shown.single.body, 'Signal No. 2 over Janiuay');
      expect(bed.pulls, 1);
      bed.push.dispose();
    });

    test('a message with no text still shows something and pulls', () async {
      final bed = PushBed();
      await bed.push.start();

      bed.messaging.deliverForeground(const PushMessage(title: ' '));
      await settle();

      expect(bed.notifier.shown.single.title, 'Alert from MDRRMO');
      expect(bed.notifier.shown.single.body,
          'Open SmartEvac to see the latest alert.');
      expect(bed.pulls, 1);
      bed.push.dispose();
    });

    test('with the switch off a message is ignored', () async {
      final bed = PushBed();
      await bed.push.start();
      await bed.push.setEnabled(false);

      bed.messaging
          .deliverForeground(const PushMessage(title: 'Fire', body: 'x'));
      await settle();
      expect(bed.notifier.shown, isEmpty);
      expect(bed.pulls, 0);
      bed.push.dispose();
    });

    test('tapping a notification the system showed pulls and shows nothing '
        'itself', () async {
      final bed = PushBed();
      await bed.push.start();

      bed.messaging.deliverOpened(const PushMessage(title: 'Earthquake'));
      await settle();
      expect(bed.pulls, 1);
      expect(bed.notifier.shown, isEmpty);
      bed.push.dispose();
    });

    test('opening the app from a notification when it was closed pulls',
        () async {
      final bed = PushBed();
      bed.messaging.launchMessage = const PushMessage(title: 'Fire');
      await bed.push.start();
      await settle();
      expect(bed.pulls, 1);
      expect(bed.notifier.shown, isEmpty);
      bed.push.dispose();
    });

    test('tapping the heads-up notification pulls', () async {
      final bed = PushBed();
      await bed.push.start();
      bed.notifier.onTap!();
      await settle();
      expect(bed.pulls, 1);
      bed.push.dispose();
    });

    test('a failing pull is quiet', () async {
      final bed = PushBed();
      bed.failPull = true;
      await bed.push.start();
      bed.messaging.deliverForeground(const PushMessage(title: 'Fire'));
      await settle();
      expect(bed.pulls, 1);
      expect(bed.notifier.shown, hasLength(1));
      bed.push.dispose();
    });

    test('a push that never arrives while the app is closed changes nothing '
        'by itself', () async {
      // Nothing but messages start a pull: starting, resuming and reconnecting
      // subscribe, they do not pull.
      final bed = PushBed();
      await bed.push.start();
      bed.push.didChangeAppLifecycleState(AppLifecycleState.resumed);
      bed.connectivity.set(true);
      await settle();
      expect(bed.pulls, 0);
      bed.push.dispose();
    });
  });
}
