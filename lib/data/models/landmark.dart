import 'package:latlong2/latlong.dart';

class Landmark {
  final String name;
  final String type;
  final LatLng position;
  final String address;

  Landmark({
    required this.name,
    required this.type,
    required this.position,
    this.address = 'Janiuay, Iloilo',
  });

  @override
  String toString() => 'Landmark(name: $name, type: $type, position: $position, address: $address)';
}
