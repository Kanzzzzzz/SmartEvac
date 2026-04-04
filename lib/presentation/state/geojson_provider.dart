import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'package:latlong2/latlong.dart';

import '../../data/sources/geojson_service.dart';
import '../../data/models/landmark.dart';

class GeoJsonProvider extends ChangeNotifier {
  GeoJsonProvider() {
    // Kick off loading once.
    _loadOnce();
  }

  final GeoJsonService _geoService = GeoJsonService();
  List<Landmark> _landmarks = [];

  List<Landmark> get landmarks => _landmarks;

  bool _isLoading = true;
  Object? _error;
  bool _started = false;

  bool get isLoading => _isLoading;
  Object? get error => _error;

  GeoJsonService get geoService => _geoService;

  Future<void> _loadOnce() async {
    if (_started) return;
    _started = true;

    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      await _geoService.loadJaniuayData();
      await loadLandmarks();
    } catch (e) {
      _error = e;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadLandmarks() async {
    try {
      final String jsonString = await rootBundle.loadString('assets/data/landmarks.geojson');
      final data = json.decode(jsonString);

      _landmarks = [];

      for (var feature in data['features']) {
        if (feature['geometry']['type'] == 'Point') {
          List coords = feature['geometry']['coordinates'];
          // GeoJSON: [long, lat] -> LatLng(lat, long)
          final lat = coords[1].toDouble();
          final lng = coords[0].toDouble();

          // Get name from properties
          final props = feature['properties'] ?? {};
          final name = props['name'] ?? 'Unknown';
          final type = props['type'] ?? 'other';

          _landmarks.add(Landmark(
            name: name,
            type: type,
            position: LatLng(lat, lng),
          ));
        }
      }
      print("✅ LANDMARKS LOADED: ${_landmarks.length} landmarks.");
      notifyListeners();  // Notify UI to rebuild with landmarks
    } catch (e) {
      print("❌ ERROR loading landmarks: $e");
    }
  }
}

