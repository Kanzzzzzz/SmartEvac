import 'package:latlong2/latlong.dart';

import 'road_edge.dart';

/// A named road (an OpenStreetMap "way") that an admin can open or close.
///
/// Only ways that carry a `name` in the GeoJSON are addressable from the
/// dashboard; unnamed alleys and tracks stay part of the routing graph but
/// cannot be blocked individually.
class RoadWay {
  /// Stable identifier: the OSM `@id` when present, otherwise a positional id.
  final String id;
  final String name;

  /// OSM `highway` classification, e.g. `primary`, `tertiary`.
  final String highway;

  /// Forward edges of this way. Each edge's [RoadEdge.reverse] is the
  /// opposite direction, so these are enough to block the way both ways.
  final List<RoadEdge> edges;

  final double lengthMeters;

  /// A point roughly in the middle of the way, used to describe where it is.
  final LatLng midpoint;

  const RoadWay({
    required this.id,
    required this.name,
    required this.highway,
    required this.edges,
    required this.lengthMeters,
    required this.midpoint,
  });

  bool get isMajor =>
      highway == 'trunk' || highway == 'primary' || highway == 'secondary';
}
