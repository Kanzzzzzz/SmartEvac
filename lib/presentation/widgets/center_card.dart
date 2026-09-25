import 'package:flutter/material.dart';

import '../../data/models/evacuation_center.dart';
import '../format.dart';
import '../theme/tokens.dart';
import 'app_card.dart';
import 'capacity_meter.dart';
import 'status_chip.dart';

/// One evacuation center: name, whether it can take people, how far it is and
/// how full it is. Used on Home (compact, the whole card is the button) and in
/// the Centers list (full, with a route button).
class CenterCard extends StatelessWidget {
  const CenterCard({
    super.key,
    required this.center,
    this.distanceMeters,
    this.onRoute,
    this.compact = false,
  });

  final EvacuationCenter center;

  /// Straight-line distance from the user, when their position is known.
  final double? distanceMeters;

  /// Routes the user to this center. Ignored when the center cannot take
  /// people.
  final VoidCallback? onRoute;
  final bool compact;

  String get _spokenSummary {
    final parts = <String>[
      center.centerName,
      labelForCenter(center),
      if (distanceMeters != null) '${formatDistance(distanceMeters!)} away',
      '${center.currentOccupancy} of ${center.maxCapacity} people',
    ];
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final available = center.isAvailable;
    final tappable = compact && available && onRoute != null;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: Radii.mdAll,
              ),
              child: Icon(Icons.night_shelter_rounded,
                  color: scheme.onPrimaryContainer),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: Space.xs),
                child: Text(
                  center.centerName,
                  style: theme.textTheme.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (tappable)
              Padding(
                padding: const EdgeInsets.only(top: Space.sm),
                child: Icon(Icons.chevron_right_rounded,
                    color: scheme.onSurfaceVariant),
              ),
          ],
        ),
        const SizedBox(height: Space.md),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            StatusChip(
              tone: toneForCenter(center),
              label: labelForCenter(center),
            ),
            if (distanceMeters != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.near_me_rounded,
                      size: 16, color: scheme.onSurfaceVariant),
                  const SizedBox(width: Space.xs),
                  Flexible(
                    child: Text(
                      '${formatDistance(distanceMeters!)} away',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: Space.md),
        CapacityMeter(
          current: center.currentOccupancy,
          max: center.maxCapacity,
        ),
        if (!compact) ...[
          const SizedBox(height: Space.lg),
          if (available && onRoute != null)
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: onRoute,
                icon: const Icon(Icons.directions_walk_rounded),
                label: Text('Route to ${center.centerName}',
                    maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
            )
          else if (!available)
            Row(
              children: [
                Icon(Icons.info_outline_rounded,
                    size: 20, color: scheme.onSurfaceVariant),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    center.currentStatus == CenterStatus.closed
                        ? 'Closed. Not accepting evacuees.'
                        : 'At capacity. Not accepting more evacuees.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
        ],
      ],
    );

    return AppCard(
      onTap: tappable ? onRoute : null,
      semanticLabel: compact ? _spokenSummary : null,
      child: body,
    );
  }
}
