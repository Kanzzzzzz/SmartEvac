import 'dart:async';

import 'package:flutter/foundation.dart';
import '../../data/models/road_edge.dart';
import '../../data/models/road_status_record.dart';
import '../../data/models/road_way.dart';
import '../../data/repositories/road_status_repository.dart';

enum RoadStatus { open, blocked, flooded, damaged }

/// One road (or road segment) that is currently not open, for the Active
/// closures list.
class RoadClosure {
  const RoadClosure({
    required this.id,
    required this.roadName,
    required this.status,
    required this.updatedAt,
    this.reason,
  });

  /// A segment pair key (`<node>|<node>`) or, for older whole-road closures,
  /// the way id.
  final String id;

  /// Null for an unnamed road.
  final String? roadName;
  final RoadStatus status;
  final DateTime updatedAt;
  final String? reason;
}

/// Shared provider for road status across admin dashboard and user map.
///
/// Blocking works by flipping [RoadEdge.isAccessible] on the live graph
/// objects, which [PathfindingService] already skips. Because the graph holds
/// one edge object per direction, every block/unblock also flags
/// [RoadEdge.reverse]. The in-memory state is what pathfinding actually reads
/// and changes synchronously; every mutation also fires an unawaited write to
/// the `Road_Status` table so the block survives a restart, without making
/// callers wait on SQLite.
class RoadStatusProvider extends ChangeNotifier {
  /// The repository defaults to the real SQLite-backed one. Tests pass an
  /// in-memory one, since sqflite is not available on the test host.
  RoadStatusProvider({RoadStatusRepository? repository})
      : _repo = repository ?? RoadStatusRepository();

  final RoadStatusRepository _repo;

  // Blocked segments keyed by their undirected node pair, so a two-way
  // segment is listed once.
  final Map<String, RoadEdge> _blockedEdges = {};

  // Status per admin-facing road id. Open roads are not stored.
  final Map<String, RoadStatus> _roadStatuses = {};

  // Every closure, whole-road or single-segment, for the Active closures list.
  final Map<String, RoadClosure> _closures = {};

  int _revision = 0;

  /// Increments on every change so listeners that cache a route can tell that
  /// the set of usable roads changed.
  int get revision => _revision;

  RoadStatus getRoadStatus(String roadId) =>
      _roadStatuses[roadId] ?? RoadStatus.open;

  /// Every road that is not open, keyed by road id.
  Map<String, RoadStatus> get closedRoads => Map.unmodifiable(_roadStatuses);

  bool isEdgeBlockedByNodes(String startId, String endId) =>
      _blockedEdges.containsKey(roadPairKey(startId, endId));

  List<RoadEdge> getAllBlockedEdges() => List.unmodifiable(_blockedEdges.values);

  /// Number of blocked road segments (two-way segments count once).
  int get blockedEdgeCount => _blockedEdges.length;

  /// The closed single segments (the ones a sync stores) with the edge each
  /// closes, for drawing a sign at the segment's midpoint.
  List<({RoadClosure closure, RoadEdge edge})> get segmentClosures => [
        for (final c in _closures.values)
          if (c.id.contains('|'))
            if (_blockedEdges[c.id] case final edge?) (closure: c, edge: edge),
      ];

  /// Everything that is closed right now, most recently changed first.
  List<RoadClosure> get closures => _closures.values.toList()
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  /// Number of roads currently not [RoadStatus.open]: whole roads plus the
  /// distinct named roads that have a closed segment, with each unnamed closed
  /// segment counting as one.
  int get blockedRoadCount {
    final names = <String>{};
    var unnamed = 0;
    for (final c in _closures.values) {
      if (_roadStatuses.containsKey(c.id)) continue; // already counted above
      final name = c.roadName;
      if (name == null) {
        unnamed++;
      } else {
        names.add(name);
      }
    }
    return _roadStatuses.length + names.length + unnamed;
  }

  /// Block a single road segment in both directions.
  ///
  /// There is no named road for a lone segment, so it is persisted under the
  /// same node-pair key used in memory.
  void blockEdge(RoadEdge edge, {String? adminId}) {
    _block(edge);
    final key = roadPairKey(edge.start.id, edge.end.id);
    _closures[key] = RoadClosure(
      id: key,
      roadName: null,
      status: RoadStatus.blocked,
      updatedAt: DateTime.now(),
    );
    _persistUpsert(
      key,
      roadName: null,
      status: RoadStatus.blocked,
      adminId: adminId,
    );
    _changed();
  }

  /// Unblock a single road segment in both directions.
  void unblockEdge(RoadEdge edge) {
    _unblock(edge);
    final key = roadPairKey(edge.start.id, edge.end.id);
    _closures.remove(key);
    _persistDelete(key);
    _changed();
  }

