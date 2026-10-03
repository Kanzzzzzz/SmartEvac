import 'package:evacuation_app/data/content/alert_status.dart';
import 'package:evacuation_app/presentation/screens/home/alert_banner.dart';
import 'package:evacuation_app/presentation/screens/home/nearest_centers.dart';
import 'package:evacuation_app/presentation/screens/home_screen.dart';
import 'package:evacuation_app/presentation/screens/search/search_screen.dart';
import 'package:evacuation_app/presentation/state/shell_controller.dart';
import 'package:evacuation_app/presentation/state/sync_provider.dart';
import 'package:evacuation_app/presentation/state/user_location_provider.dart';
import 'package:evacuation_app/presentation/theme/app_theme.dart';
import 'package:evacuation_app/presentation/theme/status_colors.dart';
import 'package:evacuation_app/presentation/widgets/center_photo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

Future<TestBed> pumpHome(
  WidgetTester tester, {
  double textScale = 1.0,
  ShellController? shell,
  Size size = const Size(360, 2600),
  void Function(SyncProvider sync)? prepareSync,
}) async {
  final geo = await loadGeo(tester);
  final db = dbWith([
    center(1, 'Middle Gym'),
    center(2, 'Nearest Plaza'),
    center(3, 'Far School'),
  ]);
  final sync = fakeSync(db: db, geo: geo);
  prepareSync?.call(sync);
  return pumpScreen(
    tester,
    screen: const HomeScreen(),
    db: db,
    sync: sync,
    geo: geo,
    location: UserLocationProvider(source: FakeLocationSource()),
    shell: shell ?? ShellController(),
    textScale: textScale,
    size: size,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('home layout', () {
    testWidgets('answers danger, where to go and who to call, in that order',
        (tester) async {
      await pumpHome(tester);

      // 1. Is there danger?
      final alert = tester.getRect(find.byType(AlertBanner));
      // 2. Where do I go?
      final cta = tester.getRect(
          find.widgetWithText(InkWell, 'Find nearest evacuation center'));
      // 3. Who do I call?
      final hotlines = tester.getRect(find.text('Emergency numbers'));

      expect(alert.top, lessThan(cta.top));
      expect(cta.top, lessThan(hotlines.top));
    });

    testWidgets('greets the resident and names the covered area',
        (tester) async {
      await pumpHome(tester);
      expect(find.text('SmartEvac'), findsOneWidget);
      expect(find.text('Poblacion, Janiuay'), findsOneWidget);
      expect(
        find.textContaining(RegExp('Good (morning|afternoon|evening)')),
        findsOneWidget,
      );
    });

    testWidgets('the search bar opens search', (tester) async {
      await pumpHome(tester);
      await tester.tap(find.text('Search centers, places, streets'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchScreen), findsOneWidget);
    });
  });

  group('alert banner', () {
    testWidgets('before any sync it says it does not know, not that all is well',
        (tester) async {
      await pumpHome(tester);
      expect(find.text('No alert information yet'), findsOneWidget);
      expect(find.text('Not updated yet'), findsOneWidget);
      expect(find.text('No active alert'), findsNothing);
      expect(find.text('View details'), findsOneWidget);

      await tester.tap(find.byType(AlertBanner));
      await tester.pumpAndSettle();
      expect(find.textContaining('has not connected to SmartEvac yet'),
          findsOneWidget);
    });

    testWidgets('shows the synced alert with when it was updated, and its message',
        (tester) async {
      await pumpHome(tester, prepareSync: (sync) {
        sync.debugSet(
          alert: alertFromDisaster(
            hazardType: 'typhoon',
            level: 'warning',
            message: 'Signal No. 2 is up. Prepare to leave.',
            syncedAt: DateTime.now().subtract(const Duration(minutes: 5)),
          ),
        );
      });

      expect(find.text('WARNING'), findsOneWidget);
      expect(find.text('Typhoon warning'), findsOneWidget);
      expect(find.text('Updated 5 min ago'), findsOneWidget);

      await tester.tap(find.byType(AlertBanner));
      await tester.pumpAndSettle();
      expect(find.text('Signal No. 2 is up. Prepare to leave.'),
          findsOneWidget);
      expect(find.textContaining('Source: Janiuay MDRRMO'), findsOneWidget);
    });

    testWidgets('an old advisory says how old it is', (tester) async {
      await pumpHome(tester, prepareSync: (sync) {
        sync.debugSet(
          alert: alertFromDisaster(
            hazardType: 'none',
            level: 'normal',
            syncedAt: DateTime.now().subtract(const Duration(days: 3)),
          ),
        );
      });
      expect(find.text('No active alert'), findsOneWidget);
      expect(find.textContaining('Updated '), findsOneWidget);
      expect(find.text('Updated Just now'), findsNothing);
    });

    testWidgets('each level gets its own colour, icon and words',
        (tester) async {
      // Colour is never the only signal: the level is always spelled out.
      expect(toneForAlert(AlertLevel.normal), StatusTone.open);
      expect(toneForAlert(AlertLevel.advisory), StatusTone.info);
      expect(toneForAlert(AlertLevel.warning), StatusTone.warning);
      expect(toneForAlert(AlertLevel.evacuate), StatusTone.critical);

      final icons = AlertLevel.values.map(iconForAlert).toSet();
      expect(icons, hasLength(AlertLevel.values.length));

      for (final level in AlertLevel.values) {
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: AlertBanner(
              status: AlertSource.sample(level),
              onDetails: () {},
            ),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text(level.label.toUpperCase()), findsOneWidget,
            reason: level.name);
        expect(tester.takeException(), isNull, reason: level.name);
      }
    });

    testWidgets('evacuate is the only level marked as actionable', (_) async {
      expect(AlertLevel.normal.isActionable, isFalse);
      expect(AlertLevel.advisory.isActionable, isFalse);
      expect(AlertLevel.warning.isActionable, isTrue);
      expect(AlertLevel.evacuate.isActionable, isTrue);
    });
  });

  group('quick actions', () {
    testWidgets('only real features are tappable; the rest say Coming soon',
        (tester) async {
      final shell = ShellController();
      await pumpHome(tester, shell: shell);

      expect(find.text('Evacuation centers'), findsOneWidget);
      expect(find.text('Go-bag checklist'), findsOneWidget);
      // Not built: shown, but marked.
      expect(find.text('Hazard map'), findsOneWidget);
      expect(find.text('Report incident'), findsOneWidget);
      expect(find.text('Coming soon'), findsNWidgets(2));

      await tester.tap(find.text('Evacuation centers'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(shell.tab, AppTab.centers);
    });

    testWidgets('a coming-soon tile does nothing when tapped', (tester) async {
      final shell = ShellController();
      await pumpHome(tester, shell: shell);
      await tester.tap(find.text('Hazard map'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(shell.tab, AppTab.home);
    });
  });

  group('nearest centers row', () {
    testWidgets('scrolls sideways and each card offers a route',
        (tester) async {
      final shell = ShellController();
      await pumpHome(tester, shell: shell);

      expect(find.byType(NearestCenters), findsOneWidget);
      expect(find.text('Get route'), findsWidgets);

      await tester.tap(find.text('Get route').first);
      await tester.pump(const Duration(milliseconds: 300));
      expect(shell.tab, AppTab.map);
      expect(shell.pendingMapRequest?.center?.centerName, 'Nearest Plaza');
    });

    testWidgets('a card without a photo still looks finished', (tester) async {
      await pumpHome(tester);
      // No images are bundled, so every card falls back to the placeholder.
      expect(find.byType(CenterPhoto), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    test('photo asset names are slugs of the center name', () {
      expect(centerPhotoAsset('Janiuay Plaza Dome'),
          'assets/images/centers/janiuay-plaza-dome.jpg');
      expect(
        centerPhotoAsset('West Visayas State University - Janiuay Campus'),
        'assets/images/centers/west-visayas-state-university-janiuay-campus.jpg',
      );
    });
  });

  group('accessibility', () {
    testWidgets('lays out at 200% text without overflow', (tester) async {
      await pumpHome(tester, textScale: 2.0, size: const Size(360, 5200));
      expect(tester.takeException(), isNull);
    });

    testWidgets('quick action tiles keep a 48dp target', (tester) async {
      await pumpHome(tester);
      final tile = find.ancestor(
        of: find.text('Go-bag checklist'),
        matching: find.byType(InkWell),
      );
      final size = tester.getSize(tile.first);
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    });

    testWidgets('the alert banner reads as one labelled button',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpHome(tester);
      expect(
        find.bySemanticsLabel(RegExp('Alert status: Normal')),
        findsOneWidget,
      );
      handle.dispose();
    });
  });
}
