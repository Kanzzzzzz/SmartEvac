import 'road_node.dart';

/// The undirected key of a road segment between two nodes: the two node ids
/// in sorted order, joined with `|`. Both directions of a segment give the same
/// key, and so does a server `segment_id` whichever way round it was written.
String roadPairKey(String a, String b) =>
    a.compareTo(b) <= 0 ? '$a|$b' : '$b|$a';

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
