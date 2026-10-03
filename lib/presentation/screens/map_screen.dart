import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../data/models/evacuation_center.dart';
import '../../data/models/incident_marker.dart';
import '../../data/sources/geojson_service.dart';
import '../../domain/services/area_filter.dart';
import '../../domain/services/center_ranking.dart';
import '../../domain/services/location_service.dart';
import '../../domain/services/route_planner.dart';
import '../format.dart';
import '../state/database_provider.dart';
import '../state/geojson_provider.dart';
import '../state/road_status_provider.dart';
import '../state/settings_provider.dart';
import '../state/shell_controller.dart';
import '../state/sync_provider.dart';
import '../state/user_location_provider.dart';
import '../theme/tokens.dart';
import '../widgets/location_banner.dart';
import '../widgets/page_scroll.dart';
import '../widgets/state_views.dart';
import '../widgets/status_chip.dart';
import '../theme/status_colors.dart';
import '../../config/area_config.dart';
import 'map/basemaps.dart';
import 'map/layer_switcher.dart';
import 'map/map_controls.dart';
import 'map/map_markers.dart';
import 'map/map_models.dart';
import 'map/map_sheets.dart';
import 'map/route_card.dart';
import 'search/search_screen.dart';

/// Within this distance of the destination (or of the last road point) the
/// resident counts as having arrived.
const double _arrivalMeters = 40;

/// Center names show under their pins from this zoom level.
const double _labelZoom = 15.5;

/// Farther than this from any mapped road, the route starts at the nearest road
/// and the resident is told.
const double _farFromRoadMeters = 1000;

/// Map tab. Shows the road network, evacuation centers and the resident's
/// route. The bottom card is where the flow happens; the map itself is for
/// looking around.
class MapScreen extends StatefulWidget {
  const MapScreen({super.key, this.tileProvider});

  /// Replaces the network tile source. Used by tests so no request is made.
  final TileProvider? tileProvider;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
  final MapController _mapController = MapController();
  late final AnimationController _routeCtrl;
  late final AnimationController _cameraCtrl;
  Tween<double>? _camLat, _camLng, _camZoom;

  ShellController? _shell;
  StreamSubscription<LocationFix>? _fixSub;
  Timer? _noticeTimer;

  bool _mapReady = false;
  bool _showLabels = false;
  /// Which basemap is drawn. Loaded from settings on first build so the
  /// user's last choice is remembered.
  Basemap _basemap = Basemaps.standard;
  bool _readBasemapPref = false;

  // Where the resident is: a GPS reading, or a point they picked on the map
  // when GPS is not available. The app never invents a position.
  LatLng? _gps;
  double? _heading;
  LatLng? _chosenStart;
  bool _pickingStart = false;
  VoidCallback? _afterStartPicked;
  int _locateToken = 0;

  RoutePhase _phase = RoutePhase.idle;
  RouteTarget? _target;
  PlannedRoute? _route;
  List<double> _segMeters = const [];
  double _totalMeters = 0;
  int? _autoReroutedFrom;

  String? _notice;
  bool _noticeIsWarning = false;

  int _seenRoadRevision = -1;
  int _lastRequestId = 0;

  // Cached so the ~10k road polylines are not rebuilt on every frame.
  List<Polyline>? _network;
  Color? _networkColor;
  int _networkEdgeCount = -1;

  LatLng? get _start => _gps ?? _chosenStart;

  /// The area this build of the app covers (Poblacion for the MVP).
  AreaConfig get _area => AreaConfig.current;

  @override
  void initState() {
    super.initState();
    _routeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _cameraCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..addListener(_onCameraTick);

    WidgetsBinding.instance.addPostFrameCallback((_) => _attach());
  }

  @override
  void dispose() {
    _shell?.removeListener(_onShellChanged);
    _fixSub?.cancel();
    _noticeTimer?.cancel();
    _routeCtrl.dispose();
    _cameraCtrl.dispose();
    _mapController.dispose();
    super.dispose();
  }

  // ── Setup ───────────────────────────────────────────────────────────────

  void _attach() {
    if (!mounted) return;
    _shell = context.read<ShellController>()..addListener(_onShellChanged);
    _handleRequest();
    _locate(request: false);
  }

