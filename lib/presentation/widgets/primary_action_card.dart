import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'pressable.dart';

/// The one big action on a screen. A solid primary-colored surface with an
/// icon, a title and a short explanation, so the most important thing to do is
/// obvious at a glance.
class PrimaryActionCard extends StatelessWidget {
  const PrimaryActionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.isBusy = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  /// Shows a spinner in place of the arrow while the action starts.
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // With large text the decorative icon gives way so the words get the width.
    final largeText = MediaQuery.textScalerOf(context).scale(16) / 16 >= 1.4;

    return Material(
      color: scheme.primary,
      shape: const RoundedRectangleBorder(borderRadius: Radii.xlAll),
      clipBehavior: Clip.antiAlias,
      child: Pressable(
        onTap: isBusy ? null : onTap,
        semanticLabel: '$title. $subtitle',
        borderRadius: Radii.xlAll,
        minSize: const Size(kMinTouch, 96),
        scaleDown: 0.98,
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Row(
            children: [
              if (!largeText) ...[
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: scheme.onPrimary.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 30, color: scheme.onPrimary),
                ),
                const SizedBox(width: Space.lg),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleLarge
                          ?.copyWith(color: scheme.onPrimary),
                    ),
                    const SizedBox(height: Space.xs),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onPrimary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              isBusy
                  ? SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 3,
                        color: scheme.onPrimary,
                      ),
                    )
                  : Icon(Icons.arrow_forward_rounded, color: scheme.onPrimary),
            ],
          ),
        ),
      ),
    );
  }
}
