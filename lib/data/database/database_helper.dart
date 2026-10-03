import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

/// SmartEvac Database Helper
/// Manages SQLite database for admin features and evacuation center data
class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._internal();
  static Database? _database;

  // Database version for migrations
  static const int _databaseVersion = 7;
  static const String _databaseName = 'smartevac.db';

  // Table names
  static const String tableNodes = 'Nodes';
  static const String tableEdges = 'Edges';
  static const String tableEvacuationCenters = 'Evacuation_Centers';
  static const String tableAdminAccounts = 'Admin_Accounts';
  static const String tableAdminUpdates = 'Admin_Updates';
  static const String tableRoadStatus = 'Road_Status';
  static const String tableSyncState = 'Sync_State';
  static const String tableDisasterState = 'Disaster_State';
  static const String tableIncidentMarkers = 'Incident_Markers';
  static const String tableHelpOutbox = 'Help_Outbox';

  /// Centers that are not designated shelters. The v3 -> v4 upgrade matches
  /// existing rows by these names, because installs from before the flag have
  /// no other way to know; new installs take the flag from landmarks.geojson.
  static const List<String> nonShelterNames = [
    'Saint Julian Academy',
    'Janiuay Plaza',
    'Janiuay Pilot Elementary School',
  ];

  factory DatabaseHelper() => _instance;

  DatabaseHelper._internal();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final databasesPath = await getDatabasesPath();
    final path = join(databasesPath, _databaseName);

    return await openDatabase(
      path,
      version: _databaseVersion,
      onConfigure: _onConfigure,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  /// SQLite ignores FOREIGN KEY clauses unless this is switched on per
  /// connection, so the schema's references would otherwise never be enforced.
  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  /// Create all tables with the provided schema
  Future<void> _onCreate(Database db, int version) async {
    // Nodes table - subset of nodes that are shelters or evacuation centers
    await db.execute('''
      CREATE TABLE $tableNodes (
        node_id INTEGER PRIMARY KEY AUTOINCREMENT,
        latitude DECIMAL(10, 8) NOT NULL,
        longitude DECIMAL(11, 8) NOT NULL,
        is_shelter BOOLEAN DEFAULT FALSE
      )
    ''');

    // Edges table - road connections with dynamic weights
    await db.execute('''
      CREATE TABLE $tableEdges (
        edge_id INTEGER PRIMARY KEY AUTOINCREMENT,
        source_node_id INTEGER NOT NULL,
        target_node_id INTEGER NOT NULL,
        base_weight REAL NOT NULL,
        current_weight REAL NOT NULL,
        FOREIGN KEY (source_node_id) REFERENCES $tableNodes(node_id),
        FOREIGN KEY (target_node_id) REFERENCES $tableNodes(node_id)
      )
    ''');

    // Evacuation Centers table
    await db.execute('''
      CREATE TABLE $tableEvacuationCenters (
        center_id INTEGER PRIMARY KEY AUTOINCREMENT,
        node_id INTEGER UNIQUE NOT NULL,
        center_name VARCHAR(255) NOT NULL,
        max_capacity INTEGER NOT NULL,
        current_occupancy INTEGER DEFAULT 0,
        current_status VARCHAR(50) DEFAULT 'Open',
        is_shelter INTEGER NOT NULL DEFAULT 1,
        server_id INTEGER,
        FOREIGN KEY (node_id) REFERENCES $tableNodes(node_id)
      )
    ''');
    await db.execute(_centerServerIdIndex);

    // Admin Accounts table. Officers now sign in with Supabase Auth, so this
    // table is unused and always empty: it is kept (never dropped) only so a
    // fresh install and an upgraded one have the same schema.
    await db.execute('''
      CREATE TABLE $tableAdminAccounts (
        admin_id INTEGER PRIMARY KEY AUTOINCREMENT,
        admin_name VARCHAR(255) NOT NULL,
        username VARCHAR(100) UNIQUE NOT NULL,
        password_hash VARCHAR(255) NOT NULL
      )
    ''');

    // Admin Updates: the audit rows an older build wrote on the phone. Nothing
    // writes here any more (the audit log is read from the server); the table
    // only keeps what an upgrade found. admin_id is text: an officer is a
    // Supabase auth user, identified by a UUID string.
    await db.execute(_createAdminUpdates(tableAdminUpdates));

    // Road Status table - persisted road block/flood/damage state, keyed by
    // the OSM way id (RoadStatusProvider's road id).
    await db.execute('''
      CREATE TABLE $tableRoadStatus (
        road_id TEXT PRIMARY KEY,
        road_name TEXT,
        status TEXT NOT NULL,
        updated_by TEXT,
        updated_at TEXT NOT NULL,
        reason TEXT
      )
    ''');

    // Sync State table - single-row bookkeeping for remote sync (Phase 4).
    await db.execute('''
      CREATE TABLE $tableSyncState (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        last_synced_version INTEGER NOT NULL DEFAULT 0,
        last_synced_at TEXT
      )
    ''');
    await db.insert(tableSyncState, {'id': 1, 'last_synced_version': 0});

    await _createSyncCacheTables(db);
    await _createHelpOutbox(db);
  }

  /// Handle database migrations
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Migration to version 2: Add current_occupancy column
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE $tableEvacuationCenters ADD COLUMN current_occupancy INTEGER DEFAULT 0');
    }

    // Migration to version 3: Road_Status + Sync_State tables, for the
    // locally-cached read of road status a remote sync will populate.
    if (oldVersion < 3) {
      await db.execute('''
        CREATE TABLE $tableRoadStatus (
          road_id TEXT PRIMARY KEY,
          road_name TEXT,
          status TEXT NOT NULL,
          updated_by INTEGER REFERENCES $tableAdminAccounts(admin_id),
          updated_at TEXT NOT NULL
        )
      ''');

      await db.execute('''
        CREATE TABLE $tableSyncState (
          id INTEGER PRIMARY KEY CHECK (id = 1),
          last_synced_version INTEGER NOT NULL DEFAULT 0,
          last_synced_at TEXT
        )
      ''');
      await db.insert(tableSyncState, {'id': 1, 'last_synced_version': 0});
    }

    // Migration to version 4: is_shelter on Evacuation_Centers. Every existing
    // center keeps its row and stays a shelter, except the named ones; no
    // reseeding is involved (the landmark seeding already ran on these
    // installs and is guarded to run once).
    if (oldVersion < 4) {
      await db.execute(
          'ALTER TABLE $tableEvacuationCenters ADD COLUMN is_shelter INTEGER NOT NULL DEFAULT 1');
      await db.update(
        tableEvacuationCenters,
        {'is_shelter': 0},
        where:
            'center_name IN (${List.filled(nonShelterNames.length, '?').join(', ')})',
        whereArgs: nonShelterNames,
      );
    }

    // Migration to version 5: what a read-only sync needs to keep locally.
    // server_id links a center to its server row, Road_Status gains the
    // closure reason, and the disaster state and fire markers are cached so
    // the banner and pins survive an offline restart.
    if (oldVersion < 5) {
      await db.execute(
          'ALTER TABLE $tableEvacuationCenters ADD COLUMN server_id INTEGER');
      await db.execute(_centerServerIdIndex);
      await db.execute('ALTER TABLE $tableRoadStatus ADD COLUMN reason TEXT');
      await _createSyncCacheTables(db);
    }

    // Migration to version 6: officers sign in with Supabase, so the local
    // accounts go, including the starter admin / admin123 one. Every other row
    // is kept. Admin_Updates and Road_Status pointed at Admin_Accounts with a
    // foreign key, which would refuse the emptying, so both are rebuilt
    // without it, and their admin ids become text.
    if (oldVersion < 6) {
      await db.execute(_createAdminUpdates('Admin_Updates_v6'));
      await db.execute('''
        INSERT INTO Admin_Updates_v6
          (update_id, admin_id, target_id, update_action, timestamp)
        SELECT update_id, CAST(admin_id AS TEXT), target_id, update_action,
               timestamp
        FROM $tableAdminUpdates
      ''');
      await db.execute('DROP TABLE $tableAdminUpdates');
      await db.execute(
          'ALTER TABLE Admin_Updates_v6 RENAME TO $tableAdminUpdates');

      await db.execute('''
        CREATE TABLE Road_Status_v6 (
          road_id TEXT PRIMARY KEY,
          road_name TEXT,
          status TEXT NOT NULL,
          updated_by TEXT,
          updated_at TEXT NOT NULL,
          reason TEXT
        )
      ''');
      await db.execute('''
        INSERT INTO Road_Status_v6
          (road_id, road_name, status, updated_by, updated_at, reason)
        SELECT road_id, road_name, status, CAST(updated_by AS TEXT),
               updated_at, reason
        FROM $tableRoadStatus
      ''');
      await db.execute('DROP TABLE $tableRoadStatus');
      await db.execute('ALTER TABLE Road_Status_v6 RENAME TO $tableRoadStatus');

      await db.delete(tableAdminAccounts);
    }

    // Migration to version 7: the help-request outbox. A new table only, so
    // every existing row in every other table is untouched.
    if (oldVersion < 7) {
      await _createHelpOutbox(db);
    }
  }

  /// Help requests, written here before anything is sent so a request survives
  /// a restart, and kept after it is sent so the status screen can show it.
  /// `server_status` is NULL until the server has confirmed the request.
  Future<void> _createHelpOutbox(Database db) async {
    await db.execute('''
      CREATE TABLE $tableHelpOutbox (
        request_id TEXT PRIMARY KEY,
        device_id TEXT NOT NULL,
        tag TEXT NOT NULL,
        note TEXT,
        contact TEXT,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        accuracy_m REAL,
        fix_time TEXT,
        manual_location INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        server_status TEXT,
        received_at TEXT,
        checked_at TEXT,
        attempts INTEGER NOT NULL DEFAULT 0,
        last_error TEXT,
        rejected INTEGER NOT NULL DEFAULT 0,
        cancel_requested INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  String _createAdminUpdates(String name) => '''
    CREATE TABLE $name (
      update_id INTEGER PRIMARY KEY AUTOINCREMENT,
      admin_id TEXT NOT NULL,
      target_id INTEGER NOT NULL,
      update_action VARCHAR(255) NOT NULL,
      timestamp DATETIME DEFAULT CURRENT_TIMESTAMP
    )
  ''';

  // Unique, but NULLs (centers not matched to the server yet) do not collide.
  static const String _centerServerIdIndex =
      'CREATE UNIQUE INDEX idx_evacuation_centers_server_id '
      'ON $tableEvacuationCenters(server_id)';

  Future<void> _createSyncCacheTables(Database db) async {
    // The server's single active-disaster row, last good copy. No row until
    // the first successful sync.
    await db.execute('''
      CREATE TABLE $tableDisasterState (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        hazard_type TEXT NOT NULL,
        level TEXT NOT NULL,
        message TEXT,
        activated_at TEXT
      )
    ''');
    // Active fire markers, keyed by the server's marker id.
    await db.execute('''
      CREATE TABLE $tableIncidentMarkers (
        marker_id INTEGER PRIMARY KEY,
        hazard_type TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        note TEXT,
        created_at TEXT NOT NULL
      )
    ''');
  }

  /// Close database connection
  Future<void> close() async {
    final db = await database;
    await db.close();
    _database = null;
  }

  /// Delete entire database (for testing/reset)
  Future<void> deleteDatabase() async {
    final databasesPath = await getDatabasesPath();
    final path = join(databasesPath, _databaseName);
    await databaseFactory.deleteDatabase(path);
    _database = null;
  }
}
