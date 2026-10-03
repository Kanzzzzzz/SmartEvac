import 'package:latlong2/latlong.dart';

import '../database/database_helper.dart';
import '../models/evacuation_center.dart';

/// The phone's copy of the evacuation centers. The server owns them: rows come
/// from the sync, and the only local change is applying what a center write
/// (`set_center_status`, `adjust_center_occupancy`) answered.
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

  /// Stores what the server answered to a center write, for the center with
  /// this [serverId]. [status] is already in the app's casing. Returns how many
  /// rows changed (0 when that center is not on this phone).
  Future<int> applyServerValues(
    int serverId, {
    required String status,
    required int occupancy,
  }) async {
    final db = await _dbHelper.database;
    return await db.update(
      DatabaseHelper.tableEvacuationCenters,
      {'current_status': status, 'current_occupancy': occupancy},
      where: 'server_id = ?',
      whereArgs: [serverId],
    );
  }
}
