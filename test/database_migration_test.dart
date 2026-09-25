import 'dart:io';

import 'package:evacuation_app/data/database/database_helper.dart';
import 'package:flutter_test/flutter_test.dart';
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

      // Opening through DatabaseHelper triggers onUpgrade(db, 2, 3).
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

      final admins = await db.query('Admin_Accounts');
      expect(admins, hasLength(1));
      expect(admins.first['username'], 'admin');

      final updates = await db.query('Admin_Updates');
      expect(updates, hasLength(1));
      expect(updates.first['admin_id'], ids.adminId);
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
        {'road_id', 'road_name', 'status', 'updated_by', 'updated_at'},
      );

      final sync = await db.query('Sync_State');
      expect(sync, hasLength(1));
      expect(sync.first['last_synced_version'], 0);

      // Road_Status can actually be written to post-migration, with a real
      // FK reference to the admin row that survived the upgrade.
      final adminId = (await db.query('Admin_Accounts')).first['admin_id'];
      await db.insert('Road_Status', {
        'road_id': 'way/123',
        'road_name': 'Rizal Street',
        'status': 'blocked',
        'updated_by': adminId,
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
      expect(await db.getVersion(), 3);
      await DatabaseHelper().close();

      // Reopening an already-migrated database must not attempt to recreate
      // Road_Status/Sync_State (that would throw "table already exists").
      final reopened = await DatabaseHelper().database;
      expect(await reopened.getVersion(), 3);
      expect(await reopened.query('Sync_State'), hasLength(1));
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
