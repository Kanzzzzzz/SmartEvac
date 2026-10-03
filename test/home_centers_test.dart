import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/domain/services/location_service.dart';
import 'package:evacuation_app/presentation/screens/centers/centers_screen.dart';
import 'package:evacuation_app/presentation/screens/home_screen.dart';
import 'package:evacuation_app/presentation/state/shell_controller.dart';
import 'package:evacuation_app/presentation/state/user_location_provider.dart';
import 'package:evacuation_app/presentation/widgets/primary_action_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'support/fakes.dart';

void main() {
  final centers = [
    center(1, 'Middle Gym'),
    center(2, 'Nearest Plaza'),
    center(3, 'Far School'),
    center(4, 'Full Court', occupancy: 100, status: CenterStatus.full),
  ];

  group('Home', () {
    testWidgets('leads with the primary action, then the nearest open centers',
        (tester) async {
      final geo = await loadGeo(tester);
      final location = UserLocationProvider(source: FakeLocationSource());
      await pumpScreen(
        tester,
        screen: const HomeScreen(),
        db: dbWith(centers),
        geo: geo,
        location: location,
        shell: ShellController(),
      );

      expect(find.text('Find nearest evacuation center'), findsOneWidget);
      expect(find.text('Nearest evacuation centers'), findsOneWidget);

      // The nearest centers are a horizontal row, so nearest-first means
      // left-to-right. The full center is not offered at all.
      final middle = tester.getTopLeft(find.text('Middle Gym')).dx;
      final nearest = tester.getTopLeft(find.text('Nearest Plaza')).dx;
      final far = tester.getTopLeft(find.text('Far School')).dx;
      expect(nearest, lessThan(middle));
      expect(middle, lessThan(far));
      expect(find.text('Full Court'), findsNothing);

      // Real numbers, not decoration.
      expect(find.text('3 of 4 centers open'), findsOneWidget);
      expect(find.textContaining('away'), findsWidgets);
      expect(find.text('Allow location'), findsNothing);
    });

    testWidgets('without location it says why and still lists centers',
        (tester) async {
      final geo = await loadGeo(tester);
      final location = UserLocationProvider(
        source: FakeLocationSource(
          status: LocationStatus.permissionDenied,
          position: null,
        ),
      );
      await pumpScreen(
        tester,
        screen: const HomeScreen(),
        db: dbWith(centers),
        geo: geo,
        location: location,
        shell: ShellController(),
        // The help card is on Home too: the list builds lazily.
        size: const Size(360, 2600),
      );

      expect(find.text('Allow location'), findsOneWidget);
      expect(find.text('Middle Gym'), findsOneWidget);
      expect(find.textContaining('away'), findsNothing);
    });

    testWidgets('tapping the primary action asks the map to auto-route',
        (tester) async {
      final geo = await loadGeo(tester);
      final shell = ShellController();
      await pumpScreen(
        tester,
        screen: const HomeScreen(),
        db: dbWith(centers),
        geo: geo,
        location: UserLocationProvider(source: FakeLocationSource()),
        shell: shell,
      );

      await tester.tap(find.text('Find nearest evacuation center'));
      await tester.pump(const Duration(milliseconds: 400));

      expect(shell.tab, AppTab.map);
      expect(shell.pendingMapRequest?.autoRoute, isTrue);
    });

    testWidgets('asks before requesting location, and Not now still opens map',
        (tester) async {
      final geo = await loadGeo(tester);
      final shell = ShellController();
      final source = FakeLocationSource(
        status: LocationStatus.permissionDenied,
        position: null,
      );
      await pumpScreen(
        tester,
        screen: const HomeScreen(),
        db: dbWith(centers),
        geo: geo,
        location: UserLocationProvider(source: source),
        shell: shell,
      );

      await tester.tap(find.text('Find nearest evacuation center'));
      await tester.pumpAndSettle();
      expect(find.text('Allow location?'), findsOneWidget);
      expect(source.requests, 0); // nothing requested before the user agrees

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(source.requests, 0);
      expect(shell.tab, AppTab.map);
    });

    testWidgets('Allow requests the permission', (tester) async {
      final geo = await loadGeo(tester);
      final shell = ShellController();
      final source = FakeLocationSource(
        status: LocationStatus.permissionDenied,
        position: const LatLng(10.98, 122.5),
      );
      await pumpScreen(
        tester,
        screen: const HomeScreen(),
        db: dbWith(centers),
        geo: geo,
        location: UserLocationProvider(source: source),
        shell: shell,
      );

      await tester.tap(find.text('Find nearest evacuation center'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();
      expect(source.requests, 1);
      expect(shell.tab, AppTab.map);
    });

    testWidgets('says so when no center can take people', (tester) async {
      final geo = await loadGeo(tester);
      await pumpScreen(
        tester,
        screen: const HomeScreen(),
        db: dbWith([
          center(4, 'Full Court', occupancy: 100, status: CenterStatus.full),
          center(1, 'Closed Gym', status: CenterStatus.closed),
        ]),
        geo: geo,
        location: UserLocationProvider(source: FakeLocationSource()),
        shell: ShellController(),
      );
      expect(find.text('None open'), findsOneWidget);
      expect(find.text('Full Court'), findsNothing);
    });

    testWidgets('has an honest empty state with no centers', (tester) async {
      final geo = await loadGeo(tester);
      await pumpScreen(
        tester,
        screen: const HomeScreen(),
        db: dbWith(const []),
        geo: geo,
        location: UserLocationProvider(source: FakeLocationSource()),
        shell: ShellController(),
        size: const Size(360, 2600),
      );
      expect(find.text('No evacuation centers yet'), findsOneWidget);
    });

    testWidgets('lays out at 200% text without overflow', (tester) async {
      final geo = await loadGeo(tester);
      await pumpScreen(
        tester,
        screen: const HomeScreen(),
        db: dbWith(centers),
        geo: geo,
        location: UserLocationProvider(
          source: FakeLocationSource(
            status: LocationStatus.permissionDenied,
            position: null,
          ),
        ),
        shell: ShellController(),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Find nearest evacuation center'), findsOneWidget);
    });

    testWidgets('the primary action is on the first screen of a small phone',
        (tester) async {
      final geo = await loadGeo(tester);
      await pumpScreen(
        tester,
        screen: const HomeScreen(),
        db: dbWith(centers),
        geo: geo,
        location: UserLocationProvider(
          source: FakeLocationSource(
            status: LocationStatus.permissionDenied,
            position: null,
          ),
        ),
        shell: ShellController(),
        size: const Size(360, 640),
      );
      // The header and the alert banner come first by design, so the button
      // sits below them. It must still start on the first screen. The test
      // font is about twice as wide as the real one, so text wraps more here
      // than on a device: assert where the card starts, not where it ends.
      final card = tester.getRect(find.byType(PrimaryActionCard));
      expect(card.top, lessThan(640),
          reason: 'the main action must begin on the first screen');

    });

    testWidgets('at 200% text the primary action is still reachable',
        (tester) async {
      final geo = await loadGeo(tester);
      await pumpScreen(
        tester,
        screen: const HomeScreen(),
        db: dbWith(centers),
        geo: geo,
        location: UserLocationProvider(source: FakeLocationSource()),
        shell: ShellController(),
        textScale: 2.0,
        size: const Size(360, 640),
      );
      // With very large text it moves below the fold; scrolling to it must
      // work and must not overflow.
      await tester.scrollUntilVisible(
        find.byType(PrimaryActionCard),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Find nearest evacuation center'), findsOneWidget);
    });
  });

  group('Centers', () {
    testWidgets('lists all centers, unavailable ones last and explained',
        (tester) async {
      final geo = await loadGeo(tester);
      await pumpScreen(
        tester,
        screen: const CentersScreen(),
        db: dbWith(centers),
        geo: geo,
        location: UserLocationProvider(source: FakeLocationSource()),
        shell: ShellController(),
      );

      expect(find.text('Evacuation centers'), findsOneWidget);
      expect(find.text('3 open · 4 total · nearest first'), findsOneWidget);
      expect(find.text('Full Court'), findsOneWidget);
      // The full center has no route button and says why.
      expect(find.text('Route to Full Court'), findsNothing);
      expect(find.textContaining('Not accepting'), findsOneWidget);
    });

    testWidgets('Open now hides centers that cannot take people',
        (tester) async {
      final geo = await loadGeo(tester);
      await pumpScreen(
        tester,
        screen: const CentersScreen(),
        db: dbWith(centers),
        geo: geo,
        location: UserLocationProvider(source: FakeLocationSource()),
        shell: ShellController(),
      );

      await tester.tap(find.text('Open now (3)'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Full Court'), findsNothing);
      expect(find.text('Nearest Plaza'), findsOneWidget);
    });

    testWidgets('Route button sends that center to the map', (tester) async {
      final geo = await loadGeo(tester);
      final shell = ShellController();
      await pumpScreen(
        tester,
        screen: const CentersScreen(),
        db: dbWith(centers),
        geo: geo,
        location: UserLocationProvider(source: FakeLocationSource()),
        shell: shell,
      );

      final button = find.text('Route to Nearest Plaza');
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 300));

      expect(shell.tab, AppTab.map);
      expect(shell.pendingMapRequest?.center?.centerName, 'Nearest Plaza');
    });

    testWidgets('lays out at 200% text without overflow', (tester) async {
      final geo = await loadGeo(tester);
      await pumpScreen(
        tester,
        screen: const CentersScreen(),
        db: dbWith(centers),
        geo: geo,
        location: UserLocationProvider(source: FakeLocationSource()),
        shell: ShellController(),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
