import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../data/models/road_edge.dart';
import '../../data/models/road_node.dart';
import '../../data/models/landmark.dart';
import '../../data/models/evacuation_center.dart';
import '../../data/database/database_helper.dart';
import '../../domain/services/pathfinding_service.dart';
import '../state/geojson_provider.dart';
import '../state/database_provider.dart';
import '../state/road_status_provider.dart';

// ════════════════════════════════════════════════════════════
//  SMARTEVAC — map_screen.dart  [UI REVAMP]
//  All logic identical — only UI/UX elevated:
//   • Custom-painted GPS marker (glow + heading cone)
//   • Category-specific landmark pin painters
//   • Glassmorphism top bar with frosted backdrop
//   • Compact elegant HUD card with animated accent line
//   • Pill-shaped contextual FABs with shadow depth
//   • Rich landmark bottom sheet with blurred header
// ════════════════════════════════════════════════════════════

// ─────────────────────────────────────────
//  DESIGN TOKENS
// ─────────────────────────────────────────
class EvacColors {
  static const deepNavy    = Color(0xFF080D1A);
  static const navyMid     = Color(0xFF0D1525);
  static const navySurface = Color(0xFF121E36);
  static const navyCard    = Color(0xFF162240);
  static const navyBorder  = Color(0xFF1E2E4A);
  static const cyan        = Color(0xFF00D4FF);
  static const cyanDim     = Color(0xFF0099BB);
  static const cyanFaint   = Color(0x1500D4FF);
  static const amber       = Color(0xFFFFB020);
  static const amberFaint  = Color(0x15FFB020);
  static const emerald     = Color(0xFF10B981);
  static const emeraldFaint= Color(0x1510B981);
  static const danger      = Color(0xFFFF4444);
  static const dangerFaint = Color(0x15FF4444);
  static const whiteHigh   = Color(0xF2FFFFFF);
  static const whiteMid    = Color(0x99FFFFFF);
  static const whiteLow    = Color(0x44FFFFFF);
  static const whiteFaint  = Color(0x18FFFFFF);
  static const borderFaint = Color(0x18FFFFFF);
  static const borderLow   = Color(0x28FFFFFF);
}

// ─────────────────────────────────────────
//  NAVIGATION STATE
// ─────────────────────────────────────────
enum NavState { idle, routing, active, arrived }

// ─────────────────────────────────────────
//  MAP STYLE
// ─────────────────────────────────────────
enum MapStyle { standard, satellite }

// ─────────────────────────────────────────
//  LANDMARK CATEGORY
// ─────────────────────────────────────────
enum LandmarkCategory { school, gym, evacuation, plaza, other }

LandmarkCategory _categorize(String type) {
  switch (type.toLowerCase()) {
    case 'school':           return LandmarkCategory.school;
    case 'gym': case 'court':return LandmarkCategory.gym;
    case 'plaza':            return LandmarkCategory.plaza;
    case 'evacuation': case 'center': return LandmarkCategory.evacuation;
    default:                 return LandmarkCategory.other;
  }
}

Color _categoryColor(LandmarkCategory cat) {
  switch (cat) {
    case LandmarkCategory.school:     return const Color(0xFF3B82F6);
    case LandmarkCategory.gym:        return const Color(0xFFF97316);
    case LandmarkCategory.evacuation: return EvacColors.emerald;
    case LandmarkCategory.plaza:      return const Color(0xFF8B5CF6);
    case LandmarkCategory.other:      return const Color(0xFF94A3B8);
  }
}

IconData _categoryIcon(LandmarkCategory cat) {
  switch (cat) {
    case LandmarkCategory.school:     return Icons.school_rounded;
    case LandmarkCategory.gym:        return Icons.sports_rounded;
    case LandmarkCategory.evacuation: return Icons.shield_rounded;
    case LandmarkCategory.plaza:      return Icons.account_balance_rounded;
    case LandmarkCategory.other:      return Icons.place_rounded;
  }
}

String _categoryLabel(LandmarkCategory cat) {
  switch (cat) {
    case LandmarkCategory.school:     return 'SCHOOL';
    case LandmarkCategory.gym:        return 'SPORTS';
    case LandmarkCategory.evacuation: return 'EVAC CENTER';
    case LandmarkCategory.plaza:      return 'PLAZA';
    case LandmarkCategory.other:      return 'LANDMARK';
  }
}

// ═══════════════════════════════════════════════════════════
//  MAP SCREEN
// ═══════════════════════════════════════════════════════════
class MapScreen extends StatefulWidget {
  final bool centerOnLocation;
  final bool autoRouteToNearest;
  const MapScreen({super.key, this.centerOnLocation = false, this.autoRouteToNearest = false});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen>
    with TickerProviderStateMixin {

  // ── Map Controller ────────────────────
  final MapController _mapController = MapController();

  // ── GPS / Location ────────────────────
  StreamSubscription<Position>? _positionStream;
  bool _isGettingLocation = false;
  String? _locationError;

  // ── Data-derived state ────────────────
  RoadNode? _destinationNode;
  RoadNode? _startNode;
  LatLng? _startLatLng;
  LatLng? _destinationLatLng;

  // ── Route state ───────────────────────
  List<LatLng> _fullRoutePoints = [];
  List<double> _segmentMeters = [];
  double _totalMeters = 0.0;
  List<LatLng> _animatedRoutePoints = [];

  // ── UI State ──────────────────────────
  NavState _navState = NavState.idle;
  double _distanceKm = 0.0;
  int _etaMinutes = 0;
  double _zoom = 14.0;
  MapStyle _mapStyle = MapStyle.satellite;
  double _heading = 0.0;

  // ── Animation ─────────────────────────
  late final AnimationController _entryCtrl;
  late final AnimationController _routeGrowCtrl;
  late final AnimationController _pulseCtrl;
  late final AnimationController _zoomAnimCtrl;
  late final AnimationController _hudAccentCtrl; // NEW: HUD accent shimmer

  late final Animation<double> _topBarFade;
  late final Animation<Offset> _topBarSlide;
  late final Animation<double> _hudFade;
  late final Animation<Offset> _hudSlide;       // NEW
  late final Animation<double> _fabFade;         // NEW

  bool _didInit = false;

  // ── Block simulation ──────────────────
  bool _simulateBlockOn = false;
  RoadEdge? _blockedEdge;

  @override
  void initState() {
    super.initState();

    _pulseCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 2200))
      ..repeat(reverse: true);

