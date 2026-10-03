import 'package:evacuation_app/data/models/road_edge.dart';
import 'package:evacuation_app/data/models/road_status_record.dart';
import 'package:evacuation_app/presentation/screens/admin/admin_roads_tab.dart';
import 'package:evacuation_app/presentation/screens/admin_dashboard_screen.dart';
import 'package:evacuation_app/presentation/state/geojson_provider.dart';
import 'package:evacuation_app/presentation/state/road_status_provider.dart';
import 'package:evacuation_app/presentation/theme/app_theme.dart';
import 'package:evacuation_app/presentation/widgets/status_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'support/admin_fakes.dart';

/// Road blocking happens on the web dashboard and reaches the phone by sync
/// (see sync_service_test.dart and road_closure_sync_test.dart). The mobile
/// Roads tab only has to list what is closed, from the real road network's own
/// segments, and offer no way to change it.
void main() {
  testWidgets('the active closures tab lists real closed segments and has no '
      'control to change them', (tester) async {
    tester.view.physicalSize = const Size(360, 2400) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final bed = AdminBed(const []);

    // GeoJsonProvider starts loading the bundled network in its constructor.
    // Create it inside runAsync so that the load runs on the real event loop
    // instead of the test's fake-async zone.
    late final GeoJsonProvider geo;
    await tester.runAsync(() async {
      geo = GeoJsonProvider();
      while (geo.isLoading) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    expect(geo.geoService.edgeIndex, isNotEmpty);

    // As if the web dashboard had closed one named road's segment and one
    // unnamed segment, and the phone had synced them down.
    final named = geo.geoService.namedWays.first.edges.first;
    final unnamed = geo.geoService.edges
        .firstWhere((e) => !geo.geoService.namedWays
            .any((w) => w.edges.contains(e)));
    final namedKey = roadPairKey(named.start.id, named.end.id);
    final unnamedKey = roadPairKey(unnamed.start.id, unnamed.end.id);
    final repo = FakeRoadStatusRepo()
      ..rows[namedKey] = RoadStatusRecord(
        roadId: namedKey,
        roadName: geo.geoService.namedWays.first.name,
        status: 'blocked',
        updatedAt: DateTime.now(),
      )
      ..rows[unnamedKey] = RoadStatusRecord(
        roadId: unnamedKey,
        status: 'damaged',
        updatedAt: DateTime.now(),
        reason: 'Washed out',
      );
    final roads = RoadStatusProvider(repository: repo);
    await roads.loadPersistedStatuses(
      geo.geoService.namedWays,
      edgeIndex: geo.geoService.edgeIndex,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: geo),
          ChangeNotifierProvider.value(value: bed.db),
          ChangeNotifierProvider.value(value: roads),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AdminDashboardScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));

    // Open the roads tab.
    await tester.tap(find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Roads'),
    ));
    await tester.pump(const Duration(milliseconds: 500));

    final tab = find.byType(AdminRoadsTab);
    expect(find.text('Active closures'), findsOneWidget);
    expect(find.descendant(of: tab, matching: find.text(geo.geoService.namedWays.first.name)),
        findsOneWidget);
    expect(find.descendant(of: tab, matching: find.text('Unnamed road')),
        findsOneWidget);
    expect(find.descendant(of: tab, matching: find.text('Washed out')),
        findsOneWidget);
    expect(find.descendant(of: tab, matching: find.widgetWithText(StatusChip, 'Blocked')),
        findsOneWidget);
    expect(find.descendant(of: tab, matching: find.widgetWithText(StatusChip, 'Damaged')),
        findsOneWidget);

    // Nothing on this tab can change a closure: no interactive status control.
    expect(find.descendant(of: tab, matching: find.byType(ChoiceChip)),
        findsNothing);
    expect(find.descendant(of: tab, matching: find.byType(DropdownButton)),
        findsNothing);

    // The closures really block the road graph, both ways.
    for (final e in [named, unnamed]) {
      expect(e.isAccessible, isFalse);
      expect(e.reverse!.isAccessible, isFalse);
    }

    // Unmount the dashboard so its state is disposed, then undo the closures
    // so the shared graph is clean.
    await tester.pumpWidget(const SizedBox());
  });
}
