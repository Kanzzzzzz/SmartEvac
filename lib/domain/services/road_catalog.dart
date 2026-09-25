import 'package:latlong2/latlong.dart';

import '../../data/models/landmark.dart';
import '../../data/models/road_edge.dart';
import '../../data/models/road_way.dart';

/// A road the MDRRMO can open or close: its name, a line of detail to tell
/// same-named roads apart, and the graph edges a status change applies to.
/// The current status is not stored here; it lives in `RoadStatusProvider`.
class RoadEntry {
  const RoadEntry({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.edges,
    required this.isMajor,
  });

  final String id;
  final String name;
  final String subtitle;
  final List<RoadEdge> edges;
  final bool isMajor;
}

/// Lists the named ways of the road network for the admin dashboard, in the
/// order they arrive (by name, then file order). A name that appears on more
/// than one way gets "segment n of m", and every road says how long it is and
/// which landmark it is nearest to.
List<RoadEntry> buildRoadCatalog(
  List<RoadWay> ways,
  List<Landmark> landmarks,
) {
  final perName = <String, int>{};
  for (final w in ways) {
    perName[w.name] = (perName[w.name] ?? 0) + 1;
  }
  final seen = <String, int>{};

  return [
    for (final w in ways)
      () {
        final n = seen[w.name] = (seen[w.name] ?? 0) + 1;
        final total = perName[w.name]!;
        return RoadEntry(
          id: w.id,
          name: w.name,
          subtitle: _describe(
            w,
            landmarks,
            segment: total > 1 ? 'segment $n of $total' : null,
          ),
          edges: w.edges,
          isMajor: w.isMajor,
        );
      }(),
  ];
}

String _describe(RoadWay way, List<Landmark> landmarks, {String? segment}) {
  final km = (way.lengthMeters / 1000)
      .toStringAsFixed(way.lengthMeters >= 1000 ? 1 : 2);
  final parts = <String>[?segment, '$km km', way.highway];

  const distance = Distance();
  Landmark? nearest;
  var best = double.infinity;
  for (final l in landmarks) {
    final d = distance.as(LengthUnit.Meter, way.midpoint, l.position);
    if (d < best) {
      best = d;
      nearest = l;
    }
  }
  if (nearest != null) parts.add('near ${nearest.name}');
  return parts.join(' · ');
}