    _hudAccentCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 3000))
      ..repeat(reverse: true);

    _entryCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1100));

    _routeGrowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..addListener(() {
        if (!mounted) return;
        _animatedRoutePoints = _computeAnimatedPoints(_routeGrowCtrl.value);
        setState(() {});
      });

    _zoomAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );

    // Staggered entry animations
    _topBarFade = CurvedAnimation(parent: _entryCtrl,
        curve: const Interval(0.0, 0.45, curve: Curves.easeOut));
    _topBarSlide = Tween<Offset>(
        begin: const Offset(0, -0.5), end: Offset.zero).animate(
        CurvedAnimation(parent: _entryCtrl,
            curve: const Interval(0.0, 0.50, curve: Curves.easeOutCubic)));

    _hudFade = CurvedAnimation(parent: _entryCtrl,
        curve: const Interval(0.25, 0.65, curve: Curves.easeOut));
    _hudSlide = Tween<Offset>(
        begin: const Offset(0, -0.3), end: Offset.zero).animate(
        CurvedAnimation(parent: _entryCtrl,
            curve: const Interval(0.25, 0.65, curve: Curves.easeOutCubic)));

    _fabFade = CurvedAnimation(parent: _entryCtrl,
        curve: const Interval(0.50, 0.90, curve: Curves.easeOut));

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _entryCtrl.forward();
      _mapController.mapEventStream.listen((event) {
        if (event is MapEventMove || event is MapEventMoveEnd) {
          final newZoom = _mapController.camera.zoom;
          if ((newZoom - _zoom).abs() > 0.1) {
            setState(() => _zoom = newZoom);
          }
        }
      });
      _getCurrentLocation().then((_) async {
        if (widget.centerOnLocation && _startLatLng != null && mounted) {
          _mapController.move(_startLatLng!, _zoom);
          // Auto-route to nearest evacuation center if requested
          if (widget.autoRouteToNearest) {
            debugPrint('Auto-route: Starting... (startNode: ${_startNode?.id})');
            await _findAndRouteToNearestCenter();
          }
        }
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInit) return;
    final geoProvider = context.read<GeoJsonProvider>();
    if (geoProvider.isLoading) return;
    final nodes = geoProvider.geoService.nodes;
    if (nodes.isEmpty) return;
    _didInit = true;
  }

  @override
  void dispose() {
    _zoomAnimCtrl.dispose();
    _routeGrowCtrl.dispose();
    _pulseCtrl.dispose();
    _hudAccentCtrl.dispose();
    _positionStream?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  // ════════════════════════════════════════
  //  GPS LOCATION  [LOGIC UNCHANGED]
  // ════════════════════════════════════════
  Future<void> _getCurrentLocation() async {
    setState(() { _isGettingLocation = true; _locationError = null; });
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() { _locationError = 'Location services disabled'; _isGettingLocation = false; });
        _fallbackToDefaultLocation();
        return;
      }
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          _fallbackToDefaultLocation();
          return;
        }
      }
      if (permission == LocationPermission.deniedForever) {
        setState(() { _locationError = 'Location permission permanently denied'; _isGettingLocation = false; });
        _fallbackToDefaultLocation();
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        forceAndroidLocationManager: true,
      ).timeout(const Duration(seconds: 15), onTimeout: () {
        throw TimeoutException('GPS fix timeout - no satellite signal');
      });
      setState(() { _startLatLng = LatLng(position.latitude, position.longitude); _isGettingLocation = false; });
      _updateStartNodeFromGPS();
      _startPositionStream();
      // Zoom to street level with premium smooth animation when locating user
      _animateToLocation(_startLatLng!, 17.0);
    } catch (e) {
      setState(() { _locationError = 'Error getting location: $e'; _isGettingLocation = false; });
      _fallbackToDefaultLocation();
    }
  }

  void _fallbackToDefaultLocation() {
    final fallback = const LatLng(10.9850, 122.5100);
    setState(() { _startLatLng = fallback; });
    final geoProvider = context.read<GeoJsonProvider>();
    final nodes = geoProvider.geoService.nodes;
    if (nodes.isNotEmpty) setState(() { _startNode = nodes.first; });
    // Use smooth animation for fallback too
    _animateToLocation(fallback, 16.0, duration: const Duration(milliseconds: 800));
  }

  void _updateStartNodeFromGPS() {
    if (_startLatLng == null) return;
    final geoProvider = context.read<GeoJsonProvider>();
    final nodes = geoProvider.geoService.nodes;
    if (nodes.isEmpty) return;
    final distance = const Distance();
    RoadNode? nearest;
    double bestDistance = double.infinity;
    for (final node in nodes) {
      final d = distance.as(LengthUnit.Meter, _startLatLng!, LatLng(node.latitude, node.longitude));
      if (d < bestDistance) { bestDistance = d; nearest = node; }
    }
    if (nearest != null) setState(() { _startNode = nearest; });
  }

  void _startPositionStream() {
    _positionStream = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(accuracy: LocationAccuracy.high, distanceFilter: 5, forceLocationManager: true),
    ).listen((Position position) {
      if (!mounted) return;
      setState(() {
        _startLatLng = LatLng(position.latitude, position.longitude);
        if (position.heading != 0 || position.speed > 0.5) _heading = position.heading;
      });
      _updateStartNodeFromGPS();
      if (_destinationNode != null) _recomputeRoute();
    });
  }

  /// Smooth animated zoom and pan like Google Maps
  void _animateToLocation(LatLng target, double targetZoom, {Duration duration = const Duration(milliseconds: 1200)}) {
    final startZoom = _mapController.camera.zoom;
    final startCenter = _mapController.camera.center;
    
    // Reset and configure animation controller
    _zoomAnimCtrl.duration = duration;
    
    // Create tweens for smooth interpolation
    final zoomTween = Tween<double>(begin: startZoom, end: targetZoom);
    final latTween = Tween<double>(begin: startCenter.latitude, end: target.latitude);
    final lngTween = Tween<double>(begin: startCenter.longitude, end: target.longitude);
    
    // Remove any previous listeners
    _zoomAnimCtrl.removeListener(() {});
    
    // Add animation listener
    _zoomAnimCtrl.addListener(() {
      if (!mounted) return;
      final t = Curves.easeOutCubic.transform(_zoomAnimCtrl.value);
      final newZoom = zoomTween.transform(t);
      final newLat = latTween.transform(t);
      final newLng = lngTween.transform(t);
      _mapController.move(LatLng(newLat, newLng), newZoom);
    });
    
    // Update state zoom value when animation completes
    _zoomAnimCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        setState(() => _zoom = targetZoom);
      }
    });
    
    _zoomAnimCtrl.forward(from: 0.0);
  }

  /// Animate to show both start and destination on screen with padding
  void _animateToFitBounds(LatLng start, LatLng destination, {Duration duration = const Duration(milliseconds: 1200)}) {
    // Calculate bounding box
    final minLat = math.min(start.latitude, destination.latitude);
    final maxLat = math.max(start.latitude, destination.latitude);
    final minLng = math.min(start.longitude, destination.longitude);
    final maxLng = math.max(start.longitude, destination.longitude);
    
    // Add padding (50% of the span) to show more context around route
    final latPadding = (maxLat - minLat) * 0.5;
    final lngPadding = (maxLng - minLng) * 0.5;
    
    final paddedMinLat = minLat - latPadding;
    final paddedMaxLat = maxLat + latPadding;
    final paddedMinLng = minLng - lngPadding;
    final paddedMaxLng = maxLng + lngPadding;
    
    // Calculate center
    final centerLat = (paddedMinLat + paddedMaxLat) / 2;
    final centerLng = (paddedMinLng + paddedMaxLng) / 2;
    final center = LatLng(centerLat, centerLng);
    
    // Calculate required zoom based on the span
    // Map zoom formula: zoom = log2(360 / span) + 1 (approximate)
    final latSpan = paddedMaxLat - paddedMinLat;
    final lngSpan = paddedMaxLng - paddedMinLng;
    
    // Get screen size (approximate with MediaQuery)
    final size = MediaQuery.of(context).size;
    final screenRatio = size.width / size.height;
    
    // Calculate zoom for both dimensions and take the smaller one
    double zoomFromLat = math.log(180 / latSpan) / math.ln2;
    double zoomFromLng = math.log(360 / lngSpan / screenRatio) / math.ln2;
    
    var targetZoom = math.min(zoomFromLat, zoomFromLng);
    
    // Clamp to reasonable bounds
    final maxZoom = _mapStyle == MapStyle.satellite ? 18.0 : 19.0;
    targetZoom = targetZoom.clamp(12.0, maxZoom);
    
    // Animate to the calculated view
    _animateToLocation(center, targetZoom, duration: duration);
  }

  /// Quick zoom animation for +/- buttons
  void _animateZoom(double targetZoom) {
    final startZoom = _mapController.camera.zoom;
    final center = _mapController.camera.center;
    
    _zoomAnimCtrl.duration = const Duration(milliseconds: 300);
    
    final zoomTween = Tween<double>(begin: startZoom, end: targetZoom);
    
    _zoomAnimCtrl.addListener(() {
      if (!mounted) return;
      final t = Curves.easeOutCubic.transform(_zoomAnimCtrl.value);
      final newZoom = zoomTween.transform(t);
      _mapController.move(center, newZoom);
    });
    
    _zoomAnimCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        setState(() => _zoom = targetZoom);
      }
    });
    
    _zoomAnimCtrl.forward(from: 0.0);
  }

  void _toggleMapStyle() {
    HapticFeedback.selectionClick();
    setState(() {
      _mapStyle = _mapStyle == MapStyle.satellite ? MapStyle.standard : MapStyle.satellite;
      if (_mapStyle == MapStyle.satellite && _zoom > 18.0) {
        _zoom = 18.0;
        _mapController.move(_mapController.camera.center, _zoom);
      }
    });
  }

  void _centerOnUser() {
    if (_startLatLng != null) { _mapController.move(_startLatLng!, _zoom); HapticFeedback.lightImpact(); }
  }

  // ════════════════════════════════════════
  //  ROUTE COMPUTATION  [LOGIC UNCHANGED]
  // ════════════════════════════════════════
  /// Find nearest evacuation center and route to it
  Future<void> _findAndRouteToNearestCenter() async {
    debugPrint('Auto-route: Checking start location...');
    if (_startLatLng == null) {
      debugPrint('Auto-route: FAILED - startLatLng is null');
      return;
    }
    if (_startNode == null) {
      debugPrint('Auto-route: FAILED - startNode is null, trying to update from GPS...');
      _updateStartNodeFromGPS();
      if (_startNode == null) {
        debugPrint('Auto-route: FAILED - still no startNode after update');
        return;
      }
    }
    debugPrint('Auto-route: startNode=${_startNode!.id}, startLatLng=$_startLatLng');

    final dbProvider = context.read<DatabaseProvider>();
    final geoProvider = context.read<GeoJsonProvider>();
    
    // Ensure evacuation centers are loaded
    if (dbProvider.evacuationCenters.isEmpty) {
      debugPrint('Auto-route: Loading evacuation centers...');
      await dbProvider.loadEvacuationCenters();
    }
    
    final centers = dbProvider.evacuationCenters;
    final roadNodes = geoProvider.geoService.nodes;

    debugPrint('Auto-route: ${centers.length} centers, ${roadNodes.length} road nodes');

    if (centers.isEmpty || roadNodes.isEmpty) {
      debugPrint('Auto-route: FAILED - No centers or road nodes available');
      return;
    }

    // Find open centers only
    final openCenters = centers.where((c) => c.currentStatus == 'Open').toList();
    debugPrint('Auto-route: ${openCenters.length} open centers');
    
    if (openCenters.isEmpty) {
      debugPrint('Auto-route: FAILED - No open evacuation centers');
      return;
    }

    // Need to get center coordinates from database to find nearest road node
    final db = await DatabaseHelper().database;
    final distance = const Distance();
    RoadNode? bestDestinationNode;
    double shortestPathDistance = double.infinity;
    String? nearestCenterName;

    // Create pathfinding service once
    final pathfinder = PathfindingService(geoProvider.geoService.adjacencyList);

    for (final center in openCenters) {
      // Get the center's coordinates from the database node table
      final nodeResult = await db.query(
        DatabaseHelper.tableNodes,
        where: 'node_id = ?',
        whereArgs: [center.nodeId],
      );
      
      if (nodeResult.isEmpty) {
        debugPrint('Auto-route: Center ${center.centerName} - no node found in DB');
        continue;
      }
      
      final centerLat = nodeResult.first['latitude'] as double;
      final centerLng = nodeResult.first['longitude'] as double;
      final centerLatLng = LatLng(centerLat, centerLng);
      
      // Find nearest road node to this center
      RoadNode? closestRoadNode;
      double closestDistance = double.infinity;
      
      for (final roadNode in roadNodes) {
        final d = distance.as(
          LengthUnit.Meter,
          centerLatLng,
          LatLng(roadNode.latitude, roadNode.longitude),
        );
        if (d < closestDistance) {
          closestDistance = d;
          closestRoadNode = roadNode;
        }
      }
      
      if (closestRoadNode == null) continue;
      
      // Calculate ACTUAL path distance using A* (not straight-line)
      final pathNodes = pathfinder.findPath(_startNode!, closestRoadNode);
      if (pathNodes.isEmpty) {
        debugPrint('Auto-route: Center ${center.centerName} - no path found');
        continue;
      }
      
      // Sum up actual path distance
      double pathDistance = 0.0;
      for (int i = 0; i < pathNodes.length - 1; i++) {
        pathDistance += distance.as(
          LengthUnit.Meter,
          LatLng(pathNodes[i].latitude, pathNodes[i].longitude),
          LatLng(pathNodes[i + 1].latitude, pathNodes[i + 1].longitude),
        );
      }
      
      debugPrint('Auto-route: Center ${center.centerName} path = ${pathDistance.toStringAsFixed(0)}m (${pathNodes.length} nodes)');
      
      if (pathDistance < shortestPathDistance) {
        shortestPathDistance = pathDistance;
        bestDestinationNode = closestRoadNode;
        nearestCenterName = center.centerName;
      }
    }

    if (bestDestinationNode != null) {
      debugPrint('Auto-route: SUCCESS - Routing to $nearestCenterName via road node ${bestDestinationNode.id} (${shortestPathDistance.toStringAsFixed(0)}m)');
      _setDestination(bestDestinationNode);
      // Auto-fit zoom to show both user and destination
      if (_startLatLng != null) {
        final destLatLng = LatLng(bestDestinationNode.latitude, bestDestinationNode.longitude);
        _animateToFitBounds(_startLatLng!, destLatLng);
      }
    } else {
      debugPrint('Auto-route: FAILED - Could not find path to any center');
    }
  }

  void _setDestination(RoadNode destination) {
    setState(() { _destinationNode = destination; _destinationLatLng = LatLng(destination.latitude, destination.longitude); });
    _recomputeRoute();
  }

  void _onLongPress(LatLng point, GeoJsonProvider geoProvider) {
    final nodes = geoProvider.geoService.nodes;
    if (nodes.isEmpty) return;
    final distance = const Distance();
    RoadNode nearest = nodes.first;
    double best = distance.as(LengthUnit.Meter, point, LatLng(nearest.latitude, nearest.longitude));
    for (final node in nodes) {
      final d = distance.as(LengthUnit.Meter, point, LatLng(node.latitude, node.longitude));
      if (d < best) { best = d; nearest = node; }
    }
    HapticFeedback.mediumImpact();
    _setDestination(nearest);
  }

  // ════════════════════════════════════════
  //  LANDMARK INTERACTION  [LOGIC UNCHANGED]
  // ════════════════════════════════════════
  void _onLandmarkTap(Landmark landmark) {
    HapticFeedback.lightImpact();
    final distance = const Distance();
    double distanceMeters = 0.0;
    if (_startLatLng != null) {
      distanceMeters = distance.as(LengthUnit.Meter, _startLatLng!, landmark.position);
    }
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => _LandmarkBottomSheet(
        landmark: landmark,
        distanceMeters: distanceMeters,
        onNavigate: () => _navigateToLandmark(landmark),
      ),
    );
  }

  void _navigateToLandmark(Landmark landmark) {
    final geoProvider = context.read<GeoJsonProvider>();
    final nodes = geoProvider.geoService.nodes;
    if (nodes.isEmpty) return;
    final distance = const Distance();
    RoadNode? nearest;
    double bestDistance = double.infinity;
    for (final node in nodes) {
      final d = distance.as(LengthUnit.Meter, landmark.position, LatLng(node.latitude, node.longitude));
      if (d < bestDistance) { bestDistance = d; nearest = node; }
    }
    if (nearest != null) {
      Navigator.of(context).pop();
      _setDestination(nearest);
      _mapController.move(landmark.position, _zoom);
    }
  }

  void _recomputeRoute() {
    final geoProvider = context.read<GeoJsonProvider>();
    if (geoProvider.isLoading) return;
    if (_startNode == null || _destinationNode == null) return;
    final geoService = geoProvider.geoService;
    if (_blockedEdge != null) { _blockedEdge!.isAccessible = true; _blockedEdge = null; }
    final pathfinder = PathfindingService(geoService.adjacencyList);
    final unblocked = pathfinder.findPath(_startNode!, _destinationNode!);
    _applyRouteNodesAndPrepare(unblocked);
    if (_simulateBlockOn && unblocked.length >= 2) {
      final edgeToBlock = _pickRandomEdgeAlongRoute(geoService, unblocked);
      if (edgeToBlock != null) {
        edgeToBlock.isAccessible = false;
        _blockedEdge = edgeToBlock;
        final rerouted = pathfinder.findPath(_startNode!, _destinationNode!);
        _applyRouteNodesAndPrepare(rerouted);
      }
    }
    _routeGrowCtrl.forward(from: 0.0);
    setState(() => _navState = NavState.active);
  }

  void _applyRouteNodesAndPrepare(List<RoadNode> nodes) {
    _fullRoutePoints = nodes.map((n) => LatLng(n.latitude, n.longitude))
        .where((p) => p.latitude.isFinite && p.longitude.isFinite).toList();
    _segmentMeters = [];
    _totalMeters = 0.0;
    final distance = const Distance();
    for (int i = 0; i < _fullRoutePoints.length - 1; i++) {
      final meters = distance.as(LengthUnit.Meter, _fullRoutePoints[i], _fullRoutePoints[i + 1]);
      _segmentMeters.add(meters);
      _totalMeters += meters;
    }
    setState(() { _distanceKm = _totalMeters / 1000.0; _etaMinutes = (_totalMeters / 83.0).ceil(); });
    _animatedRoutePoints = _computeAnimatedPoints(0.0);
  }

  List<LatLng> _computeAnimatedPoints(double t) {
    if (_fullRoutePoints.length < 2) return _fullRoutePoints.isEmpty ? <LatLng>[] : <LatLng>[_fullRoutePoints.first];
    if (_totalMeters <= 0.0) return _fullRoutePoints;
    final target = (_totalMeters * t).clamp(0.0, _totalMeters);
    final List<LatLng> out = [];
    out.add(_fullRoutePoints.first);
    double accumulated = 0.0;
    for (int i = 0; i < _segmentMeters.length; i++) {
      final segMeters = _segmentMeters[i];
      if (segMeters <= 0.0) { out.add(_fullRoutePoints[i + 1]); continue; }
      final nextAccum = accumulated + segMeters;
      if (nextAccum <= target + 1e-9) { out.add(_fullRoutePoints[i + 1]); accumulated = nextAccum; continue; }
      final remaining = target - accumulated;
      final frac = (remaining / segMeters).clamp(0.0, 1.0);
      out.add(_interpolate(_fullRoutePoints[i], _fullRoutePoints[i + 1], frac));
      break;
    }
    return out;
  }

  LatLng _interpolate(LatLng a, LatLng b, double t) =>
      LatLng(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t);

  RoadEdge? _pickRandomEdgeAlongRoute(dynamic geoService, List<RoadNode> routeNodes) {
    final candidates = <RoadEdge>[];
    for (int i = 0; i < routeNodes.length - 1; i++) {
      final edges = geoService.adjacencyList[routeNodes[i].id] ?? const <RoadEdge>[];
      for (final edge in edges) { if (edge.end.id == routeNodes[i + 1].id) candidates.add(edge); }
    }
    if (candidates.isEmpty) return null;
    return candidates[math.Random().nextInt(candidates.length)];
  }

  // ════════════════════════════════════════
  //  BUILD
  // ════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final geoProvider = context.watch<GeoJsonProvider>();
    final geoService = geoProvider.geoService;
    final roadStatusProvider = context.watch<RoadStatusProvider>();
    final blockedEdges = roadStatusProvider.getAllBlockedEdges();

    if (geoProvider.isLoading || geoService.nodes.isEmpty) {
      return Scaffold(
        backgroundColor: EvacColors.deepNavy,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Custom animated loader
              _EvacLoader(),
              const SizedBox(height: 20),
              const Text('Loading Janiuay Road Network',
                  style: TextStyle(
                      color: EvacColors.whiteMid,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.4)),
              const SizedBox(height: 6),
              const Text('Offline mode · No internet required',
                  style: TextStyle(
                      color: EvacColors.whiteLow,
                      fontSize: 11,
                      letterSpacing: 0.3)),
            ],
          ),
        ),
      );
    }

    final startPoint = _startLatLng ?? const LatLng(10.9850, 122.5100);

    return Scaffold(
      backgroundColor: EvacColors.deepNavy,
      body: Stack(
        children: [

          // ── Layer 0: FlutterMap ────────────────
          Positioned.fill(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: startPoint,
                initialZoom: _zoom,
                minZoom: 10.0,
                maxZoom: _mapStyle == MapStyle.satellite ? 18.0 : 19.0,
                cameraConstraint: CameraConstraint.contain(
                  bounds: LatLngBounds(
                    const LatLng(10.90, 122.42),
                    const LatLng(11.07, 122.60),
                  ),
                ),
                onLongPress: (TapPosition tapPosition, LatLng point) {
                  final provider = context.read<GeoJsonProvider>();
                  _onLongPress(point, provider);
                },
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all,
                  enableMultiFingerGestureRace: true,
                  scrollWheelVelocity: 0.005,
                  pinchZoomThreshold: 0.5,
                  rotationThreshold: 20.0,
                ),
              ),
              children: [
                // Tile layer
                if (_mapStyle == MapStyle.satellite)
                  TileLayer(
                    urlTemplate:
                        'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
                    userAgentPackageName: 'com.smartevac.app',
                  )
                else
                  TileLayer(
                    urlTemplate:
                        'https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}{r}.png',
                    subdomains: const ['a', 'b', 'c', 'd'],
                    userAgentPackageName: 'com.smartevac.app',
                  ),

                // Road network
                PolylineLayer(
                  polylines: geoService.edges.map((edge) => Polyline(
                    points: [
                      LatLng(edge.start.latitude, edge.start.longitude),
                      LatLng(edge.end.latitude, edge.end.longitude),
                    ],
                    color: Colors.white.withOpacity(0.18),
                    strokeWidth: 1.8,
                  )).toList(),
                ),

                // Active route — glow layer
                if (_animatedRoutePoints.length >= 2)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _animatedRoutePoints,
                        color: EvacColors.cyan.withOpacity(0.22),
                        strokeWidth: 14.0,
                        strokeCap: StrokeCap.round,
                        strokeJoin: StrokeJoin.round,
                      ),
                    ],
                  ),

                // Active route — main line
                if (_animatedRoutePoints.length >= 2)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _animatedRoutePoints,
                        color: EvacColors.cyan,
                        strokeWidth: 4.5,
                        strokeCap: StrokeCap.round,
                        strokeJoin: StrokeJoin.round,
                      ),
                    ],
                  ),

                // Blocked segment (local simulation)
                if (_blockedEdge != null)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: [
                          LatLng(_blockedEdge!.start.latitude, _blockedEdge!.start.longitude),
                          LatLng(_blockedEdge!.end.latitude, _blockedEdge!.end.longitude),
                        ],
                        color: EvacColors.danger,
                        strokeWidth: 6.0,
                        strokeCap: StrokeCap.round,
                      ),
                    ],
                  ),

                // Admin-blocked roads from dashboard (RED LINES)
                if (blockedEdges.isNotEmpty)
                  PolylineLayer(
                    polylines: blockedEdges.map((edge) => Polyline(
                      points: [
                        LatLng(edge.start.latitude, edge.start.longitude),
                        LatLng(edge.end.latitude, edge.end.longitude),
                      ],
                      color: EvacColors.danger,
                      strokeWidth: 8.0,
                      strokeCap: StrokeCap.round,
                      strokeJoin: StrokeJoin.round,
                    )).toList(),
                  ),

                // Markers
                MarkerLayer(
                  markers: [

                    // ── Landmark markers ──────────────────
                    ...geoProvider.landmarks.map((landmark) {
                      final cat = _categorize(landmark.type);
                      return Marker(
                        point: landmark.position,
                        width: 80,
                        height: 72,
                        child: GestureDetector(
                          onTap: () => _onLandmarkTap(landmark),
                          child: _LandmarkPin(
                            category: cat,
                            label: landmark.name,
                            showLabel: _zoom > 15.5,
                          ),
                        ),
                      );
                    }).toList(),

                    // ── Destination pin ───────────────────
                    if (_destinationLatLng != null)
                      Marker(
                        point: _destinationLatLng!,
                        width: 56,
                        height: 72,
                        child: const _DestinationPin(),
                      ),

                    // ── User location marker ──────────────
                    if (_startLatLng != null)
                      Marker(
                        point: _startLatLng!,
                        width: 72,
                        height: 72,
                        child: AnimatedBuilder(
                          animation: _pulseCtrl,
                          builder: (_, __) => _UserLocationMarker(
                            heading: _heading,
                            pulse: _pulseCtrl.value,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),

          // ── Layer 1: Top bar (frosted glass) ───
          Positioned(
            top: 0, left: 0, right: 0,
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  FadeTransition(
                    opacity: _topBarFade,
                    child: SlideTransition(
                      position: _topBarSlide,
                      child: _buildTopBar(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FadeTransition(
                    opacity: _hudFade,
                    child: SlideTransition(
                      position: _hudSlide,
                      child: _buildHUDCard(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_isGettingLocation)
                    FadeTransition(
                      opacity: _hudFade,
                      child: _buildGPSStatusBadge(),
                    ),
                ],
              ),
            ),
          ),

          // ── Layer 2: FABs (right rail) ─────────
          Positioned(
            right: 14,
            top: MediaQuery.of(context).padding.top + 188,
            child: FadeTransition(
              opacity: _fabFade,
              child: _buildFABRail(),
            ),
          ),

          // ── Layer 3: Zoom level chip (bottom-left) ─
          Positioned(
            left: 14,
            bottom: 24,
            child: FadeTransition(
              opacity: _fabFade,
              child: _ZoomChip(zoom: _zoom),
            ),
          ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════
  //  TOP BAR  [UI REVAMP]
  // ════════════════════════════════════════
  Widget _buildTopBar() {
    final hasError = _locationError != null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: EvacColors.navyCard.withOpacity(0.88),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: hasError
                    ? EvacColors.danger.withOpacity(0.40)
                    : EvacColors.borderLow,
                width: 1,
              ),
            ),
            child: Row(
              children: [
                // Back button
                _GlassIconBtn(
                  icon: Icons.arrow_back_ios_new_rounded,
                  size: 16,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 12),

                // SmartEvac wordmark + state
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const Text('Smart',
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w300,
                                color: EvacColors.whiteHigh,
                                letterSpacing: -0.3,
                                height: 1.0)),
                        const Text('Evac',
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: EvacColors.cyan,
                                letterSpacing: -0.3,
                                height: 1.0)),
                        const SizedBox(width: 10),
                        _NavStateBadge(state: _navState),
                      ]),
                      const SizedBox(height: 2),
                      Text(
                        _navState == NavState.active
                            ? 'Route active · ${_distanceKm.toStringAsFixed(1)} km'
                            : 'Janiuay, Iloilo · Offline',
                        style: const TextStyle(
                            fontSize: 10.5,
                            color: EvacColors.whiteLow,
                            letterSpacing: 0.2),
                      ),
                    ],
                  ),
                ),

                // GPS button
                _GlassIconBtn(
                  icon: hasError
                      ? Icons.gps_off_rounded
                      : Icons.gps_fixed_rounded,
                  size: 18,
                  accentColor: hasError ? EvacColors.danger : EvacColors.cyan,
                  onTap: _getCurrentLocation,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ════════════════════════════════════════
  //  HUD CARD  [UI REVAMP]
  // ════════════════════════════════════════
  Widget _buildHUDCard() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: AnimatedBuilder(
            animation: _hudAccentCtrl,
            builder: (_, __) => Container(
              decoration: BoxDecoration(
                color: EvacColors.navyCard.withOpacity(0.90),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _navState == NavState.active
                      ? EvacColors.cyan.withOpacity(
                          0.20 + _hudAccentCtrl.value * 0.15)
                      : EvacColors.borderFaint,
                  width: 1,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Cyan accent bar at top (only when active)
                  if (_navState == NavState.active)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 400),
                      height: 2,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [
                          Colors.transparent,
                          EvacColors.cyan.withOpacity(
                              0.5 + _hudAccentCtrl.value * 0.4),
                          Colors.transparent,
                        ]),
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(16)),
                      ),
                    ),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      children: [
                        // ── Stats row ──────────────────────
                        Row(children: [
                          // Distance
                          Expanded(
                            child: _HUDStat(
                              label: 'DISTANCE',
                              value: _navState == NavState.active
                                  ? _distanceKm.toStringAsFixed(1)
                                  : '--',
                              unit: 'km',
                              color: EvacColors.whiteHigh,
                            ),
                          ),

                          // Separator
                          Container(
                            width: 1, height: 40,
                            color: EvacColors.borderLow,
                            margin: const EdgeInsets.symmetric(horizontal: 12),
                          ),

                          // ETA
                          Expanded(
                            child: _HUDStat(
                              label: 'EST. TIME',
                              value: _navState == NavState.active
                                  ? '$_etaMinutes'
                                  : '--',
                              unit: 'min',
                              color: EvacColors.cyan,
                            ),
                          ),

                          // Separator
                          Container(
                            width: 1, height: 40,
                            color: EvacColors.borderLow,
                            margin: const EdgeInsets.symmetric(horizontal: 12),
                          ),

                          // Map style toggle as stat
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text('MAP VIEW',
                                  style: TextStyle(
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.w700,
                                      color: EvacColors.whiteLow,
                                      letterSpacing: 1.0)),
                              const SizedBox(height: 4),
                              GestureDetector(
                                onTap: _toggleMapStyle,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: EvacColors.cyanFaint,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                        color: EvacColors.cyan.withOpacity(0.25),
                                        width: 1),
                                  ),
                                  child: Text(
                                    _mapStyle == MapStyle.satellite
                                        ? 'SAT'
                                        : 'MAP',
                                    style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: EvacColors.cyan,
                                        letterSpacing: 0.5),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ]),

                        const SizedBox(height: 10),

                        // ── Instruction pill ──────────────
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: EvacColors.whiteFaint,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: _navState == NavState.active
                                    ? EvacColors.cyan.withOpacity(0.22)
                                    : EvacColors.borderFaint,
                                width: 1),
                          ),
                          child: Row(children: [
                            Icon(
                              _navState == NavState.active
                                  ? Icons.navigation_rounded
                                  : Icons.touch_app_rounded,
                              color: EvacColors.cyan,
                              size: 14,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _destinationNode == null
                                    ? 'Long press on map to set destination'
                                    : 'Follow the cyan path to safety',
                                style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: EvacColors.whiteMid,
                                    letterSpacing: 0.1),
                              ),
                            ),
                          ]),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ════════════════════════════════════════
  //  GPS STATUS BADGE  [UI REVAMP]
  // ════════════════════════════════════════
  Widget _buildGPSStatusBadge() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: EvacColors.navyCard.withOpacity(0.85),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _locationError != null
                    ? EvacColors.danger.withOpacity(0.35)
                    : EvacColors.amber.withOpacity(0.35),
                width: 1,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_isGettingLocation)
                  SizedBox(
                    width: 12, height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      color: _locationError != null
                          ? EvacColors.danger
                          : EvacColors.amber,
                    ),
                  )
                else
                  Icon(
                    _locationError != null
                        ? Icons.error_outline_rounded
                        : Icons.gps_fixed_rounded,
                    size: 13,
                    color: _locationError != null
                        ? EvacColors.danger
                        : EvacColors.amber,
                  ),
                const SizedBox(width: 7),
                Text(
                  _isGettingLocation
                      ? 'Acquiring GPS signal…'
                      : (_locationError ?? 'Location active'),
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: _locationError != null
                          ? EvacColors.danger
                          : EvacColors.amber,
                      letterSpacing: 0.3),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ════════════════════════════════════════
  //  FAB RAIL  [UI REVAMP]
  // ════════════════════════════════════════
  Widget _buildFABRail() {
    return Column(
      children: [
        _RailFAB(
          icon: Icons.add_rounded,
          onTap: () {
            HapticFeedback.selectionClick();
            final maxZoom = _mapStyle == MapStyle.satellite ? 18.0 : 19.0;
            _animateZoom((_zoom + 1).clamp(10.0, maxZoom));
          },
        ),
        const SizedBox(height: 8),
        _RailFAB(
          icon: Icons.remove_rounded,
          onTap: () {
            HapticFeedback.selectionClick();
            _animateZoom((_zoom - 1).clamp(10.0, 19.0));
          },
        ),
        const SizedBox(height: 12),
        // Separator dot
        Container(
          width: 4, height: 4,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: EvacColors.borderLow,
          ),
        ),
        const SizedBox(height: 12),
        _RailFAB(
          icon: _mapStyle == MapStyle.satellite
              ? Icons.satellite_alt_rounded
              : Icons.map_rounded,
          accentColor: EvacColors.cyan,
          onTap: _toggleMapStyle,
          tooltip: _mapStyle == MapStyle.satellite ? 'Map view' : 'Satellite',
        ),
        const SizedBox(height: 8),
        _RailFAB(
          icon: Icons.my_location_rounded,
          accentColor: EvacColors.emerald,
          onTap: _centerOnUser,
          tooltip: 'Center on me',
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  USER LOCATION MARKER  [REVAMPED]
//  Custom painter: precise GPS dot + heading cone + glow rings
// ═══════════════════════════════════════════════════════════
class _UserLocationMarker extends StatelessWidget {
  final double heading;
  final double pulse;
  const _UserLocationMarker({required this.heading, required this.pulse});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(72, 72),
      painter: _UserMarkerPainter(heading: heading, pulse: pulse),
    );
  }
}

class _UserMarkerPainter extends CustomPainter {
  final double heading;
  final double pulse;
  const _UserMarkerPainter({required this.heading, required this.pulse});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final center = Offset(cx, cy);

    // ── Outer accuracy ring (pulses) ──────
    canvas.drawCircle(center, 28 + pulse * 8,
        Paint()..color = const Color(0xFF2196F3).withOpacity(0.08 + pulse * 0.06));

    // ── Mid ring ─────────────────────────
    canvas.drawCircle(center, 20,
        Paint()
          ..color = const Color(0xFF2196F3).withOpacity(0.14)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0);

    // ── Heading cone ─────────────────────
    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(heading * math.pi / 180);

    final conePaint = Paint()
      ..shader = ui.Gradient.radial(
        ui.Offset.zero,
        28,
        [
          const Color(0xFF2196F3).withOpacity(0.55),
          const Color(0xFF2196F3).withOpacity(0.0),
        ],
      );

    final conePath = ui.Path()
      ..moveTo(0, 0)
      ..arcTo(
        ui.Rect.fromCircle(center: ui.Offset.zero, radius: 28),
        -math.pi / 2 - math.pi / 5.5, // -90° - 32°
        math.pi / 2.75,                // sweep 65°
        false,
      )
      ..close();

    canvas.drawPath(conePath, conePaint);
    canvas.restore();

    // ── White border circle ───────────────
    canvas.drawCircle(center, 11,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.fill);

    // ── Blue inner dot ────────────────────
    canvas.drawCircle(center, 8.5,
        Paint()..color = const Color(0xFF1565C0));

    // ── Center bright dot ─────────────────
    canvas.drawCircle(center, 4,
        Paint()..color = const Color(0xFF42A5F5));

    // ── Subtle drop shadow ring ───────────
    canvas.drawCircle(center, 11.5,
        Paint()
          ..color = Colors.black.withOpacity(0.18)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(_UserMarkerPainter old) =>
      old.heading != heading || old.pulse != pulse;
}

// ═══════════════════════════════════════════════════════════
//  DESTINATION PIN  [REVAMPED]
//  Teardrop shape with emerald glow
// ═══════════════════════════════════════════════════════════
class _DestinationPin extends StatelessWidget {
  const _DestinationPin();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(56, 72),
      painter: _DestinationPinPainter(),
    );
  }
}

