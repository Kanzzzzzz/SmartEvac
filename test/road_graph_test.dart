import 'dart:convert';
import 'dart:io';

import 'package:evacuation_app/data/models/road_node.dart';
import 'package:evacuation_app/data/sources/geojson_service.dart';
import 'package:evacuation_app/domain/services/pathfinding_service.dart';
import 'package:evacuation_app/presentation/state/road_status_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'support/admin_fakes.dart';

/// Two roads between A and C:
///
///   A ---- B ---- C        "Main Road"   (short, direct)
///   |             |
///   D ----------- F        "Detour Road" (longer way round)
const _tinyNetwork = {
  'type': 'FeatureCollection',
  'features': [
    {
      'type': 'Feature',
      'properties': {'@id': 'way/1', 'name': 'Main Road', 'highway': 'primary'},
      'geometry': {
        'type': 'LineString',
        'coordinates': [
          [122.500, 10.980],
          [122.501, 10.980],
          [122.502, 10.980],
        ],
      },
    },
    {
      'type': 'Feature',
      'properties': {'@id': 'way/2', 'name': 'Detour Road', 'highway': 'tertiary'},
      'geometry': {
        'type': 'LineString',
        'coordinates': [
          [122.500, 10.980],
          [122.500, 10.981],
          [122.502, 10.981],
          [122.502, 10.980],
        ],
      },
    },
    {
      // Unnamed: part of the graph but not addressable from the dashboard.
      'type': 'Feature',
      'properties': {'@id': 'way/3', 'highway': 'footway'},
      'geometry': {
        'type': 'LineString',
        'coordinates': [
          [122.5005, 10.980],
          [122.5005, 10.9795],
        ],
      },
    },
  ],
};

const _pointA = LatLng(10.980, 122.500);
const _pointC = LatLng(10.980, 122.502);

GeoJsonService _tinyService() =>
    GeoJsonService()..parseGeoJson(Map<String, dynamic>.from(_tinyNetwork));

/// True when [path] travels between [a] and [b] in either direction.
bool _usesSegment(List<RoadNode> path, RoadNode a, RoadNode b) {
  for (var i = 0; i < path.length - 1; i++) {
    final x = path[i].id, y = path[i + 1].id;
    if ((x == a.id && y == b.id) || (x == b.id && y == a.id)) return true;
  }
  return false;
}

