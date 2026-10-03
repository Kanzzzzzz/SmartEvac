import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../database/database_helper.dart';
import '../models/road_status_record.dart';
import 'remote_models.dart';
import 'sync_remote.dart';

/// How a [SyncService.pull] ended.
enum SyncOutcome {
  /// New data was fetched and stored.
  updated,

  /// The server's version equals the one already stored: nothing to fetch.
  upToDate,

  /// The server describes a different road graph than this build ships with,
  /// so nothing was read or changed.
  graphMismatch,

  /// Something went wrong (no network, a timeout, a bad row, a database error).
  /// The existing local data was kept.
  failed,
}

class SyncResult {
  const SyncResult(
    this.outcome, {
    this.version,
    this.unmatchedSegments = 0,
    this.error,
  });

  final SyncOutcome outcome;

  /// The server version now stored (when [outcome] is updated or upToDate).
  final int? version;

  /// Closures the server listed that this phone's road graph does not contain.
  /// They are not applied. Should always be zero while the graph versions match.
  final int unmatchedSegments;
  final Object? error;

  /// True when local data changed and the app should reload from it.
  bool get changed => outcome == SyncOutcome.updated;
}

/// Pulls shared data from the server into SQLite. Read-only: it never writes to
/// the server and needs no sign-in.
///
/// One pull is: read the version; stop if it is for another graph or has not
/// changed; otherwise fetch every table, check every row, and only then replace
/// the local copies in a single transaction together with the stored version.
/// Anything that goes wrong beforehand leaves the local data exactly as it was.
class SyncService {
  SyncService({
    required SyncRemote remote,
    Future<Database> Function()? database,
    this.timeout = const Duration(seconds: 10),
    DateTime Function()? clock,
  })  : _remote = remote,
        _database = database ?? (() => DatabaseHelper().database),
        _clock = clock ?? DateTime.now;

  final SyncRemote _remote;
  final Future<Database> Function() _database;
  final DateTime Function() _clock;

  /// Limit for everything that talks to the server in one pull.
  final Duration timeout;

