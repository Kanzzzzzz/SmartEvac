import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

/// SmartEvac Database Helper
/// Manages SQLite database for admin features and evacuation center data
class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._internal();
  static Database? _database;

  // Database version for migrations
  static const int _databaseVersion = 3;
  static const String _databaseName = 'smartevac.db';

  // Table names
  static const String tableNodes = 'Nodes';
  static const String tableEdges = 'Edges';
  static const String tableEvacuationCenters = 'Evacuation_Centers';
  static const String tableAdminAccounts = 'Admin_Accounts';
  static const String tableAdminUpdates = 'Admin_Updates';
  static const String tableRoadStatus = 'Road_Status';
  static const String tableSyncState = 'Sync_State';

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
        FOREIGN KEY (node_id) REFERENCES $tableNodes(node_id)
      )
    ''');

    // Admin Accounts table
    await db.execute('''
      CREATE TABLE $tableAdminAccounts (
        admin_id INTEGER PRIMARY KEY AUTOINCREMENT,
        admin_name VARCHAR(255) NOT NULL,
        username VARCHAR(100) UNIQUE NOT NULL,
        password_hash VARCHAR(255) NOT NULL
      )
    ''');

    // Admin Updates table - audit trail
    await db.execute('''
      CREATE TABLE $tableAdminUpdates (
        update_id INTEGER PRIMARY KEY AUTOINCREMENT,
        admin_id INTEGER NOT NULL,
        target_id INTEGER NOT NULL,
        update_action VARCHAR(255) NOT NULL,
        timestamp DATETIME DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (admin_id) REFERENCES $tableAdminAccounts(admin_id)
      )
    ''');

    // Road Status table - persisted road block/flood/damage state, keyed by
    // the OSM way id (RoadEntry.id / RoadStatusProvider's road id).
    await db.execute('''
      CREATE TABLE $tableRoadStatus (
        road_id TEXT PRIMARY KEY,
        road_name TEXT,
        status TEXT NOT NULL,
        updated_by INTEGER REFERENCES $tableAdminAccounts(admin_id),
        updated_at TEXT NOT NULL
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

    // Create default admin account (password: admin123)
    // Hashed with bcrypt - will be inserted by AdminRepository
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
