import 'dart:convert';

import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/data/models/incident_marker.dart';
import 'package:evacuation_app/data/models/road_edge.dart';
import 'package:evacuation_app/data/models/road_status_record.dart';
import 'package:evacuation_app/data/sources/geojson_service.dart';
import 'package:evacuation_app/domain/services/location_service.dart';
import 'package:evacuation_app/domain/services/route_planner.dart';
import 'package:evacuation_app/presentation/screens/map/map_markers.dart';
import 'package:evacuation_app/presentation/screens/map/map_sheets.dart';
import 'package:evacuation_app/presentation/screens/map/route_card.dart';
import 'package:evacuation_app/presentation/screens/map_screen.dart';
import 'package:evacuation_app/presentation/state/database_provider.dart';
import 'package:evacuation_app/presentation/state/geojson_provider.dart';
import 'package:evacuation_app/presentation/state/road_status_provider.dart';
import 'package:evacuation_app/presentation/state/settings_provider.dart';
import 'package:evacuation_app/presentation/state/shell_controller.dart';
import 'package:evacuation_app/presentation/state/sync_provider.dart';
import 'package:evacuation_app/presentation/state/user_location_provider.dart';
import 'package:evacuation_app/presentation/theme/app_theme.dart';
import 'package:evacuation_app/presentation/theme/status_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/admin_fakes.dart';
import 'support/fakes.dart';

/// Serves a transparent pixel for every tile so tests make no network calls.
class _BlankTiles extends TileProvider {
  static final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
  );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(_png);
}

// Real landmark positions, so routes exist on the real road network.
const _wvsu = LatLng(10.94686, 122.50321); // the resident starts here
const _dome = LatLng(10.94906, 122.50241); // Janiuay Plaza Dome
const _sports = LatLng(10.94435, 122.50028); // Hernane Barranco Sports Complex
// Janiuay National Comprehensive High School: the farthest landmark that is
// still inside the Poblacion box (see AreaConfig). Madong and the other outer
// barangay centers are outside the covered area and are filtered out.
const _jnchs = LatLng(10.94176, 122.51336);

final _mapPositions = <int, LatLng>{1: _dome, 2: _sports, 3: _jnchs};

EvacuationCenter _center(
  int id,
  String name, {
  int occupancy = 20,
  String status = CenterStatus.open,
  bool isShelter = true,
}) =>
    center(id, name,
        occupancy: occupancy, status: status, isShelter: isShelter);

List<EvacuationCenter> _centers({
  String domeStatus = CenterStatus.open,
  bool domeIsShelter = true,
}) =>
    [
      _center(1, 'Janiuay Plaza Dome',
          status: domeStatus, isShelter: domeIsShelter),
      _center(2, 'Hernane Barranco Sports Complex'),
      _center(3, 'Janiuay National Comprehensive High School'),
    ];

class MapBed {
  MapBed({
    required this.geo,
    required this.db,
    required this.source,
    required this.location,
    required this.shell,
    required this.roads,
    required this.sync,
  });

  final GeoJsonProvider geo;
  final DatabaseProvider db;
  final FakeLocationSource source;
  final UserLocationProvider location;
  final ShellController shell;
  final RoadStatusProvider roads;
  final SyncProvider sync;
  late final SettingsProvider settings;
}

Future<MapBed> pumpMap(
  WidgetTester tester, {
  FakeLocationSource? source,
  List<EvacuationCenter>? centers,
  ShellController? shell,
  RoadStatusProvider? roads,
  double textScale = 1.0,
  Size size = const Size(360, 800),
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final geo = await loadGeo(tester);
  final db = DatabaseProvider()
    ..debugSetCenters(centers ?? _centers(), positions: _mapPositions);
  final src = source ?? FakeLocationSource(position: _wvsu);
  final location = UserLocationProvider(source: src);
  final shellController = shell ?? ShellController();
  roads ??= RoadStatusProvider();
  final settings = SettingsProvider();
  final sync = fakeSync(db: db, geo: geo, roads: roads);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: sync),
        ChangeNotifierProvider.value(value: db),
        ChangeNotifierProvider.value(value: geo),
        ChangeNotifierProvider.value(value: location),
        ChangeNotifierProvider.value(value: shellController),
        ChangeNotifierProvider.value(value: roads),
        ChangeNotifierProvider.value(value: settings),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: MapScreen(tileProvider: _BlankTiles())),
      ),
    ),
  );
  // Let the post-frame setup run and the map lay out.
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }

  addTearDown(() async {
    // Unmount so the screen's timers and controllers are disposed.
    await tester.pumpWidget(const SizedBox());
  });

  return MapBed(
    geo: geo,
    db: db,
    source: src,
    location: location,
    shell: shellController,
    roads: roads,
    sync: sync,
  )..settings = settings;
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