class _DestinationPinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    const r = 20.0;
    const pinTop = 6.0;
    final circleCenter = Offset(cx, pinTop + r);

    // ── Glow ─────────────────────────────
    canvas.drawCircle(circleCenter, r + 8,
        Paint()..color = EvacColors.emerald.withOpacity(0.20));

    // ── Shadow ────────────────────────────
    canvas.drawCircle(circleCenter, r + 1,
        Paint()..color = Colors.black.withOpacity(0.25));

    // ── Pin circle ────────────────────────
    canvas.drawCircle(circleCenter, r,
        Paint()..color = EvacColors.emerald);

    // ── White border ─────────────────────
    canvas.drawCircle(circleCenter, r,
        Paint()
          ..color = Colors.white.withOpacity(0.30)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);

    // ── Teardrop tail ─────────────────────
    final tailPath = ui.Path()
      ..moveTo(cx - 7, pinTop + r * 1.5)
      ..lineTo(cx, size.height - 4)
      ..lineTo(cx + 7, pinTop + r * 1.5)
      ..close();
    canvas.drawPath(tailPath, Paint()..color = EvacColors.emerald);

    // ── Shield icon (hand-drawn) ──────────
    final iconPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final shieldPath = ui.Path()
      ..moveTo(cx, circleCenter.dy - 10)
      ..lineTo(cx - 8, circleCenter.dy - 6)
      ..lineTo(cx - 8, circleCenter.dy + 2)
      ..quadraticBezierTo(cx - 8, circleCenter.dy + 10, cx, circleCenter.dy + 12)
      ..quadraticBezierTo(cx + 8, circleCenter.dy + 10, cx + 8, circleCenter.dy + 2)
      ..lineTo(cx + 8, circleCenter.dy - 6)
      ..close();
    canvas.drawPath(shieldPath, iconPaint);

    // Checkmark inside shield
    canvas.drawPath(
      ui.Path()
        ..moveTo(cx - 4, circleCenter.dy + 1)
        ..lineTo(cx - 1, circleCenter.dy + 5)
        ..lineTo(cx + 5, circleCenter.dy - 3),
      iconPaint..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(_DestinationPinPainter old) => false;
}

