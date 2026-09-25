import 'package:sqflite/sqflite.dart';

import '../database/database_helper.dart';
import '../models/road_status_record.dart';

/// Repository for persisted road status (block/flood/damage) operations.
class RoadStatusRepository {
  final DatabaseHelper _dbHelper = DatabaseHelper();

  /// Load every persisted road status at once, e.g. to restore
  /// `RoadStatusProvider`'s in-memory state on app start.
  Future<List<RoadStatusRecord>> getAll() async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      DatabaseHelper.tableRoadStatus,
    );
    return List.generate(maps.length, (i) => RoadStatusRecord.fromMap(maps[i]));
  }

  /// Insert or replace a road's persisted status (blocked/flooded/damaged).
  Future<void> upsert(RoadStatusRecord record) async {
    final db = await _dbHelper.database;
    await db.insert(
      DatabaseHelper.tableRoadStatus,
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Remove a road's persisted status, i.e. it has been reopened.
  Future<void> delete(String roadId) async {
    final db = await _dbHelper.database;
    await db.delete(
      DatabaseHelper.tableRoadStatus,
      where: 'road_id = ?',
      whereArgs: [roadId],
    );
  }
}
