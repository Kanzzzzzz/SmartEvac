import 'package:flutter/material.dart';

import '../../data/models/evacuation_center.dart';
import '../state/road_status_provider.dart';
import '../theme/status_colors.dart';
import '../theme/tokens.dart';

StatusTone toneForRoad(RoadStatus status) => switch (status) {
      RoadStatus.open => StatusTone.open,
      RoadStatus.blocked => StatusTone.blocked,
      RoadStatus.flooded => StatusTone.flooded,
      RoadStatus.damaged => StatusTone.damaged,
    };

String labelForRoad(RoadStatus status) => switch (status) {
      RoadStatus.open => 'Open',
      RoadStatus.blocked => 'Blocked',
      RoadStatus.flooded => 'Flooded',
      RoadStatus.damaged => 'Damaged',
    };

/// Tone for a center, derived from what a resident cares about: can I go
/// there? An Open center that has reached capacity reads as Full even if its
/// stored status was not flipped yet.
StatusTone toneForCenter(EvacuationCenter center) {
  if (center.currentStatus == CenterStatus.closed) return StatusTone.closed;
  if (center.currentStatus == CenterStatus.full || center.isAtCapacity) {
    return StatusTone.full;
  }
  return StatusTone.open;
}

/// Label shown for [center]: "Open", "Full" or "Closed".
String labelForCenter(EvacuationCenter center) =>
    switch (toneForCenter(center)) {
      StatusTone.closed => CenterStatus.closed,
      StatusTone.full => CenterStatus.full,
      _ => CenterStatus.open,
    };

/// A small pill with an icon and a text label, so the state is readable
/// without relying on color.
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.tone,
    required this.label,
    this.icon,
  });

  final StatusTone tone;
  final String label;

  /// Overrides the default icon for [tone].
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = StatusColors.of(context).tone(tone);
    final style = Theme.of(context)
        .textTheme
        .labelMedium
        ?.copyWith(color: colors.foreground);

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.background,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.md,
          vertical: Space.xs + 2,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon ?? tone.icon, size: 16, color: colors.foreground),
            const SizedBox(width: Space.xs + 2),
            Flexible(child: Text(label, style: style)),
          ],
        ),
      ),
    );
  }
}
