import 'package:evacuation_app/domain/services/launcher_service.dart';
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

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('AppShell', () {
    Future<void> pumpShell(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 1800) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final geo = await loadGeo(tester);
      final content = await loadContent(tester);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: content),
            ChangeNotifierProvider.value(value: PreparednessProvider()),
            Provider<Launcher>.value(value: FakeLauncher()),
            ChangeNotifierProvider.value(value: dbWith([
              center(1, 'Middle Gym'),
              center(2, 'Nearest Plaza'),
            ])),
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
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: settings,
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

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: SettingsProvider(),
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
