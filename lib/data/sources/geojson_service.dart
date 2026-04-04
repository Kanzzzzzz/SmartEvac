import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import '../models/road_node.dart';
import '../models/road_edge.dart';

Map<String, List<RoadEdge>> adjacencyList = {};

class GeoJsonService {
  List<RoadNode> nodes = [];
  List<RoadEdge> edges = [];
  // This is the "Map Brain" - it must be filled to work
  Map<String, List<RoadEdge>> adjacencyList = {};

  Future<void> loadJaniuayData() async {
    try {
      final String jsonString = await rootBundle.loadString('assets/data/janiuay_road_network.geojson');
      final data = json.decode(jsonString);

      nodes.clear();
      edges.clear();
      adjacencyList.clear(); // Clear the brain before refilling

      final Distance distanceCalculator = const Distance();

      for (var feature in data['features']) {
        if (feature['geometry']['type'] == 'LineString') {
          List coords = feature['geometry']['coordinates'];
          RoadNode? previousNode;

          for (var point in coords) {
            RoadNode currentNode = RoadNode(
              id: "${point[1]}_${point[0]}",
              latitude: point[1],
              longitude: point[0],
            );
            nodes.add(currentNode);

            if (previousNode != null) {
              double meters = distanceCalculator.as(
                LengthUnit.Meter,
                LatLng(previousNode.latitude, previousNode.longitude),
                LatLng(currentNode.latitude, currentNode.longitude),
              );

              RoadEdge newEdge = RoadEdge(
                start: previousNode,
                end: currentNode,
                weight: meters,
              );

              edges.add(newEdge);

              // --- MANDATORY: Connect the nodes in the Adjacency List ---
              // Connect A to B
              adjacencyList.putIfAbsent(previousNode.id, () => []).add(newEdge);
              
              // Connect B to A (Reverse)
              adjacencyList.putIfAbsent(currentNode.id, () => []).add(
                RoadEdge(start: currentNode, end: previousNode, weight: meters)
              );
            }
            previousNode = currentNode;
          }
        }
      }
      print("✅ SUCCESS: ${nodes.length} nodes, ${edges.length} edges.");
      print("📍 Connections built: ${adjacencyList.length} intersections connected.");
    } catch (e) {
      print("❌ ERROR: $e");
    }
  }
}