import 'package:evacuation_app/data/models/road_edge.dart';
import 'package:evacuation_app/data/models/road_status_record.dart';
import 'package:evacuation_app/data/sources/geojson_service.dart';
import 'package:evacuation_app/presentation/state/road_status_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/admin_fakes.dart';

/// How synced closures reach the road graph: stored rows -> edges blocked in
/// both directions, an open road is simply absent, and a restart restores it.
void main() {
  // Main Street runs west to east in two segments; a side lane (unnamed) leaves
  // it at the middle node.
  late GeoJsonService geo;
  late String mainWest; // Main Street, first segment
  late String lane; // the unnamed lane

  setUp(() {
    geo = GeoJsonService()
      ..parseGeoJson({
        'features': [
          {
            'geometry': {
              'type': 'LineString',
              'coordinates': [
                [122.500, 10.950],
                [122.510, 10.950],
                [122.520, 10.950],
              ],
            },
            'properties': {'name': 'Main Street', '@id': 'way/1'},
          },
          {
            'geometry': {
              'type': 'LineString',
              'coordinates': [
                [122.510, 10.950],
                [122.510, 10.960],
              ],
            },
            'properties': <String, dynamic>{},
          },
        ],
      });
    mainWest = roadPairKey('10.95_122.5', '10.95_122.51');
    lane = roadPairKey('10.95_122.51', '10.96_122.51');
  });

  RoadStatusRecord row(
    String id,
    String status, {
    String? name,
    String? reason,
    DateTime? at,
  }) =>
      RoadStatusRecord(
        roadId: id,
        roadName: name,
        status: status,
        updatedAt: at ?? DateTime(2026, 10, 2, 7),
        reason: reason,
      );

  Future<RoadStatusProvider> load(
    FakeRoadStatusRepo repo, [
    RoadStatusProvider? into,
  ]) async {
    final roads = into ?? RoadStatusProvider(repository: repo);
    await roads.loadPersistedStatuses(geo.namedWays, edgeIndex: geo.edgeIndex);
    return roads;
  }

  test('the edge index has one forward edge per physical segment', () {
    expect(geo.edgeIndex.keys.toSet(), {
      mainWest,
      roadPairKey('10.95_122.51', '10.95_122.52'),
      lane,
    });
    // However the ids are ordered, the key is the same.
    expect(roadPairKey('b', 'a'), roadPairKey('a', 'b'));
  });

  test('a named closure blocks the segment in both directions', () async {
    final repo = FakeRoadStatusRepo()
      ..rows[mainWest] = row(mainWest, 'blocked', name: 'Main Street');
    final roads = await load(repo);

    final edge = geo.edgeIndex[mainWest]!;
    expect(edge.isAccessible, isFalse);
    expect(edge.reverse!.isAccessible, isFalse);
    expect(roads.isEdgeBlockedByNodes(edge.start.id, edge.end.id), isTrue);
    expect(roads.isEdgeBlockedByNodes(edge.end.id, edge.start.id), isTrue);
    // Only that segment: the rest of the street is open.
    final other = geo.edgeIndex[roadPairKey('10.95_122.51', '10.95_122.52')]!;
    expect(other.isAccessible, isTrue);
  });

  test('an unnamed segment works the same way', () async {
    final repo = FakeRoadStatusRepo()
      ..rows[lane] = row(lane, 'flooded', reason: 'River overflow');
    final roads = await load(repo);

    final edge = geo.edgeIndex[lane]!;
    expect(edge.isAccessible, isFalse);
    expect(edge.reverse!.isAccessible, isFalse);
    final closure = roads.closures.single;
    expect(closure.roadName, isNull);
    expect(closure.status, RoadStatus.flooded);
    expect(closure.reason, 'River overflow');
    expect(roads.blockedRoadCount, 1);
  });

  test('closures list newest first, with name, status, reason and time',
      () async {
    final older = DateTime(2026, 10, 1, 9);
    final newer = DateTime(2026, 10, 2, 7);
    final repo = FakeRoadStatusRepo()
      ..rows[mainWest] =
          row(mainWest, 'blocked', name: 'Main Street', at: older)
      ..rows[lane] = row(lane, 'damaged', reason: 'Washed out', at: newer);
    final roads = await load(repo);

    final list = roads.closures;
    expect([for (final c in list) c.roadName], [null, 'Main Street']);
    expect(list.first.updatedAt, newer);
    expect(list.last.status, RoadStatus.blocked);
  });

  test('two closed segments of one named road count as one road', () async {
    final eastKey = roadPairKey('10.95_122.51', '10.95_122.52');
    final repo = FakeRoadStatusRepo()
      ..rows[mainWest] = row(mainWest, 'blocked', name: 'Main Street')
      ..rows[eastKey] = row(eastKey, 'blocked', name: 'Main Street');
    final roads = await load(repo);
    expect(roads.closures, hasLength(2));
    expect(roads.blockedRoadCount, 1);
  });

  test('the road graph changing the route is signalled by revision', () async {
    final repo = FakeRoadStatusRepo();
    final roads = await load(repo);
    final start = roads.revision;

    repo.rows[mainWest] = row(mainWest, 'blocked', name: 'Main Street');
    await load(repo, roads);
    expect(roads.revision, greaterThan(start),
        reason: 'an active route re-plans when closures arrive');

    final afterBlock = roads.revision;
    repo.rows.clear();
    await load(repo, roads);
    expect(roads.revision, greaterThan(afterBlock),
        reason: 'and again when they are lifted');

    final afterLift = roads.revision;
    await load(repo, roads);
    expect(roads.revision, afterLift, reason: 'nothing changed: no re-plan');
  });

  test('a segment the server dropped is open again', () async {
    final repo = FakeRoadStatusRepo()
      ..rows[mainWest] = row(mainWest, 'blocked', name: 'Main Street');
    final roads = await load(repo);
    expect(geo.edgeIndex[mainWest]!.isAccessible, isFalse);

    repo.rows.clear(); // the next sync stored no closures
    await load(repo, roads);

    expect(geo.edgeIndex[mainWest]!.isAccessible, isTrue);
    expect(geo.edgeIndex[mainWest]!.reverse!.isAccessible, isTrue);
    expect(roads.closures, isEmpty);
    expect(roads.getAllBlockedEdges(), isEmpty);
  });

  test('a stored segment that is not in the graph is ignored', () async {
    final repo = FakeRoadStatusRepo()
      ..rows['x|y'] = row('x|y', 'blocked', name: 'Ghost Road');
    final roads = await load(repo);
    expect(roads.closures, isEmpty);
    expect(roads.getAllBlockedEdges(), isEmpty);
  });

  test('an offline restart restores the last synced closures', () async {
    final repo = FakeRoadStatusRepo()
      ..rows[mainWest] = row(mainWest, 'blocked', name: 'Main Street')
      ..rows[lane] = row(lane, 'flooded');
    await load(repo);

    // New process: fresh graph, fresh provider, same stored rows, no network.
    final restartedGeo = GeoJsonService()
      ..parseGeoJson({
        'features': [
          {
            'geometry': {
              'type': 'LineString',
              'coordinates': [
                [122.500, 10.950],
                [122.510, 10.950],
              ],
            },
            'properties': {'name': 'Main Street', '@id': 'way/1'},
          },
        ],
      });
    final roads = RoadStatusProvider(repository: repo);
    await roads.loadPersistedStatuses(restartedGeo.namedWays,
        edgeIndex: restartedGeo.edgeIndex);

    expect(restartedGeo.edgeIndex[mainWest]!.isAccessible, isFalse);
    expect(roads.closures, hasLength(1), reason: 'the lane is not in this graph');
  });

  test('an older whole-road row still restores, named from the row', () async {
    final repo = FakeRoadStatusRepo()
      ..rows['way/1'] = row('way/1', 'blocked', name: 'Main Street');
    final roads = await load(repo);

    for (final e in geo.namedWays.single.edges) {
      expect(e.isAccessible, isFalse);
    }
    expect(roads.getRoadStatus('way/1'), RoadStatus.blocked);
    expect(roads.closures.single.roadName, 'Main Street');
  });
}
