import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../data/models/evacuation_center.dart';

/// The tabs of the main navigation, in display order.
enum AppTab { home, map, centers, prepare, more }

/// A request for the map to do something as soon as it is shown.
@immutable
class MapRequest {
  const MapRequest._({
    required this.id,
    required this.autoRoute,
    this.center,
    this.lookAt,
    this.label,
  });

  /// Unique per request, so the map can tell a new request from one it has
  /// already handled.
  final int id;

  /// Route to the nearest open center.
  final bool autoRoute;

  /// Route to this specific center.
  final EvacuationCenter? center;

  /// Move the camera here without planning a route. Used by search when the
  /// result is a landmark or a street rather than a center.
  final LatLng? lookAt;

  /// What to call [lookAt] on screen.
  final String? label;
}

/// Which tab is showing, and what any screen wants the map to do next. Screens
/// call [showMap] instead of pushing a second map on top of the navigation.
class ShellController extends ChangeNotifier {
  AppTab _tab = AppTab.home;
  MapRequest? _pendingMapRequest;
  int _requestSeq = 0;

  AppTab get tab => _tab;
  MapRequest? get pendingMapRequest => _pendingMapRequest;

  void select(AppTab tab) {
    if (tab == _tab) return;
    _tab = tab;
    notifyListeners();
  }

  /// Switches to the map. With [autoRoute] the map routes to the nearest open
  /// center; with [center] it routes to that one.
  void showMap({bool autoRoute = false, EvacuationCenter? center}) {
    if (autoRoute || center != null) {
      _pendingMapRequest = MapRequest._(
        id: ++_requestSeq,
        autoRoute: autoRoute,
        center: center,
      );
    }
    _tab = AppTab.map;
    notifyListeners();
  }

  /// Switches to the map and looks at [point], without planning a route.
  void showMapAt(LatLng point, {String? label}) {
    _pendingMapRequest = MapRequest._(
      id: ++_requestSeq,
      autoRoute: false,
      lookAt: point,
      label: label,
    );
    _tab = AppTab.map;
    notifyListeners();
  }

  /// Called by the map once it has started handling the pending request.
  MapRequest? takeMapRequest() {
    final request = _pendingMapRequest;
    _pendingMapRequest = null;
    return request;
  }
}