  void _onShellChanged() {
    if (!mounted) return;
    _handleRequest();
    // Save battery: only keep listening for GPS while a route is being followed
    // or the map is on screen.
    final onMap = _shell?.tab == AppTab.map;
    final keep = onMap || _phase == RoutePhase.active;
    if (keep) {
      _fixSub?.resume();
    } else {
      _fixSub?.pause();
    }
  }

  /// A screen elsewhere in the app asked the map to route somewhere.
  void _handleRequest() {
    final shell = _shell;
    final request = shell?.pendingMapRequest;
    if (shell == null || request == null || request.id == _lastRequestId) {
      return;
    }
    _lastRequestId = request.id;
    shell.takeMapRequest();
    if (request.center != null) {
      _routeToCenter(request.center!);
    } else if (request.autoRoute) {
      _routeToNearest();
    } else if (request.lookAt != null) {
      // A search result that is not a center: just show it.
      _animateCamera(request.lookAt!, 17);
      if (request.label != null) _flash('Showing ${request.label}.');
    }
  }

  // ── Location ────────────────────────────────────────────────────────────

  Future<void> _locate({required bool request}) async {
    final location = context.read<UserLocationProvider>();
    await location.refresh(requestPermission: request);
    if (!mounted) return;
    _adopt(location);
  }

  /// Uses the position the provider knows about, once, and starts listening for
  /// movement.
  void _adopt(UserLocationProvider location) {
    final position = location.position;
    if (location.status != LocationStatus.ready || position == null) return;
    if (_gps != null) return;

    setState(() {
      _gps = position;
      _pickingStart = false;
    });
    _fixSub ??= location.watch().listen(_onFix);
    if (_phase == RoutePhase.idle) _animateCamera(position, 16);
    final resume = _afterStartPicked;
    _afterStartPicked = null;
    resume?.call();
  }

  void _onFix(LocationFix fix) {
    if (!mounted) return;
    setState(() {
      _gps = fix.position;
      _heading = fix.headingDegrees ?? _heading;
    });
    context.read<UserLocationProvider>().updateFromMap(fix.position);
    if (_phase == RoutePhase.active) {
      _checkArrival();
      if (_phase == RoutePhase.active) _replan();
    }
  }

  void _checkArrival() {
    final me = _gps;
    final target = _target;
    if (me == null || target == null) return;
    const distance = Distance();
    var closest = distance.as(LengthUnit.Meter, me, target.position);
    final nodes = _route?.nodes;
    if (nodes != null && nodes.isNotEmpty) {
      final end = LatLng(nodes.last.latitude, nodes.last.longitude);
      closest = math.min(closest, distance.as(LengthUnit.Meter, me, end));
    }
    if (closest <= _arrivalMeters) {
      HapticFeedback.heavyImpact();
      setState(() => _phase = RoutePhase.arrived);
    }
  }

  /// Makes sure there is a starting point. Tries GPS (asking permission if
  /// needed); if that fails, lets the resident say where they are on the map.
  /// Returns null when routing has to wait for that.
  Future<LatLng?> _ensureStart(VoidCallback retry) async {
    final existing = _start;
    if (existing != null) return existing;

    final token = ++_locateToken;
    setState(() => _phase = RoutePhase.locating);
    await _locate(request: true);
    if (!mounted || token != _locateToken) return null; // cancelled

    final found = _start;
    setState(() => _phase = RoutePhase.idle);
    if (found != null) return found;

    setState(() {
      _pickingStart = true;
      _afterStartPicked = retry;
    });
    return null;
  }

  void _beginPickStart() {
    setState(() => _pickingStart = true);
  }

  void _cancelPickStart() {
    setState(() {
      _pickingStart = false;
      _afterStartPicked = null;
    });
  }

  void _setChosenStart(LatLng point) {
    HapticFeedback.mediumImpact();
    setState(() {
      _chosenStart = point;
      _pickingStart = false;
    });
    final resume = _afterStartPicked;
    _afterStartPicked = null;
    if (resume != null) {
      resume();
    } else {
      _animateCamera(point, 16.5);
      if (_phase == RoutePhase.active || _phase == RoutePhase.noRoute) {
        _replan();
      }
    }
  }

  // ── Routing ─────────────────────────────────────────────────────────────

  RoutePlanner get _planner =>
      RoutePlanner(context.read<GeoJsonProvider>().geoService);