// ═══════════════════════════════════════════════════════════
//  LANDMARK PIN  [REVAMPED]
//  Category-specific colors, custom rounded-square shape
// ═══════════════════════════════════════════════════════════
class _LandmarkPin extends StatelessWidget {
  final LandmarkCategory category;
  final String label;
  final bool showLabel;
  const _LandmarkPin({
    required this.category,
    required this.label,
    required this.showLabel,
  });

  @override
  Widget build(BuildContext context) {
    final color = _categoryColor(category);
    final icon  = _categoryIcon(category);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: const Size(40, 48),
          painter: _LandmarkPinPainter(color: color),
          child: SizedBox(
            width: 40, height: 40,
            child: Align(
              alignment: const Alignment(0, -0.15),
              child: Icon(icon, color: Colors.white, size: 18),
            ),
          ),
        ),
        if (showLabel)
          Container(
            margin: const EdgeInsets.only(top: 1),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            constraints: const BoxConstraints(maxWidth: 78),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.72),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                  color: color.withOpacity(0.35), width: 0.5),
            ),
            child: Text(
              label,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  height: 1.2),
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }
}

class _LandmarkPinPainter extends CustomPainter {
  final Color color;
  const _LandmarkPinPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    const r = 17.0;
    const pinTop = 3.0;
    final circleCenter = Offset(cx, pinTop + r);

