import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../domain/services/location_service.dart';

/// The user's last known position and whether location is usable. Home and
/// Centers read it to show distances. It never invents a position: when
/// location is off or denied, [position] stays null and [status] says why.
class UserLocationProvider extends ChangeNotifier {
  UserLocationProvider({LocationSource? source})
      : _source = source ?? const GeolocatorLocationSource();

  final LocationSource _source;

  LocationStatus _status = LocationStatus.unknown;
  LatLng? _position;
  DateTime? _updatedAt;
  bool _isRefreshing = false;

  LocationStatus get status => _status;
  LatLng? get position => _position;
  DateTime? get updatedAt => _updatedAt;
  bool get isRefreshing => _isRefreshing;

  /// True when there is a position to measure distances from.
  bool get hasPosition => _position != null;

  /// Whether asking again could help: permission was not permanently refused.
  bool get canRequestPermission => _status != LocationStatus.permissionBlocked;

  /// Re-checks permission and reads the position. With [requestPermission] the
  /// system dialog is shown when the user has not decided yet. With
  /// [readPosition] false only the permission state is updated, which returns
  /// quickly instead of waiting for a GPS fix.
  Future<void> refresh({
    bool requestPermission = false,
    bool readPosition = true,
  }) async {
    if (_isRefreshing) return;
    _isRefreshing = true;
    notifyListeners();
    try {
      final status = await _source.check(requestPermission: requestPermission);
      _status = status;
      if (status == LocationStatus.ready && readPosition) {
        final position = await _source.currentPosition();
        if (position != null) {
          _position = position;
          _updatedAt = DateTime.now();
        } else {
          _status = LocationStatus.unavailable;
        }
      }
    } finally {
      _isRefreshing = false;
      notifyListeners();
    }
  }

  /// Reads a position with its accuracy and the time of the fix, asking for
  /// permission when it has not been decided. Returns null, and leaves
  /// [status] saying why, when there is no fix; it never makes one up. Shares
  /// what it reads with [position] so Home and the map stay in step.
  Future<GpsFix?> readGpsFix({bool requestPermission = true}) async {
    final status = await _source.check(requestPermission: requestPermission);
    _status = status;
    GpsFix? fix;
    if (status == LocationStatus.ready) {
      fix = await _source.currentFix();
      if (fix != null) {
        _position = fix.position;
        _updatedAt = DateTime.now();
      } else {
        _status = LocationStatus.unavailable;
      }
    }
    notifyListeners();
    return fix;
  }

  /// Live readings while the user moves (used by the map while routing).
  Stream<LocationFix> watch() => _source.updates();

  Future<void> openSettings() => _source.openSettings();
  Future<void> openLocationSettings() => _source.openLocationSettings();

  /// Lets the map share the fix it already has, so Home and Centers stay in
  /// step with it without a second GPS read.
  void updateFromMap(LatLng position) {
    _position = position;
    _updatedAt = DateTime.now();
    _status = LocationStatus.ready;
    notifyListeners();
  }
}
