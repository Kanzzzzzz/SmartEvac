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

  // Address mapping for evacuation centers
  static final Map<String, String> _addressMap = {
    'West Visayas State University - Janiuay Campus': 'Locsin Street, Janiuay, Iloilo 5034, Philippines',
    'Saint Julian Academy': 'San Julian St., Janiuay, Iloilo 5034, Philippines',
    'Janiuay Plaza Dome': 'Janiuay Plaza, Poblacion, Janiuay, Iloilo, Philippines',
    'Quipot National High School': 'Quipot, Janiuay, Iloilo, Philippines',
    'Janiuay Pilot Elementary School': 'S.M. Villa (Barangay GM Villa), Janiuay, Iloilo, Philippines',
    'Janiuay National Comprehensive High School': 'Damu-ong, Janiuay, Iloilo',
    'Jibolo Elementary School': 'Jibolo, Janiuay, Iloilo',
    'Matag-ub Covered Gym': 'Matag-ub, Janiuay, Iloilo',
    'Madong Central Elementary School': 'Madong, Janiuay, Iloilo',
    'Madong Covered Gym': 'Madong, Janiuay, Iloilo',
    'Damires Covered Gym': 'Damires, Janiuay, Iloilo',
    'Martin Tirador Memorial Elementary School': 'Damires, Janiuay, Iloilo',
    'Hernane Barranco Sports Complex': 'Poblacion, Janiuay, Iloilo, Philippines',
    'Janiuay Plaza': 'Poblacion, Janiuay, Iloilo, Philippines',
  };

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
          
          // Get address from mapping, default to 'Janiuay, Iloilo'
          final address = _addressMap[name] ?? 'Janiuay, Iloilo';

          _landmarks.add(Landmark(
            name: name,
            type: type,
            position: LatLng(lat, lng),
            address: address,
          ));
        }
      }
      debugPrint("✅ LANDMARKS LOADED: ${_landmarks.length} landmarks.");
      notifyListeners();  // Notify UI to rebuild with landmarks
    } catch (e) {
      debugPrint("❌ ERROR loading landmarks: $e");
    }
  }
}

