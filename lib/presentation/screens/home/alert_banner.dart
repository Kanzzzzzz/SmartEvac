import 'package:flutter/material.dart';

import '../../../data/content/alert_status.dart';
import '../../format.dart';
import '../../theme/status_colors.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// Maps an alert level onto the app's status palette, so the alert colours are
/// the same ones used for center and road states. Red, amber and green are
/// reserved for exactly this kind of meaning.
StatusTone toneForAlert(AlertLevel level) => switch (level) {
      AlertLevel.normal => StatusTone.open,
      AlertLevel.advisory => StatusTone.info,
      AlertLevel.warning => StatusTone.warning,
      AlertLevel.evacuate => StatusTone.critical,
    };

IconData iconForAlert(AlertLevel level) => switch (level) {
      AlertLevel.normal => Icons.check_circle_rounded,
      AlertLevel.advisory => Icons.info_rounded,
      AlertLevel.warning => Icons.warning_amber_rounded,
      AlertLevel.evacuate => Icons.campaign_rounded,
    };

/// "Updated 5 min ago", from the last time this phone heard from the server,
/// or "Not updated yet" when it never has. An old alert is never shown as if it
/// were fresh.
String updatedText(AlertStatus status) {
  final at = status.updatedAt;
  return at == null ? 'Not updated yet' : 'Updated ${formatWhen(at)}';
}

/// The "is there danger?" card. Colour, icon and words all carry the level, so
/// it still reads correctly in greyscale or for a colour-blind resident.
class AlertBanner extends StatelessWidget {
  const AlertBanner({super.key, required this.status, required this.onDetails});

  final AlertStatus status;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = toneForAlert(status.level);
    final colors = StatusColors.of(context).tone(tone);

    return Pressable(
      onTap: onDetails,
      borderRadius: Radii.lgAll,
      semanticLabel: 'Alert status: ${status.level.label}. ${status.headline} '
          '${updatedText(status)}. Opens details.',
      minSize: const Size(kMinTouch, kMinTouch),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: Radii.lgAll,
          border: Border.all(color: colors.foreground, width: 1.5),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(iconForAlert(status.level),
                  color: colors.foreground, size: 28),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      status.level.label.toUpperCase(),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.foreground,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: Space.xs),
                    Text(
                      status.headline,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: colors.foreground),
                    ),
                    const SizedBox(height: Space.xs),
                    Text(
                      updatedText(status),
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: colors.foreground),
                    ),
                    const SizedBox(height: Space.sm),
                    // Its own line, so a long label and large text can never
                    // collide with the headline.
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            'View details',
                            style: theme.textTheme.labelMedium
                                ?.copyWith(color: colors.foreground),
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded,
                            size: 18, color: colors.foreground),
                      ],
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

/// The full advisory, opened from the banner.
class AlertDetailSheet extends StatelessWidget {
  const AlertDetailSheet({super.key, required this.status});

  final AlertStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = StatusColors.of(context).tone(toneForAlert(status.level));

    return SafeArea(
      child: SingleChildScrollView(
        padding:
            const EdgeInsets.fromLTRB(Space.xl, Space.xs, Space.xl, Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(iconForAlert(status.level), color: colors.foreground),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(status.level.label,
                        style: theme.textTheme.titleLarge),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            Text(status.headline, style: theme.textTheme.bodyLarge),
            const SizedBox(height: Space.lg),
            Text(status.detail, style: theme.textTheme.bodyMedium),
            const SizedBox(height: Space.xl),
            Text(
              '${updatedText(status)} · Source: ${status.source}',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
