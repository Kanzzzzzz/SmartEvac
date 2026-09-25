import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// A round 48dp button that floats over the map. Always has a tooltip, which
/// is also its screen-reader label.
class MapRailButton extends StatelessWidget {
  const MapRailButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 3,
      shape: const CircleBorder(),
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon),
        style: IconButton.styleFrom(
          foregroundColor: scheme.onSurface,
          minimumSize: const Size(kMinTouch, kMinTouch),
          fixedSize: const Size(kMinTouch, kMinTouch),
        ),
      ),
    );
  }
}

/// A message that sits on top of the map: an update the resident should know
/// about or something they need to do. Announced to screen readers when it
/// appears.
class MapNotice extends StatelessWidget {
  const MapNotice({
    super.key,
    required this.message,
    this.icon = Icons.info_rounded,
    this.isWarning = false,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
  });

  final String message;
  final IconData icon;
  final bool isWarning;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bg = isWarning ? scheme.errorContainer : scheme.inverseSurface;
    final fg = isWarning ? scheme.onErrorContainer : scheme.onInverseSurface;

    return Semantics(
      liveRegion: true,
      container: true,
      child: Material(
        color: bg,
        elevation: 3,
        shape: const RoundedRectangleBorder(borderRadius: Radii.lgAll),
        child: Padding(
          padding: const EdgeInsets.only(
              left: Space.lg, top: Space.md, bottom: Space.md, right: Space.xs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(icon, color: fg, size: 22),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(message,
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(color: fg)),
                      if (actionLabel != null && onAction != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: fg,
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: onAction,
                            child: Text(actionLabel!),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (onDismiss != null)
                IconButton(
                  tooltip: 'Dismiss',
                  icon: Icon(Icons.close_rounded, color: fg),
                  onPressed: onDismiss,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
