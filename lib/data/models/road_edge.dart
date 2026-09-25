import 'road_node.dart';

class RoadEdge {
  final RoadNode start;
  final RoadNode end;
  final double weight; // Usually the physical distance in meters
  bool isAccessible;

  /// The same road segment traversed in the opposite direction.
  ///
  /// The graph stores one [RoadEdge] per direction, so blocking a segment has
  /// to flag both objects. Linking them here keeps that in one place.
  RoadEdge? reverse;

  RoadEdge({
    required this.start,
    required this.end,
    required this.weight,
    this.isAccessible = true,
    this.reverse,
  });
}