    // Drop shadow
    canvas.drawCircle(circleCenter, r + 1.5,
        Paint()..color = Colors.black.withOpacity(0.22));

    // Glow
    canvas.drawCircle(circleCenter, r + 5,
        Paint()..color = color.withOpacity(0.15));

    // Main circle
    canvas.drawCircle(circleCenter, r,
        Paint()..color = color);

    // Shine
    canvas.drawCircle(
      Offset(circleCenter.dx - 5, circleCenter.dy - 5),
      7,
      Paint()..color = Colors.white.withOpacity(0.15),
    );

    // White border
    canvas.drawCircle(circleCenter, r,
        Paint()
          ..color = Colors.white.withOpacity(0.25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0);

    // Tiny tail
    final tail = ui.Path()
      ..moveTo(cx - 5, pinTop + r * 1.6)
      ..lineTo(cx, size.height)
      ..lineTo(cx + 5, pinTop + r * 1.6)
      ..close();
    canvas.drawPath(tail, Paint()..color = color);
    canvas.drawPath(tail,
        Paint()
          ..color = Colors.black.withOpacity(0.12)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.5);
  }

  @override
  bool shouldRepaint(_LandmarkPinPainter old) => old.color != color;
}

// ═══════════════════════════════════════════════════════════
//  LANDMARK BOTTOM SHEET  [REVAMPED]
// ═══════════════════════════════════════════════════════════
class _LandmarkBottomSheet extends StatelessWidget {
  final Landmark landmark;
  final double distanceMeters;
  final VoidCallback onNavigate;

