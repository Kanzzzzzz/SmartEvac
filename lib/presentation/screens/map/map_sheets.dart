import 'package:flutter/material.dart';

import '../../../data/models/evacuation_center.dart';
import '../../../domain/services/center_ranking.dart';
import '../../format.dart';
import '../../theme/tokens.dart';
import '../../widgets/capacity_meter.dart';
import '../../widgets/center_card.dart';
import '../../widgets/status_chip.dart';

/// Details of one center, opened from its pin. Offers a route when the center
/// can take people, and the nearest open one when it cannot.
class CenterDetailSheet extends StatelessWidget {
  const CenterDetailSheet({
    super.key,
    required this.center,
    required this.onRoute,
    required this.onRouteNearest,
    this.distanceMeters,
  });

  final EvacuationCenter center;
  final double? distanceMeters;
  final VoidCallback onRoute;
  final VoidCallback onRouteNearest;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final available = center.isAvailable;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
            Space.xl, Space.xs, Space.xl, Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(center.centerName, style: theme.textTheme.titleLarge),
            ),
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.md,
              runSpacing: Space.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusChip(
                  tone: toneForCenter(center),
                  label: labelForCenter(center),
                ),
                if (distanceMeters != null)
                  Text(
                    '${formatDistance(distanceMeters!)} from you (straight line)',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
            const SizedBox(height: Space.lg),
            CapacityMeter(
              current: center.currentOccupancy,
              max: center.maxCapacity,
            ),
            const SizedBox(height: Space.xl),
            if (available)
              FilledButton.icon(
                onPressed: onRoute,
                icon: const Icon(Icons.directions_walk_rounded),
                label: const Text('Route here'),
              )
            else ...[
              Text(
                center.currentStatus == CenterStatus.closed
                    ? 'This center is closed and is not accepting evacuees.'
                    : 'This center is at capacity and is not accepting more '
                        'evacuees.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: Space.lg),
              FilledButton.icon(
                onPressed: onRouteNearest,
                icon: const Icon(Icons.shield_rounded),
                label: const Text('Route to nearest open center'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// List of every center, nearest first, for choosing a destination without
/// touching the map.
class CenterPickerSheet extends StatelessWidget {
  const CenterPickerSheet({
    super.key,
    required this.ranked,
    required this.onPick,
  });

  final List<RankedCenter> ranked;
  final ValueChanged<EvacuationCenter> onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, controller) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                Space.xl, Space.xs, Space.xl, Space.md),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                header: true,
                child:
                    Text('Choose a center', style: theme.textTheme.titleLarge),
              ),
            ),
          ),
          Expanded(
            child: ranked.isEmpty
                ? Center(
                    child: Text('No evacuation centers yet.',
                        style: theme.textTheme.bodyMedium),
                  )
                : ListView.separated(
                    controller: controller,
                    padding: const EdgeInsets.fromLTRB(
                        Space.lg, 0, Space.lg, Space.xl),
                    itemCount: ranked.length,
                    separatorBuilder: (_, _) => const SizedBox(height: Space.md),
                    itemBuilder: (context, i) => CenterCard(
                      center: ranked[i].center,
                      distanceMeters: ranked[i].distanceMeters,
                      onRoute: () => onPick(ranked[i].center),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
