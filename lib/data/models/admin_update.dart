/// Admin Update model for audit trail
class AdminUpdate {
  final int? updateId;
  final int adminId;
  final int targetId;
  final String updateAction;
  final DateTime timestamp;

  AdminUpdate({
    this.updateId,
    required this.adminId,
    required this.targetId,
    required this.updateAction,
    required this.timestamp,
  });

  factory AdminUpdate.fromMap(Map<String, dynamic> map) {
    return AdminUpdate(
      updateId: map['update_id'] as int?,
      adminId: map['admin_id'] as int,
      targetId: map['target_id'] as int,
      updateAction: map['update_action'] as String,
      // Stored as UTC; show it in the device's local time.
      timestamp: DateTime.parse(map['timestamp'] as String).toLocal(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'update_id': updateId,
      'admin_id': adminId,
      'target_id': targetId,
      'update_action': updateAction,
      'timestamp': timestamp.toUtc().toIso8601String(),
    };
  }
}
