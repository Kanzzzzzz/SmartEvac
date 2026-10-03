import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../format.dart';
import '../../state/road_status_provider.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/page_scroll.dart';
import '../../widgets/state_views.dart';
import '../../widgets/status_chip.dart';

/// Active closures: the roads that are not open right now, as the MDRRMO set
/// them on the web dashboard and the phone last synced them. A road that is
/// open is simply not listed. Read-only: nothing here changes a road.
class AdminRoadsTab extends StatelessWidget {
  const AdminRoadsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final roads = context.watch<RoadStatusProvider>();
    final closures = roads.closures;

    final counts = {for (final s in RoadStatus.values) s: 0};
    for (final c in closures) {
      counts[c.status] = counts[c.status]! + 1;
    }

    return PageScroll(
      children: [
        const ScreenTitle(
          title: 'Active closures',
          subtitle: 'Roads that are not open, set by MDRRMO staff on the web '
              'dashboard. Roads not listed are open.',
        ),
        const SizedBox(height: Space.lg),
        if (closures.isEmpty)
          const EmptyState(
            icon: Icons.check_circle_outline_rounded,
            title: 'No active closures',
            message: 'Every road is open.',
          )
        else ...[
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final s in RoadStatus.values)
                if (s != RoadStatus.open && counts[s]! > 0)
                  StatusChip(
                    tone: toneForRoad(s),
                    label: '${counts[s]} ${labelForRoad(s).toLowerCase()}',
                  ),
            ],
          ),
          const SizedBox(height: Space.lg),
          for (final closure in closures)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: _ClosureCard(closure: closure),
            ),
        ],
      ],
    );
  }
}

class _ClosureCard extends StatelessWidget {
  const _ClosureCard({required this.closure});

  final RoadClosure closure;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final reason = closure.reason;

    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(closure.roadName ?? 'Unnamed road',
                    style: theme.textTheme.titleSmall),
                if (reason != null) Text(reason, style: theme.textTheme.bodyMedium),
                Text('Updated ${formatWhen(closure.updatedAt)}', style: muted),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          // Icon and word together: the status is never carried by color alone.
          StatusChip(
            tone: toneForRoad(closure.status),
            label: labelForRoad(closure.status),
          ),
        ],
      ),
    );
  }
}
