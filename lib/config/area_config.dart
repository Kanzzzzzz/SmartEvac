import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// The single place that defines which area SmartEvac covers.
///
/// The MVP is limited to the town proper (Poblacion) on the panel's advice.
/// To cover the whole municipality later, replace [current] with
/// [AreaConfig.janiuay] — that one line is the entire change.
///
/// ## Where these numbers come from
///
/// OpenStreetMap has **no boundary polygon** for Poblacion, Janiuay: the only
/// feature is a `place=suburb` **node** (OSM node 8292536127) at
/// 10.9500504, 122.5028526. The bounding box Nominatim returns for it is a
/// synthetic +/-0.02 degrees around the point, not a surveyed boundary, so it
/// is not used here.
///
/// The box below is therefore an explicit, documented approximation: a
/// 1.25 km half-width square around that node. It was chosen by measuring the
/// bundled data — it contains the tight cluster of town-proper evacuation
/// centers plus Janiuay National Comprehensive High School, and about 5% of
/// the road network's vertices.
///
/// To replace it with a surveyed boundary, get the barangay polygon from
/// PhilGIS (https://philgis.org) or the PSA and set [bounds] to its extent.
class AreaConfig {
  const AreaConfig({
    required this.name,
    required this.shortName,
    required this.center,
    required this.halfWidthKm,
    this.defaultZoom = 16,
    this.minZoom = 14,
    this.maxZoom = 18,
    this.showPlacesOutside = false,
  });

  /// Shown wherever the covered area is named, e.g. "Poblacion, Janiuay".
  final String name;

  /// Short form for tight spaces, e.g. a chip or an app bar.
  final String shortName;

  /// Where the map opens and what "Recenter" returns to.
  final LatLng center;

  /// Half the width and height of the covered box, in kilometres.
  final double halfWidthKm;

  final double defaultZoom;

  /// Stops users zooming out past the area into empty, unmapped space.
  final double minZoom;
  final double maxZoom;

  /// Whether places outside the area are still listed, marked as outside.
  ///
  /// False (the MVP default) keeps the app self-consistent: the camera cannot
  /// pan outside the area, so a center out there could not be reached on the
  /// map anyway. Nothing is hidden silently — `AreaNotice` says how many are
  /// left out. Set it to true to list them everywhere instead.
  final bool showPlacesOutside;

  /// The area the MVP covers. Change this one line to expand.
  static const AreaConfig current = poblacion;

  static const AreaConfig poblacion = AreaConfig(
    name: 'Poblacion, Janiuay',
    shortName: 'Poblacion',
    // OSM node 8292536127, place=suburb "Poblacion".
    center: LatLng(10.9500504, 122.5028526),
    halfWidthKm: 1.25,
  );

  /// The whole municipality, for when the MVP expands. The center is the town
  /// proper and the box covers the bundled road network.
  static const AreaConfig janiuay = AreaConfig(
    name: 'Janiuay, Iloilo',
    shortName: 'Janiuay',
    center: LatLng(10.9500504, 122.5028526),
    halfWidthKm: 12,
    defaultZoom: 14,
    minZoom: 11,
  );

  /// Degrees of latitude for [halfWidthKm]. One degree is ~111.32 km.
  double get _halfLat => halfWidthKm / 111.32;

  /// Degrees of longitude for [halfWidthKm], which narrow towards the poles.
  double get _halfLng {
    final shrink =
        math.cos(center.latitude * math.pi / 180).abs().clamp(0.000001, 1.0);
    return halfWidthKm / (111.32 * shrink);
  }

  /// The covered area as map bounds.
  LatLngBounds get bounds => LatLngBounds(
        LatLng(center.latitude - _halfLat, center.longitude - _halfLng),
        LatLng(center.latitude + _halfLat, center.longitude + _halfLng),
      );

  /// A slightly larger box, so the camera can breathe at the edges without
  /// letting the user wander off into unmapped space.
  LatLngBounds get cameraBounds {
    const padding = 1.25;
    return LatLngBounds(
      LatLng(center.latitude - _halfLat * padding,
          center.longitude - _halfLng * padding),
      LatLng(center.latitude + _halfLat * padding,
          center.longitude + _halfLng * padding),
    );
  }

  /// Whether [point] is inside the covered area.
  bool contains(LatLng point) =>
      (point.latitude - center.latitude).abs() <= _halfLat &&
      (point.longitude - center.longitude).abs() <= _halfLng;
}
