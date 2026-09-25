import 'package:latlong2/latlong.dart';

import '../../data/models/evacuation_center.dart';
import '../../data/models/road_node.dart';
import '../../data/sources/geojson_service.dart';
import 'pathfinding_service.dart';

/// Where a route should end: a specific evacuation center or any point the
/// resident picked on the map.
class RouteTarget {
  const RouteTarget({required this.position, required this.name, this.center});

  /// Real-world position of the place (not the road node next to it).
  final LatLng position;
  final String name;

  /// Set when the target is an evacuation center.
  final EvacuationCenter? center;
}

/// A computed route over the road network.
class PlannedRoute {
  const PlannedRoute({
    required this.target,
    required this.nodes,
    required this.meters,
  });

  final RouteTarget target;

  /// Road nodes from the start to the road node nearest the target. Empty when
  /// no accessible road connects them.
  final List<RoadNode> nodes;

  /// Length along the roads, in meters.
  final double meters;

  /// False when no accessible road connects the start to the target. A single
  /// node means the start is already at the target.
  bool get isReachable => nodes.isNotEmpty;

  List<LatLng> get points =>
      [for (final n in nodes) LatLng(n.latitude, n.longitude)];

  /// Changes whenever the sequence of roads changes. Used to tell a resident
  /// that their route was updated, not just recomputed to the same result.
  int get signature => Object.hashAll(nodes.map((n) => n.id));
}

/// Plans walking routes over the bundled road network with A*. It reads the
/// live graph, so roads the MDRRMO closed are avoided automatically.
class RoutePlanner {
  RoutePlanner(this.geo);

  final GeoJsonService geo;

  static const Distance _distance = Distance();

  /// Road node nearest [point], or null if the network is empty.
  RoadNode? snap(LatLng point) => geo.findNearestNode(point);

  /// How far [point] is from the nearest mapped road, in meters.
  double? distanceToRoad(LatLng point) {
    final node = snap(point);
    if (node == null) return null;
    return _distance.as(
        LengthUnit.Meter, point, LatLng(node.latitude, node.longitude));
  }

  /// Route from [from] to [target]. Returns null only when the road network is
  /// not loaded; otherwise a [PlannedRoute] whose [PlannedRoute.isReachable]
  /// says whether a route exists.
  PlannedRoute? plan(LatLng from, RouteTarget target) {
    final start = snap(from);
    final end = snap(target.position);
    if (start == null || end == null) return null;
    return _planNodes(start, end, target);
  }

  /// The reachable target with the shortest route by road distance (not
  /// straight-line), or null when none can be reached.
  PlannedRoute? planNearest(LatLng from, Iterable<RouteTarget> targets) {
    final start = snap(from);
    if (start == null) return null;

    PlannedRoute? best;
    for (final target in targets) {
      final end = snap(target.position);
      if (end == null) continue;
      final route = _planNodes(start, end, target);
      if (!route.isReachable) continue;
      if (best == null || route.meters < best.meters) best = route;
    }
    return best;
  }

  PlannedRoute _planNodes(RoadNode start, RoadNode end, RouteTarget target) {
    final nodes = PathfindingService(geo.adjacencyList).findPath(start, end);
    var meters = 0.0;
    for (var i = 0; i < nodes.length - 1; i++) {
      meters += _distance.as(
        LengthUnit.Meter,
        LatLng(nodes[i].latitude, nodes[i].longitude),
        LatLng(nodes[i + 1].latitude, nodes[i + 1].longitude),
      );
    }
    return PlannedRoute(target: target, nodes: nodes, meters: meters);
  }
}
