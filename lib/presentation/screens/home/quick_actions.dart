import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// One tile in the quick-action grid.
///
/// [onTap] is null for a feature that does not exist yet; the tile then reads
/// "Coming soon" and is not tappable, rather than pretending to work.
@immutable
class QuickAction {
  const QuickAction({
    required this.icon,
    required this.label,
    required this.color,
    this.onTap,
  });

  final IconData icon;
  final String label;

  /// The tint for this tile's icon badge. Kept away from the alert palette:
  /// red, amber and green mean hazard levels everywhere else in the app.
  final Color color;

  final VoidCallback? onTap;

  bool get isComingSoon => onTap == null;
}

/// A grid of rounded tiles, the shape used by most Philippine service apps.
/// Four across on a normal phone, two when the text is scaled up so the
/// labels stay readable instead of truncating.
class QuickActionGrid extends StatelessWidget {
  const QuickActionGrid({super.key, required this.actions});

  final List<QuickAction> actions;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final columns = scale >= 1.4 ? 2 : 4;

    return LayoutBuilder(
      builder: (context, constraints) {
        final gaps = Space.md * (columns - 1);
        final width = (constraints.maxWidth - gaps) / columns;
        return Wrap(
          spacing: Space.md,
          runSpacing: Space.md,
          children: [
            for (final action in actions)
              SizedBox(width: width, child: _Tile(action: action)),
          ],
        );
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.action});

  final QuickAction action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dimmed = action.isComingSoon;

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: action.color.withValues(alpha: dimmed ? 0.10 : 0.18),
            borderRadius: Radii.mdAll,
          ),
          child: Icon(
            action.icon,
            size: 26,
            color: dimmed ? scheme.onSurfaceVariant : action.color,
          ),
        ),
        const SizedBox(height: Space.sm),
        Text(
          action.label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: dimmed ? scheme.onSurfaceVariant : scheme.onSurface,
            fontWeight: FontWeight.w700,
          ),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (dimmed)
          Text(
            'Coming soon',
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w400,
              fontSize: 11,
            ),
            textAlign: TextAlign.center,
          ),
      ],
    );

    if (dimmed) {
      return Semantics(
        label: '${action.label}. Coming soon, not available yet',
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          child: content,
        ),
      );
    }

    return Pressable(
      onTap: action.onTap,
      borderRadius: Radii.mdAll,
      semanticLabel: action.label,
      minSize: const Size(kMinTouch, kMinTouch),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        child: content,
      ),
    );
  }
}