  const _LandmarkBottomSheet({
    required this.landmark,
    required this.distanceMeters,
    required this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final cat    = _categorize(landmark.type);
    final color  = _categoryColor(cat);
    final icon   = _categoryIcon(cat);
    final catLbl = _categoryLabel(cat);

    final distText = distanceMeters > 1000
        ? '${(distanceMeters / 1000).toStringAsFixed(1)} km away'
        : '${distanceMeters.toStringAsFixed(0)} m away';

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      decoration: BoxDecoration(
        color: EvacColors.navyCard,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color.withOpacity(0.25), width: 1),
        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.12),
            blurRadius: 28,
            offset: const Offset(0, -4),
          ),
          BoxShadow(
            color: Colors.black.withOpacity(0.40),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [

          // ── Colored header band ─────────────
          Container(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            decoration: BoxDecoration(
              color: color.withOpacity(0.10),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(
                bottom: BorderSide(color: color.withOpacity(0.18), width: 1),
              ),
            ),
            child: Row(children: [
              // Category icon circle
              Container(
                width: 50, height: 50,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.18),
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: color.withOpacity(0.40), width: 1.5),
                ),
                child: Icon(icon, color: color, size: 24),
              ),
              const SizedBox(width: 14),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Category pill
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: color.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(catLbl,
                          style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: color,
                              letterSpacing: 1.2)),
                    ),
                    const SizedBox(height: 5),
                    Text(landmark.name,
                        style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: EvacColors.whiteHigh,
                            letterSpacing: -0.3,
                            height: 1.15)),
                  ],
                ),
              ),

              // Drag handle (top-right)
              Column(children: [
                Container(
                  width: 36, height: 4,
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ]),
            ]),
          ),

          // ── Info rows ──────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
            child: Column(children: [
              // Distance row
              _InfoRow(
                icon: Icons.near_me_rounded,
                label: 'Distance',
                value: distText,
                valueColor: color,
              ),
              const SizedBox(height: 10),
              _InfoRow(
                icon: Icons.location_city_rounded,
                label: 'Location',
                value: 'Janiuay, Iloilo',
                valueColor: EvacColors.whiteMid,
              ),
              const SizedBox(height: 10),
              _InfoRow(
                icon: Icons.wifi_off_rounded,
                label: 'Mode',
                value: 'Offline routing available',
                valueColor: EvacColors.emerald,
              ),

              const SizedBox(height: 16),

              // Navigate button
              GestureDetector(
                onTap: onNavigate,
                child: Container(
                  width: double.infinity,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [color, color.withOpacity(0.75)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: color.withOpacity(0.32),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.navigation_rounded,
                          color: Colors.white, size: 18),
                      const SizedBox(width: 8),
                      const Text('Navigate Here',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              letterSpacing: 0.2)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ]),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String   label;
  final String   value;
  final Color    valueColor;
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Container(
        width: 30, height: 30,
        decoration: BoxDecoration(
          color: EvacColors.whiteFaint,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, color: EvacColors.whiteLow, size: 14),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                  color: EvacColors.whiteLow,
                  letterSpacing: 0.8)),
          Text(value,
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: valueColor,
                  letterSpacing: 0.1)),
        ]),
      ),
    ]);
  }
}

