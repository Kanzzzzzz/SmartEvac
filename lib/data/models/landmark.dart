import 'package:latlong2/latlong.dart';

class Landmark {
  final String name;
  final String type;
  final LatLng position;

  Landmark({
    required this.name,
    required this.type,
    required this.position,
  });

  @override
  String toString() => 'Landmark(name: $name, type: $type, position: $position)';
}