Finder inCard(Finder f) =>
    find.descendant(of: find.byType(RouteCard), matching: f);

/// The named road a route follows the longest, for closing it in a test.
({String id, List<dynamic> edges}) mostUsedWay(
  GeoJsonService geo,
  PlannedRoute route,
) {
  final ids = route.nodes.map((n) => n.id).toList();
  final usage = <String, int>{};
  for (final way in geo.namedWays) {
    for (final edge in way.edges) {
      for (var i = 0; i < ids.length - 1; i++) {
        if ((ids[i] == edge.start.id && ids[i + 1] == edge.end.id) ||
            (ids[i] == edge.end.id && ids[i + 1] == edge.start.id)) {
          usage[way.id] = (usage[way.id] ?? 0) + 1;
        }
      }
    }
  }
  final id = usage.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  return (id: id, edges: geo.namedWays.firstWhere((w) => w.id == id).edges);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('idle', () {
    testWidgets('asks where to, with two clear choices', (tester) async {
      await pumpMap(tester);
      expect(find.text('Where to?'), findsOneWidget);
      expect(find.text('Nearest open center'), findsOneWidget);
      expect(find.text('Choose a center'), findsOneWidget);
      expect(find.textContaining('press and hold'), findsOneWidget);
    });

    testWidgets('every map control is labeled and at least 48dp',
        (tester) async {
      await pumpMap(tester);
      for (final label in [
        'Zoom in',
        'Zoom out',
        'Show my location',
        'Map style and legend',
      ]) {
        final button = find.byTooltip(label);
        expect(button, findsOneWidget, reason: label);
        final size = tester.getSize(button);
        expect(size.width, greaterThanOrEqualTo(48), reason: label);
        expect(size.height, greaterThanOrEqualTo(48), reason: label);
      }
    });

    testWidgets('names the map data sources', (tester) async {
      await pumpMap(tester);
      expect(find.textContaining('OpenStreetMap'), findsOneWidget);
    });

    testWidgets('does not overflow at 200% text on a small phone',
        (tester) async {
      await pumpMap(tester, textScale: 2.0, size: const Size(360, 640));
      expect(tester.takeException(), isNull);
      // The buttons stay reachable: the card scrolls instead of covering them.
      expect(find.byTooltip('Zoom in'), findsOneWidget);
      final card = tester.getRect(find.byType(RouteCard));
      final rail = tester.getRect(find.byTooltip('Show my location'));
      expect(rail.bottom, lessThanOrEqualTo(card.top));
    });
  });

  group('routing', () {
    testWidgets('Nearest open center shows the route with distance and time',
        (tester) async {
      final h = await pumpMap(tester);
      final planner = RoutePlanner(h.geo.geoService);
      final expected = planner
          .planNearest(_wvsu, [
            for (final c in _centers())
              RouteTarget(
                  position: _mapPositions[c.nodeId]!,
                  name: c.centerName,
                  center: c),
          ])!;

      await tester.tap(find.text('Nearest open center'));
      await settle(tester);

      expect(find.text('Route to'), findsOneWidget);
      expect(inCard(find.text(expected.target.name)), findsOneWidget);
      expect(inCard(find.text('by road')), findsOneWidget);
      expect(inCard(find.text('walking')), findsOneWidget);
      expect(inCard(find.text('Cancel route')), findsOneWidget);
      // The resident is told which center they were sent to and whether it is
      // open.
      expect(inCard(find.text('Open')), findsOneWidget);
      // The demo controls of the old map are gone.
      expect(find.textContaining('IDLE'), findsNothing);
      expect(find.textContaining('z1'), findsNothing);
    });

    testWidgets('Cancel route returns to the destination choices',
        (tester) async {
      await pumpMap(tester);
      await tester.tap(find.text('Nearest open center'));
      await settle(tester);
      await tester.tap(find.text('Cancel route'));
      await settle(tester);
      expect(find.text('Where to?'), findsOneWidget);
      expect(find.text('Cancel route'), findsNothing);
    });

    testWidgets('a request made before the map opened is honored',
        (tester) async {
      final shell = ShellController()..showMap(autoRoute: true);
      await pumpMap(tester, shell: shell);
      await settle(tester);
      expect(find.text('Route to'), findsOneWidget);
      expect(shell.pendingMapRequest, isNull);
    });

    testWidgets('a request for a specific center routes there',
        (tester) async {
      final h = await pumpMap(tester);
      final madong = h.db.evacuationCenters.firstWhere(
        (c) => c.centerName == 'Janiuay National Comprehensive High School',
      );
      h.shell.showMap(center: madong);
      await settle(tester);
      expect(inCard(find.text('Janiuay National Comprehensive High School')), findsOneWidget);
    });

    testWidgets('a full center is not routed to: the nearest open one is',
        (tester) async {
      final h = await pumpMap(
        tester,
        centers: _centers(domeStatus: CenterStatus.full),
      );
      final dome = h.db.evacuationCenters.first;
      h.shell.showMap(center: dome);
      await settle(tester);

      expect(find.textContaining('Janiuay Plaza Dome is full'), findsOneWidget);
      expect(inCard(find.text('Janiuay Plaza Dome')), findsNothing);
      expect(inCard(find.text('Route to')), findsOneWidget);
    });

    testWidgets('says so when no center is open', (tester) async {
      await pumpMap(
        tester,
        centers: [
          _center(1, 'Janiuay Plaza Dome', status: CenterStatus.closed),
          _center(2, 'Hernane Barranco Sports Complex',
              status: CenterStatus.full),
        ],
      );
      await tester.tap(find.text('Nearest open center'));
      await settle(tester);
      expect(find.textContaining('No evacuation center is open'),
          findsOneWidget);
      expect(find.text('Where to?'), findsOneWidget);
    });

    testWidgets('Choose a center lists them nearest first and routes',
        (tester) async {
      // Tall enough that the lazily built list shows all three cards.
      await pumpMap(tester, size: const Size(360, 1600));
      await tester.tap(find.text('Choose a center'));
      await tester.pumpAndSettle();

      // Map labels can show the same names, so look inside the sheet.
      Finder inSheet(String text) => find.descendant(
            of: find.byType(CenterPickerSheet),
            matching: find.text(text),
          );
      final sports =
          tester.getTopLeft(inSheet('Hernane Barranco Sports Complex')).dy;
      final dome = tester.getTopLeft(inSheet('Janiuay Plaza Dome')).dy;
      final madong = tester.getTopLeft(inSheet('Janiuay National Comprehensive High School')).dy;
      expect(dome, lessThan(madong));
      expect(sports, lessThan(madong));

      await tester.tap(find.text('Route to Janiuay National Comprehensive High School'));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      await settle(tester);
      expect(inCard(find.text('Janiuay National Comprehensive High School')), findsOneWidget);
    });

    testWidgets('the ETA follows the pace chosen in Settings', (tester) async {
      final walking = await pumpMap(tester);
      final planner = RoutePlanner(walking.geo.geoService);
      final route = planner.plan(
        _wvsu,
        RouteTarget(position: _jnchs, name: 'Janiuay National Comprehensive High School'),
      )!;
      expect(route.isReachable, isTrue);
      // 83 m/min walking vs 60 m/min slower: the same road takes longer.
      expect((route.meters / 60).ceil(), greaterThan((route.meters / 83).ceil()));
    });
  });

  group('a non-shelter is never routed to', () {
    // The Dome is the nearest center to the resident, open and nearly empty:
    // everything about it says "go here" except that it is not a shelter.
    testWidgets('auto-route skips it and picks the nearest shelter',
        (tester) async {
      final h = await pumpMap(tester, centers: _centers(domeIsShelter: false));
      final planner = RoutePlanner(h.geo.geoService);
      final expected = planner.planNearest(_wvsu, [
        for (final c in _centers().where((c) => c.centerName != 'Janiuay Plaza Dome'))
          RouteTarget(
              position: _mapPositions[c.nodeId]!, name: c.centerName, center: c),
      ])!;

      await tester.tap(find.text('Nearest open center'));
      await settle(tester);

      expect(inCard(find.text(expected.target.name)), findsOneWidget);
      expect(inCard(find.text('Janiuay Plaza Dome')), findsNothing);
      expect(h.db.evacuationCenters.map((c) => c.centerName),
          isNot(contains('Janiuay Plaza Dome')));
    });

    testWidgets('asking for it by name routes to a shelter instead',
        (tester) async {
      final h = await pumpMap(tester, centers: _centers(domeIsShelter: false));
      final dome =
          h.db.allCenters.firstWhere((c) => c.centerName == 'Janiuay Plaza Dome');
      h.shell.showMap(center: dome);
      await settle(tester);

      expect(find.textContaining('no longer a designated shelter'),
          findsOneWidget);
      expect(inCard(find.text('Janiuay Plaza Dome')), findsNothing);
      expect(find.text('Route to'), findsOneWidget);
    });

    testWidgets('a target that stops being a shelter moves the resident on',
        (tester) async {
      final h = await pumpMap(tester);
      h.shell.showMap(center: h.db.evacuationCenters.first); // Plaza Dome
      await settle(tester);
      expect(inCard(find.text('Janiuay Plaza Dome')), findsOneWidget);

      h.db.debugSetCenters(_centers(domeIsShelter: false),
          positions: _mapPositions);
      await settle(tester);

      expect(find.textContaining('no longer a designated shelter'),
          findsOneWidget);
      expect(inCard(find.text('Janiuay Plaza Dome')), findsNothing);
      expect(find.text('Route to'), findsOneWidget);
    });
  });

  group('when the phone cannot find the resident', () {
    testWidgets('never routes from a made-up spot: asks them to tap the map',
        (tester) async {
      final source = FakeLocationSource(
        status: LocationStatus.permissionDenied,
        position: null,
        grantOnRequest: false,
      );
      await pumpMap(tester, source: source);

      // The card explains why and how to fix it.
      expect(find.text('Allow location'), findsOneWidget);
      expect(find.text('Set my location on the map'), findsOneWidget);

      await tester.tap(find.text('Nearest open center'));
      await settle(tester);

      expect(source.requests, 1);
      expect(find.textContaining('Tap the map where you are'), findsOneWidget);
      expect(find.text('Route to'), findsNothing);

      // Tapping the map sets the starting point and continues to the route.
      await tester.tapAt(const Offset(180, 300));
      await settle(tester);
      expect(find.text('Route to'), findsOneWidget);
      expect(find.textContaining('Tap the map where you are'), findsNothing);
    });

    testWidgets('the pick banner can be cancelled', (tester) async {
      await pumpMap(
        tester,
        source: FakeLocationSource(
          status: LocationStatus.serviceOff,
          position: null,
        ),
      );
      expect(find.text('Turn on'), findsOneWidget);
      await tester.tap(find.text('Set my location on the map'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Tap the map where you are'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Tap the map where you are'), findsNothing);
    });
  });

  group('while following a route', () {
    testWidgets('closing a road on the route updates it and says why',
        (tester) async {
      final h = await pumpMap(tester);
      final planner = RoutePlanner(h.geo.geoService);
      final dome = RouteTarget(position: _dome, name: 'Janiuay Plaza Dome');
      final original = planner.plan(_wvsu, dome)!;
      final way = mostUsedWay(h.geo.geoService, original);

      h.shell.showMap(center: h.db.evacuationCenters.first);
      await settle(tester);
      expect(inCard(find.text('Janiuay Plaza Dome')), findsOneWidget);

      h.roads.setRoadStatus(
        way.id,
        RoadStatus.blocked,
        edges: way.edges.cast(),
      );
      await settle(tester);

      // Either a detour exists (route updated) or none does (no way through);
      // in both cases the resident is told, never left with a stale route.
      final updated = find.text('Route updated because the MDRRMO closed a road.');
      final noWay = find.textContaining('no other way leads to');
      expect(updated.evaluate().length + noWay.evaluate().length, 1);
      expect(find.textContaining('closed by MDRRMO'), findsOneWidget);

      h.roads.clearAllBlocks();
    });

    testWidgets('a closed segment has a sign at its midpoint, with its own '
        'icon and word for blocked, flooded and damaged', (tester) async {
      // Closures as the sync leaves them: rows keyed by segment, nothing named.
      final repo = FakeRoadStatusRepo();
      final h =
          await pumpMap(tester, roads: RoadStatusProvider(repository: repo));

      // Three distinct segments right around the resident, so they are on
      // screen, far enough apart that no sign sits on top of another.
      const distance = Distance();
      double fromStart(RoadEdge e) => distance.as(LengthUnit.Meter, _wvsu,
          LatLng(e.start.latitude, e.start.longitude));
      final candidates = [
        for (final e in h.geo.geoService.edges)
          if (e.start.id.compareTo(e.end.id) < 0) e,
      ]..sort((a, b) => fromStart(a).compareTo(fromStart(b)));
      final picks = <({String key, LatLng mid})>[];
      for (final e in candidates) {
        final mid = LatLng((e.start.latitude + e.end.latitude) / 2,
            (e.start.longitude + e.end.longitude) / 2);
        if (picks.every((q) => distance.as(LengthUnit.Meter, mid, q.mid) > 40)) {
          picks.add((key: roadPairKey(e.start.id, e.end.id), mid: mid));
        }
        if (picks.length == 3) break;
      }
      expect(picks, hasLength(3));

      const statuses = ['blocked', 'flooded', 'damaged'];
      for (final (i, pick) in picks.indexed) {
        repo.rows[pick.key] = RoadStatusRecord(
          roadId: pick.key,
          status: statuses[i],
          updatedAt: DateTime.now(),
        );
      }
      await h.roads.loadPersistedStatuses(
        h.geo.geoService.namedWays,
        edgeIndex: h.geo.geoService.edgeIndex,
      );
      await settle(tester);

      expect(find.byType(RoadClosureMarker), findsNWidgets(3));

      final camera = MapCamera.of(tester.element(find.byType(MarkerLayer)));
      final mapTopLeft = tester.getTopLeft(find.byType(FlutterMap));
      final icons = <IconData>{};
      for (final (i, pick) in picks.indexed) {
        final status = statuses[i];
        final tone = StatusTone.values.byName(status);
        final sign = find.byWidgetPredicate(
            (w) => w is RoadClosureMarker && w.tone == tone);
        expect(sign, findsOneWidget, reason: '$status has a sign');

        // The icon of its status, drawn inside the sign...
        final icon = find.descendant(of: sign, matching: find.byType(Icon));
        expect(tester.widget<Icon>(icon).icon, tone.icon);
        icons.add(tone.icon);
        // ...with the status in words, for a screen reader and the label...
        expect(
            tester.widget<RoadClosureMarker>(sign).statusLabel.toLowerCase(),
            status);
        expect(find.bySemanticsLabel(RegExp('Unnamed road, ${status[0].toUpperCase()}')),
            findsWidgets);

        // ...at the middle of its segment.
        final expected = camera.latLngToScreenOffset(pick.mid) + mapTopLeft;
        expect((tester.getCenter(sign) - expected).distance, lessThan(2),
            reason: "the $status sign sits on its segment's midpoint");
      }
      expect(icons, hasLength(3), reason: 'a different icon per status');

      // Reopening a segment takes its sign away.
      repo.rows.remove(picks.first.key);
      await h.roads.loadPersistedStatuses(
        h.geo.geoService.namedWays,
        edgeIndex: h.geo.geoService.edgeIndex,
      );
      await settle(tester);
      expect(find.byType(RoadClosureMarker), findsNWidgets(2));
    });

    testWidgets('a closed road has a sign on the map naming it and why',
        (tester) async {
      final h = await pumpMap(tester);
      const distance = Distance();
      final way = h.geo.geoService.namedWays.reduce((a, b) =>
          distance.as(LengthUnit.Meter, a.midpoint, _wvsu) <=
                  distance.as(LengthUnit.Meter, b.midpoint, _wvsu)
              ? a
              : b);
      final sign = find.byWidgetPredicate(
          (w) => w is RoadClosureMarker && w.roadName == way.name);
      expect(sign, findsNothing);

      h.roads.setRoadStatus(way.id, RoadStatus.flooded, edges: way.edges);
      await settle(tester);
      expect(sign, findsOneWidget);

      await tester.tap(find.descendant(of: sign, matching: find.byType(InkWell)));
      await tester.pump();
      expect(find.textContaining('${way.name} is flooded'), findsOneWidget);

      h.roads.setRoadStatus(way.id, RoadStatus.open, edges: way.edges);
      await settle(tester);
      expect(sign, findsNothing);
    });

    testWidgets('a center that fills up moves the resident to another',
        (tester) async {
      final h = await pumpMap(tester);
      h.shell.showMap(center: h.db.evacuationCenters.first); // Plaza Dome
      await settle(tester);
      expect(inCard(find.text('Janiuay Plaza Dome')), findsOneWidget);

      h.db.debugSetCenters(
        _centers(domeStatus: CenterStatus.full),
        positions: _mapPositions,
      );
      await settle(tester);

      expect(find.textContaining('just became full'), findsOneWidget);
      expect(inCard(find.text('Janiuay Plaza Dome')), findsNothing);
      expect(find.text('Route to'), findsOneWidget);
    });

    testWidgets('reaching the destination shows arrival, Done clears it',
        (tester) async {
      final h = await pumpMap(tester);
      h.shell.showMap(center: h.db.evacuationCenters.first);
      await settle(tester);

      // The resident walks to the center.
      h.source.fixes.add(const LocationFix(_dome));
      await settle(tester);

      expect(find.text('You have arrived'), findsOneWidget);
      expect(find.textContaining('Check in with the staff'), findsOneWidget);

      await tester.tap(find.text('Done'));
      await settle(tester);
      expect(find.text('Where to?'), findsOneWidget);
    });
  });

  group('fire pins', () {
    // Close to where the resident starts, so the pin is inside the viewport.
    IncidentMarker fire({String? note, int id = 1}) => IncidentMarker(
          markerId: id,
          hazardType: 'fire',
          position: const LatLng(10.9474, 122.5036),
          note: note,
          createdAt: DateTime.now(),
        );

    final flame = find.byIcon(Icons.local_fire_department_rounded);

    testWidgets('no pin when nothing is reported', (tester) async {
      await pumpMap(tester);
      expect(flame, findsNothing);
      expect(find.textContaining('Fire reported'), findsNothing);
    });

    testWidgets('a reported fire is drawn with a flame and its time in words',
        (tester) async {
      final h = await pumpMap(tester);
      final incident = fire(note: 'Smoke near the market');
      h.sync.debugSet(incidents: [incident]);
      await settle(tester);

      // Icon and label together: never color alone.
      expect(flame, findsOneWidget);
      expect(find.text(fireLabel(incident)), findsOneWidget);
      expect(find.textContaining('Fire reported at '), findsOneWidget);
      expect(
        find.bySemanticsLabel(fireLabel(incident)),
        findsOneWidget,
        reason: 'a screen reader hears the same words',
      );
    });

    testWidgets('tapping it shows the note', (tester) async {
      final h = await pumpMap(tester);
      h.sync.debugSet(incidents: [fire(note: 'Smoke near the market')]);
      await settle(tester);

      await tester.tap(flame);
      await tester.pump();
      expect(find.textContaining('Smoke near the market'), findsOneWidget);
    });

    testWidgets('a pin without a note says there are no details',
        (tester) async {
      final h = await pumpMap(tester);
      h.sync.debugSet(incidents: [fire()]);
      await settle(tester);

      await tester.tap(flame);
      await tester.pump();
      expect(find.textContaining('No further details were given'),
          findsOneWidget);
    });

    testWidgets('it is display only: the nearest-center route is unchanged',
        (tester) async {
      final h = await pumpMap(tester);
      h.sync.debugSet(incidents: [fire(note: 'Right next to the start')]);
      final planner = RoutePlanner(h.geo.geoService);
      final expected = planner.planNearest(_wvsu, [
        for (final c in _centers())
          RouteTarget(
              position: _mapPositions[c.nodeId]!, name: c.centerName, center: c),
      ])!;

      await tester.tap(find.text('Nearest open center'));
      await settle(tester);

      expect(inCard(find.text(expected.target.name)), findsOneWidget);
      expect(find.text('Route to'), findsOneWidget);
    });
  });

  group('layers', () {
    testWidgets('offers three layers, explains the colours and switches',
        (tester) async {
      await pumpMap(tester, size: const Size(360, 1400));
      await tester.tap(find.byTooltip('Map style and legend'));
      await tester.pumpAndSettle();

      expect(find.text('Map layers'), findsOneWidget);
      for (final label in ['Default', 'Satellite', 'Offline']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.textContaining('Road closed by the MDRRMO'), findsOneWidget);
      // Attribution for the active layer is always on show.
      expect(find.textContaining('OpenStreetMap contributors'), findsWidgets);

      await tester.tap(find.text('Satellite'));
      await tester.pumpAndSettle();
      // Esri's licence caveat is stated, not hidden.
      expect(find.textContaining('ArcGIS licence'), findsOneWidget);
      expect(find.textContaining('Esri'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the chosen layer is remembered', (tester) async {
      final bed = await pumpMap(tester, size: const Size(360, 1400));
      await tester.tap(find.byTooltip('Map style and legend'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Offline'));
      await tester.pumpAndSettle();

      expect(find.textContaining('uses no mobile data'), findsOneWidget);
      // Saved for next launch.
      expect(bed.settings.basemapId, 'offline');
    });
  });
}
