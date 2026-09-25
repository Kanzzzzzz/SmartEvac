import 'package:latlong2/latlong.dart';

import '../database/database_helper.dart';
import '../models/evacuation_center.dart';

/// Repository for Evacuation Center CRUD operations
class EvacuationCenterRepository {
  final DatabaseHelper _dbHelper = DatabaseHelper();

  /// Get all evacuation centers
  Future<List<EvacuationCenter>> getAll() async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      DatabaseHelper.tableEvacuationCenters,
    );
    return List.generate(maps.length, (i) => EvacuationCenter.fromMap(maps[i]));
  }

  /// Get evacuation center by ID
  Future<EvacuationCenter?> getById(int centerId) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      DatabaseHelper.tableEvacuationCenters,
      where: 'center_id = ?',
      whereArgs: [centerId],
    );
    if (maps.isEmpty) return null;
    return EvacuationCenter.fromMap(maps.first);
  }

  /// Get evacuation center by node ID
  Future<EvacuationCenter?> getByNodeId(int nodeId) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      DatabaseHelper.tableEvacuationCenters,
      where: 'node_id = ?',
      whereArgs: [nodeId],
    );
    if (maps.isEmpty) return null;
    return EvacuationCenter.fromMap(maps.first);
  }

  /// Insert new evacuation center
  Future<int> insert(EvacuationCenter center) async {
    final db = await _dbHelper.database;
    return await db.insert(
      DatabaseHelper.tableEvacuationCenters,
      center.toMap()..remove('center_id'),
    );
  }

  /// Update evacuation center
  Future<int> update(EvacuationCenter center) async {
    final db = await _dbHelper.database;
    return await db.update(
      DatabaseHelper.tableEvacuationCenters,
      center.toMap(),
      where: 'center_id = ?',
      whereArgs: [center.centerId],
    );
  }

  /// Update center status
  Future<int> updateStatus(int centerId, String status) async {
    final db = await _dbHelper.database;
    return await db.update(
      DatabaseHelper.tableEvacuationCenters,
      {'current_status': status},
      where: 'center_id = ?',
      whereArgs: [centerId],
    );
  }

  /// Delete evacuation center together with the shelter node it owned, so no
  /// orphaned `Nodes` row is left behind.
  Future<int> delete(int centerId) async {
    final db = await _dbHelper.database;
    return await db.transaction((txn) async {
      final rows = await txn.query(
        DatabaseHelper.tableEvacuationCenters,
        columns: ['node_id'],
        where: 'center_id = ?',
        whereArgs: [centerId],
      );
      final deleted = await txn.delete(
        DatabaseHelper.tableEvacuationCenters,
        where: 'center_id = ?',
        whereArgs: [centerId],
      );
      if (rows.isNotEmpty) {
        await txn.delete(
          DatabaseHelper.tableNodes,
          where: 'node_id = ?',
          whereArgs: [rows.first['node_id']],
        );
      }
      return deleted;
    });
  }

  /// Get centers by status
  Future<List<EvacuationCenter>> getByStatus(String status) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      DatabaseHelper.tableEvacuationCenters,
      where: 'current_status = ?',
      whereArgs: [status],
    );
    return List.generate(maps.length, (i) => EvacuationCenter.fromMap(maps[i]));
  }

  /// Coordinates of every center's shelter node, keyed by `node_id`.
  Future<Map<int, LatLng>> getNodePositions() async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery(
      'SELECT n.node_id, n.latitude, n.longitude '
      'FROM ${DatabaseHelper.tableNodes} n '
      'INNER JOIN ${DatabaseHelper.tableEvacuationCenters} c '
      'ON c.node_id = n.node_id',
    );
    return {
      for (final row in rows)
        row['node_id'] as int: LatLng(
          (row['latitude'] as num).toDouble(),
          (row['longitude'] as num).toDouble(),
        ),
    };
  }

  /// Count total centers
  Future<int> count() async {
    final db = await _dbHelper.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM ${DatabaseHelper.tableEvacuationCenters}',
    );
    return result.first['count'] as int? ?? 0;
  }

  /// Update center occupancy
  Future<int> updateOccupancy(int centerId, int occupancy) async {
    final db = await _dbHelper.database;
    return await db.update(
      DatabaseHelper.tableEvacuationCenters,
      {'current_occupancy': occupancy},
      where: 'center_id = ?',
      whereArgs: [centerId],
    );
  }
}