  /// [hasSegment] says whether a segment (a [roadPairKey]) exists in the road
  /// graph loaded on this phone; closures for other segments cannot be applied.
  Future<SyncResult> pull({required bool Function(String pairKey) hasSegment}) async {
    try {
      final db = await _database();
      final lastVersion = await _lastSyncedVersion(db);

      // Only the server conversation is under the time limit: the local write
      // below must never be abandoned halfway by a timeout.
      final fetched = await _fetch(lastVersion).timeout(timeout);

      switch (fetched.outcome) {
        case SyncOutcome.graphMismatch:
          return SyncResult(SyncOutcome.graphMismatch, version: fetched.ledger.currentVersion);
        case SyncOutcome.upToDate:
          // Still a successful check: the data is as fresh as the server's.
          await _touchSyncedAt(db);
          return SyncResult(SyncOutcome.upToDate, version: fetched.ledger.currentVersion);
        default:
          break;
      }

      final data = fetched.data!;
      final segments = [for (final r in data.segments) RemoteSegment.fromRow(r)];
      final matched = [for (final s in segments) if (hasSegment(s.pairKey)) s];
      final centers = [for (final r in data.centers) RemoteCenter.fromRow(r)];
      final incidents = [for (final r in data.incidents) RemoteIncident.fromRow(r)];
      final disaster = data.disaster == null ? null : RemoteDisaster.fromRow(data.disaster!);

      await db.transaction((txn) async {
        await _applyCenters(txn, centers);
        await _applyClosures(txn, matched);
        await _applyDisaster(txn, disaster);
        await _applyIncidents(txn, incidents);
        await txn.insert(
          DatabaseHelper.tableSyncState,
          {
            'id': 1,
            'last_synced_version': fetched.ledger.currentVersion,
            'last_synced_at': _clock().toUtc().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      });

      final unmatched = segments.length - matched.length;
      if (unmatched > 0) {
        debugPrint('Sync: $unmatched closed segment(s) are not in this '
            "phone's road graph and were not applied.");
      }
      return SyncResult(
        SyncOutcome.updated,
        version: fetched.ledger.currentVersion,
        unmatchedSegments: unmatched,
      );
    } catch (e) {
      debugPrint('Sync failed, keeping local data: $e');
      return SyncResult(SyncOutcome.failed, error: e);
    }
  }

  Future<_Fetched> _fetch(int lastVersion) async {
    final ledger = await _remote.readLedger();
    if (ledger.graphVersion != kGraphVersion) {
      return _Fetched(SyncOutcome.graphMismatch, ledger);
    }
    if (ledger.currentVersion == lastVersion) {
      return _Fetched(SyncOutcome.upToDate, ledger);
    }
    // The version was read first: if the server moves on while these are
    // read, the stored version is older than the data, so the next pull
    // simply fetches again.
    final results = await Future.wait([
      _remote.fetchSegmentStatus(),
      _remote.fetchCenters(),
      _remote.fetchDisasterState(),
      _remote.fetchActiveIncidents(),
    ]);
    return _Fetched(
      SyncOutcome.updated,
      ledger,
      data: _FetchedData(
        segments: results[0] as List<Map<String, dynamic>>,
        centers: results[1] as List<Map<String, dynamic>>,
        disaster: results[2] as Map<String, dynamic>?,
        incidents: results[3] as List<Map<String, dynamic>>,
      ),
    );
  }

  Future<int> _lastSyncedVersion(Database db) async {
    final rows = await db.query(DatabaseHelper.tableSyncState, limit: 1);
    return rows.isEmpty ? 0 : rows.first['last_synced_version'] as int;
  }

  Future<void> _touchSyncedAt(Database db) async {
    await db.update(
      DatabaseHelper.tableSyncState,
      {'last_synced_at': _clock().toUtc().toIso8601String()},
      where: 'id = 1',
    );
  }

  /// A center is found by its server id; the first time, by name among the
  /// centers not linked to the server yet. Status, occupancy, capacity and the
  /// shelter flag always come from the server. A server center with no local
  /// match is added. Local centers the server does not list are left alone.
  Future<void> _applyCenters(Transaction txn, List<RemoteCenter> centers) async {
    const table = DatabaseHelper.tableEvacuationCenters;
    for (final c in centers) {
      var rows = await txn.query(table,
          columns: ['center_id'], where: 'server_id = ?', whereArgs: [c.serverId]);
      if (rows.isEmpty) {
        rows = await txn.query(table,
            columns: ['center_id'],
            where: 'server_id IS NULL AND center_name = ?',
            whereArgs: [c.name],
            limit: 1);
      }

      final values = {
        'server_id': c.serverId,
        'center_name': c.name,
        'max_capacity': c.maxCapacity,
        'current_occupancy': c.currentOccupancy,
        'current_status': c.status,
        'is_shelter': c.isShelter ? 1 : 0,
      };
      if (rows.isNotEmpty) {
        await txn.update(table, values,
            where: 'center_id = ?', whereArgs: [rows.first['center_id']]);
      } else {
        final nodeId = await txn.insert(DatabaseHelper.tableNodes, {
          'latitude': c.latitude,
          'longitude': c.longitude,
          'is_shelter': 1,
        });
        await txn.insert(table, {...values, 'node_id': nodeId});
      }
    }
  }

  /// The server's closures replace every local one: a segment that is absent
  /// is open. Rows are keyed by segment pair.
  Future<void> _applyClosures(Transaction txn, List<RemoteSegment> segments) async {
    await txn.delete(DatabaseHelper.tableRoadStatus);
    for (final s in segments) {
      await txn.insert(
        DatabaseHelper.tableRoadStatus,
        RoadStatusRecord(
          roadId: s.pairKey,
          roadName: s.roadName,
          status: s.status,
          updatedAt: s.updatedAt,
          reason: s.reason,
        ).toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<void> _applyDisaster(Transaction txn, RemoteDisaster? disaster) async {
    if (disaster == null) return; // keep the last good copy
    await txn.insert(
      DatabaseHelper.tableDisasterState,
      {
        'id': 1,
        'hazard_type': disaster.hazardType,
        'level': disaster.level,
        'message': disaster.message,
        'activated_at': disaster.activatedAt?.toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> _applyIncidents(Transaction txn, List<RemoteIncident> incidents) async {
    await txn.delete(DatabaseHelper.tableIncidentMarkers);
    for (final i in incidents) {
      await txn.insert(DatabaseHelper.tableIncidentMarkers, {
        'marker_id': i.markerId,
        'hazard_type': i.hazardType,
        'latitude': i.latitude,
        'longitude': i.longitude,
        'note': i.note,
        'created_at': i.createdAt.toIso8601String(),
      });
    }
  }
}

class _Fetched {
  const _Fetched(this.outcome, this.ledger, {this.data});
  final SyncOutcome outcome;
  final LedgerMeta ledger;
  final _FetchedData? data;
}

class _FetchedData {
  const _FetchedData({
    required this.segments,
    required this.centers,
    required this.disaster,
    required this.incidents,
  });

  final List<Map<String, dynamic>> segments;
  final List<Map<String, dynamic>> centers;
  final Map<String, dynamic>? disaster;
  final List<Map<String, dynamic>> incidents;
}
