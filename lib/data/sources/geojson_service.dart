import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import '../models/road_node.dart';
import '../models/road_edge.dart';
import '../models/road_way.dart';

class GeoJsonService {
  static const String roadNetworkAsset =
      'assets/data/updated_janiuay_road_network.geojson';

  static const Distance _distance = Distance();

  List<RoadNode> nodes = [];
  List<RoadEdge> edges = [];

  Map<String, RoadEdge>? _edgeIndex;

  /// One forward edge per physical segment, by [roadPairKey]. Built the first
  /// time it is needed and kept until the graph is parsed again. (The bundled
  /// network has no two segments between the same pair of nodes.)
  Map<String, RoadEdge> get edgeIndex => _edgeIndex ??= {
        for (final e in edges) roadPairKey(e.start.id, e.end.id): e,
      };
  // This is the "Map Brain" - it must be filled to work
  Map<String, List<RoadEdge>> adjacencyList = {};

  /// Named ways the MDRRMO can open or close from the admin dashboard,
  /// ordered by name and then by their order in the GeoJSON file.
  List<RoadWay> namedWays = [];

  Future<void> loadJaniuayData() async {
    try {
      final String jsonString = await rootBundle.loadString(roadNetworkAsset);
      parseGeoJson(json.decode(jsonString));
      debugPrint('✅ SUCCESS: ${nodes.length} nodes, ${edges.length} edges, '
          '${namedWays.length} named ways.');
      debugPrint('📍 Connections built: ${adjacencyList.length} intersections connected.');
    } catch (e) {
      debugPrint('❌ ERROR: $e');
    }
  }

  /// Builds the routing graph from a decoded GeoJSON FeatureCollection.
  ///
  /// Every LineString vertex becomes a [RoadNode] whose id is `"<lat>_<lng>"`,
  /// so roads join wherever they share an identical coordinate. Each pair of
  /// consecutive vertices becomes two directed edges that point at each other
  /// through [RoadEdge.reverse].
  void parseGeoJson(Map<String, dynamic> data) {
    nodes.clear();
    edges.clear();
    _edgeIndex = null;
    adjacencyList.clear(); // Clear the brain before refilling
    namedWays = [];

    final List<RoadWay> ways = [];

    for (final feature in data['features']) {
      if (feature['geometry']['type'] != 'LineString') continue;

      final List coords = feature['geometry']['coordinates'];
      final Map props = feature['properties'] ?? const {};
      final List<RoadEdge> wayEdges = [];
      double wayMeters = 0;
      RoadNode? previousNode;

      for (final point in coords) {
        final RoadNode currentNode = RoadNode(
          id: '${point[1]}_${point[0]}',
          latitude: (point[1] as num).toDouble(),
          longitude: (point[0] as num).toDouble(),
        );
        nodes.add(currentNode);

        if (previousNode != null) {
          final double meters = _distance.as(
            LengthUnit.Meter,
            LatLng(previousNode.latitude, previousNode.longitude),
            LatLng(currentNode.latitude, currentNode.longitude),
          );

          final RoadEdge forward =
              RoadEdge(start: previousNode, end: currentNode, weight: meters);
          final RoadEdge backward =
              RoadEdge(start: currentNode, end: previousNode, weight: meters);
          forward.reverse = backward;
          backward.reverse = forward;

          edges.add(forward);
          wayEdges.add(forward);
          wayMeters += meters;

          // Connect A to B and B to A in the adjacency list
          adjacencyList.putIfAbsent(previousNode.id, () => []).add(forward);
          adjacencyList.putIfAbsent(currentNode.id, () => []).add(backward);
        }
        previousNode = currentNode;
      }

      final String name = (props['name'] ?? '').toString().trim();
      if (name.isNotEmpty && wayEdges.isNotEmpty) {
        final mid = coords[coords.length ~/ 2];
        ways.add(RoadWay(
          id: (props['@id'] ?? 'way_${ways.length}').toString(),
          name: name,
          highway: (props['highway'] ?? '').toString(),
          edges: wayEdges,
          lengthMeters: wayMeters,
          midpoint: LatLng((mid[1] as num).toDouble(), (mid[0] as num).toDouble()),
        ));
      }
    }

    // Stable sort: same-name ways keep their file order.
    final indexed = ways.asMap().entries.toList()
      ..sort((a, b) {
        final byName = a.value.name.compareTo(b.value.name);
        return byName != 0 ? byName : a.key.compareTo(b.key);
      });
    namedWays = indexed.map((e) => e.value).toList();
  }

  /// Find the nearest road node to a given point
  RoadNode? findNearestNode(LatLng point) {
    if (nodes.isEmpty) return null;

    RoadNode? nearest;
    double bestDistance = double.infinity;

    for (final node in nodes) {
      final d = _distance.as(
        LengthUnit.Meter,
        point,
        LatLng(node.latitude, node.longitude),
      );
      if (d < bestDistance) {
        bestDistance = d;
        nearest = node;
      }
    }
    return nearest;
  }
}