// ═══════════════════════════════════════════════════════════
//  HUD STAT CELL
// ═══════════════════════════════════════════════════════════
class _HUDStat extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  final Color  color;
  const _HUDStat({
    required this.label,
    required this.value,
    required this.unit,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label,
          style: const TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w700,
              color: EvacColors.whiteLow,
              letterSpacing: 1.1)),
      const SizedBox(height: 3),
      RichText(
        text: TextSpan(children: [
          TextSpan(
            text: value,
            style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w900,
                color: color,
                letterSpacing: -0.8),
          ),
          TextSpan(
            text: '  $unit',
            style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: EvacColors.whiteLow),
          ),
        ]),
      ),
    ]);
  }
}

// ═══════════════════════════════════════════════════════════
//  NAV STATE BADGE  [REVAMPED]
// ═══════════════════════════════════════════════════════════
class _NavStateBadge extends StatelessWidget {
  final NavState state;
  const _NavStateBadge({required this.state});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (state) {
      NavState.idle    => ('IDLE',    EvacColors.whiteLow),
      NavState.routing => ('ROUTING', EvacColors.amber),
      NavState.active  => ('ACTIVE',  EvacColors.emerald),
      NavState.arrived => ('ARRIVED', EvacColors.cyan),
    };

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: Container(
        key: ValueKey(state),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: color.withOpacity(0.28), width: 1),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (state == NavState.active)
            Container(
              width: 5, height: 5, margin: const EdgeInsets.only(right: 4),
              decoration: BoxDecoration(
                shape: BoxShape.circle, color: color),
            ),
          Text(label,
              style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                  color: color,
                  letterSpacing: 1.0)),
        ]),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  GLASS ICON BUTTON  [NEW]
