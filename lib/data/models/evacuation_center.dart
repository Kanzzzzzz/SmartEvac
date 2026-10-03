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

  /// Whether this is a designated evacuation shelter. The one rule for what
  /// residents may be sent to or shown: a center with this false is never a
  /// routing target, a list entry or a map marker. Stored as `is_shelter`
  /// (default 1); a later sync sets it from the server.
  final bool isShelter;

  /// The center's id on the server (`evacuation_centers.center_id`), set by the
  /// first sync. The write RPCs take this, not the local [centerId]; null until
  /// the center has been matched to a server row.
  final int? serverId;

  EvacuationCenter({
    this.centerId,
    required this.nodeId,
    required this.centerName,
    required this.maxCapacity,
    this.currentOccupancy = 0,
    this.currentStatus = CenterStatus.open,
    this.isShelter = true,
    this.serverId,
  });

  factory EvacuationCenter.fromMap(Map<String, dynamic> map) {
    return EvacuationCenter(
      centerId: map['center_id'] as int?,
      nodeId: map['node_id'] as int,
      centerName: map['center_name'] as String,
      maxCapacity: map['max_capacity'] as int,
      currentOccupancy: map['current_occupancy'] as int? ?? 0,
      currentStatus: map['current_status'] as String? ?? CenterStatus.open,
      isShelter: (map['is_shelter'] as int? ?? 1) != 0,
      serverId: map['server_id'] as int?,
    );
  }

  /// True once occupancy has reached the maximum capacity.
  bool get isAtCapacity => currentOccupancy >= maxCapacity;

  /// Whether residents should be routed here: the center is open and still
  /// has room. A center whose status was never flipped to Full but whose
  /// occupancy is at capacity is not available either.
  bool get isAvailable =>
      isShelter && currentStatus == CenterStatus.open && !isAtCapacity;

  Map<String, dynamic> toMap() {
    return {
      'center_id': centerId,
      'node_id': nodeId,
      'center_name': centerName,
      'max_capacity': maxCapacity,
      'current_occupancy': currentOccupancy,
      'current_status': currentStatus,
      'is_shelter': isShelter ? 1 : 0,
      'server_id': serverId,
    };
  }

  EvacuationCenter copyWith({
    int? centerId,
    int? nodeId,
    String? centerName,
    int? maxCapacity,
    int? currentOccupancy,
    String? currentStatus,
    bool? isShelter,
    int? serverId,
  }) {
    return EvacuationCenter(
      centerId: centerId ?? this.centerId,
      nodeId: nodeId ?? this.nodeId,
      centerName: centerName ?? this.centerName,
      maxCapacity: maxCapacity ?? this.maxCapacity,
      currentOccupancy: currentOccupancy ?? this.currentOccupancy,
      currentStatus: currentStatus ?? this.currentStatus,
      isShelter: isShelter ?? this.isShelter,
      serverId: serverId ?? this.serverId,
    );
  }
}

/// The shared shelter rule applied to a collection. Every list, ranking, count
/// and map layer that residents see goes through this (or through
/// [EvacuationCenter.isAvailable], which includes it), so a non-shelter cannot
/// slip into one by accident.
extension ShelterFilter on Iterable<EvacuationCenter> {
  List<EvacuationCenter> get shelters =>
      [for (final c in this) if (c.isShelter) c];
}
