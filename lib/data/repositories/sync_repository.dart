import '../database/database_helper.dart';
import '../models/incident_marker.dart';
import '../sync/remote_models.dart';

/// What the last good sync left in SQLite, for the banner and the map to show
/// (also while offline).
class SyncCache {
  const SyncCache({
    this.disaster,
    this.incidents = const [],
    this.lastSyncedAt,
    this.lastSyncedVersion = 0,
  });

  /// Null until a sync has succeeded once.
  final RemoteDisaster? disaster;
  final List<IncidentMarker> incidents;
  final DateTime? lastSyncedAt;
  final int lastSyncedVersion;
}

/// Reads the sync cache. Tests pass an in-memory subclass.
class SyncRepository {
  final DatabaseHelper _dbHelper = DatabaseHelper();

  Future<SyncCache> load() async {
    final db = await _dbHelper.database;

    final state = await db.query(DatabaseHelper.tableSyncState, limit: 1);
    final syncedAt = state.isEmpty ? null : state.first['last_synced_at'] as String?;
    final version = state.isEmpty ? 0 : state.first['last_synced_version'] as int;

    final disasterRows =
        await db.query(DatabaseHelper.tableDisasterState, limit: 1);
    final incidentRows = await db.query(DatabaseHelper.tableIncidentMarkers,
        orderBy: 'created_at DESC');

    return SyncCache(
      disaster: disasterRows.isEmpty
          ? null
          : RemoteDisaster.fromRow(disasterRows.first),
      incidents: [for (final r in incidentRows) IncidentMarker.fromMap(r)],
      // Never synced: version 0 and no time. (A time is only ever written
      // together with a sync.)
      lastSyncedAt: syncedAt == null ? null : DateTime.parse(syncedAt).toLocal(),
      lastSyncedVersion: version,
    );
  }
}
