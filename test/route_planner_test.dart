import 'dart:convert';
import 'dart:io';

import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/data/sources/geojson_service.dart';
import 'package:evacuation_app/domain/services/route_planner.dart';
import 'package:evacuation_app/presentation/state/road_status_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// Two separate roads far apart, so nothing connects them.
const _islands = {
  'type': 'FeatureCollection',
  'features': [
    {
      'type': 'Feature',
      'properties': {'@id': 'way/1', 'name': 'West Road', 'highway': 'primary'},
      'geometry': {
        'type': 'LineString',
        'coordinates': [
          [122.500, 10.950],
          [122.501, 10.950],
        ],
      },
    },
    {
      'type': 'Feature',
      'properties': {'@id': 'way/2', 'name': 'East Road', 'highway': 'primary'},
      'geometry': {
        'type': 'LineString',
        'coordinates': [
          [122.520, 10.960],
          [122.521, 10.960],
        ],
      },
    },
  ],
};

RouteTarget target(String name, LatLng position) => RouteTarget(
      name: name,
      position: position,
      center: EvacuationCenter(
        nodeId: name.hashCode,
        centerName: name,
        maxCapacity: 100,
      ),
    );

void main() {
  group('RoutePlanner on a network with two unconnected roads', () {
    late RoutePlanner planner;
    setUp(() {
      planner = RoutePlanner(
        GeoJsonService()..parseGeoJson(Map<String, dynamic>.from(_islands)),
      );
    });

    test('reports unreachable instead of inventing a route', () {
      final route = planner.plan(
        const LatLng(10.950, 122.500),
        target('East', const LatLng(10.960, 122.521)),
      );
      expect(route, isNotNull);
      expect(route!.isReachable, isFalse);
      expect(route.points, isEmpty);
    });

    test('planNearest returns null when no target can be reached', () {
      final route = planner.planNearest(
        const LatLng(10.950, 122.500),
        [target('East', const LatLng(10.960, 122.521))],
      );
      expect(route, isNull);
    });

    test('a start already at the target is a zero-length route', () {
      final route = planner.plan(
        const LatLng(10.950, 122.5005),
        target('Here', const LatLng(10.950, 122.5005)),
      );
      expect(route!.isReachable, isTrue);
      expect(route.meters, 0);
    });

    test('measures how far a point is from the nearest road', () {
      final d = planner.distanceToRoad(const LatLng(10.950, 122.500));
      expect(d, lessThan(1));
      final far = planner.distanceToRoad(const LatLng(10.99, 122.55));
      expect(far, greaterThan(1000));
    });

    test('an empty network yields null rather than crashing', () {
      final empty = RoutePlanner(GeoJsonService());
      expect(empty.plan(const LatLng(10, 122), target('x', const LatLng(10, 122))),
          isNull);
      expect(empty.distanceToRoad(const LatLng(10, 122)), isNull);
    });
  });

  group('RoutePlanner on the real Janiuay network', () {
    late GeoJsonService service;
    late RoutePlanner planner;
    late Map<String, LatLng> landmarks;

    setUpAll(() {
      service = GeoJsonService()
        ..parseGeoJson(jsonDecode(
          File(GeoJsonService.roadNetworkAsset).readAsStringSync(),
        ));
      planner = RoutePlanner(service);
      final data =
          jsonDecode(File('assets/data/landmarks.geojson').readAsStringSync());
      landmarks = {
        for (final f in data['features'] as List)
          f['properties']['name'] as String: LatLng(
            (f['geometry']['coordinates'][1] as num).toDouble(),
            (f['geometry']['coordinates'][0] as num).toDouble(),
          ),
      };
    });

    tearDown(() => RoadStatusProvider().clearAllBlocks());

    RouteTarget landmark(String name) => target(name, landmarks[name]!);

    test('plans a route whose road length is at least the straight line', () {
      final from = landmarks['Janiuay Plaza Dome']!;
      final route = planner.plan(from, landmark('Madong Covered Gym'))!;
      expect(route.isReachable, isTrue);
      const straight = Distance();
      final crow = straight.as(
          LengthUnit.Meter, from, landmarks['Madong Covered Gym']!);
      expect(route.meters, greaterThanOrEqualTo(crow * 0.95));
      expect(route.points.length, route.nodes.length);
    });

    test('planNearest picks the shortest by road distance', () {
      final from = landmarks['West Visayas State University - Janiuay Campus']!;
      final targets = [
        landmark('Madong Covered Gym'),
        landmark('Janiuay Plaza Dome'),
        landmark('Hernane Barranco Sports Complex'),
        landmark('Jibolo Elementary School'),
      ];
      final best = planner.planNearest(from, targets)!;
      final all = [for (final t in targets) planner.plan(from, t)!];
      final shortest = all.reduce((a, b) => a.meters <= b.meters ? a : b);
      expect(best.target.name, shortest.target.name);
      expect(best.meters, closeTo(shortest.meters, 0.001));
    });

    test('a closed road changes the route and reopening restores it', () {
      final from = landmarks['Janiuay Plaza Dome']!;
      final to = landmark('Madong Covered Gym');
      final original = planner.plan(from, to)!;

      // Close the named road the route follows the longest.
      final usage = <String, int>{};
      final ids = original.nodes.map((n) => n.id).toList();
      for (final way in service.namedWays) {
        for (final edge in way.edges) {
          for (var i = 0; i < ids.length - 1; i++) {
            if ((ids[i] == edge.start.id && ids[i + 1] == edge.end.id) ||
                (ids[i] == edge.end.id && ids[i + 1] == edge.start.id)) {
              usage[way.id] = (usage[way.id] ?? 0) + 1;
            }
          }
        }
      }
      expect(usage, isNotEmpty);
      final wayId =
          usage.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
      final way = service.namedWays.firstWhere((w) => w.id == wayId);

      final status = RoadStatusProvider();
      status.setRoadStatus(way.id, RoadStatus.blocked, edges: way.edges);
      final detour = planner.plan(from, to)!;
      expect(detour.signature, isNot(original.signature));
      if (detour.isReachable) {
        expect(detour.meters, greaterThanOrEqualTo(original.meters - 0.001));
      }

      status.clearAllBlocks();
      final restored = planner.plan(from, to)!;
      expect(restored.signature, original.signature);
      expect(restored.meters, closeTo(original.meters, 0.001));
    });
  });
}
