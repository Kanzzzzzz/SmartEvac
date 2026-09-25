import 'package:collection/collection.dart';
import 'package:latlong2/latlong.dart';
import '../../data/models/road_node.dart';
import '../../data/models/road_edge.dart';

/// A* shortest-path search over the road graph.
///
/// Edge weights are road lengths in meters, measured with the same
/// [Distance] function used for the heuristic, so the straight-line estimate
/// to the goal never overestimates and the returned path is the shortest
/// accessible one.
class PathfindingService {
  static const Distance _distance = Distance();

  final Map<String, List<RoadEdge>> adjacencyList;

  PathfindingService(this.adjacencyList);

  /// Returns the nodes from [start] to [end] (inclusive), or an empty list when
  /// no accessible route exists (e.g. the town is completely cut off).
  List<RoadNode> findPath(RoadNode start, RoadNode end) {
    // 1. Nodes to visit, prioritized by cost so far + estimated cost to go
    final priorityQueue =
        PriorityQueue<_NodeScore>((a, b) => a.fScore.compareTo(b.fScore));

    // 2. Tracks the cheapest known cost to reach any node
    final Map<String, double> gScore = {start.id: 0};

    // 3. Tracks the "Parent" of each node so we can reconstruct the path
    final Map<String, RoadNode> cameFrom = {};

    priorityQueue.add(_NodeScore(start, 0, _heuristic(start, end)));

    while (priorityQueue.isNotEmpty) {
      final entry = priorityQueue.removeFirst();
      final current = entry.node;

      // A cheaper route to this node was already found after this entry was
      // queued; skip the stale entry.
      if (entry.gScore > (gScore[current.id] ?? double.infinity)) continue;

      // Found the destination!
      if (current.id == end.id) {
        return _reconstructPath(cameFrom, current);
      }

      final neighbors = adjacencyList[current.id] ?? const <RoadEdge>[];

      for (final edge in neighbors) {
        // --- THE "SMART" CHECK ---
        // If MDRRMO blocked this road, the algorithm skips it entirely.
        if (!edge.isAccessible) continue;

        final double tentativeGScore = gScore[current.id]! + edge.weight;

        if (tentativeGScore < (gScore[edge.end.id] ?? double.infinity)) {
          cameFrom[edge.end.id] = current;
          gScore[edge.end.id] = tentativeGScore;

          // Score = Cost so far + Straight-line distance to goal (Heuristic)
          priorityQueue.add(_NodeScore(
            edge.end,
            tentativeGScore,
            tentativeGScore + _heuristic(edge.end, end),
          ));
        }
      }
    }

    return []; // No path found
  }

  double _heuristic(RoadNode a, RoadNode b) => _distance.as(
        LengthUnit.Meter,
        LatLng(a.latitude, a.longitude),
        LatLng(b.latitude, b.longitude),
      );

  List<RoadNode> _reconstructPath(Map<String, RoadNode> cameFrom, RoadNode current) {
    final path = [current];
    while (cameFrom.containsKey(current.id)) {
      current = cameFrom[current.id]!;
      path.insert(0, current);
    }
    return path;
  }
}

// Helper class to store a node with its cost so far (g) and g + heuristic (f)
class _NodeScore {
  final RoadNode node;
  final double gScore;
  final double fScore;
  _NodeScore(this.node, this.gScore, this.fScore);
}
