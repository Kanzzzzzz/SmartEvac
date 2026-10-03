/// A road's persisted status, as stored in the `Road_Status` table.
///
/// This is the on-disk counterpart to the in-memory `RoadStatus` enum in
/// `RoadStatusProvider`; the status is kept as a plain string here (mirroring
/// `EvacuationCenter.currentStatus`) so the data layer doesn't depend on the
/// presentation layer's enum.
class RoadStatusRecord {
  final String roadId;
  final String? roadName;
  final String status;
  final String? updatedBy;
  final DateTime updatedAt;

  /// Why the road is closed, as the MDRRMO wrote it (null when none given).
  final String? reason;

  RoadStatusRecord({
    required this.roadId,
    this.roadName,
    required this.status,
    this.updatedBy,
    required this.updatedAt,
    this.reason,
  });

  factory RoadStatusRecord.fromMap(Map<String, dynamic> map) {
    return RoadStatusRecord(
      roadId: map['road_id'] as String,
      roadName: map['road_name'] as String?,
      status: map['status'] as String,
      updatedBy: map['updated_by']?.toString(),
      // Stored as UTC; show it in the device's local time.
      updatedAt: DateTime.parse(map['updated_at'] as String).toLocal(),
      reason: map['reason'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'road_id': roadId,
      'road_name': roadName,
      'status': status,
      'updated_by': updatedBy,
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'reason': reason,
    };
  }
}