void main() {
  group('GeoJsonService.parseGeoJson', () {
    test('builds two directed edges per segment and links them as reverses', () {
      final service = _tinyService();

      // Main: 2 segments, Detour: 3 segments, footway: 1 segment
      expect(service.edges, hasLength(6));
      for (final edge in service.edges) {
        final back = edge.reverse!;
        expect(back.start.id, edge.end.id);
        expect(back.end.id, edge.start.id);
        expect(back.reverse, same(edge));
        expect(back.weight, edge.weight);
      }
      // Every directed edge appears in the adjacency list of its start node.
      final adjacent = service.adjacencyList.values.expand((e) => e).length;
      expect(adjacent, 12);
    });

    test('joins roads that share a coordinate', () {
      final service = _tinyService();
      final a = service.findNearestNode(_pointA)!;
      // A is the start of both named roads: 2 outgoing edges.
      expect(service.adjacencyList[a.id], hasLength(2));
    });

    test('lists only named ways, with stable ids and highway class', () {
      final service = _tinyService();
      expect(service.namedWays.map((w) => w.name), ['Detour Road', 'Main Road']);

      final main = service.namedWays.firstWhere((w) => w.id == 'way/1');
      expect(main.highway, 'primary');
      expect(main.isMajor, isTrue);
      expect(main.edges, hasLength(2));
      expect(main.lengthMeters, greaterThan(150));
      expect(service.namedWays.firstWhere((w) => w.id == 'way/2').isMajor, isFalse);
    });

    test('re-parsing replaces the previous graph', () {
      final service = _tinyService()
        ..parseGeoJson(Map<String, dynamic>.from(_tinyNetwork));
      expect(service.edges, hasLength(6));
      expect(service.namedWays, hasLength(2));
    });
  });

  group('PathfindingService', () {
    late GeoJsonService service;
    late PathfindingService pathfinder;
    late RoadNode a, c;

    setUp(() {
      service = _tinyService();
      pathfinder = PathfindingService(service.adjacencyList);
      a = service.findNearestNode(_pointA)!;
      c = service.findNearestNode(_pointC)!;
    });

    test('takes the shortest road', () {
      final path = pathfinder.findPath(a, c);
      expect(path.first.id, a.id);
      expect(path.last.id, c.id);
      expect(path, hasLength(3)); // A -> B -> C along Main Road
    });

    test('start equals end returns just that node', () {
      expect(pathfinder.findPath(a, a).map((n) => n.id), [a.id]);
    });

    test('routes around a blocked edge', () {
      final main = service.namedWays.firstWhere((w) => w.name == 'Main Road');
      main.edges.first.isAccessible = false;
      main.edges.first.reverse!.isAccessible = false;

      final path = pathfinder.findPath(a, c);
      expect(path, hasLength(4)); // A -> D -> F -> C along Detour Road
    });

    test('returns an empty path when every route is blocked', () {
      final status = RoadStatusProvider();
      for (final way in service.namedWays) {
        status.setRoadStatus(way.id, RoadStatus.blocked, edges: way.edges);
      }
      expect(pathfinder.findPath(a, c), isEmpty);
    });

    test('a road blocked one way is also blocked when travelling the other way', () {
      final status = RoadStatusProvider();
      final main = service.namedWays.firstWhere((w) => w.name == 'Main Road');
      status.setRoadStatus(main.id, RoadStatus.flooded, edges: main.edges);

      // Both directions must avoid Main Road.
      expect(pathfinder.findPath(a, c), hasLength(4));
      expect(pathfinder.findPath(c, a), hasLength(4));
    });

    test('reopening a road makes it usable again', () {
      final status = RoadStatusProvider();
      final main = service.namedWays.firstWhere((w) => w.name == 'Main Road');
      status.setRoadStatus(main.id, RoadStatus.damaged, edges: main.edges);
      expect(pathfinder.findPath(a, c), hasLength(4));

      status.setRoadStatus(main.id, RoadStatus.open, edges: main.edges);
      expect(pathfinder.findPath(a, c), hasLength(3));
    });
  });

  group('RoadStatusProvider', () {
    test('tracks status per road and counts blocked roads', () {
      final service = _tinyService();
      final status = RoadStatusProvider();
      final main = service.namedWays.firstWhere((w) => w.name == 'Main Road');

      expect(status.getRoadStatus(main.id), RoadStatus.open);
      expect(status.blockedRoadCount, 0);

      status.setRoadStatus(main.id, RoadStatus.blocked, edges: main.edges);
      expect(status.getRoadStatus(main.id), RoadStatus.blocked);
      expect(status.blockedRoadCount, 1);
      // Two-way segments are listed once.
      expect(status.blockedEdgeCount, main.edges.length);
      expect(status.getAllBlockedEdges(), hasLength(main.edges.length));

      final e = main.edges.first;
      expect(status.isEdgeBlockedByNodes(e.start.id, e.end.id), isTrue);
      expect(status.isEdgeBlockedByNodes(e.end.id, e.start.id), isTrue);
    });

    test('blocking flags both directions of each edge; unblocking restores them', () {
      final service = _tinyService();
      final status = RoadStatusProvider();
      final edge = service.edges.first;

      status.blockEdge(edge);
      expect(edge.isAccessible, isFalse);
      expect(edge.reverse!.isAccessible, isFalse);

      status.unblockEdge(edge);
      expect(edge.isAccessible, isTrue);
      expect(edge.reverse!.isAccessible, isTrue);
    });

    test('clearAllBlocks restores every edge and status', () {
      final service = _tinyService();
      final status = RoadStatusProvider();
      for (final way in service.namedWays) {
        status.setRoadStatus(way.id, RoadStatus.blocked, edges: way.edges);
      }
      status.clearAllBlocks();

      expect(status.blockedEdgeCount, 0);
      expect(status.blockedRoadCount, 0);
      for (final edge in service.edges) {
        expect(edge.isAccessible, isTrue);
        expect(edge.reverse!.isAccessible, isTrue);
      }
    });

    test('notifies listeners and bumps the revision on every change', () {
      final service = _tinyService();
      final status = RoadStatusProvider();
      var notified = 0;
      status.addListener(() => notified++);
      final start = status.revision;

      final main = service.namedWays.firstWhere((w) => w.name == 'Main Road');
      status.setRoadStatus(main.id, RoadStatus.blocked, edges: main.edges);
      status.setRoadStatus(main.id, RoadStatus.open, edges: main.edges);

      expect(notified, 2);
      expect(status.revision, start + 2);
    });

    test('a persisted block survives a restart via loadPersistedStatuses',
        () async {
      final service = _tinyService();
      final repo = FakeRoadStatusRepo();
      final main = service.namedWays.firstWhere((w) => w.name == 'Main Road');

      final status = RoadStatusProvider(repository: repo);
      status.setRoadStatus(main.id, RoadStatus.blocked,
          edges: main.edges, roadName: main.name);
      // The write-through is fire-and-forget; give it a turn to land.
      await Future<void>.delayed(Duration.zero);
      expect(repo.rows[main.id]?.status, RoadStatus.blocked.name);

      // A real restart re-parses the geojson into fresh edge objects, so
      // reset these ones to open before "restarting" to prove
      // loadPersistedStatuses is what re-blocks them, not leftover state.
      for (final edge in main.edges) {
        edge.isAccessible = true;
        edge.reverse!.isAccessible = true;
      }

      final restarted = RoadStatusProvider(repository: repo);
      await restarted.loadPersistedStatuses(service.namedWays);

      expect(restarted.getRoadStatus(main.id), RoadStatus.blocked);
      for (final edge in main.edges) {
        expect(edge.isAccessible, isFalse);
        expect(edge.reverse!.isAccessible, isFalse);
      }
    });
  });

  // Runs against the real bundled network so a data change that breaks
  // routing or the dashboard's road list is caught.
  group('Janiuay road network', () {
    late GeoJsonService service;
    late PathfindingService pathfinder;

    LatLng landmark(String name) {
      final data = jsonDecode(File('assets/data/landmarks.geojson').readAsStringSync());
      final f = (data['features'] as List)
          .firstWhere((f) => f['properties']['name'] == name);
      final c = f['geometry']['coordinates'];
      return LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble());
    }

    setUpAll(() {
      service = GeoJsonService()
        ..parseGeoJson(jsonDecode(
          File(GeoJsonService.roadNetworkAsset).readAsStringSync(),
        ));
      pathfinder = PathfindingService(service.adjacencyList);
    });

    test('loads a graph and a list of named roads for the dashboard', () {
      expect(service.nodes, isNotEmpty);
      expect(service.edges, isNotEmpty);
      expect(service.namedWays, isNotEmpty);
      // ids are unique so the dashboard can key its state on them
      final ids = service.namedWays.map((w) => w.id).toSet();
      expect(ids, hasLength(service.namedWays.length));
    });

    test('routes between two landmarks within the thesis time budget', () {
      final start = service.findNearestNode(landmark('Janiuay Plaza Dome'))!;
      final end = service.findNearestNode(landmark('Madong Covered Gym'))!;

      final watch = Stopwatch()..start();
      final path = pathfinder.findPath(start, end);
      watch.stop();

      // ignore: avoid_print
      print('Route of ${path.length} nodes computed in ${watch.elapsedMilliseconds} ms');
      expect(path, isNotEmpty);
      expect(path.first.id, start.id);
      expect(path.last.id, end.id);
      // Thesis non-functional requirement: under 2 seconds (1.5 s in the
      // requirements table); this is on a desktop, not a mid-range phone.
      expect(watch.elapsedMilliseconds, lessThan(1500));
    });

    test('blocking a road on the route forces a different route', () {
      final start = service.findNearestNode(landmark('Janiuay Plaza Dome'))!;
      final end = service.findNearestNode(landmark('Madong Covered Gym'))!;
      final original = pathfinder.findPath(start, end);
      expect(original, isNotEmpty);

      // Find the named way the route travels along the longest.
      final onRoute = <String, int>{};
      for (final way in service.namedWays) {
        for (final edge in way.edges) {
          if (_usesSegment(original, edge.start, edge.end)) {
            onRoute[way.id] = (onRoute[way.id] ?? 0) + 1;
          }
        }
      }
      // The chosen landmarks are joined by named roads, so the dashboard can
      // block part of the route. If the data changes and this fails, pick
      // landmarks whose route uses a named road.
      expect(onRoute, isNotEmpty);
      final wayId = onRoute.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
      final way = service.namedWays.firstWhere((w) => w.id == wayId);
      // ignore: avoid_print
      print('Blocking "${way.name}" (${onRoute[wayId]} route segments of ${way.edges.length})');

      final status = RoadStatusProvider();
      status.setRoadStatus(way.id, RoadStatus.blocked, edges: way.edges);
      final rerouted = pathfinder.findPath(start, end);

      for (final edge in way.edges) {
        expect(_usesSegment(rerouted, edge.start, edge.end), isFalse,
            reason: 'route must not use a blocked segment in either direction');
      }

      status.clearAllBlocks();
      expect(pathfinder.findPath(start, end).length, original.length);
    });
  });
}
