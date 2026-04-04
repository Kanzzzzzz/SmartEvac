import 'road_node.dart';

class RoadEdge {
  final RoadNode start;
  final RoadNode end;
  final double weight; // Usually the physical distance in meters
  bool isAccessible;

  RoadEdge({
    required this.start,
    required this.end,
    required this.weight,
    this.isAccessible = true,
  });
}