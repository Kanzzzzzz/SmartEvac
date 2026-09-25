import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../domain/services/location_service.dart';
import '../state/user_location_provider.dart';
import '../theme/status_colors.dart';
import '../theme/tokens.dart';

/// Explains, in one line with one button, why the app does not know where the
/// user is and how to fix it. Shows nothing while location works or is still
/// being checked, so it never nags.
class LocationBanner extends StatelessWidget {
  const LocationBanner({super.key, this.secondaryLabel, this.onSecondary});

  /// An extra way forward when location cannot be fixed, such as picking the
  /// starting point on the map.
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final location = context.watch<UserLocationProvider>();

    final (String message, String action, VoidCallback onAction)? content =
        switch (location.status) {
      LocationStatus.ready || LocationStatus.unknown => null,
      LocationStatus.permissionDenied => (
          'Allow location to see distances and get your route.',
          'Allow location',
          () => location.refresh(requestPermission: true),
        ),
      LocationStatus.permissionBlocked => (
          'Location is blocked for SmartEvac. You can allow it in Settings.',
          'Open settings',
          location.openSettings,
        ),
      LocationStatus.serviceOff => (
          'Location is turned off on this phone.',
          'Turn on',
          location.openLocationSettings,
        ),
      LocationStatus.unavailable => (
          'Cannot find your position right now.',
          'Try again',
          () => location.refresh(),
        ),
    };
    if (content == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final tone = StatusColors.of(context).tone(StatusTone.warning);
    final (message, action, onAction) = content;

    return Padding(
      padding: const EdgeInsets.only(bottom: Space.lg),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tone.background,
          borderRadius: Radii.lgAll,
        ),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.location_off_rounded, color: tone.foreground),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Text(
                      message,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: tone.foreground),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.sm),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: Space.sm,
                children: [
                  if (secondaryLabel != null && onSecondary != null)
                    TextButton(
                      style: TextButton.styleFrom(
                          foregroundColor: tone.foreground),
                      onPressed: onSecondary,
                      child: Text(secondaryLabel!),
                    ),
                  TextButton(
                    style:
                        TextButton.styleFrom(foregroundColor: tone.foreground),
                    onPressed: location.isRefreshing ? null : onAction,
                    child: Text(action),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