  List<RouteTarget> _targetsFor(
    DatabaseProvider db,
    Iterable<EvacuationCenter> centers,
  ) =>
      [
        for (final c in centers)
          if (db.positionOf(c) case final position?)
            RouteTarget(position: position, name: c.centerName, center: c),
      ];

  Future<void> _routeToNearest() async {
    final start = await _ensureStart(_routeToNearest);
    if (start == null || !mounted) return;

    final db = context.read<DatabaseProvider>();
    if (db.evacuationCenters.isEmpty) {
      _flash('No evacuation centers are set up yet.', warning: true);
      return;
    }
    final inArea = splitByArea(db.evacuationCenters, db.positionOf).visible;
    final targets = _targetsFor(db, inArea.where((c) => c.isAvailable));
    if (targets.isEmpty) {
      _flash(
        'No evacuation center is open right now. Follow instructions from '
        'the MDRRMO.',
        warning: true,
      );
      return;
    }

    final route = _planner.planNearest(start, targets);
    if (route == null) {
      setState(() {
        _route = null;
        _target = null;
        _phase = RoutePhase.noRoute;
      });
      return;
    }
    _showRoute(route);
  }

  Future<void> _routeToCenter(EvacuationCenter center) async {
    if (!center.isAvailable) {
      _flash('${center.centerName} ${_whyUnavailable(center)}. Showing the '
          'nearest open center instead.');
      return _routeToNearest();
    }
    final start = await _ensureStart(() => _routeToCenter(center));
    if (start == null || !mounted) return;

    final position = context.read<DatabaseProvider>().positionOf(center);
    if (position == null) {
      _flash('We do not know where ${center.centerName} is.', warning: true);
      return;
    }
    _planTo(
      start,
      RouteTarget(position: position, name: center.centerName, center: center),
    );
  }

  Future<void> _routeToPoint(LatLng point) async {
    final start = await _ensureStart(() => _routeToPoint(point));
    if (start == null || !mounted) return;
    _planTo(start, RouteTarget(position: point, name: 'Selected spot'));
  }

  void _planTo(LatLng start, RouteTarget target) {
    final route = _planner.plan(start, target);
    if (route == null) {
      _flash('The road map is not ready yet.', warning: true);
      return;
    }
    if (!route.isReachable) {
      setState(() {
        _route = null;
        _target = target;
        _phase = RoutePhase.noRoute;
      });
      _fitCamera();
      return;
    }
    _showRoute(route);
  }

  void _showRoute(PlannedRoute route) {
    setState(() {
      _route = route;
      _target = route.target;
      _phase = RoutePhase.active;
      _setSegments(route);
      _autoReroutedFrom = null;
    });
    if (Motion.reduced(context)) {
      _routeCtrl.value = 1;
    } else {
      _routeCtrl.forward(from: 0);
    }
    _fitCamera();
    HapticFeedback.selectionClick();

    final start = _start;
    final offRoad = start == null ? null : _planner.distanceToRoad(start);
    if (offRoad != null && offRoad > _farFromRoadMeters) {
      _flash('You are far from the mapped roads. The route starts at the '
          'nearest road.');
    }
  }

  void _setSegments(PlannedRoute route) {
    const distance = Distance();
    final points = route.points;
    _segMeters = [
      for (var i = 0; i < points.length - 1; i++)
        distance.as(LengthUnit.Meter, points[i], points[i + 1]),
    ];
    _totalMeters = _segMeters.fold(0.0, (a, b) => a + b);
  }

  /// Plans the current destination again: the resident moved, or the MDRRMO
  /// opened or closed a road.
  void _replan({bool roadChange = false}) {
    final target = _target;
    final start = _start;
    if (target == null || start == null) return;
    if (_phase != RoutePhase.active && _phase != RoutePhase.noRoute) return;

    final route = _planner.plan(start, target);
    if (route == null) return;

    if (!route.isReachable) {
      if (_phase == RoutePhase.active) {
        setState(() {
          _route = null;
          _phase = RoutePhase.noRoute;
        });
        _flash(
          'A road on your route was closed and no other way leads to '
          '${target.name}.',
          warning: true,
        );
      }
      return;
    }

    final before = _route;
    final wasBlocked = _phase == RoutePhase.noRoute;
    final changed = before == null || route.signature != before.signature;
    setState(() {
      _route = route;
      _phase = RoutePhase.active;
      _setSegments(route);
    });
    _routeCtrl.value = 1;
    if (roadChange && changed) {
      _flash(wasBlocked
          ? 'A road reopened. Your route is back.'
          : 'Route updated because the MDRRMO closed a road.');
    }
  }

