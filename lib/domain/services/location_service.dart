import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Why the app can or cannot know where the user is.
enum LocationStatus {
  /// Not checked yet.
  unknown,

  /// Permission granted, location services on.
  ready,

  /// Permission not granted yet; it can still be requested.
  permissionDenied,

  /// Permission refused for good; only the system settings can change it.
  permissionBlocked,

  /// Location services are switched off on the phone.
  serviceOff,

  /// Allowed, but no position could be read (no signal, timeout, error).
  unavailable,
}

/// A position reading with the direction of travel when the phone knows it.
class LocationFix {
  const LocationFix(this.position, {this.headingDegrees});

  final LatLng position;

  /// Compass heading, 0-360, or null when standing still or unknown.
  final double? headingDegrees;
}

/// A position with what the phone knows about how good it is: the accuracy
/// radius and when the fix was taken. A help request sends both, so the
/// MDRRMO can judge how far to trust it.
class GpsFix {
  const GpsFix(this.position, {this.accuracyM, this.time});

  final LatLng position;

  /// Accuracy radius in meters, or null when the phone did not say.
  final double? accuracyM;

  /// When the fix was taken, which can be well before it is read (a cached
  /// last-known position). Null when the phone did not say.
  final DateTime? time;
}

/// Where the app reads the user's position from. A seam so screens can be
/// tested without a device.
abstract class LocationSource {
  /// Current permission and service state. With [requestPermission] the system
  /// permission dialog is shown if permission has not been decided yet.
  Future<LocationStatus> check({required bool requestPermission});

  /// The freshest position available, or null.
  Future<LatLng?> currentPosition();

  /// Like [currentPosition], with the fix's accuracy and time. A last-known
  /// fix older than [maxAge] is only used when no fresh one can be had, and its
  /// [GpsFix.time] says how old it is.
  Future<GpsFix?> currentFix({Duration maxAge = const Duration(minutes: 1)});

  /// Live readings while the user moves. Only meaningful once [check] reports
  /// [LocationStatus.ready]; errors are swallowed so listeners never crash.
  Stream<LocationFix> updates();

  /// Opens the app's system settings page, where permission can be allowed.
  Future<void> openSettings();

  /// Opens the system page where location services can be switched on.
  Future<void> openLocationSettings();
}

/// [LocationSource] backed by the `geolocator` plugin. Uses the same settings
/// as the map (Android LocationManager, 15 s fix timeout).
class GeolocatorLocationSource implements LocationSource {
  const GeolocatorLocationSource();

  @override
  Future<LocationStatus> check({required bool requestPermission}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return LocationStatus.serviceOff;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }
      return switch (permission) {
        LocationPermission.denied ||
        LocationPermission.unableToDetermine =>
          LocationStatus.permissionDenied,
        LocationPermission.deniedForever => LocationStatus.permissionBlocked,
        _ => LocationStatus.ready,
      };
    } catch (_) {
      return LocationStatus.unavailable;
    }
  }

  @override
  Future<LatLng?> currentPosition() async {
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) return LatLng(last.latitude, last.longitude);
    } catch (_) {
      // Fall through to a fresh fix.
    }
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.high,
          forceLocationManager: true,
        ),
      ).timeout(const Duration(seconds: 15));
      return LatLng(position.latitude, position.longitude);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<GpsFix?> currentFix(
      {Duration maxAge = const Duration(minutes: 1)}) async {
    GpsFix fix(Position p) => GpsFix(
          LatLng(p.latitude, p.longitude),
          accuracyM: p.accuracy,
          time: p.timestamp,
        );

    Position? last;
    try {
      last = await Geolocator.getLastKnownPosition();
    } catch (_) {
      // Fall through to a fresh fix.
    }
    if (last != null &&
        DateTime.now().difference(last.timestamp).abs() <= maxAge) {
      return fix(last);
    }
    try {
      final fresh = await Geolocator.getCurrentPosition(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.high,
          forceLocationManager: true,
        ),
      ).timeout(const Duration(seconds: 15));
      return fix(fresh);
    } catch (_) {
      // An old position, with its real time, beats none: the person sees its
      // age and decides.
      return last == null ? null : fix(last);
    }
  }

  @override
  Stream<LocationFix> updates() {
    return Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
        forceLocationManager: true,
      ),
    )
        .map((p) => LocationFix(
              LatLng(p.latitude, p.longitude),
              // Heading is only meaningful while moving.
              headingDegrees:
                  (p.speed > 0.5 && p.heading > 0) ? p.heading : null,
            ))
        .handleError((Object _) {});
  }

  @override
  Future<void> openSettings() async {
    try {
      await Geolocator.openAppSettings();
    } catch (_) {}
  }

  @override
  Future<void> openLocationSettings() async {
    try {
      await Geolocator.openLocationSettings();
    } catch (_) {}
  }
}
