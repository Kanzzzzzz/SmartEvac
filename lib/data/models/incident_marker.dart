import 'package:latlong2/latlong.dart';

/// A reported hazard at a point on the map (for now only fire), as synced from
/// the MDRRMO. Display only: nothing about routing reads it.
class IncidentMarker {
  const IncidentMarker({
    required this.markerId,
    required this.hazardType,
    required this.position,
    required this.note,
    required this.createdAt,
  });

  /// The server's marker id.
  final int markerId;
  final String hazardType;
  final LatLng position;

  /// What the MDRRMO wrote about it, if anything.
  final String? note;
  final DateTime createdAt;

  factory IncidentMarker.fromMap(Map<String, dynamic> map) => IncidentMarker(
        markerId: map['marker_id'] as int,
        hazardType: map['hazard_type'] as String,
        position: LatLng(
          (map['latitude'] as num).toDouble(),
          (map['longitude'] as num).toDouble(),
        ),
        note: map['note'] as String?,
        createdAt: DateTime.parse(map['created_at'] as String).toLocal(),
      );

  Map<String, dynamic> toMap() => {
        'marker_id': markerId,
        'hazard_type': hazardType,
        'latitude': position.latitude,
        'longitude': position.longitude,
        'note': note,
        'created_at': createdAt.toUtc().toIso8601String(),
      };
}