  /// If the center being routed to fills up or closes, moves the resident to
  /// the nearest one that still has room.
  void _checkTargetStillOpen(DatabaseProvider db) {
    final centerId = _target?.center?.centerId;
    if (centerId == null || _phase != RoutePhase.active) return;
    if (_autoReroutedFrom == centerId) return;

    // Looked up among every stored center, not just shelters: a target that
    // stops being a designated shelter has to trigger a re-route too.
    EvacuationCenter? live;
    for (final c in db.allCenters) {
      if (c.centerId == centerId) live = c;
    }
    if (live == null || live.isAvailable) return;

    _autoReroutedFrom = centerId;
    _flash('${live.centerName} ${_whyUnavailable(live, changed: true)}. '
        'Finding the nearest open center.', warning: true);
    _routeToNearest();
  }

  /// Why [center] cannot take people, as a verb phrase ("is full", "just
  /// became closed", "is no longer a designated shelter").
  String _whyUnavailable(EvacuationCenter center, {bool changed = false}) {
    if (!center.isShelter) return 'is no longer a designated shelter';
    final state =
        center.currentStatus == CenterStatus.closed ? 'closed' : 'full';
    return changed ? 'just became $state' : 'is $state';
  }

  void _clearRoute() {
    _routeCtrl.stop();
    setState(() {
      _route = null;
      _target = null;
      _phase = RoutePhase.idle;
      _segMeters = const [];
      _totalMeters = 0;
      _autoReroutedFrom = null;
    });
  }

  void _onCancel() {
    if (_phase == RoutePhase.locating) {
      _locateToken++;
      setState(() => _phase = RoutePhase.idle);
    } else {
      _clearRoute();
    }
  }

  // ── Camera ──────────────────────────────────────────────────────────────

  void _animateCamera(LatLng to, double zoom) {
    if (!_mapReady) return;
    final camera = _mapController.camera;
    if (Motion.reduced(context)) {
      _mapController.move(to, zoom);
      return;
    }
    _camLat = Tween(begin: camera.center.latitude, end: to.latitude);
    _camLng = Tween(begin: camera.center.longitude, end: to.longitude);
    _camZoom = Tween(begin: camera.zoom, end: zoom);
    _cameraCtrl.forward(from: 0);
  }

  void _onCameraTick() {
    if (!mounted || !_mapReady) return;
    final lat = _camLat, lng = _camLng, zoom = _camZoom;
    if (lat == null || lng == null || zoom == null) return;
    final t = Curves.easeOutCubic.transform(_cameraCtrl.value);
    _mapController.move(LatLng(lat.transform(t), lng.transform(t)),
        zoom.transform(t));
  }

