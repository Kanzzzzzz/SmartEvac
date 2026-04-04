import 'package:flutter/foundation.dart';
import '../../data/models/road_edge.dart';

/// Shared provider for road status across admin dashboard and user map
/// Allows admin to block roads and have them immediately reflected on user maps
class RoadStatusProvider extends ChangeNotifier {
  // Set of blocked edge IDs (format: "startId_endId")
  final Set<String> _blockedEdgeIds = {};
  
  // Cache of actual blocked edge objects for quick lookup
  final Map<String, RoadEdge> _blockedEdges = {};
  
  // Map of road segment IDs to their status for admin dashboard
  final Map<String, RoadStatus> _roadStatuses = {};
  
  Set<String> get blockedEdgeIds => Set.unmodifiable(_blockedEdgeIds);
  Map<String, RoadEdge> get blockedEdges => Map.unmodifiable(_blockedEdges);
  
  bool isEdgeBlocked(String edgeId) => _blockedEdgeIds.contains(edgeId);
  bool isEdgeBlockedByNodes(String startId, String endId) => 
      _blockedEdgeIds.contains('${startId}_$endId') || 
      _blockedEdgeIds.contains('${endId}_$startId');
  
  RoadStatus getRoadStatus(String roadId) => 
      _roadStatuses[roadId] ?? RoadStatus.open;
  
  List<RoadEdge> getAllBlockedEdges() => List.unmodifiable(_blockedEdges.values);
  
  /// Block a specific road edge (bidirectional)
  void blockEdge(RoadEdge edge) {
    final id1 = '${edge.start.id}_${edge.end.id}';
    final id2 = '${edge.end.id}_${edge.start.id}';
    
    _blockedEdgeIds.add(id1);
    _blockedEdgeIds.add(id2);
    _blockedEdges[id1] = edge;
    _blockedEdges[id2] = edge;
    
    // Mark edge as inaccessible for pathfinding
    edge.isAccessible = false;
    
    notifyListeners();
  }
  
  /// Unblock a specific road edge
  void unblockEdge(RoadEdge edge) {
    final id1 = '${edge.start.id}_${edge.end.id}';
    final id2 = '${edge.end.id}_${edge.start.id}';
    
    _blockedEdgeIds.remove(id1);
    _blockedEdgeIds.remove(id2);
    _blockedEdges.remove(id1);
    _blockedEdges.remove(id2);
    
    // Restore edge accessibility
    edge.isAccessible = true;
    
    notifyListeners();
  }
  
  /// Set road status by segment ID (for admin dashboard)
  void setRoadStatus(String roadId, RoadStatus status, {RoadEdge? edge}) {
    _roadStatuses[roadId] = status;
    
    if (status == RoadStatus.open) {
      // Unblock if it was previously blocked
      if (edge != null) {
        unblockEdge(edge);
      }
    } else {
      // Block the edge for other statuses (blocked, flooded, damaged)
      if (edge != null) {
        blockEdge(edge);
      }
    }
    
    notifyListeners();
  }
  
  /// Clear all blocked roads (emergency reset)
  void clearAllBlocks() {
    // Restore accessibility to all edges
    for (final edge in _blockedEdges.values) {
      edge.isAccessible = true;
    }
    
    _blockedEdgeIds.clear();
    _blockedEdges.clear();
    _roadStatuses.clear();
    
    notifyListeners();
  }
  
  /// Get count of blocked roads
  int get blockedCount => _blockedEdgeIds.length ~/ 2; // Divide by 2 since we store bidirectional
}

enum RoadStatus { open, blocked, flooded, damaged }
