import 'dart:io';

import 'package:evacuation_app/data/database/database_helper.dart';
import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/presentation/state/database_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Exercises [DatabaseHelper]'s real `onCreate`/`onUpgrade` against a real
/// SQLite engine (via `sqflite_common_ffi`, since plain `sqflite` has no
/// desktop backend and these migrations have therefore never actually run
/// under `flutter test`). Every "legacy schema" here is hand-built to match
/// what `_onUpgrade`'s comments say that version looked like, since
/// `_onCreate` was long ago rewritten to build the *current* schema directly
/// rather than replaying each historical version.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('smartevac_migration_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  tearDown(() async {
    try {
      await DatabaseHelper().close();
    } catch (_) {
      // Not every test opens the database through DatabaseHelper.
    }
    await tempDir.delete(recursive: true);
  });

  Future<String> dbPath() async =>
      p.join(await databaseFactory.getDatabasesPath(), 'smartevac.db');

  /// A version-1 database: no `current_occupancy` column, no Road_Status or
  /// Sync_State tables. This is what `_onUpgrade`'s `oldVersion < 2` branch
  /// assumes it is migrating from.
  Future<void> createV1Database(String path) async {
    final db = await openDatabase(path, version: 1, onCreate: (db, v) async {
      await db.execute('''
        CREATE TABLE Nodes (
          node_id INTEGER PRIMARY KEY AUTOINCREMENT,
          latitude DECIMAL(10, 8) NOT NULL,
          longitude DECIMAL(11, 8) NOT NULL,
          is_shelter BOOLEAN DEFAULT FALSE
        )
      ''');
      await db.execute('''
        CREATE TABLE Edges (
          edge_id INTEGER PRIMARY KEY AUTOINCREMENT,
          source_node_id INTEGER NOT NULL,
          target_node_id INTEGER NOT NULL,
          base_weight REAL NOT NULL,
          current_weight REAL NOT NULL,
          FOREIGN KEY (source_node_id) REFERENCES Nodes(node_id),
          FOREIGN KEY (target_node_id) REFERENCES Nodes(node_id)
        )
      ''');
      await db.execute('''
        CREATE TABLE Evacuation_Centers (
          center_id INTEGER PRIMARY KEY AUTOINCREMENT,
          node_id INTEGER UNIQUE NOT NULL,
          center_name VARCHAR(255) NOT NULL,
          max_capacity INTEGER NOT NULL,
          current_status VARCHAR(50) DEFAULT 'Open',
          FOREIGN KEY (node_id) REFERENCES Nodes(node_id)
        )
      ''');
      await db.execute('''
        CREATE TABLE Admin_Accounts (
          admin_id INTEGER PRIMARY KEY AUTOINCREMENT,
          admin_name VARCHAR(255) NOT NULL,
          username VARCHAR(100) UNIQUE NOT NULL,
          password_hash VARCHAR(255) NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE Admin_Updates (
          update_id INTEGER PRIMARY KEY AUTOINCREMENT,
          admin_id INTEGER NOT NULL,
          target_id INTEGER NOT NULL,
          update_action VARCHAR(255) NOT NULL,
          timestamp DATETIME DEFAULT CURRENT_TIMESTAMP,
          FOREIGN KEY (admin_id) REFERENCES Admin_Accounts(admin_id)
        )
      ''');
    });
    await db.close();
  }

  /// A version-2 database: `current_occupancy` already added, but still no
  /// Road_Status or Sync_State. This is what `_onUpgrade`'s `oldVersion < 3`
  /// branch assumes it is migrating from — the exact case you upgraded
  /// through.
  Future<void> createV2Database(String path) async {
    final db = await openDatabase(path, version: 2, onCreate: (db, v) async {
      await db.execute('''
        CREATE TABLE Nodes (
          node_id INTEGER PRIMARY KEY AUTOINCREMENT,
          latitude DECIMAL(10, 8) NOT NULL,
          longitude DECIMAL(11, 8) NOT NULL,
          is_shelter BOOLEAN DEFAULT FALSE
        )
      ''');
      await db.execute('''
        CREATE TABLE Edges (
          edge_id INTEGER PRIMARY KEY AUTOINCREMENT,
          source_node_id INTEGER NOT NULL,
          target_node_id INTEGER NOT NULL,
          base_weight REAL NOT NULL,
          current_weight REAL NOT NULL,
          FOREIGN KEY (source_node_id) REFERENCES Nodes(node_id),
          FOREIGN KEY (target_node_id) REFERENCES Nodes(node_id)
        )
      ''');
      await db.execute('''
        CREATE TABLE Evacuation_Centers (
          center_id INTEGER PRIMARY KEY AUTOINCREMENT,
          node_id INTEGER UNIQUE NOT NULL,
          center_name VARCHAR(255) NOT NULL,
          max_capacity INTEGER NOT NULL,
          current_occupancy INTEGER DEFAULT 0,
          current_status VARCHAR(50) DEFAULT 'Open',
          FOREIGN KEY (node_id) REFERENCES Nodes(node_id)
        )
      ''');
      await db.execute('''
        CREATE TABLE Admin_Accounts (
          admin_id INTEGER PRIMARY KEY AUTOINCREMENT,
          admin_name VARCHAR(255) NOT NULL,
          username VARCHAR(100) UNIQUE NOT NULL,
          password_hash VARCHAR(255) NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE Admin_Updates (
          update_id INTEGER PRIMARY KEY AUTOINCREMENT,
          admin_id INTEGER NOT NULL,
          target_id INTEGER NOT NULL,
          update_action VARCHAR(255) NOT NULL,
          timestamp DATETIME DEFAULT CURRENT_TIMESTAMP,
          FOREIGN KEY (admin_id) REFERENCES Admin_Accounts(admin_id)
        )
      ''');
    });
    await db.close();
  }

  /// A version-3 database: Road_Status and Sync_State exist, but
  /// Evacuation_Centers has no `is_shelter`. This is what `_onUpgrade`'s
  /// `oldVersion < 4` branch migrates from, and what every installed phone
  /// has today.
  Future<void> createV3Database(String path) async {
    await createV2Database(path);
    final db = await openDatabase(path, version: 3, onUpgrade: (db, o, n) async {
      await db.execute('''
        CREATE TABLE Road_Status (
          road_id TEXT PRIMARY KEY,
          road_name TEXT,
          status TEXT NOT NULL,
          updated_by INTEGER REFERENCES Admin_Accounts(admin_id),
          updated_at TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE Sync_State (
          id INTEGER PRIMARY KEY CHECK (id = 1),
          last_synced_version INTEGER NOT NULL DEFAULT 0,
          last_synced_at TEXT
        )
      ''');
      await db.insert('Sync_State', {'id': 1, 'last_synced_version': 0});
    });
    await db.close();
  }

  /// A version-4 database: `is_shelter` exists on Evacuation_Centers, but there
  /// is no `server_id`, no `reason` on Road_Status and no cache tables. This is
  /// what `_onUpgrade`'s `oldVersion < 5` branch migrates from.
  Future<void> createV4Database(String path) async {
    await createV3Database(path);
    final db = await openDatabase(path, version: 4, onUpgrade: (db, o, n) async {
      await db.execute(
          'ALTER TABLE Evacuation_Centers ADD COLUMN is_shelter INTEGER NOT NULL DEFAULT 1');
    });
    await db.close();
  }

  /// Seeds one realistic row per pre-existing table (everything but
  /// Road_Status/Sync_State, which do not exist yet), threading real foreign
  /// keys the way the app does: a center's `node_id` points at its shelter
  /// node, and an audit row points at the admin that made it.
  Future<({int nodeId, int centerId, int adminId})> seedLegacyData(
    Database db, {
    required bool hasOccupancy,
  }) async {
    final nodeId = await db.insert('Nodes', {
      'latitude': 10.9506,
      'longitude': 122.5031,
      'is_shelter': 1,
    });
    final centerRow = <String, Object?>{
      'node_id': nodeId,
      'center_name': 'Janiuay Plaza Dome',
      'max_capacity': 200,
      'current_status': 'Open',
    };
    if (hasOccupancy) centerRow['current_occupancy'] = 42;
    final centerId = await db.insert('Evacuation_Centers', centerRow);
    final adminId = await db.insert('Admin_Accounts', {
      'admin_name': 'MDRRMO Admin',
      'username': 'admin',
      'password_hash': r'$2a$10$fakehashfakehashfakehashfa',
    });
    await db.insert('Admin_Updates', {
      'admin_id': adminId,
      'target_id': centerId,
      'update_action': 'UPDATE_STATUS: Open',
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    });
    return (nodeId: nodeId, centerId: centerId, adminId: adminId);
  }

  Future<Set<String>> tableNames(Database db) async {
    final rows = await db
        .query('sqlite_master', where: "type = 'table'", columns: ['name']);
    return rows.map((r) => r['name'] as String).toSet();
  }

  Future<Set<String>> columnNames(Database db, String table) async {
    final rows = await db.rawQuery('PRAGMA table_info($table)');
    return rows.map((r) => r['name'] as String).toSet();
  }

  group('fresh install', () {
    test('onCreate builds the full current schema directly', () async {
      final db = await DatabaseHelper().database;

      final tables = await tableNames(db);
      expect(
        tables,
        containsAll({
          'Nodes',
          'Edges',
          'Evacuation_Centers',
          'Admin_Accounts',
          'Admin_Updates',
          'Road_Status',
          'Sync_State',
        }),
      );

      expect(
        await columnNames(db, 'Evacuation_Centers'),
        contains('current_occupancy'),
      );

      // No starter account is created: nobody can sign in on the phone itself.
      expect(await db.query('Admin_Accounts'), isEmpty);
      expect(await db.query('Admin_Updates'), isEmpty);

      final sync = await db.query('Sync_State');
      expect(sync, hasLength(1));
      expect(sync.first['id'], 1);
      expect(sync.first['last_synced_version'], 0);

      final fk = await db.rawQuery('PRAGMA foreign_keys');
      expect(fk.first['foreign_keys'], 1);
    });
  });

  group('upgrading from v2 (your actual upgrade)', () {
    test('every pre-existing row survives, unchanged', () async {
      final path = await dbPath();
      await createV2Database(path);
      final legacy = await openDatabase(path);
      final ids = await seedLegacyData(legacy, hasOccupancy: true);
      await legacy.close();

      // Opening through DatabaseHelper triggers onUpgrade(db, 2, 7).
      final db = await DatabaseHelper().database;

      final nodes = await db.query('Nodes');
      expect(nodes, hasLength(1));
      expect(nodes.first['node_id'], ids.nodeId);
      expect(nodes.first['latitude'], 10.9506);

      final centers = await db.query('Evacuation_Centers');
      expect(centers, hasLength(1));
      expect(centers.first['center_name'], 'Janiuay Plaza Dome');
      expect(centers.first['current_occupancy'], 42,
          reason: 'a column that already existed before this migration '
              'must not be touched by it');

      // The local accounts are gone (officers sign in with Supabase now), but
      // the audit row the old build wrote is kept, its admin id as text.
      expect(await db.query('Admin_Accounts'), isEmpty);

      final updates = await db.query('Admin_Updates');
      expect(updates, hasLength(1));
      expect(updates.first['admin_id'], '${ids.adminId}');
      expect(updates.first['update_action'], 'UPDATE_STATUS: Open');
    });

    test('adds Road_Status and a seeded Sync_State without touching old data',
        () async {
      final path = await dbPath();
      await createV2Database(path);
      final legacy = await openDatabase(path);
      await seedLegacyData(legacy, hasOccupancy: true);
      await legacy.close();

      final db = await DatabaseHelper().database;

      expect(await tableNames(db), containsAll({'Road_Status', 'Sync_State'}));
      expect(
        await columnNames(db, 'Road_Status'),
        {'road_id', 'road_name', 'status', 'updated_by', 'updated_at', 'reason'},
      );

      final sync = await db.query('Sync_State');
      expect(sync, hasLength(1));
      expect(sync.first['last_synced_version'], 0);

      // Road_Status can actually be written to post-migration; the admin
      // that made a change is a Supabase user id (a UUID string).
      await db.insert('Road_Status', {
        'road_id': 'way/123',
        'road_name': 'Rizal Street',
        'status': 'blocked',
        'updated_by': '404fee93-48cd-4dc6-ad32-ec6a2b913e21',
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      expect(await db.query('Road_Status'), hasLength(1));
    });

    test('reports the new schema version and stops re-running the migration',
        () async {
      final path = await dbPath();
      await createV2Database(path);
      final legacy = await openDatabase(path);
      await seedLegacyData(legacy, hasOccupancy: true);
      await legacy.close();

      final db = await DatabaseHelper().database;
      expect(await db.getVersion(), 7);
      await DatabaseHelper().close();

      // Reopening an already-migrated database must not attempt to recreate
      // Road_Status/Sync_State (that would throw "table already exists").
      final reopened = await DatabaseHelper().database;
      expect(await reopened.getVersion(), 7);
      expect(await reopened.query('Sync_State'), hasLength(1));
    });
  });

  group('upgrading from v3 (every installed phone)', () {
    /// A sample of what a v3 install holds. Janiuay Plaza is absent, as on
    /// every real v3 install (the old seeding skipped it). Occupancy and
    /// status differ per row so a clobbered column shows.
    const names = [
      'West Visayas State University - Janiuay Campus',
      'Saint Julian Academy',
      'Janiuay Plaza Dome',
      'Quipot National High School',
      'Janiuay Pilot Elementary School',
      'Janiuay National Comprehensive High School',
      'Hernane Barranco Sports Complex',
    ];

    Future<void> seedV3Centers(Database db) async {
      for (var i = 0; i < names.length; i++) {
        final nodeId = await db.insert('Nodes', {
          'latitude': 10.94 + i / 1000,
          'longitude': 122.5,
          'is_shelter': 1,
        });
        await db.insert('Evacuation_Centers', {
          'node_id': nodeId,
          'center_name': names[i],
          'max_capacity': 300 + i,
          'current_occupancy': 10 + i,
          'current_status': i == 2 ? 'Full' : 'Open',
        });
      }
    }

    test('the three named centers become non-shelters; the rest, and all '
        'their data, are untouched', () async {
      final path = await dbPath();
      await createV3Database(path);
      final legacy = await openDatabase(path);
      await seedV3Centers(legacy);
      final before = await legacy.query('Evacuation_Centers', orderBy: 'center_id');
      await legacy.close();

      final db = await DatabaseHelper().database;
      expect(await db.getVersion(), 7);

      final rows = await db.query('Evacuation_Centers', orderBy: 'center_id');
      expect(rows, hasLength(names.length),
          reason: 'upgrading must not add, drop or reseed centers');
      final nonShelters = {
        for (final r in rows)
          if (r['is_shelter'] == 0) r['center_name']
      };
      expect(nonShelters, {
        'Saint Julian Academy',
        'Janiuay Pilot Elementary School',
      }, reason: 'Janiuay Plaza is not on a v3 install, so only the two '
          'that are there change; every other center defaults to shelter');
      expect(rows.where((r) => r['is_shelter'] == 1), hasLength(names.length - 2));

      for (var i = 0; i < rows.length; i++) {
        for (final column in before[i].keys) {
          expect(rows[i][column], before[i][column],
              reason: '$column of ${before[i]['center_name']} must survive');
        }
      }
      // Existing data stays consistent with the model.
      final saintJulian = EvacuationCenter.fromMap(
          rows.firstWhere((r) => r['center_name'] == 'Saint Julian Academy'));
      expect(saintJulian.isShelter, isFalse);
      expect(saintJulian.isAvailable, isFalse);
    });

    test('reopening a migrated database does not run the upgrade again',
        () async {
      final path = await dbPath();
      await createV3Database(path);
      final legacy = await openDatabase(path);
      await seedV3Centers(legacy);
      await legacy.close();

      var db = await DatabaseHelper().database;
      // An admin (or a later sync) re-designates Saint Julian.
      await db.update('Evacuation_Centers', {'is_shelter': 1},
          where: "center_name = 'Saint Julian Academy'");
      await DatabaseHelper().close();

      db = await DatabaseHelper().database;
      final row = (await db.query('Evacuation_Centers',
              where: "center_name = 'Saint Julian Academy'"))
          .single;
      expect(row['is_shelter'], 1);
    });
  });

  group('upgrading from v4 (the sync tables)', () {
    Future<void> seedV4(Database db) async {
      final node = await db.insert('Nodes',
          {'latitude': 10.95, 'longitude': 122.5, 'is_shelter': 1});
      await db.insert('Evacuation_Centers', {
        'node_id': node,
        'center_name': 'Janiuay Plaza Dome',
        'max_capacity': 400,
        'current_occupancy': 42,
        'current_status': 'Full',
        'is_shelter': 1,
      });
      final node2 = await db.insert('Nodes',
          {'latitude': 10.96, 'longitude': 122.5, 'is_shelter': 1});
      await db.insert('Evacuation_Centers', {
        'node_id': node2,
        'center_name': 'Saint Julian Academy',
        'max_capacity': 300,
        'is_shelter': 0,
      });
      await db.insert('Road_Status', {
        'road_id': 'way/1',
        'road_name': 'Rizal Street',
        'status': 'blocked',
        'updated_at': '2026-09-30T00:00:00.000Z',
      });
      await db.update('Sync_State', {'last_synced_version': 0});
    }

    test('adds server_id, the closure reason and the cache tables; keeps '
        'every row', () async {
      final path = await dbPath();
      await createV4Database(path);
      final legacy = await openDatabase(path);
      await seedV4(legacy);
      await legacy.close();

      final db = await DatabaseHelper().database;
      expect(await db.getVersion(), 7);

      expect(await columnNames(db, 'Evacuation_Centers'),
          containsAll({'server_id', 'is_shelter', 'current_occupancy'}));
      expect(await columnNames(db, 'Road_Status'), contains('reason'));
      expect(await tableNames(db),
          containsAll({'Disaster_State', 'Incident_Markers'}));
      expect(await db.query('Disaster_State'), isEmpty);
      expect(await db.query('Incident_Markers'), isEmpty);

      final centers = await db.query('Evacuation_Centers', orderBy: 'center_id');
      expect(centers.map((c) => c['center_name']),
          ['Janiuay Plaza Dome', 'Saint Julian Academy']);
      expect(centers.first['current_occupancy'], 42);
      expect(centers.first['current_status'], 'Full');
      expect(centers.last['is_shelter'], 0);
      expect(centers.map((c) => c['server_id']), [null, null],
          reason: 'linked to the server by the first sync, by name');

      final road = (await db.query('Road_Status')).single;
      expect(road['road_name'], 'Rizal Street');
      expect(road['reason'], isNull);
    });

    test('server_id is unique once set, but many centers may be unlinked',
        () async {
      final path = await dbPath();
      await createV4Database(path);
      final legacy = await openDatabase(path);
      await seedV4(legacy);
      await legacy.close();

      final db = await DatabaseHelper().database;
      await db.update('Evacuation_Centers', {'server_id': 3},
          where: "center_name = 'Janiuay Plaza Dome'");
      await expectLater(
        db.update('Evacuation_Centers', {'server_id': 3},
            where: "center_name = 'Saint Julian Academy'"),
        throwsA(anything),
        reason: 'two local centers must never claim one server row',
      );
    });
  });

  group('upgrading from v5 (officers move to Supabase)', () {
    const hash = r'$2a$10$abcdefghijklmnopqrstuuABCDEFGHIJKLMNOPQRSTUVWXYZ01234';

    /// What a v5 phone holds: the same tables as now, with the starter admin
    /// account, foreign keys from the audit trail and Road_Status to it, and
    /// centers already linked to the server.
    Future<void> createV5Database(String path) async {
      await createV4Database(path);
      final db = await openDatabase(path, version: 5, onUpgrade: (db, o, n) async {
        await db.execute('ALTER TABLE Evacuation_Centers ADD COLUMN server_id INTEGER');
        await db.execute('CREATE UNIQUE INDEX idx_evacuation_centers_server_id '
            'ON Evacuation_Centers(server_id)');
        await db.execute('ALTER TABLE Road_Status ADD COLUMN reason TEXT');
        await db.execute('''
          CREATE TABLE Disaster_State (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            hazard_type TEXT NOT NULL,
            level TEXT NOT NULL,
            message TEXT,
            activated_at TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE Incident_Markers (
            marker_id INTEGER PRIMARY KEY,
            hazard_type TEXT NOT NULL,
            latitude REAL NOT NULL,
            longitude REAL NOT NULL,
            note TEXT,
            created_at TEXT NOT NULL
          )
        ''');
      });
      await db.close();
    }

    Future<void> seedV5(Database db) async {
      final node = await db.insert('Nodes',
          {'latitude': 10.95, 'longitude': 122.5, 'is_shelter': 1});
      await db.insert('Evacuation_Centers', {
        'node_id': node,
        'center_name': 'Janiuay Plaza Dome',
        'max_capacity': 400,
        'current_occupancy': 42,
        'current_status': 'Full',
        'is_shelter': 1,
        'server_id': 3,
      });
      final node2 = await db.insert('Nodes',
          {'latitude': 10.96, 'longitude': 122.5, 'is_shelter': 1});
      await db.insert('Evacuation_Centers', {
        'node_id': node2,
        'center_name': 'Saint Julian Academy',
        'max_capacity': 300,
        'is_shelter': 0,
        'server_id': 2,
      });
      // The default account every v5 phone has, and one an operator added.
      final starter = await db.insert('Admin_Accounts', {
        'admin_name': 'System Administrator',
        'username': 'admin',
        'password_hash': hash,
      });
      await db.insert('Admin_Accounts', {
        'admin_name': 'Second Admin',
        'username': 'second',
        'password_hash': hash,
      });
      await db.insert('Admin_Updates', {
        'admin_id': starter,
        'target_id': 1,
        'update_action': 'UPDATE_STATUS: Full',
        'timestamp': '2026-09-20T07:42:00.000Z',
      });
      await db.insert('Admin_Updates', {
        'admin_id': starter,
        'target_id': 1,
        'update_action': 'ADD_PEOPLE: +5 (total: 47)',
        'timestamp': '2026-09-20T07:45:00.000Z',
      });
      await db.insert('Road_Status', {
        'road_id': 'way/1',
        'road_name': 'Rizal Street',
        'status': 'blocked',
        'updated_by': starter,
        'updated_at': '2026-09-30T00:00:00.000Z',
        'reason': 'Fallen tree',
      });
      await db.insert('Road_Status', {
        'road_id': 'a|b',
        'status': 'flooded',
        'updated_at': '2026-09-30T01:00:00.000Z',
      });
      await db.update('Sync_State',
          {'last_synced_version': 31, 'last_synced_at': '2026-10-01T00:00:00.000Z'});
      await db.insert('Disaster_State', {
        'id': 1,
        'hazard_type': 'typhoon',
        'level': 'warning',
        'message': 'Stay indoors',
      });
      await db.insert('Incident_Markers', {
        'marker_id': 7,
        'hazard_type': 'fire',
        'latitude': 10.948,
        'longitude': 122.504,
        'created_at': '2026-10-01T10:00:00.000Z',
      });
    }

    Future<Database> upgraded() async {
      final path = await dbPath();
      await createV5Database(path);
      final legacy = await openDatabase(path);
      await seedV5(legacy);
      await legacy.close();
      return DatabaseHelper().database;
    }

    test('Admin_Accounts is emptied: no local credentials survive, the '
        'starter account included', () async {
      final db = await upgraded();
      expect(await db.getVersion(), 7);
      expect(await tableNames(db), contains('Admin_Accounts'));
      expect(await db.query('Admin_Accounts'), isEmpty);
      expect(
          await db.query('Admin_Accounts', where: "username = 'admin'"), isEmpty);
      expect(await columnNames(db, 'Admin_Accounts'),
          containsAll({'admin_id', 'admin_name', 'username', 'password_hash'}),
          reason: 'the table stays, so a fresh and an upgraded install match');
    });

    test('every other row survives, unchanged', () async {
      final db = await upgraded();

      final centers = await db.query('Evacuation_Centers', orderBy: 'center_id');
      expect(centers.map((c) => c['center_name']),
          ['Janiuay Plaza Dome', 'Saint Julian Academy']);
      expect(centers.first['current_occupancy'], 42);
      expect(centers.first['current_status'], 'Full');
      expect(centers.map((c) => c['server_id']), [3, 2]);
      expect(centers.last['is_shelter'], 0);
      expect(await db.query('Nodes'), hasLength(2));

      final sync = (await db.query('Sync_State')).single;
      expect(sync['last_synced_version'], 31);
      expect(sync['last_synced_at'], '2026-10-01T00:00:00.000Z');
      expect((await db.query('Disaster_State')).single['message'], 'Stay indoors');
      expect((await db.query('Incident_Markers')).single['marker_id'], 7);
    });

    test('the audit rows the old build wrote are kept, with the admin id as '
        'text', () async {
      final db = await upgraded();
      final rows = await db.query('Admin_Updates', orderBy: 'update_id');
      expect(rows.map((r) => r['update_action']),
          ['UPDATE_STATUS: Full', 'ADD_PEOPLE: +5 (total: 47)']);
      expect(rows.map((r) => r['timestamp']),
          ['2026-09-20T07:42:00.000Z', '2026-09-20T07:45:00.000Z']);
      expect(rows.every((r) => r['admin_id'] is String), isTrue);
      expect(rows.map((r) => r['target_id']), [1, 1]);
    });

    test('Road_Status keeps its rows, reasons included', () async {
      final db = await upgraded();
      final rows = await db.query('Road_Status', orderBy: 'road_id');
      expect(rows.map((r) => r['road_id']), ['a|b', 'way/1']);
      final way = rows.last;
      expect(way['road_name'], 'Rizal Street');
      expect(way['status'], 'blocked');
      expect(way['reason'], 'Fallen tree');
      expect(way['updated_by'], isA<String>());
      expect(rows.first['updated_by'], isNull);
    });

    test('admin ids are free text now: a UUID can be stored, with no account '
        'to point at', () async {
      final db = await upgraded();
      await db.insert('Admin_Updates', {
        'admin_id': '404fee93-48cd-4dc6-ad32-ec6a2b913e21',
        'target_id': 0,
        'update_action': 'SOMETHING',
      });
      await db.insert('Road_Status', {
        'road_id': 'c|d',
        'status': 'damaged',
        'updated_by': '404fee93-48cd-4dc6-ad32-ec6a2b913e21',
        'updated_at': '2026-10-02T00:00:00.000Z',
      });
      expect(await db.rawQuery('PRAGMA foreign_key_list(Admin_Updates)'), isEmpty);
      expect(await db.rawQuery('PRAGMA foreign_key_list(Road_Status)'), isEmpty);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect((await db.rawQuery('PRAGMA foreign_keys')).first['foreign_keys'], 1,
          reason: 'enforcement is still on for the tables that keep a key');
    });

    test('a v5 phone with no accounts and no audit rows upgrades cleanly',
        () async {
      final path = await dbPath();
      await createV5Database(path);
      final db = await DatabaseHelper().database;
      expect(await db.getVersion(), 7);
      expect(await db.query('Admin_Accounts'), isEmpty);
      expect(await db.query('Admin_Updates'), isEmpty);
    });

    test('reopening does not run the upgrade, or touch what was added since',
        () async {
      var db = await upgraded();
      await db.insert('Admin_Updates', {
        'admin_id': 'x',
        'target_id': 0,
        'update_action': 'KEEP ME',
      });
      await DatabaseHelper().close();

      db = await DatabaseHelper().database;
      expect(await db.query('Admin_Updates'), hasLength(3));
      expect(await db.query('Admin_Accounts'), isEmpty);
    });
  });

  group('upgrading from v6 (the help-request outbox)', () {
    /// A v6 phone is today's schema without Help_Outbox: build the current
    /// schema, take the new table away and set the version back, then put real
    /// rows in it.
    Future<void> createV6Database(String path) async {
      final db = await DatabaseHelper().database;
      await db.execute('DROP TABLE Help_Outbox');
      await db.setVersion(6);
      await DatabaseHelper().close();
    }

    Future<Database> upgraded() async {
      final path = await dbPath();
      await createV6Database(path);
      final legacy = await openDatabase(path);
      final node = await legacy.insert('Nodes',
          {'latitude': 10.95, 'longitude': 122.5, 'is_shelter': 1});
      await legacy.insert('Evacuation_Centers', {
        'node_id': node,
        'center_name': 'Janiuay Plaza Dome',
        'max_capacity': 400,
        'current_occupancy': 42,
        'current_status': 'Full',
        'is_shelter': 1,
        'server_id': 3,
      });
      await legacy.insert('Road_Status', {
        'road_id': 'a|b',
        'road_name': 'Rizal Street',
        'status': 'blocked',
        'updated_by': '404fee93-48cd-4dc6-ad32-ec6a2b913e21',
        'updated_at': '2026-09-30T00:00:00.000Z',
        'reason': 'Fallen tree',
      });
      await legacy.insert('Admin_Updates', {
        'admin_id': '404fee93-48cd-4dc6-ad32-ec6a2b913e21',
        'target_id': 1,
        'update_action': 'UPDATE_STATUS: Full',
        'timestamp': '2026-09-20T07:42:00.000Z',
      });
      await legacy.update('Sync_State',
          {'last_synced_version': 31, 'last_synced_at': '2026-10-01T00:00:00.000Z'});
      await legacy.insert('Disaster_State', {
        'id': 1,
        'hazard_type': 'earthquake',
        'level': 'warning',
        'message': 'Drop, cover, hold',
      });
      await legacy.insert('Incident_Markers', {
        'marker_id': 7,
        'hazard_type': 'fire',
        'latitude': 10.948,
        'longitude': 122.504,
        'created_at': '2026-10-01T10:00:00.000Z',
      });
      expect(await tableNames(legacy), isNot(contains('Help_Outbox')));
      await legacy.close();
      return DatabaseHelper().database;
    }

    test('adds the outbox and keeps every existing row', () async {
      final db = await upgraded();
      expect(await db.getVersion(), 7);
      expect(await tableNames(db), contains('Help_Outbox'));
      expect(await db.query('Help_Outbox'), isEmpty);

      final center = (await db.query('Evacuation_Centers')).single;
      expect(center['center_name'], 'Janiuay Plaza Dome');
      expect(center['current_occupancy'], 42);
      expect(center['current_status'], 'Full');
      expect(center['server_id'], 3);
      expect(await db.query('Nodes'), hasLength(1));

      final road = (await db.query('Road_Status')).single;
      expect(road['reason'], 'Fallen tree');
      expect(road['updated_by'], '404fee93-48cd-4dc6-ad32-ec6a2b913e21');
      expect((await db.query('Admin_Updates')).single['update_action'],
          'UPDATE_STATUS: Full');

      final sync = (await db.query('Sync_State')).single;
      expect(sync['last_synced_version'], 31);
      expect(sync['last_synced_at'], '2026-10-01T00:00:00.000Z');
      expect((await db.query('Disaster_State')).single['hazard_type'],
          'earthquake');
      expect((await db.query('Incident_Markers')).single['marker_id'], 7);
    });

    test('the new table has the columns the app writes, and takes a request',
        () async {
      final db = await upgraded();
      expect(
        await columnNames(db, 'Help_Outbox'),
        {
          'request_id', 'device_id', 'tag', 'note', 'contact', 'latitude',
          'longitude', 'accuracy_m', 'fix_time', 'manual_location',
          'created_at', 'server_status', 'received_at', 'checked_at',
          'attempts', 'last_error', 'rejected', 'cancel_requested',
        },
      );
      await db.insert('Help_Outbox', {
        'request_id': 'r1',
        'device_id': 'd1',
        'tag': 'trapped',
        'latitude': 10.95,
        'longitude': 122.5,
        'created_at': '2026-10-02T08:00:00.000Z',
      });
      final row = (await db.query('Help_Outbox')).single;
      expect(row['server_status'], isNull, reason: 'not confirmed yet');
      expect(row['attempts'], 0);
      expect(row['manual_location'], 0);
    });

    test('reopening does not run the upgrade again, or touch the outbox',
        () async {
      var db = await upgraded();
      await db.insert('Help_Outbox', {
        'request_id': 'keep',
        'device_id': 'd1',
        'tag': 'other',
        'latitude': 10.95,
        'longitude': 122.5,
        'created_at': '2026-10-02T08:00:00.000Z',
      });
      await DatabaseHelper().close();
      db = await DatabaseHelper().database;
      expect((await db.query('Help_Outbox')).single['request_id'], 'keep');
      expect(await db.query('Evacuation_Centers'), hasLength(1));
    });
  });

  group('seeding from the bundled landmarks', () {
    test('seeds all 14, with exactly the three non-shelters flagged',
        () async {
      SharedPreferences.setMockInitialValues({});
      final provider = DatabaseProvider();
      await provider.syncEvacuationCentersFromLandmarks();

      final all = provider.allCenters;
      expect(all, hasLength(14));
      expect(
        {for (final c in all) if (!c.isShelter) c.centerName},
        {
          'Saint Julian Academy',
          'Janiuay Plaza',
          'Janiuay Pilot Elementary School',
        },
      );
      // 11 are shelters; only the 5 inside Poblacion are shown and counted,
      // by residents and officers alike.
      expect(provider.evacuationCenters, hasLength(11));
      expect(provider.evacuationCenters.every((c) => c.isShelter), isTrue);
      expect(provider.areaSplit.visible, hasLength(5));
      expect(provider.areaSplit.hiddenCount, 6);
      expect(provider.getCenterStats()['total'], 5);
    });
  });

  group('upgrading from v1 (older installs, both migrations at once)', () {
    test('adds current_occupancy with a safe default and preserves rows',
        () async {
      final path = await dbPath();
      await createV1Database(path);
      final legacy = await openDatabase(path);
      final ids = await seedLegacyData(legacy, hasOccupancy: false);
      await legacy.close();

      final db = await DatabaseHelper().database;

      final centers = await db.query('Evacuation_Centers');
      expect(centers, hasLength(1));
      expect(centers.first['center_id'], ids.centerId);
      expect(centers.first['center_name'], 'Janiuay Plaza Dome',
          reason: 'a v1 row must survive both migrations, not just the '
              'first one');
      expect(centers.first['current_occupancy'], 0,
          reason: 'ALTER TABLE ... DEFAULT 0 must backfill existing rows, '
              'never leave them NULL');

      expect(await tableNames(db), containsAll({'Road_Status', 'Sync_State'}));
    });
  });

  group('schema parity (guards against future drift)', () {
    test('a fresh install and a v1-upgraded install end up structurally '
        'identical', () async {
      // Fresh path: onCreate.
      final freshPath = p.join(tempDir.path, 'fresh.db');
      await databaseFactory.setDatabasesPath(tempDir.path);
      final freshHelperDb = await DatabaseHelper().database;
      final freshTables = await tableNames(freshHelperDb);
      final freshColumns = {
        for (final t in freshTables) t: await columnNames(freshHelperDb, t),
      };
      await DatabaseHelper().close();
      // freshPath is unused directly; DatabaseHelper always opens
      // "smartevac.db" under the configured databases path.
      expect(await File(await dbPath()).exists(), isTrue);

      // Move the fresh db aside, then build + upgrade a v1 db in its place.
      final freshFile = File(await dbPath());
      final movedAside = '$freshPath.reference';
      await freshFile.rename(movedAside);

      await createV1Database(await dbPath());
      final legacy = await openDatabase(await dbPath());
      await seedLegacyData(legacy, hasOccupancy: false);
      await legacy.close();

      final upgradedDb = await DatabaseHelper().database;
      final upgradedTables = await tableNames(upgradedDb);
      final upgradedColumns = {
        for (final t in upgradedTables) t: await columnNames(upgradedDb, t),
      };

      expect(
        upgradedTables,
        freshTables,
        reason: 'onCreate and onUpgrade have drifted: a table exists on one '
            'path but not the other. Whenever _databaseVersion is bumped in '
            'the future, both onCreate and onUpgrade must be updated '
            'together, or new installs and upgraded installs will end up '
            'with different schemas.',
      );
      for (final table in freshTables) {
        expect(
          upgradedColumns[table],
          freshColumns[table],
          reason: 'columns for `$table` differ between a fresh install and '
              'an upgraded one',
        );
      }
    });
  });
}
