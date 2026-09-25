import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/content_provider.dart';
import '../state/preparedness_provider.dart';
import '../theme/tokens.dart';
import 'app_card.dart';
import 'progress_ring.dart';

/// How ready the household is, with the one next thing to do. Tapping it (when
/// [onTap] is set) opens the Prepare tab.
class ReadinessCard extends StatelessWidget {
  const ReadinessCard({super.key, this.onTap});

  final VoidCallback? onTap;

  static String nextStepText(ReadinessStep? step) => switch (step) {
        ReadinessStep.goBag => 'Next: pack your go-bag',
        ReadinessStep.familyPlan => 'Next: make your family plan',
        ReadinessStep.hazardGuide => 'Next: read a hazard guide',
        ReadinessStep.nearestCenter => 'Next: look at your nearest center',
        null => 'You are ready. Check your go-bag every few months.',
      };

  @override
  Widget build(BuildContext context) {
    final guides = context.watch<ContentProvider>().guides;
    if (guides == null) return const SizedBox.shrink();
    final prep = context.watch<PreparednessProvider>();
    final theme = Theme.of(context);

    final ids = guides.goBag.map((g) => g.id).toList();
    final value = prep.readiness(ids);
    final step = prep.nextStep(ids);

    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          ProgressRing(
            value: value,
            semanticLabel: 'Household readiness',
          ),
          const SizedBox(width: Space.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Your readiness', style: theme.textTheme.titleMedium),
                const SizedBox(height: Space.xs),
                Text(
                  nextStepText(step),
                  style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (onTap != null)
            Icon(Icons.chevron_right_rounded,
                color: theme.colorScheme.onSurfaceVariant),
        ],
      ),
    );
  }
}
