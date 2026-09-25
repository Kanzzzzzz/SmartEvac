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

/// Road blocking now happens on the web dashboard, synced into
/// `RoadStatusProvider` (see road_graph_test.dart's restart-persistence
/// test). The mobile Roads tab only has to display that status correctly and
/// offer no way to change it.
void main() {
  testWidgets(
      'the roads tab shows real road status but has no control to change it',
      (tester) async {
    tester.view.physicalSize = const Size(360, 2400) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final roads = RoadStatusProvider();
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
    expect(geo.geoService.namedWays, isNotEmpty);

    // As if a commander had blocked this road from the web dashboard and it
    // had synced down to this device.
    final firstWay = geo.geoService.namedWays.first;
    roads.setRoadStatus(firstWay.id, RoadStatus.blocked, edges: firstWay.edges);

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

    // The list comes from the real network, not invented streets, and shows
    // the blocked road's real status.
    expect(find.text(firstWay.name), findsWidgets);
    expect(
      find.descendant(
          of: find.byType(AdminRoadsTab),
          matching: find.widgetWithText(StatusChip, 'Blocked')),
      findsWidgets,
    );

    // Nothing on this tab can change it: no interactive status control.
    expect(
      find.descendant(
          of: find.byType(AdminRoadsTab), matching: find.byType(ChoiceChip)),
      findsNothing,
    );
    expect(roads.getRoadStatus(firstWay.id), RoadStatus.blocked);
    for (final edge in firstWay.edges) {
      expect(edge.isAccessible, isFalse);
    }

    // Unmount the dashboard so its state is disposed.
    await tester.pumpWidget(const SizedBox());
  });
}
