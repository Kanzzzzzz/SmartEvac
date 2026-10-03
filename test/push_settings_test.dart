import 'package:evacuation_app/config/supabase_config.dart';
import 'package:evacuation_app/domain/services/notification_permission.dart';
import 'package:evacuation_app/presentation/screens/settings/settings_screen.dart';
import 'package:evacuation_app/presentation/state/shell_controller.dart';
import 'package:evacuation_app/presentation/state/user_location_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';
import 'support/push_fakes.dart';

/// The Settings rows for alert notifications, and the `pushTopic` setting.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pumpSettings(WidgetTester tester, PushBed bed,
      {bool start = true}) async {
    if (start) await bed.push.start();
    final geo = await loadGeo(tester);
    await pumpScreen(
      tester,
      screen: const SettingsScreen(),
      db: dbWith(const []),
      geo: geo,
      push: bed.push,
      location: UserLocationProvider(source: FakeLocationSource()),
      shell: ShellController(),
      size: const Size(360, 2400),
    );
  }

  group('Settings', () {
    testWidgets('shows nothing about push until start-up has settled',
        (tester) async {
      await pumpSettings(tester, PushBed(), start: false);
      expect(find.text('Alert notifications'), findsNothing);
      expect(find.text('Notifications are off in this build'), findsNothing);
    });

    testWidgets('allowed: the switch is there and no "off" row',
        (tester) async {
      await pumpSettings(tester, PushBed());
      expect(find.text('Alert notifications'), findsOneWidget);
      expect(find.text('Notifications are off'), findsNothing);
      expect(find.text('Notifications are off in this build'), findsNothing);
      expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value,
          isTrue);
    });

    testWidgets('the switch unsubscribes and subscribes again',
        (tester) async {
      final bed = PushBed();
      await pumpSettings(tester, bed);
      expect(bed.messaging.current, {'alerts'});

      await tester.tap(find.text('Alert notifications'));
      await tester.pump();
      await tester.pump();
      expect(bed.push.enabled, isFalse);
      expect(bed.messaging.current, isEmpty);

      await tester.tap(find.text('Alert notifications'));
      await tester.pump();
      await tester.pump();
      expect(bed.messaging.current, {'alerts'});
    });

    testWidgets('denied: "Notifications are off" with a button to the phone '
        'settings', (tester) async {
      final bed = PushBed(access: NotificationAccess.denied);
      await pumpSettings(tester, bed);

      expect(find.text('Notifications are off'), findsOneWidget);
      await tester.tap(find.text('Open settings'));
      await tester.pump();
      expect(bed.permission.settingsOpened, 1);
    });

    testWidgets('no Firebase in this build: says so, with no switch',
        (tester) async {
      final bed = PushBed();
      bed.messaging.initializeFails = StateError('no google-services.json');
      await pumpSettings(tester, bed);

      expect(find.text('Notifications are off in this build'), findsOneWidget);
      expect(find.text('Alert notifications'), findsNothing);
      expect(find.text('Open settings'), findsNothing);
    });
  });

  group('pushTopic in config/supabase.json', () {
    const url = 'https://p.supabase.co';
    const anon = 'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.sig';

    SupabaseSettings read(String json) =>
        SupabaseConfig.resolve(defineUrl: '', defineKey: '', fileText: json);

    test('is alerts unless the file names another', () {
      final s = read('{"SUPABASE_URL": "$url", "SUPABASE_ANON_KEY": "$anon"}');
      expect(s.isConfigured, isTrue);
      expect(s.pushTopic, 'alerts');
    });

    test('can be overridden', () {
      final s = read('{"SUPABASE_URL": "$url", "SUPABASE_ANON_KEY": "$anon", '
          '"pushTopic": "janiuay-test"}');
      expect(s.pushTopic, 'janiuay-test');
      expect(s.isConfigured, isTrue);
    });

    test('an invalid name falls back to alerts', () {
      for (final bad in ['has space', '/topics/alerts', '', '  ']) {
        final s = read('{"SUPABASE_URL": "$url", "SUPABASE_ANON_KEY": "$anon", '
            '"pushTopic": "$bad"}');
        expect(s.pushTopic, 'alerts', reason: '"$bad"');
      }
      final notText = read('{"SUPABASE_URL": "$url", '
          '"SUPABASE_ANON_KEY": "$anon", "pushTopic": 5}');
      expect(notText.pushTopic, 'alerts');
    });

    test('is still read when sync itself is not configured', () {
      final s = read('{"SUPABASE_URL": "https://YOUR-PROJECT-REF.supabase.co", '
          '"SUPABASE_ANON_KEY": "YOUR-ANON-KEY", "pushTopic": "mine"}');
      expect(s.isConfigured, isFalse);
      expect(s.pushTopic, 'mine');
    });

    test('with no file the topic is alerts', () {
      final s = SupabaseConfig.resolve(defineUrl: '', defineKey: '');
      expect(s.isConfigured, isFalse);
      expect(s.pushTopic, 'alerts');
    });
  });
}
