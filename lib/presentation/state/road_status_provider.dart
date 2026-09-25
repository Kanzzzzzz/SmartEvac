import 'dart:async';

import 'package:flutter/foundation.dart';
import '../../data/models/road_edge.dart';
import '../../data/models/road_status_record.dart';
import '../../data/models/road_way.dart';
import '../../data/repositories/road_status_repository.dart';

enum RoadStatus { open, blocked, flooded, damaged }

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

  int _revision = 0;

  /// Increments on every change so listeners that cache a route can tell that
  /// the set of usable roads changed.
  int get revision => _revision;

  RoadStatus getRoadStatus(String roadId) =>
      _roadStatuses[roadId] ?? RoadStatus.open;

  /// Every road that is not open, keyed by road id.
  Map<String, RoadStatus> get closedRoads => Map.unmodifiable(_roadStatuses);

  bool isEdgeBlockedByNodes(String startId, String endId) =>
      _blockedEdges.containsKey(_pairKey(startId, endId));

  List<RoadEdge> getAllBlockedEdges() => List.unmodifiable(_blockedEdges.values);

  /// Number of blocked road segments (two-way segments count once).
  int get blockedEdgeCount => _blockedEdges.length;

  /// Number of admin-facing roads currently not [RoadStatus.open].
  int get blockedRoadCount => _roadStatuses.length;

  /// Block a single road segment in both directions.
  ///
  /// There is no named road for a lone segment, so it is persisted under the
  /// same node-pair key used in memory.
  void blockEdge(RoadEdge edge, {int? adminId}) {
    _block(edge);
    _persistUpsert(
      _pairKey(edge.start.id, edge.end.id),
      roadName: null,
      status: RoadStatus.blocked,
      adminId: adminId,
    );
    _changed();
  }

  /// Unblock a single road segment in both directions.
  void unblockEdge(RoadEdge edge) {
    _unblock(edge);
    _persistDelete(_pairKey(edge.start.id, edge.end.id));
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
    int? adminId,
  }) {
    if (status == RoadStatus.open) {
      _roadStatuses.remove(roadId);
      for (final edge in edges) {
        _unblock(edge);
      }
      _persistDelete(roadId);
    } else {
      _roadStatuses[roadId] = status;
      for (final edge in edges) {
        _block(edge);
      }
      _persistUpsert(roadId, roadName: roadName, status: status, adminId: adminId);
    }
    _changed();
  }

  /// Restore road statuses persisted in the `Road_Status` table into memory,
  /// e.g. once at app start after the road graph has parsed. Each row is one
  /// way (no grouping needed, unlike the admin dashboard's name-based
  /// catalog): a row whose `road_id` no longer matches a [RoadWay] (the
  /// geojson changed) is skipped. Reapplies the same edge-blocking logic
  /// [setRoadStatus] uses, but without re-writing rows that were just read
  /// from disk, and notifies listeners once at the end rather than per row.
  Future<void> loadPersistedStatuses(List<RoadWay> namedWays) async {
    List<RoadStatusRecord> rows;
    try {
      rows = await _repo.getAll();
    } catch (e) {
      debugPrint('Failed to load persisted road statuses: $e');
      return;
    }
    if (rows.isEmpty) return;

    final wayById = {for (final way in namedWays) way.id: way};
    final statusByName = {for (final s in RoadStatus.values) s.name: s};

    for (final row in rows) {
      final way = wayById[row.roadId];
      final status = statusByName[row.status];
      if (way == null || status == null || status == RoadStatus.open) continue;

      _roadStatuses[row.roadId] = status;
      for (final edge in way.edges) {
        _block(edge);
      }
    }
    notifyListeners();
  }

  /// Clear all blocked roads (emergency reset)
  void clearAllBlocks() {
    // Every id that might have a persisted row: named roads from
    // setRoadStatus plus raw segment keys from blockEdge (setRoadStatus's own
    // edges also land in _blockedEdges, but were never persisted under their
    // pair key, so deleting those too is just a harmless no-op).
    final idsToClear = {..._roadStatuses.keys, ..._blockedEdges.keys};

    for (final edge in _blockedEdges.values) {
      edge.isAccessible = true;
      edge.reverse?.isAccessible = true;
    }
    _blockedEdges.clear();
    _roadStatuses.clear();
    for (final id in idsToClear) {
      _persistDelete(id);
    }
    _changed();
  }

  void _block(RoadEdge edge) {
    edge.isAccessible = false;
    edge.reverse?.isAccessible = false;
    _blockedEdges[_pairKey(edge.start.id, edge.end.id)] = edge;
  }

  void _unblock(RoadEdge edge) {
    edge.isAccessible = true;
    edge.reverse?.isAccessible = true;
    _blockedEdges.remove(_pairKey(edge.start.id, edge.end.id));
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
    required int? adminId,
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

  static String _pairKey(String a, String b) =>
      a.compareTo(b) <= 0 ? '$a|$b' : '$b|$a';
}