// ═══════════════════════════════════════════════════════════
class _GlassIconBtn extends StatefulWidget {
  final IconData icon;
  final double size;
  final Color? accentColor;
  final VoidCallback onTap;
  const _GlassIconBtn({
    required this.icon,
    required this.size,
    this.accentColor,
    required this.onTap,
  });

  @override
  State<_GlassIconBtn> createState() => _GlassIconBtnState();
}

class _GlassIconBtnState extends State<_GlassIconBtn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double>   _s;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this,
        duration: const Duration(milliseconds: 90));
    _s = Tween<double>(begin: 1.0, end: 0.86)
        .animate(CurvedAnimation(parent: _c, curve: Curves.easeOut));
  }

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final color = widget.accentColor ?? EvacColors.whiteMid;
    return GestureDetector(
      onTapDown:   (_) => _c.forward(),
      onTapUp:     (_) { _c.reverse(); widget.onTap(); },
      onTapCancel: ()  => _c.reverse(),
      child: ScaleTransition(
        scale: _s,
        child: Container(
          width: 36, height: 36,
          decoration: BoxDecoration(
            color: widget.accentColor != null
                ? widget.accentColor!.withOpacity(0.12)
                : EvacColors.whiteFaint,
            shape: BoxShape.circle,
            border: Border.all(
              color: widget.accentColor != null
                  ? widget.accentColor!.withOpacity(0.30)
                  : EvacColors.borderFaint,
              width: 1,
            ),
          ),
          child: Icon(widget.icon, color: color, size: widget.size),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  RAIL FAB  [NEW]
//  Pill-shaped FAB with press animation + optional tooltip
// ═══════════════════════════════════════════════════════════
class _RailFAB extends StatefulWidget {
  final IconData icon;
  final Color?   accentColor;
  final String?  tooltip;
  final VoidCallback onTap;
  const _RailFAB({
    required this.icon,
    required this.onTap,
    this.accentColor,
    this.tooltip,
  });

  @override
  State<_RailFAB> createState() => _RailFABState();
}

class _RailFABState extends State<_RailFAB>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double>   _s;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this,
        duration: const Duration(milliseconds: 90));
    _s = Tween<double>(begin: 1.0, end: 0.88)
        .animate(CurvedAnimation(parent: _c, curve: Curves.easeOut));
  }

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accentColor;
    final btn = GestureDetector(
      onTapDown:   (_) => _c.forward(),
      onTapUp:     (_) { _c.reverse(); widget.onTap(); },
      onTapCancel: ()  => _c.reverse(),
      child: ScaleTransition(
        scale: _s,
        child: Container(
          width: 46, height: 46,
          decoration: BoxDecoration(
            color: accent != null
                ? accent.withOpacity(0.14)
                : EvacColors.navyCard,
            shape: BoxShape.circle,
            border: Border.all(
              color: accent != null
                  ? accent.withOpacity(0.35)
                  : EvacColors.borderLow,
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.28),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
              if (accent != null)
                BoxShadow(
                  color: accent.withOpacity(0.15),
                  blurRadius: 12,
                  spreadRadius: 0,
                ),
            ],
          ),
          child: Icon(widget.icon,
              color: accent ?? EvacColors.whiteHigh, size: 20),
        ),
      ),
    );

    if (widget.tooltip != null) {
      return Tooltip(
        message: widget.tooltip!,
        textStyle: const TextStyle(
            fontSize: 11, color: EvacColors.whiteHigh),
        decoration: BoxDecoration(
          color: EvacColors.navyCard,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: EvacColors.borderLow, width: 1),
        ),
        child: btn,
      );
    }
    return btn;
  }
}

// ═══════════════════════════════════════════════════════════
//  ZOOM LEVEL CHIP  [NEW]
// ═══════════════════════════════════════════════════════════
class _ZoomChip extends StatelessWidget {
  final double zoom;
  const _ZoomChip({required this.zoom});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: EvacColors.navyCard.withOpacity(0.80),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: EvacColors.borderFaint, width: 1),
          ),
          child: Text(
            'z${zoom.toStringAsFixed(1)}',
            style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: EvacColors.whiteLow,
                letterSpacing: 0.5),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  EVAC LOADER  [NEW]
//  Spinning node-ring loading indicator
// ═══════════════════════════════════════════════════════════
class _EvacLoader extends StatefulWidget {
  @override
  State<_EvacLoader> createState() => _EvacLoaderState();
}

class _EvacLoaderState extends State<_EvacLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this,
        duration: const Duration(milliseconds: 1800))..repeat();
  }

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => CustomPaint(
        size: const Size(64, 64),
        painter: _LoaderPainter(progress: _c.value),
      ),
    );
  }
}

class _LoaderPainter extends CustomPainter {
  final double progress;
  const _LoaderPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final center = Offset(cx, cy);

    // Background ring
    canvas.drawCircle(center, 28,
        Paint()
          ..color = EvacColors.whiteFaint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0);

    // Sweeping arc
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: 28),
      -math.pi / 2 + progress * 2 * math.pi,
      math.pi * 0.7,
      false,
      Paint()
        ..color = EvacColors.cyan
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );

    // Center dot
    canvas.drawCircle(center, 6,
        Paint()..color = EvacColors.cyan.withOpacity(0.8));

    // Orbiting nodes
    for (int i = 0; i < 5; i++) {
      final angle = progress * 2 * math.pi + (i / 5) * 2 * math.pi;
      final nx = cx + math.cos(angle) * 28;
      final ny = cy + math.sin(angle) * 28;
      canvas.drawCircle(Offset(nx, ny), 3,
          Paint()..color = EvacColors.cyan.withOpacity(0.4 + (i / 5) * 0.5));
    }
  }

  @override
  bool shouldRepaint(_LoaderPainter old) => old.progress != progress;
}