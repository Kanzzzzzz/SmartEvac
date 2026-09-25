import 'package:evacuation_app/presentation/screens/search/search_screen.dart';
import 'package:evacuation_app/presentation/state/shell_controller.dart';
import 'package:evacuation_app/presentation/state/user_location_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

/// Real Poblacion positions, so results fall inside the covered area.
final _positions = <int, LatLng>{
  1: const LatLng(10.94906, 122.50241), // Janiuay Plaza Dome
  2: const LatLng(10.94435, 122.50028), // Hernane Barranco Sports Complex
};

Future<ShellController> pumpSearch(WidgetTester tester) async {
  final geo = await loadGeo(tester);
  final shell = ShellController();
  final db = dbWith(const []);
  db.debugSetCenters([
    center(1, 'Janiuay Plaza Dome'),
    center(2, 'Hernane Barranco Sports Complex'),
  ], positions: _positions);

  await pumpScreen(
    tester,
    screen: const SearchScreen(),
    bare: true,
    db: db,
    geo: geo,
    location: UserLocationProvider(source: FakeLocationSource()),
    shell: shell,
    size: const Size(360, 900),
  );
  return shell;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('starts with a prompt, not an empty screen', (tester) async {
    await pumpSearch(tester);
    expect(find.text('Search SmartEvac'), findsOneWidget);
    expect(find.textContaining('Works without internet'), findsOneWidget);
  });

  testWidgets('finds an evacuation center and routes to it', (tester) async {
    final shell = await pumpSearch(tester);
    await tester.enterText(find.byType(TextField), 'dome');
    await tester.pumpAndSettle();

    expect(find.text('Janiuay Plaza Dome'), findsOneWidget);
    // Status and capacity are shown so the choice is informed.
    expect(find.textContaining('places taken'), findsOneWidget);

    await tester.tap(find.text('Janiuay Plaza Dome'));
    await tester.pumpAndSettle();
    expect(shell.tab, AppTab.map);
    expect(shell.pendingMapRequest?.center?.centerName, 'Janiuay Plaza Dome');
  });

  testWidgets('finds a landmark that is not a center', (tester) async {
    final shell = await pumpSearch(tester);
    await tester.enterText(find.byType(TextField), 'saint julian');
    await tester.pumpAndSettle();

    expect(find.text('Saint Julian Academy'), findsOneWidget);
    await tester.tap(find.text('Saint Julian Academy'));
    await tester.pumpAndSettle();
    // Not a center, so the map just looks at it rather than routing.
    expect(shell.tab, AppTab.map);
    expect(shell.pendingMapRequest?.center, isNull);
    expect(shell.pendingMapRequest?.lookAt, isNotNull);
  });

  testWidgets('finds a street from the bundled road network', (tester) async {
    await pumpSearch(tester);
    await tester.enterText(find.byType(TextField), 'street');
    await tester.pumpAndSettle();
    // The real network has named streets in the town proper.
    expect(find.byIcon(Icons.signpost_rounded), findsWidgets);
  });

  testWidgets('says nothing matched, and why', (tester) async {
    await pumpSearch(tester);
    await tester.enterText(find.byType(TextField), 'zzzqqq');
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing matches'), findsOneWidget);
    expect(find.textContaining('Poblacion, Janiuay'), findsOneWidget);
  });

  testWidgets('results outside the covered area are not offered',
      (tester) async {
    await pumpSearch(tester);
    // Madong is a real landmark, but 4 km outside Poblacion.
    await tester.enterText(find.byType(TextField), 'madong');
    await tester.pumpAndSettle();
    expect(find.text('Madong Covered Gym'), findsNothing);
    expect(find.textContaining('Nothing matches'), findsOneWidget);
  });

  testWidgets('the query can be cleared', (tester) async {
    await pumpSearch(tester);
    await tester.enterText(find.byType(TextField), 'dome');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Search SmartEvac'), findsOneWidget);
  });
}
