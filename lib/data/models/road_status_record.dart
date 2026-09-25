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
  final int? updatedBy;
  final DateTime updatedAt;

  RoadStatusRecord({
    required this.roadId,
    this.roadName,
    required this.status,
    this.updatedBy,
    required this.updatedAt,
  });

  factory RoadStatusRecord.fromMap(Map<String, dynamic> map) {
    return RoadStatusRecord(
      roadId: map['road_id'] as String,
      roadName: map['road_name'] as String?,
      status: map['status'] as String,
      updatedBy: map['updated_by'] as int?,
      // Stored as UTC; show it in the device's local time.
      updatedAt: DateTime.parse(map['updated_at'] as String).toLocal(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'road_id': roadId,
      'road_name': roadName,
      'status': status,
      'updated_by': updatedBy,
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }
}
