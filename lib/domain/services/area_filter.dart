import 'package:latlong2/latlong.dart';

import '../../config/area_config.dart';
import '../../data/models/evacuation_center.dart';

/// Evacuation centers split by whether they fall inside the covered area.
///
/// Nothing is thrown away: the MVP shows [inside], and [outside] is still
/// counted so the app can say out loud how many centers it is not showing.
/// Hiding a usable shelter from someone in danger is a real risk, so it is
/// never done silently.
class AreaSplit {
  const AreaSplit({required this.inside, required this.outside});

  final List<EvacuationCenter> inside;
  final List<EvacuationCenter> outside;

  /// What the app should actually list, honouring
  /// [AreaConfig.showPlacesOutside].
  List<EvacuationCenter> get visible =>
      AreaConfig.current.showPlacesOutside ? [...inside, ...outside] : inside;

  /// How many centers are being withheld. Zero when none are hidden.
  int get hiddenCount =>
      AreaConfig.current.showPlacesOutside ? 0 : outside.length;
}

/// Splits [centers] against [AreaConfig.current]. Non-shelters are dropped
/// first, so nothing downstream (lists, counts, map markers, routing targets)
/// can see one.
///
/// A center whose position is unknown is treated as inside, so a missing
/// coordinate never makes a shelter disappear.
AreaSplit splitByArea(
  List<EvacuationCenter> centers,
  LatLng? Function(EvacuationCenter center) positionOf,
) {
  final area = AreaConfig.current;
  final inside = <EvacuationCenter>[];
  final outside = <EvacuationCenter>[];
  for (final center in centers.shelters) {
    final position = positionOf(center);
    if (position == null || area.contains(position)) {
      inside.add(center);
    } else {
      outside.add(center);
    }
  }
  return AreaSplit(inside: inside, outside: outside);
}
