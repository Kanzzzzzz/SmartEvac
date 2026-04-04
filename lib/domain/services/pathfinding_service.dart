import 'package:collection/collection.dart';
import '../../data/models/road_node.dart';
import '../../data/models/road_edge.dart';

class PathfindingService {
  final Map<String, List<RoadEdge>> adjacencyList;

  PathfindingService(this.adjacencyList);

  List<RoadNode> findPath(RoadNode start, RoadNode end) {
    // 1. Nodes to visit, prioritized by "cost"
    final priorityQueue = PriorityQueue<_NodeScore>((a, b) => a.score.compareTo(b.score));
    
    // 2. Tracks the cheapest way to get to any node
    final Map<String, double> gScore = {start.id: 0};
    
    // 3. Tracks the "Parent" of each node so we can reconstruct the path
    final Map<String, RoadNode> cameFrom = {};

    priorityQueue.add(_NodeScore(start, 0));

    while (priorityQueue.isNotEmpty) {
      final current = priorityQueue.removeFirst().node;

      // Found the destination!
      if (current.id == end.id) {
        return _reconstructPath(cameFrom, current);
      }

      final neighbors = adjacencyList[current.id] ?? [];

      for (var edge in neighbors) {
        // --- THE "SMART" CHECK ---
        // If MDRRMO blocked this road, the algorithm skips it entirely.
        if (!edge.isAccessible || edge.end.isBlocked) continue;

        double tentativeGScore = gScore[current.id]! + edge.weight;

        if (tentativeGScore < (gScore[edge.end.id] ?? double.infinity)) {
          cameFrom[edge.end.id] = current;
          gScore[edge.end.id] = tentativeGScore;
          
          // Score = Cost so far + Straight-line distance to goal (Heuristic)
          priorityQueue.add(_NodeScore(edge.end, tentativeGScore));
        }
      }
    }

    return []; // No path found (e.g., town is completely cut off)
  }

  List<RoadNode> _reconstructPath(Map<String, RoadNode> cameFrom, RoadNode current) {
    final path = [current];
    while (cameFrom.containsKey(current.id)) {
      current = cameFrom[current.id]!;
      path.insert(0, current);
    }
    return path;
  }
}

// Helper class to store the node and its current cost in the queue
class _NodeScore {
  final RoadNode node;
  final double score;
  _NodeScore(this.node, this.score);
}