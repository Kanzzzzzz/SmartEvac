import 'dart:async';

import 'package:evacuation_app/data/database/database_helper.dart';
import 'package:evacuation_app/data/sync/remote_models.dart';
import 'package:evacuation_app/data/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

import 'support/sync_fakes.dart';

/// SyncService against a real SQLite engine and a scripted server.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempDatabase();

  final fixedNow = DateTime.utc(2026, 10, 2, 8, 30);

  SyncService serviceFor(FakeRemote remote,
          {Duration timeout = const Duration(seconds: 10)}) =>
      SyncService(remote: remote, timeout: timeout, clock: () => fixedNow);

  bool knows(String key) => const {'a|b', 'c|d', 'e|f'}.contains(key);

  Future<Database> db() => DatabaseHelper().database;

  /// Two centers as an install from before sync has them (no server id).
  Future<void> seedLocalCenters() async {
    final d = await db();
    Future<void> add(String name, int occupancy, String status) async {
      final node = await d.insert(DatabaseHelper.tableNodes,
          {'latitude': 10.9, 'longitude': 122.5, 'is_shelter': 1});
      await d.insert(DatabaseHelper.tableEvacuationCenters, {
        'node_id': node,
        'center_name': name,
        'max_capacity': 300,
        'current_occupancy': occupancy,
        'current_status': status,
      });
    }

    await add('Saint Julian Academy', 7, 'Open');
    await add('Quipot National High School', 3, 'Open');
    await add('Local Only Gym', 1, 'Open'); // the server does not list it
  }

  Future<Map<String, Object?>> center(String name) async => (await (await db())
          .query(DatabaseHelper.tableEvacuationCenters,
              where: 'center_name = ?', whereArgs: [name]))
      .single;

  Future<Map<String, Object?>> syncState() async =>
      (await (await db()).query(DatabaseHelper.tableSyncState)).single;

  Future<int> count(String table) async =>
      Sqflite.firstIntValue(await (await db()).rawQuery('SELECT COUNT(*) FROM $table'))!;

  group('skipping', () {
    test('a different graph version reads and changes nothing', () async {
      await seedLocalCenters();
      final remote = FakeRemote(graphVersion: 'poblacion-v2')
        ..centers = [centerRow(2, 'Saint Julian Academy', status: 'closed')];

      final result = await serviceFor(remote).pull(hasSegment: knows);

      expect(result.outcome, SyncOutcome.graphMismatch);
      expect(remote.dataFetches, 0, reason: 'only the ledger is read');
      expect((await center('Saint Julian Academy'))['current_status'], 'Open');
      expect((await syncState())['last_synced_version'], 0);
      expect((await syncState())['last_synced_at'], isNull);
    });

    test('an unchanged version fetches nothing but notes the check', () async {
      final d = await db();
      await d.update(DatabaseHelper.tableSyncState, {'last_synced_version': 5});
      final remote = FakeRemote(version: 5);

      final result = await serviceFor(remote).pull(hasSegment: knows);

      expect(result.outcome, SyncOutcome.upToDate);
      expect(remote.ledgerReads, 1);
      expect(remote.dataFetches, 0);
      final state = await syncState();
      expect(state['last_synced_version'], 5);
      expect(state['last_synced_at'], fixedNow.toIso8601String());
    });
  });

  group('a full pull', () {
    late FakeRemote remote;

    setUp(() {
      remote = FakeRemote(version: 9)
        ..centers = [
          centerRow(2, 'Saint Julian Academy',
              status: 'full', capacity: 120, occupancy: 120, isShelter: false),
          centerRow(5, 'Quipot National High School', status: 'closed', occupancy: 12),
          centerRow(4, 'Janiuay Plaza',
              isShelter: false, lat: 10.94927, lng: 122.50154),
        ]
        ..segments = [
          // The server wrote this one with the nodes the other way round.
          segmentRow('b|a', name: 'Locsin Street', reason: 'Fallen tree'),
          segmentRow('c|d', status: 'flooded'), // unnamed
          segmentRow('x|y', name: 'Not In The Graph'),
        ]
        ..disaster = disasterRow('typhoon', 'warning', message: 'Signal No. 2')
        ..incidents = [incidentRow(7, note: 'Smoke'), incidentRow(8)];
    });

    test('centers: matched by name the first time, taken from the server, '
        'missing ones added, others left alone', () async {
      await seedLocalCenters();
      final result = await serviceFor(remote).pull(hasSegment: knows);
      expect(result.outcome, SyncOutcome.updated);

      final saint = await center('Saint Julian Academy');
      expect(saint['server_id'], 2);
      expect(saint['current_status'], 'Full', reason: 'app casing');
      expect(saint['current_occupancy'], 120);
      expect(saint['max_capacity'], 120);
      expect(saint['is_shelter'], 0);

      final quipot = await center('Quipot National High School');
      expect(quipot['server_id'], 5);
      expect(quipot['current_status'], 'Closed');
      expect(quipot['is_shelter'], 1);

      final plaza = await center('Janiuay Plaza');
      expect(plaza['server_id'], 4);
      expect(plaza['is_shelter'], 0);
      final node = (await (await db()).query(DatabaseHelper.tableNodes,
              where: 'node_id = ?', whereArgs: [plaza['node_id']]))
          .single;
      expect(node['latitude'], 10.94927);

      final local = await center('Local Only Gym');
      expect(local['server_id'], isNull);
      expect(local['current_occupancy'], 1);
      expect(await count(DatabaseHelper.tableEvacuationCenters), 4);
    });

    test('centers: the next pull follows the server id, even if renamed',
        () async {
      await seedLocalCenters();
      final svc = serviceFor(remote);
      await svc.pull(hasSegment: knows);
      final firstLocalId = (await center('Saint Julian Academy'))['center_id'];

      remote
        ..ledger = const LedgerMeta(currentVersion: 10, graphVersion: kGraphVersion)
        ..centers = [
          centerRow(2, 'St. Julian Academy', status: 'open', occupancy: 4),
        ];
      await svc.pull(hasSegment: knows);

      final renamed = await center('St. Julian Academy');
      expect(renamed['center_id'], firstLocalId, reason: 'same row, not a copy');
      expect(renamed['current_status'], 'Open');
      expect(renamed['current_occupancy'], 4);
      expect(await count(DatabaseHelper.tableEvacuationCenters), 4);
    });

    test('closures: keyed by pair, with name, reason and time; unknown '
        'segments are counted, not stored', () async {
      final result = await serviceFor(remote).pull(hasSegment: knows);
      expect(result.unmatchedSegments, 1);

      final rows = await (await db()).query(DatabaseHelper.tableRoadStatus,
          orderBy: 'road_id');
      expect(rows.map((r) => r['road_id']), ['a|b', 'c|d'],
          reason: 'b|a was normalized with the app\'s pair key');
      expect(rows[0]['road_name'], 'Locsin Street');
      expect(rows[0]['status'], 'blocked');
      expect(rows[0]['reason'], 'Fallen tree');
      expect(rows[0]['updated_at'], '2026-10-02T07:00:00.000Z');
      expect(rows[1]['road_name'], isNull, reason: 'an unnamed road works');
      expect(rows[1]['status'], 'flooded');
    });

    test('closures: whatever the server no longer lists is open again',
        () async {
      final d = await db();
      await d.insert(DatabaseHelper.tableRoadStatus, {
        'road_id': 'way/9',
        'road_name': 'Old local block',
        'status': 'blocked',
        'updated_at': '2026-09-01T00:00:00.000Z',
      });
      remote.segments = [];

      await serviceFor(remote).pull(hasSegment: knows);

      expect(await count(DatabaseHelper.tableRoadStatus), 0);
    });

    test('disaster state and fire markers are stored; stale markers go',
        () async {
      final d = await db();
      await d.insert(DatabaseHelper.tableIncidentMarkers, {
        'marker_id': 99,
        'hazard_type': 'fire',
        'latitude': 1.0,
        'longitude': 1.0,
        'created_at': '2026-09-01T00:00:00.000Z',
      });

      await serviceFor(remote).pull(hasSegment: knows);

      final disaster = (await d.query(DatabaseHelper.tableDisasterState)).single;
      expect(disaster['hazard_type'], 'typhoon');
      expect(disaster['level'], 'warning');
      expect(disaster['message'], 'Signal No. 2');
      final markers = await d.query(DatabaseHelper.tableIncidentMarkers,
          orderBy: 'marker_id');
      expect(markers.map((m) => m['marker_id']), [7, 8]);
      expect(markers.first['note'], 'Smoke');
    });

    test('Sync_State is updated last, with the version and time', () async {
      await serviceFor(remote).pull(hasSegment: knows);
      final state = await syncState();
      expect(state['last_synced_version'], 9);
      expect(state['last_synced_at'], fixedNow.toIso8601String());
    });

    test('pulling again at the same version does nothing more', () async {
      final svc = serviceFor(remote);
      await svc.pull(hasSegment: knows);
      final before = remote.dataFetches;
      final again = await svc.pull(hasSegment: knows);
      expect(again.outcome, SyncOutcome.upToDate);
      expect(remote.dataFetches, before);
    });
  });

  group('failure keeps the existing local data', () {
    late FakeRemote remote;

    setUp(() {
      remote = FakeRemote(version: 9)
        ..centers = [centerRow(2, 'Saint Julian Academy', status: 'closed')]
        ..segments = [segmentRow('a|b', name: 'Locsin Street')]
        ..disaster = disasterRow('typhoon', 'warning')
        ..incidents = [incidentRow(7)];
    });

    /// A previous good sync, then a failed one: nothing about the first moves.
    Future<void> expectUntouched() async {
      expect((await center('Saint Julian Academy'))['current_status'], 'Open');
      expect((await center('Saint Julian Academy'))['server_id'], isNull);
      expect(await count(DatabaseHelper.tableRoadStatus), 1);
      expect(await count(DatabaseHelper.tableDisasterState), 0);
      expect(await count(DatabaseHelper.tableIncidentMarkers), 0);
      expect((await syncState())['last_synced_version'], 0);
    }

    Future<void> seedLocal() async {
      await seedLocalCenters();
      await (await db()).insert(DatabaseHelper.tableRoadStatus, {
        'road_id': 'way/9',
        'road_name': 'Old block',
        'status': 'blocked',
        'updated_at': '2026-09-01T00:00:00.000Z',
      });
    }

    test('the server errors while reading', () async {
      await seedLocal();
      remote.failIncidents = StateError('connection reset');
      final result = await serviceFor(remote).pull(hasSegment: knows);
      expect(result.outcome, SyncOutcome.failed);
      expect(result.error, isA<StateError>());
      await expectUntouched();
    });

    test('a row is malformed', () async {
      await seedLocal();
      remote.centers = [centerRow(2, 'Saint Julian Academy', status: 'weird')];
      final result = await serviceFor(remote).pull(hasSegment: knows);
      expect(result.outcome, SyncOutcome.failed);
      expect(result.error, isA<FormatException>());
      await expectUntouched();
    });

    test('the server does not answer within the time limit', () async {
      await seedLocal();
      remote.hang = Completer<void>();
      final result = await serviceFor(remote,
              timeout: const Duration(milliseconds: 50))
          .pull(hasSegment: knows);
      expect(result.outcome, SyncOutcome.failed);
      expect(result.error, isA<TimeoutException>());
      await expectUntouched();
    });

    test('the default time limit is 10 seconds', () {
      expect(serviceFor(remote).timeout, const Duration(seconds: 10));
    });

    test('a database error halfway rolls everything back together', () async {
      await seedLocal();
      // Two markers with the same id: the second insert breaks the primary
      // key after the centers and closures were already written.
      remote.incidents = [incidentRow(7), incidentRow(7)];
      final result = await serviceFor(remote).pull(hasSegment: knows);
      expect(result.outcome, SyncOutcome.failed);
      await expectUntouched();
    });
  });
}
