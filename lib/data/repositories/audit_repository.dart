import '../database/database_helper.dart';
import '../models/admin_update.dart';

/// Repository for Admin Audit Trail operations
class AuditRepository {
  final DatabaseHelper _dbHelper = DatabaseHelper();

  /// Log an admin action
  Future<int> logAction({
    required int adminId,
    required int targetId,
    required String action,
  }) async {
    final db = await _dbHelper.database;
    final update = AdminUpdate(
      adminId: adminId,
      targetId: targetId,
      updateAction: action,
      timestamp: DateTime.now(),
    );
    return await db.insert(
      DatabaseHelper.tableAdminUpdates,
      update.toMap()..remove('update_id'),
    );
  }

  /// Get all admin updates (audit trail)
  Future<List<AdminUpdate>> getAll() async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      DatabaseHelper.tableAdminUpdates,
      orderBy: 'timestamp DESC',
    );
    return List.generate(maps.length, (i) => AdminUpdate.fromMap(maps[i]));
  }

  /// Get recent updates with limit
  Future<List<AdminUpdate>> getRecent({int limit = 50}) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      DatabaseHelper.tableAdminUpdates,
      orderBy: 'timestamp DESC',
      limit: limit,
    );
    return List.generate(maps.length, (i) => AdminUpdate.fromMap(maps[i]));
  }

  /// Get updates by admin ID
  Future<List<AdminUpdate>> getByAdminId(int adminId) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      DatabaseHelper.tableAdminUpdates,
      where: 'admin_id = ?',
      whereArgs: [adminId],
      orderBy: 'timestamp DESC',
    );
    return List.generate(maps.length, (i) => AdminUpdate.fromMap(maps[i]));
  }

  /// Get updates by target ID
  Future<List<AdminUpdate>> getByTargetId(int targetId) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      DatabaseHelper.tableAdminUpdates,
      where: 'target_id = ?',
      whereArgs: [targetId],
      orderBy: 'timestamp DESC',
    );
    return List.generate(maps.length, (i) => AdminUpdate.fromMap(maps[i]));
  }

  /// Get updates within date range
  Future<List<AdminUpdate>> getByDateRange(
    DateTime start,
    DateTime end,
  ) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      DatabaseHelper.tableAdminUpdates,
      where: 'timestamp BETWEEN ? AND ?',
      whereArgs: [start.toUtc().toIso8601String(), end.toUtc().toIso8601String()],
      orderBy: 'timestamp DESC',
    );
    return List.generate(maps.length, (i) => AdminUpdate.fromMap(maps[i]));
  }

  /// Delete old updates (for cleanup)
  Future<int> deleteOlderThan(DateTime date) async {
    final db = await _dbHelper.database;
    return await db.delete(
      DatabaseHelper.tableAdminUpdates,
      where: 'timestamp < ?',
      whereArgs: [date.toUtc().toIso8601String()],
    );
  }
}