  void _fitCamera() {
    if (!_mapReady) return;
    final points = <LatLng>[?_start, ?_target?.position];
    if (points.isEmpty) return;
    if (points.length == 1) {
      _animateCamera(points.first, 16.5);
      return;
    }
    final height = MediaQuery.sizeOf(context).height;
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: points,
        // Leave room for the controls on top and the card below.
        padding: EdgeInsets.fromLTRB(56, 120, 56, height * 0.42),
        maxZoom: 17,
      ),
    );
  }

  void _zoomBy(double delta) {
    if (!_mapReady) return;
    final camera = _mapController.camera;
    _animateCamera(camera.center, (camera.zoom + delta).clamp(11.0, 18.0));
  }

  /// Returns the camera to the covered area at its default zoom. Separate
  /// from "show my location": this one always works, even with no GPS.
  void _recenterArea() {
    _animateCamera(_area.center, _area.defaultZoom);
  }

  Future<void> _recenter() async {
    final me = _start;
    if (me != null) {
      _animateCamera(me, math.max(_mapController.camera.zoom, 16.5));
      return;
    }
    await _locate(request: true);
    if (!mounted) return;
    if (_start == null) _beginPickStart();
  }

  void _onPositionChanged(MapCamera camera, bool hasGesture) {
    final show = camera.zoom >= _labelZoom;
    if (show == _showLabels) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && show != _showLabels) setState(() => _showLabels = show);
    });
  }

  // ── Map interaction ─────────────────────────────────────────────────────

  void _onMapTap(LatLng point) {
    if (_pickingStart) _setChosenStart(point);
  }

  void _onMapLongPress(LatLng point) {
    HapticFeedback.mediumImpact();
    if (_pickingStart) {
      _setChosenStart(point);
    } else {
      _routeToPoint(point);
    }
  }

  void _flash(String message, {bool warning = false}) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    setState(() {
      _notice = message;
      _noticeIsWarning = warning;
    });
    _noticeTimer = Timer(const Duration(seconds: 9), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  void _dismissNotice() {
    _noticeTimer?.cancel();
    setState(() => _notice = null);
  }

  // ── Sheets ──────────────────────────────────────────────────────────────

  void _onCenterTap(EvacuationCenter center) {
    HapticFeedback.selectionClick();
    final position = context.read<DatabaseProvider>().positionOf(center);
    final me = _start;
    final meters = (position != null && me != null)
        ? const Distance().as(LengthUnit.Meter, me, position)
        : null;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => CenterDetailSheet(
        center: center,
        distanceMeters: meters,
        onRoute: () {
          Navigator.of(sheet).pop();
          _routeToCenter(center);
        },
        onRouteNearest: () {
          Navigator.of(sheet).pop();
          _routeToNearest();
        },
      ),
    );
  }

  void _onIncidentTap(IncidentMarker incident) {
    HapticFeedback.selectionClick();
    final note = incident.note;
    _flash(
      '${fireLabel(incident)}. ${note ?? 'No further details were given.'}',
      warning: true,
    );
  }

  void _onClosureTap(String roadName, RoadStatus status) {
    HapticFeedback.selectionClick();
    _flash(
      '$roadName is ${labelForRoad(status).toLowerCase()} and closed by the '
      'MDRRMO. Routes avoid it.',
      warning: true,
    );
  }

  void _showPicker() {
    final db = context.read<DatabaseProvider>();
    final ranked = rankCenters(
      splitByArea(db.evacuationCenters, db.positionOf).visible,
      from: _start,
      positionOf: db.positionOf,
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => CenterPickerSheet(
        ranked: ranked,
        onPick: (center) {
          Navigator.of(sheet).pop();
          _routeToCenter(center);
        },
      ),
    );
  }

  void _showLayers() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, setSheet) => LayerSwitcherSheet(
          selected: _basemap,
          onSelected: (basemap) {
            // Only the tiles change: the camera, route and markers stay put.
            setState(() => _basemap = basemap);
            context.read<SettingsProvider>().setBasemapId(basemap.id);
            setSheet(() {});
          },
        ),
      ),
    );
  }

  // ── Building ────────────────────────────────────────────────────────────

  List<Polyline> _networkPolylines(GeoJsonService geo, Color color) {
    if (_network != null &&
        _networkColor == color &&
        _networkEdgeCount == geo.edges.length) {
      return _network!;
    }
    _networkColor = color;
    _networkEdgeCount = geo.edges.length;
    // Each road segment exists as two directed edges; draw it once.
    return _network = [
      for (final edge in geo.edges)
        if (edge.start.id.compareTo(edge.end.id) < 0)
          Polyline(
            points: [
              LatLng(edge.start.latitude, edge.start.longitude),
              LatLng(edge.end.latitude, edge.end.longitude),
            ],
            color: color,
            strokeWidth: 2,
          ),
    ];
  }

  List<LatLng> _drawnRoute() {
    final route = _route;
    if (route == null) return const [];
    final points = route.points;
    final t = _routeCtrl.value;
    if (points.length < 2 || t >= 1 || _totalMeters <= 0) return points;

    final goal = _totalMeters * t;
    final out = <LatLng>[points.first];
    var walked = 0.0;
    for (var i = 0; i < _segMeters.length; i++) {
      final seg = _segMeters[i];
      if (walked + seg <= goal) {
        out.add(points[i + 1]);
        walked += seg;
        continue;
      }
      final f = seg <= 0 ? 0.0 : ((goal - walked) / seg).clamp(0.0, 1.0);
      out.add(LatLng(
        points[i].latitude + (points[i + 1].latitude - points[i].latitude) * f,
        points[i].longitude +
            (points[i + 1].longitude - points[i].longitude) * f,
      ));
      break;
    }
    return out;
  }

  /// The tile layer for the selected basemap, or nothing at all for the
  /// offline basemap, which draws only the bundled roads.
  Widget _tiles() {
    final url = _basemap.urlTemplate;
    if (url == null) return const SizedBox.shrink();
    return TileLayer(
      urlTemplate: url,
      subdomains: _basemap.subdomains,
      userAgentPackageName: kTileUserAgent,
      tileProvider: widget.tileProvider,
      maxNativeZoom: _basemap.maxNativeZoom,
      // A failed tile leaves the background showing; the bundled roads on top
      // still make the map usable.
      errorTileCallback: (_, _, _) {},
    );
  }

  String _paceLabel(TravelMode mode) => switch (mode) {
        TravelMode.walking => 'walking',
        TravelMode.slower => 'at a slower pace',
        TravelMode.mobilityAid => 'with a mobility aid',
      };

  @override
  Widget build(BuildContext context) {
    final geo = context.watch<GeoJsonProvider>();
    final db = context.watch<DatabaseProvider>();
    final roads = context.watch<RoadStatusProvider>();
    final incidents = context.watch<SyncProvider>().incidents;
    final settings = context.watch<SettingsProvider>();
    final location = context.watch<UserLocationProvider>();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final media = MediaQuery.of(context);

    if (!_readBasemapPref) {
      _readBasemapPref = true;
      _basemap = Basemaps.byId(settings.basemapId);
    }

    if (geo.isLoading) {
      return const _MapLoading();
    }
    if (geo.error != null || geo.geoService.nodes.isEmpty) {
      return const Center(
        child: ErrorState(
          title: 'The road map could not be loaded',
          message: 'Close and reopen SmartEvac. If this keeps happening, '
              'tell the MDRRMO.',
        ),
      );
    }

    // React to changes that happen outside this screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _adopt(location);
      _checkTargetStillOpen(db);
      if (roads.revision != _seenRoadRevision) {
        final first = _seenRoadRevision == -1;
        _seenRoadRevision = roads.revision;
        if (!first) _replan(roadChange: true);
      }
    });

    final blocked = roads.getAllBlockedEdges();
    final closedRoads = roads.closedRoads;
    final closures = [
      for (final way in geo.geoService.namedWays)
        if (closedRoads[way.id] case final status?)
          (way: way, status: status),
    ];
    final roadColor = _basemap.id == Basemaps.satellite.id
        ? Colors.white.withValues(alpha: 0.55)
        : (theme.brightness == Brightness.dark
            ? Colors.white.withValues(alpha: 0.28)
            : scheme.primary.withValues(alpha: 0.32));

    final route = _route;
    final minutes = route == null
        ? null
        : etaMinutes(route.meters, settings.travelMode.metersPerMinute);
    final liveCenter = _liveCenter(db);
    final selectedId = _target?.center?.centerId;

    // Only centers inside the covered area get a pin: the camera cannot pan
    // outside it, so a marker out there could never be reached.
    final split = splitByArea(db.evacuationCenters, db.positionOf);
    final markers = <Marker>[
      // First, so center pins draw on top where they overlap.
      for (final c in closures)
        Marker(
          point: c.way.midpoint,
          width: kMarkerSize,
          height: kMarkerSize,
          child: RoadClosureMarker(
            roadName: c.way.name,
            tone: toneForRoad(c.status),
            statusLabel: labelForRoad(c.status),
            showLabel: _showLabels,
            onTap: () => _onClosureTap(c.way.name, c.status),
          ),
        ),
      // Closed segments (what the sync delivers): a sign at the middle of
      // each, with the icon and label of its status, so the red line is never
      // the only sign of a closure.
      for (final s in roads.segmentClosures)
        Marker(
          point: LatLng(
            (s.edge.start.latitude + s.edge.end.latitude) / 2,
            (s.edge.start.longitude + s.edge.end.longitude) / 2,
          ),
          width: kMarkerSize,
          height: kMarkerSize,
          child: RoadClosureMarker(
            roadName: s.closure.roadName ?? 'Unnamed road',
            tone: toneForRoad(s.closure.status),
            statusLabel: labelForRoad(s.closure.status),
            showLabel: _showLabels,
            onTap: () => _onClosureTap(
                s.closure.roadName ?? 'Unnamed road', s.closure.status),
          ),
        ),
      // Reported fires: shown for information only, routing ignores them.
      for (final i in incidents)
        Marker(
          point: i.position,
          width: kMarkerSize,
          height: kMarkerSize,
          child: FireMarker(incident: i, onTap: () => _onIncidentTap(i)),
        ),
      for (final c in split.visible)
        if (db.positionOf(c) case final position?)
          Marker(
            point: position,
            width: kMarkerSize,
            height: kMarkerSize,
            child: CenterMarker(
              center: c,
              showLabel: _showLabels,
              isSelected: selectedId != null && c.centerId == selectedId,
              onTap: () => _onCenterTap(c),
            ),
          ),
      if (_target != null && _target!.center == null)
        Marker(
          point: _target!.position,
          width: kMarkerSize,
          height: kMarkerSize,
          alignment: Alignment.topCenter,
          child: const DestinationMarker(),
        ),
      if (_start != null)
        Marker(
          point: _start!,
          width: kMarkerSize,
          height: kMarkerSize,
          child: UserMarker(
            headingDegrees: _gps != null ? _heading : null,
            isChosenPoint: _gps == null,
          ),
        ),
    ];

    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            label: 'Map of Janiuay with evacuation centers',
            hint: 'To choose a destination without the map, use the Centers '
                'tab.',
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                // Everything about the covered area comes from one config.
                initialCenter: _start ?? _area.center,
                initialZoom: _area.defaultZoom,
                minZoom: _area.minZoom,
                maxZoom: _area.maxZoom,
                backgroundColor: scheme.surfaceContainerHighest,
                // containCenter, not contain: the covered area is only a
                // couple of kilometres across, so at the minimum zoom the
                // viewport is wider than the box and `contain` would be
                // impossible to satisfy (it asserts). Constraining the centre
                // still stops the user wandering out of the area.
                cameraConstraint:
                    CameraConstraint.containCenter(bounds: _area.cameraBounds),
                interactionOptions: InteractionOptions(
                  // No rotation: north stays up, so there is no compass to
                  // reset and no two-finger twist to trip over.
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onMapReady: () {
                  _mapReady = true;
                },
                onPositionChanged: _onPositionChanged,
                onTap: (_, point) => _onMapTap(point),
                onLongPress: (_, point) => _onMapLongPress(point),
              ),
              children: [
                _tiles(),
                PolylineLayer(
                  polylines: _networkPolylines(geo.geoService, roadColor),
                ),
                if (blocked.isNotEmpty)
                  PolylineLayer(
                    polylines: [
                      for (final edge in blocked)
                        Polyline(
                          points: [
                            LatLng(edge.start.latitude, edge.start.longitude),
                            LatLng(edge.end.latitude, edge.end.longitude),
                          ],
                          color: scheme.error,
                          strokeWidth: 7,
                          strokeCap: StrokeCap.round,
                        ),
                    ],
                  ),
                AnimatedBuilder(
                  animation: _routeCtrl,
                  builder: (context, _) {
                    final points = _drawnRoute();
                    if (points.length < 2) return const SizedBox.shrink();
                    return PolylineLayer(
                      polylines: [
                        Polyline(
                          points: points,
                          color: Colors.white,
                          strokeWidth: 11,
                          strokeCap: StrokeCap.round,
                          strokeJoin: StrokeJoin.round,
                        ),
                        Polyline(
                          points: points,
                          color: scheme.primary,
                          strokeWidth: 6,
                          strokeCap: StrokeCap.round,
                          strokeJoin: StrokeJoin.round,
                        ),
                      ],
                    );
                  },
                ),
                MarkerLayer(markers: markers),
              ],
            ),
          ),
        ),

        // Top left: things the resident needs to know or do.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.md, Space.sm, 72, 0), // room for the buttons at right
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _MapSearchBar(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SearchScreen(),
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                  if (_pickingStart)
                    MapNotice(
                      icon: Icons.touch_app_rounded,
                      message: _gps == null && _chosenStart == null
                          ? 'We cannot find you. Tap the map where you are.'
                          : 'Tap the map where you are.',
                      actionLabel: 'Cancel',
                      onAction: _cancelPickStart,
                    ),
                  if (_notice != null) ...[
                    if (_pickingStart) const SizedBox(height: Space.sm),
                    MapNotice(
                      icon: _noticeIsWarning
                          ? Icons.warning_amber_rounded
                          : Icons.info_rounded,
                      isWarning: _noticeIsWarning,
                      message: _notice!,
                      onDismiss: _dismissNotice,
                    ),
                  ],
                  if (blocked.isNotEmpty) ...[
                    const SizedBox(height: Space.sm),
                    StatusChip(
                      tone: StatusTone.blocked,
                      label: roads.blockedRoadCount == 1
                          ? '1 road closed by MDRRMO'
                          : '${roads.blockedRoadCount} roads closed by MDRRMO',
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),

        // Top right: map buttons, all 48dp with tooltips.
        Positioned(
          top: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, Space.sm, Space.md, 0),
              child: Column(
                children: [
                  MapRailButton(
                    icon: Icons.add_rounded,
                    tooltip: 'Zoom in',
                    onPressed: () => _zoomBy(1),
                  ),
                  const SizedBox(height: Space.sm),
                  MapRailButton(
                    icon: Icons.remove_rounded,
                    tooltip: 'Zoom out',
                    onPressed: () => _zoomBy(-1),
                  ),
                  const SizedBox(height: Space.sm),
                  MapRailButton(
                    icon: Icons.my_location_rounded,
                    tooltip: 'Show my location',
                    onPressed: _recenter,
                  ),
                  const SizedBox(height: Space.sm),
                  MapRailButton(
                    icon: Icons.filter_center_focus_rounded,
                    tooltip: 'Recenter on ${AreaConfig.current.shortName}',
                    onPressed: _recenterArea,
                  ),
                  const SizedBox(height: Space.sm),
                  MapRailButton(
                    icon: Icons.layers_rounded,
                    tooltip: 'Map style and legend',
                    onPressed: _showLayers,
                  ),
                ],
              ),
            ),
          ),
        ),

        // Bottom: where the flow happens.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: kMaxContentWidth),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                      Space.md, 0, Space.md, Space.md),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.surface.withValues(alpha: 0.85),
                            borderRadius: Radii.smAll,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: Space.sm, vertical: 2),
                            child: Text(
                              _basemap.attribution,
                              style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w400),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: Space.xs),
                      RouteCard(
                        phase: _phase,
                        targetName: _target?.name,
                        center: liveCenter,
                        meters: route?.meters,
                        minutes: minutes,
                        paceLabel: _paceLabel(settings.travelMode),
                        maxHeight: media.size.height * 0.5,
                        onNearest: _routeToNearest,
                        onChoose: _showPicker,
                        onCancel: _onCancel,
                        idleExtra: LocationBanner(
                          secondaryLabel: 'Set my location on the map',
                          onSecondary: _beginPickStart,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The current record of the center being routed to, so its capacity meter
  /// follows changes an admin makes while the resident is walking.
  EvacuationCenter? _liveCenter(DatabaseProvider db) {
    final target = _target?.center;
    if (target == null) return null;
    for (final c in db.evacuationCenters) {
      if (c.centerId == target.centerId) return c;
    }
    return target;
  }
}

/// A floating rounded search field over the map, the shape people expect
/// from a maps app. Tapping opens the search screen, which owns the field.
class _MapSearchBar extends StatelessWidget {
  const _MapSearchBar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Semantics(
      button: true,
      label: 'Search evacuation centers, places and streets',
      excludeSemantics: true,
      child: Material(
        color: scheme.surface,
        elevation: 3,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: Space.lg, vertical: Space.md),
            child: Row(
              children: [
                Icon(Icons.search_rounded,
                    size: 20, color: scheme.onSurfaceVariant),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    'Search ${AreaConfig.current.shortName}',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MapLoading extends StatelessWidget {
  const _MapLoading();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: Space.lg),
          Text('Loading the Janiuay road network…',
              style: theme.textTheme.titleSmall),
          const SizedBox(height: Space.xs),
          Text(
            'It is stored on this phone.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
