import 'package:flutter/material.dart';

import '../../../data/models/evacuation_center.dart';
import '../../../domain/services/center_ranking.dart';
import '../../format.dart';
import '../../theme/status_colors.dart';
import '../../theme/tokens.dart';
import '../../widgets/capacity_meter.dart';
import '../../widgets/center_photo.dart';
import '../../widgets/state_views.dart';
import '../../widgets/status_chip.dart';

/// Width of one card. Narrow enough that the next one peeks in, which is what
/// tells people the row scrolls.
const double _cardWidth = 260;
const double _photoHeight = 108;

/// The nearest open centers as a horizontal row of cards.
///
/// Only centers that can actually take people are passed in, so every card
/// here is somewhere a resident can be sent right now.
class NearestCenters extends StatelessWidget {
  const NearestCenters({
    super.key,
    required this.ranked,
    required this.onRoute,
    this.isLoading = false,
    this.maxCards = 6,
  });

  final List<RankedCenter> ranked;
  final ValueChanged<EvacuationCenter> onRoute;
  final bool isLoading;
  final int maxCards;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (isLoading) {
      return const _Row(children: [_SkeletonCard(), _SkeletonCard()]);
    }
    if (ranked.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const StatusChip(tone: StatusTone.full, label: 'None open'),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                'No center is accepting evacuees right now. Follow '
                'instructions from the MDRRMO.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      );
    }

    final shown = ranked.take(maxCards).toList();
    return _Row(
      children: [
        for (final item in shown)
          _CenterCard(
            center: item.center,
            distanceMeters: item.distanceMeters,
            onRoute: () => onRoute(item.center),
          ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) const SizedBox(width: Space.md),
            child,
          ],
        ],
      ),
    );
  }
}

class _CenterCard extends StatelessWidget {
  const _CenterCard({
    required this.center,
    required this.distanceMeters,
    required this.onRoute,
  });

  final EvacuationCenter center;
  final double? distanceMeters;
  final VoidCallback onRoute;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final away =
        distanceMeters == null ? null : '${formatDistance(distanceMeters!)} away';

    return Semantics(
      container: true,
      label: [
        center.centerName,
        labelForCenter(center),
        ?away,
        '${center.currentOccupancy} of ${center.maxCapacity} places taken',
      ].join(', '),
      child: SizedBox(
        width: _cardWidth,
        child: Material(
          color: scheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: Radii.lgAll,
            side: BorderSide(color: scheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                children: [
                  CenterPhoto(
                    centerName: center.centerName,
                    width: _cardWidth,
                    height: _photoHeight,
                  ),
                  Positioned(
                    top: Space.sm,
                    left: Space.sm,
                    child: ExcludeSemantics(
                      child: StatusChip(
                        tone: toneForCenter(center),
                        label: labelForCenter(center),
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.all(Space.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      center.centerName,
                      style: theme.textTheme.titleSmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (away != null) ...[
                      const SizedBox(height: Space.xs),
                      Row(
                        children: [
                          Icon(Icons.near_me_rounded,
                              size: 14, color: scheme.onSurfaceVariant),
                          const SizedBox(width: Space.xs),
                          Flexible(
                            child: Text(
                              away,
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: Space.md),
                    ExcludeSemantics(
                      child: CapacityMeter(
                        current: center.currentOccupancy,
                        max: center.maxCapacity,
                        showNumbers: false,
                      ),
                    ),
                    const SizedBox(height: Space.xs),
                    Text(
                      '${center.currentOccupancy} of ${center.maxCapacity} '
                      'places taken',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: Space.md),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed: onRoute,
                        icon: const Icon(Icons.directions_walk_rounded),
                        label: const Text('Get route'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: _cardWidth,
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: Radii.lgAll,
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            LoadingSkeleton(height: _photoHeight, radius: 0),
            Padding(
              padding: EdgeInsets.all(Space.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LoadingSkeleton(height: 18, width: 170),
                  SizedBox(height: Space.sm),
                  LoadingSkeleton(height: 10),
                  SizedBox(height: Space.md),
                  LoadingSkeleton(height: 40),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
