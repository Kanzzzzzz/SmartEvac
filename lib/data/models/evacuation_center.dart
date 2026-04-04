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
    this.currentStatus = 'Open',
  });

  factory EvacuationCenter.fromMap(Map<String, dynamic> map) {
    return EvacuationCenter(
      centerId: map['center_id'] as int?,
      nodeId: map['node_id'] as int,
      centerName: map['center_name'] as String,
      maxCapacity: map['max_capacity'] as int,
      currentOccupancy: map['current_occupancy'] as int? ?? 0,
      currentStatus: map['current_status'] as String? ?? 'Open',
    );
  }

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
