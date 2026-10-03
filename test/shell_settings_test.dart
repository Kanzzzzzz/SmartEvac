import 'support/help_fakes.dart';
import 'package:evacuation_app/domain/services/launcher_service.dart';
import 'package:evacuation_app/domain/services/notification_permission.dart';
import 'package:evacuation_app/presentation/state/push_provider.dart';
import 'package:evacuation_app/presentation/screens/settings/settings_screen.dart';
import 'package:evacuation_app/presentation/screens/shell/app_shell.dart';
import 'package:evacuation_app/presentation/state/preparedness_provider.dart';
import 'package:evacuation_app/presentation/state/settings_provider.dart';
import 'package:evacuation_app/presentation/state/user_location_provider.dart';
import 'package:evacuation_app/presentation/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';
import 'support/push_fakes.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('AppShell', () {
    Future<void> pumpShell(WidgetTester tester,
        {PushBed? bed}) async {
      bed ??= PushBed();
      await bed.push.start();
      tester.view.physicalSize = const Size(360, 1800) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final geo = await loadGeo(tester);
      final content = await loadContent(tester);
      final db = dbWith([
        center(1, 'Middle Gym'),
        center(2, 'Nearest Plaza'),
      ]);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: content),
            ChangeNotifierProvider.value(value: PreparednessProvider()),
            Provider<Launcher>.value(value: FakeLauncher()),
            ChangeNotifierProvider.value(value: bed.push),
            ChangeNotifierProvider.value(value: db),
            ChangeNotifierProvider.value(value: fakeSync(db: db, geo: geo)),
            ChangeNotifierProvider.value(value: helpProvider()),
            ChangeNotifierProvider.value(value: geo),
            ChangeNotifierProvider.value(
              value: UserLocationProvider(source: FakeLocationSource()),
            ),
            ChangeNotifierProvider.value(value: SettingsProvider()),
          ],
          child: MaterialApp(theme: AppTheme.light(), home: const AppShell()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    group('the notification prompt', () {
      testWidgets('does not appear when notifications are already on',
          (tester) async {
        await pumpShell(tester);
        expect(find.text('Turn on notifications?'), findsNothing);
      });

      testWidgets('appears on opening while they are off and says what it is '
          'for; Turn on asks the system', (tester) async {
        final bed = PushBed(access: NotificationAccess.denied);
        await pumpShell(tester, bed: bed);

        expect(find.text('Turn on notifications?'), findsOneWidget);
        expect(
            find.text('Get alerts from MDRRMO about typhoons, earthquakes and '
                'fires.'),
            findsOneWidget);
        await tester.tap(find.text('Turn on'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));

        expect(bed.permission.requests, 1);
        expect(bed.permission.settingsOpened, 0);
        expect(find.text('Turn on notifications?'), findsNothing);
        // Allowed: the phone is subscribed.
        expect(bed.messaging.current, {'alerts'});
      });

      testWidgets('Not now leaves everything alone and asks only once',
          (tester) async {
        final bed = PushBed(access: NotificationAccess.denied);
        await pumpShell(tester, bed: bed);

        await tester.tap(find.text('Not now'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(bed.permission.requests, 0);
        expect(bed.permission.settingsOpened, 0);
        expect(bed.messaging.calls, isEmpty);

        // Moving around the app does not bring it back.
        await tester.tap(find.descendant(
            of: find.byType(NavigationBar), matching: find.text('Centers')));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Turn on notifications?'), findsNothing);
      });

      testWidgets('when the system will not ask again, Turn on opens the '
          "phone's settings", (tester) async {
        final bed = PushBed(access: NotificationAccess.blocked);
        await pumpShell(tester, bed: bed);

        await tester.tap(find.text('Turn on'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(bed.permission.requests, 0);
        expect(bed.permission.settingsOpened, 1);
      });

      testWidgets('is not asked when push is off in this build',
          (tester) async {
        final bed = PushBed(access: NotificationAccess.denied);
        bed.messaging.initializeFails = StateError('no google-services.json');
        await pumpShell(tester, bed: bed);
        expect(find.text('Turn on notifications?'), findsNothing);
      });

      testWidgets('is not asked after the resident switched alerts off',
          (tester) async {
        SharedPreferences.setMockInitialValues(
            {PushProvider.enabledKey: false});
        final bed = PushBed(access: NotificationAccess.denied);
        await pumpShell(tester, bed: bed);
        expect(find.text('Turn on notifications?'), findsNothing);
      });
    });

    testWidgets('has five labeled destinations and opens on Home',
        (tester) async {
      await pumpShell(tester);
      final bar = find.byType(NavigationBar);
      for (final label in ['Home', 'Map', 'Centers', 'Prepare', 'More']) {
        expect(find.descendant(of: bar, matching: find.text(label)),
            findsOneWidget,
            reason: label);
      }
      expect(find.text('Find nearest evacuation center'), findsOneWidget);
    });

    testWidgets('switching tabs keeps Home alive and system back returns to it',
        (tester) async {
      await pumpShell(tester);
      final bar = find.byType(NavigationBar);

      await tester.tap(find.descendant(of: bar, matching: find.text('Centers')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Evacuation centers'), findsOneWidget);

      await tester.tap(find.descendant(of: bar, matching: find.text('More')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Settings'), findsOneWidget);

      // Back from any other tab goes to Home instead of leaving the app.
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Find nearest evacuation center'), findsOneWidget);
      expect(find.text('Settings'), findsNothing);
    });

    testWidgets('See all on Home opens the Centers tab', (tester) async {
      await pumpShell(tester);
      await tester.tap(find.text('See all'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Evacuation centers'), findsOneWidget);
    });

    testWidgets('the selected tab is announced as selected', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpShell(tester);
      final home = find.descendant(
        of: find.byType(NavigationBar),
        matching: find.bySemanticsLabel(RegExp('Home')),
      );
      expect(
        tester.getSemantics(home.first),
        matchesSemantics(
          label: 'Home\nTab 1 of 5',
          isSelected: true,
          hasSelectedState: true,
          isButton: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
          hasEnabledState: true,
          isEnabled: true,
        ),
      );
      handle.dispose();
    });
  });

  group('SettingsScreen', () {
    testWidgets('changes are applied to the provider and saved',
        (tester) async {
      tester.view.physicalSize = const Size(360, 3200) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final settings = await SettingsProvider.load();
      final bed = PushBed();
      await bed.push.start();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: bed.push),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );

      await tester.tap(find.text('Dark'));
      await tester.tap(find.text('Large'));
      await tester.tap(find.text('Hiligaynon'));
      await tester.tap(find.text('Slower pace'));
      await tester.tap(find.text('Reduce motion'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(settings.themeMode, ThemeMode.dark);
      expect(settings.textSize, TextSizePref.large);
      expect(settings.language, AppLanguage.hil);
      expect(settings.travelMode, TravelMode.slower);
      expect(settings.reduceMotion, isTrue);

      final restored = await SettingsProvider.load();
      expect(restored.themeMode, ThemeMode.dark);
      expect(restored.travelMode, TravelMode.slower);
    });

    testWidgets('every row is at least 48dp tall and nothing overflows at 200%',
        (tester) async {
      tester.view.physicalSize = const Size(360, 6000) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      // Notifications off, so the extra "Notifications are off" row is measured.
      final bed = PushBed(access: NotificationAccess.denied);
      await bed.push.start();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: SettingsProvider()),
            ChangeNotifierProvider.value(value: bed.push),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      for (final tile in tester.widgetList<ListTile>(find.byType(ListTile))) {
        final size = tester.getSize(find.byWidget(tile));
        expect(size.height, greaterThanOrEqualTo(48));
      }
    });
  });
}
