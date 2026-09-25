/// Allowed values of [EvacuationCenter.currentStatus], as stored in the
/// `current_status` column.
abstract final class CenterStatus {
  static const String open = 'Open';
  static const String full = 'Full';
  static const String closed = 'Closed';
}

/// Evacuation Center model matching database schema
class EvacuationCenter {
  final int? centerId;
  final int nodeId;
  final String centerName;
  final int maxCapacity;
  final int currentOccupancy;
  String currentStatus;

  EvacuationCenter({
    this.centerId,
    required this.nodeId,
    required this.centerName,
    required this.maxCapacity,
    this.currentOccupancy = 0,
    this.currentStatus = CenterStatus.open,
  });

  factory EvacuationCenter.fromMap(Map<String, dynamic> map) {
    return EvacuationCenter(
      centerId: map['center_id'] as int?,
      nodeId: map['node_id'] as int,
      centerName: map['center_name'] as String,
      maxCapacity: map['max_capacity'] as int,
      currentOccupancy: map['current_occupancy'] as int? ?? 0,
      currentStatus: map['current_status'] as String? ?? CenterStatus.open,
    );
  }

  /// True once occupancy has reached the maximum capacity.
  bool get isAtCapacity => currentOccupancy >= maxCapacity;

  /// Whether residents should be routed here: the center is open and still
  /// has room. A center whose status was never flipped to Full but whose
  /// occupancy is at capacity is not available either.
  bool get isAvailable => currentStatus == CenterStatus.open && !isAtCapacity;

  Map<String, dynamic> toMap() {
    return {
      'center_id': centerId,
      'node_id': nodeId,
      'center_name': centerName,
      'max_capacity': maxCapacity,
      'current_occupancy': currentOccupancy,
      'current_status': currentStatus,
    };
  }

  EvacuationCenter copyWith({
    int? centerId,
    int? nodeId,
    String? centerName,
    int? maxCapacity,
    int? currentOccupancy,
    String? currentStatus,
  }) {
    return EvacuationCenter(
      centerId: centerId ?? this.centerId,
      nodeId: nodeId ?? this.nodeId,
      centerName: centerName ?? this.centerName,
      maxCapacity: maxCapacity ?? this.maxCapacity,
      currentOccupancy: currentOccupancy ?? this.currentOccupancy,
      currentStatus: currentStatus ?? this.currentStatus,
    );
  }
}
