// A scripted server for sync tests, plus helpers for a real SQLite engine.
import 'dart:async';
import 'dart:io';

import 'package:evacuation_app/data/database/database_helper.dart';
import 'package:evacuation_app/data/sync/remote_models.dart';
import 'package:evacuation_app/data/sync/sync_remote.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// What the "server" holds, and what a test wants to go wrong with it.
class FakeRemote implements SyncRemote {
  FakeRemote({int version = 5, String graphVersion = kGraphVersion})
      : ledger = LedgerMeta(currentVersion: version, graphVersion: graphVersion);

  LedgerMeta ledger;
  List<Map<String, dynamic>> segments = [];
  List<Map<String, dynamic>> centers = [];
  Map<String, dynamic>? disaster;
  List<Map<String, dynamic>> incidents = [];

  /// Throws this from [fetchActiveIncidents], the last table read.
  Object? failIncidents;

  /// When set, every call waits on it (never completed: a dead connection).
  Completer<void>? hang;

  int ledgerReads = 0;
  int dataFetches = 0;

  Future<void> _wait() async {
    if (hang != null) await hang!.future;
  }

  @override
  Future<LedgerMeta> readLedger() async {
    ledgerReads++;
    await _wait();
    return ledger;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchSegmentStatus() async {
    dataFetches++;
    await _wait();
    return segments;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchCenters() async {
    dataFetches++;
    await _wait();
    return centers;
  }

  @override
  Future<Map<String, dynamic>?> fetchDisasterState() async {
    dataFetches++;
    await _wait();
    return disaster;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchActiveIncidents() async {
    dataFetches++;
    await _wait();
    if (failIncidents != null) throw failIncidents!;
    return incidents;
  }
}

Map<String, dynamic> centerRow(
  int id,
  String name, {
  String status = 'open',
  int capacity = 100,
  int occupancy = 0,
  bool isShelter = true,
  double lat = 10.95,
  double lng = 122.50,
}) =>
    {
      'center_id': id,
      'center_name': name,
      'max_capacity': capacity,
      'current_occupancy': occupancy,
      'current_status': status,
      'latitude': lat,
      'longitude': lng,
      'in_scope': true,
      'is_shelter': isShelter,
      'updated_at': null,
      'updated_by': null,
    };

Map<String, dynamic> segmentRow(
  String id, {
  String? name,
  String status = 'blocked',
  String? reason,
  String updatedAt = '2026-10-02T07:00:00+00:00',
}) =>
    {
      'segment_id': id,
      'road_name': name,
      'way_id': 'way/1',
      'status': status,
      'reason': reason,
      'updated_by': null,
      'updated_at': updatedAt,
      'expires_at': null,
    };

Map<String, dynamic> disasterRow(String hazard, String level, {String? message}) => {
      'id': true,
      'hazard_type': hazard,
      'level': level,
      'message': message,
      'activated_by': null,
      'activated_at': '2026-10-02T06:00:00+00:00',
    };

Map<String, dynamic> incidentRow(int id, {String? note}) => {
      'marker_id': id,
      'hazard_type': 'fire',
      'latitude': 10.949,
      'longitude': 122.502,
      'note': note,
      'active': true,
      'created_by': 'x',
      'created_at': '2026-10-02T07:42:00+00:00',
      'cleared_by': null,
      'cleared_at': null,
    };

/// Points [DatabaseHelper] at a throwaway database on a real SQLite engine
/// (sqflite_common_ffi). Call once in `main()`; it registers its own setUp and
/// tearDown.
void useTempDatabase() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('smartevac_sync_');
    await databaseFactory.setDatabasesPath(dir.path);
  });

  tearDown(() async {
    try {
      await DatabaseHelper().close();
    } catch (_) {}
    await dir.delete(recursive: true);
  });
}

Future<String> tempDbPath() async =>
    p.join(await databaseFactory.getDatabasesPath(), 'smartevac.db');
