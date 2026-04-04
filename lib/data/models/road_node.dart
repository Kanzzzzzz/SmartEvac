class RoadNode {
  final String id;
  final double latitude;
  final double longitude;
  bool isBlocked; // For the "Smart" rerouting part

  RoadNode({
    required this.id,
    required this.latitude,
    required this.longitude,
    this.isBlocked = false,
  });
}