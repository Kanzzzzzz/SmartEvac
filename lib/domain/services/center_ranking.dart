import 'package:latlong2/latlong.dart';

import '../../data/models/evacuation_center.dart';

/// A center with its straight-line distance from the user, when known.
class RankedCenter {
  const RankedCenter(this.center, this.distanceMeters);

  final EvacuationCenter center;

  /// Null when the user's or the center's position is unknown.
  final double? distanceMeters;
}

/// Orders [centers] for a resident who needs shelter. Non-shelters are dropped
/// first, whatever the caller passed in (see [ShelterFilter.shelters]):
///
/// 1. Centers that can take people ([EvacuationCenter.isAvailable]) come first,
///    Full and Closed ones after them.
/// 2. Within each group, nearest first when distances are known; centers
///    without a distance follow, sorted by name so the order is stable.
///
/// Distances are straight-line and only used for ranking and display. Routing
/// itself always uses the road network.
List<RankedCenter> rankCenters(
  List<EvacuationCenter> centers, {
  required LatLng? from,
  required LatLng? Function(EvacuationCenter center) positionOf,
  bool onlyAvailable = false,
}) {
  const distance = Distance();
  final ranked = <RankedCenter>[];
  for (final center in centers.shelters) {
    if (onlyAvailable && !center.isAvailable) continue;
    final position = positionOf(center);
    final meters = (from != null && position != null)
        ? distance.as(LengthUnit.Meter, from, position)
        : null;
    ranked.add(RankedCenter(center, meters));
  }

  ranked.sort((a, b) {
    final byAvailability = (b.center.isAvailable ? 1 : 0)
        .compareTo(a.center.isAvailable ? 1 : 0);
    if (byAvailability != 0) return byAvailability;

    final da = a.distanceMeters;
    final db = b.distanceMeters;
    if (da != null && db != null) {
      final byDistance = da.compareTo(db);
      if (byDistance != 0) return byDistance;
    } else if (da != null) {
      return -1;
    } else if (db != null) {
      return 1;
    }
    return a.center.centerName
        .toLowerCase()
        .compareTo(b.center.centerName.toLowerCase());
  });
  return ranked;
}
