import 'package:flutter/material.dart';

import '../theme/status_colors.dart';
import '../theme/tokens.dart';

/// Occupancy of a center: a bar plus the numbers in text. The bar fills with
/// an animation when the value changes and never carries meaning alone.
class CapacityMeter extends StatelessWidget {
  const CapacityMeter({
    super.key,
    required this.current,
    required this.max,
    this.tone,
    this.showNumbers = true,
  });

  final int current;
  final int max;

  /// Fill color. Defaults to a tone based on how full the center is.
  final StatusTone? tone;
  final bool showNumbers;

  double get _ratio => max <= 0 ? 1 : (current / max).clamp(0.0, 1.0);

  StatusTone get _autoTone {
    if (_ratio >= 1) return StatusTone.full;
    if (_ratio >= 0.85) return StatusTone.warning;
    return StatusTone.open;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = StatusColors.of(context).tone(tone ?? _autoTone);
    final percent = (_ratio * 100).round();

    return Semantics(
      label: 'Occupancy',
      value: '$current of $max people, $percent percent full',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showNumbers)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs + 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '$current',
                            style: theme.textTheme.titleSmall,
                          ),
                          TextSpan(
                            text: ' / $max people',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Text(
                    '$percent%',
                    style: theme.textTheme.labelMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ClipRRect(
            borderRadius: Radii.smAll,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: _ratio),
              duration: Motion.of(context, Motion.slow),
              curve: Motion.enter,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 10,
                color: colors.foreground,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