  /// Set the status of a whole road (all of its [edges]).
  ///
  /// [RoadStatus.open] restores the edges; any other status makes them
  /// impassable for pathfinding.
  void setRoadStatus(
    String roadId,
    RoadStatus status, {
    Iterable<RoadEdge> edges = const [],
    String? roadName,
    String? adminId,
  }) {
    if (status == RoadStatus.open) {
      _roadStatuses.remove(roadId);
      _closures.remove(roadId);
      for (final edge in edges) {
        _unblock(edge);
      }
      _persistDelete(roadId);
    } else {
      _roadStatuses[roadId] = status;
      _closures[roadId] = RoadClosure(
        id: roadId,
        roadName: roadName,
        status: status,
        updatedAt: DateTime.now(),
      );
      for (final edge in edges) {
        _block(edge);
      }
      _persistUpsert(roadId, roadName: roadName, status: status, adminId: adminId);
    }
    _changed();
  }

  /// Rebuilds the in-memory closures from the `Road_Status` table: at app start
  /// after the road graph has parsed, and again whenever a sync has replaced
  /// the table. Whatever was blocked before is first undone, so the result is
  /// exactly what is stored (a closure the server dropped becomes open).
  ///
  /// A row keyed `<node>|<node>` is a single segment, found in [edgeIndex]
  /// (`GeoJsonService.edgeIndex`) and blocked in both directions; a row keyed
  /// by an OSM way id is a whole named road from [namedWays]. A row that no
  /// longer matches the graph is skipped. Nothing is written back: the rows
  /// were just read from disk. [revision] is bumped when anything changed so a
  /// route in progress is planned again.
  Future<void> loadPersistedStatuses(
    List<RoadWay> namedWays, {
    Map<String, RoadEdge> edgeIndex = const {},
  }) async {
    List<RoadStatusRecord> rows;
    try {
      rows = await _repo.getAll();
    } catch (e) {
      debugPrint('Failed to load persisted road statuses: $e');
      return;
    }

    final hadClosures = _closures.isNotEmpty ||
        _blockedEdges.isNotEmpty ||
        _roadStatuses.isNotEmpty;
    _resetClosures();

    final wayById = {for (final way in namedWays) way.id: way};
    final statusByName = {for (final s in RoadStatus.values) s.name: s};

    for (final row in rows) {
      final status = statusByName[row.status];
      if (status == null || status == RoadStatus.open) continue;

      final isSegment = row.roadId.contains('|');
      final List<RoadEdge> edges;
      if (isSegment) {
        final edge = edgeIndex[row.roadId];
        if (edge == null) continue;
        edges = [edge];
      } else {
        final way = wayById[row.roadId];
        if (way == null) continue;
        edges = way.edges;
        _roadStatuses[row.roadId] = status;
      }

      for (final edge in edges) {
        _block(edge);
      }
      _closures[row.roadId] = RoadClosure(
        id: row.roadId,
        roadName: row.roadName ?? wayById[row.roadId]?.name,
        status: status,
        updatedAt: row.updatedAt,
        reason: row.reason,
      );
    }

    if (hadClosures || _closures.isNotEmpty) _revision++;
    notifyListeners();
  }

  void _resetClosures() {
    for (final edge in _blockedEdges.values) {
      edge.isAccessible = true;
      edge.reverse?.isAccessible = true;
    }
    _blockedEdges.clear();
    _roadStatuses.clear();
    _closures.clear();
  }

  /// Clear all blocked roads (emergency reset)
  void clearAllBlocks() {
    // Every id that might have a persisted row: named roads from
    // setRoadStatus plus raw segment keys from blockEdge (setRoadStatus's own
    // edges also land in _blockedEdges, but were never persisted under their
    // pair key, so deleting those too is just a harmless no-op).
    final idsToClear = {..._roadStatuses.keys, ..._blockedEdges.keys, ..._closures.keys};

    for (final edge in _blockedEdges.values) {
      edge.isAccessible = true;
      edge.reverse?.isAccessible = true;
    }
    _blockedEdges.clear();
    _roadStatuses.clear();
    _closures.clear();
    for (final id in idsToClear) {
      _persistDelete(id);
    }
    _changed();
  }

  void _block(RoadEdge edge) {
    edge.isAccessible = false;
    edge.reverse?.isAccessible = false;
    _blockedEdges[roadPairKey(edge.start.id, edge.end.id)] = edge;
  }

  void _unblock(RoadEdge edge) {
    edge.isAccessible = true;
    edge.reverse?.isAccessible = true;
    _blockedEdges.remove(roadPairKey(edge.start.id, edge.end.id));
  }

  void _changed() {
    _revision++;
    notifyListeners();
  }

  /// Fire-and-forget write-through to SQLite: pathfinding and the UI must
  /// never wait on disk, so persistence failures are logged, not surfaced.
  void _persistUpsert(
    String roadId, {
    required String? roadName,
    required RoadStatus status,
    required String? adminId,
  }) {
    unawaited(
      _repo
          .upsert(RoadStatusRecord(
            roadId: roadId,
            roadName: roadName,
            status: status.name,
            updatedBy: adminId,
            updatedAt: DateTime.now(),
          ))
          .catchError((e) => debugPrint('Failed to persist road status for $roadId: $e')),
    );
  }

  void _persistDelete(String roadId) {
    unawaited(
      _repo.delete(roadId).catchError(
            (e) => debugPrint('Failed to clear persisted road status for $roadId: $e'),
          ),
    );
  }
}
