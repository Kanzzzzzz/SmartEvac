import 'package:flutter/material.dart';

import '../../../data/models/evacuation_center.dart';
import '../../format.dart';
import '../../theme/status_colors.dart';
import '../../theme/tokens.dart';
import '../../widgets/capacity_meter.dart';
import '../../widgets/status_chip.dart';
import 'map_models.dart';

/// The card at the bottom of the map. It always answers "what is happening and
/// what can I do?": pick a destination, wait for GPS, follow the route, you
/// have arrived, or no road leads there.
class RouteCard extends StatelessWidget {
  const RouteCard({
    super.key,
    required this.phase,
    required this.onNearest,
    required this.onChoose,
    required this.onCancel,
    this.targetName,
    this.center,
    this.meters,
    this.minutes,
    this.paceLabel = 'walking',
    this.idleExtra,
    this.maxHeight = double.infinity,
  });

  final RoutePhase phase;

  /// Route to the nearest open center.
  final VoidCallback onNearest;

  /// Open the list of centers to choose from.
  final VoidCallback onChoose;

  /// Clears the route (or cancels locating).
  final VoidCallback onCancel;

  final String? targetName;

  /// Set when the destination is an evacuation center.
  final EvacuationCenter? center;
  final double? meters;
  final int? minutes;

  /// Words after the time, such as "walking".
  final String paceLabel;

  /// Shown above the buttons when idle, e.g. a location warning.
  final Widget? idleExtra;

  /// The card scrolls inside this height, so with very large text it never
  /// grows over the map controls.
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 6,
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: Radii.xlAll),
      clipBehavior: Clip.antiAlias,
      child: AnimatedSize(
        duration: Motion.of(context, Motion.base),
        curve: Motion.enter,
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            child: AnimatedSwitcher(
              duration: Motion.of(context, Motion.base),
              child: Padding(
                key: ValueKey(phase),
                padding: const EdgeInsets.all(Space.lg),
                child: switch (phase) {
                  RoutePhase.idle => _idle(context),
                  RoutePhase.locating => _locating(context),
                  RoutePhase.active => _active(context),
                  RoutePhase.arrived => _arrived(context),
                  RoutePhase.noRoute => _noRoute(context),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _idle(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text('Where to?', style: theme.textTheme.titleMedium),
        ),
        const SizedBox(height: Space.md),
        if (idleExtra != null) ...[idleExtra!],
        FilledButton.icon(
          onPressed: onNearest,
          icon: const Icon(Icons.shield_rounded),
          label: const Text('Nearest open center'),
        ),
        const SizedBox(height: Space.sm),
        OutlinedButton.icon(
          onPressed: onChoose,
          icon: const Icon(Icons.list_alt_rounded),
          label: const Text('Choose a center'),
        ),
        const SizedBox(height: Space.md),
        Text(
          'Or press and hold on the map to pick any spot.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _locating(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Row(
            children: [
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Text('Finding your location…',
                    style: theme.textTheme.titleMedium),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.md),
        OutlinedButton(onPressed: onCancel, child: const Text('Cancel')),
      ],
    );
  }

  Widget _active(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = center;

    final summary = [
      'Route to ${targetName ?? 'destination'}',
      if (meters != null) formatDistance(meters!),
      if (minutes != null) '${formatMinutes(minutes!)} $paceLabel',
    ].join(', ');

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            liveRegion: true,
            label: summary,
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Route to',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant)),
                Text(targetName ?? 'Selected spot',
                    style: theme.textTheme.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: Space.md),
                Wrap(
                  spacing: Space.xl,
                  runSpacing: Space.sm,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    if (meters != null)
                      _Stat(value: formatDistance(meters!), label: 'by road'),
                    if (minutes != null)
                      _Stat(value: formatMinutes(minutes!), label: paceLabel),
                    if (c != null)
                      StatusChip(
                        tone: toneForCenter(c),
                        label: labelForCenter(c),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (c != null) ...[
          const SizedBox(height: Space.md),
          CapacityMeter(current: c.currentOccupancy, max: c.maxCapacity),
        ],
        const SizedBox(height: Space.lg),
        OutlinedButton.icon(
          onPressed: onCancel,
          icon: const Icon(Icons.close_rounded),
          label: const Text('Cancel route'),
        ),
      ],
    );
  }

  Widget _arrived(BuildContext context) {
    final theme = Theme.of(context);
    final open = StatusColors.of(context).tone(StatusTone.open);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.check_circle_rounded, color: open.foreground, size: 36),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('You have arrived',
                        style: theme.textTheme.titleMedium),
                    Text(
                      targetName ?? 'Destination',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (center != null) ...[
          const SizedBox(height: Space.md),
          Text(
            'Check in with the staff at the center.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: Space.lg),
        FilledButton(onPressed: onCancel, child: const Text('Done')),
      ],
    );
  }

  Widget _noRoute(BuildContext context) {
    final theme = Theme.of(context);
    final warn = StatusColors.of(context).tone(StatusTone.warning);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded,
                  color: warn.foreground, size: 32),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('No way through right now',
                        style: theme.textTheme.titleMedium),
                    Text(
                      targetName == null
                          ? 'No open center can be reached. Roads may be '
                              'closed.'
                          : 'Roads to $targetName may be closed. Try another '
                              'center.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.lg),
        FilledButton.icon(
          onPressed: onNearest,
          icon: const Icon(Icons.shield_rounded),
          label: const Text('Try nearest open center'),
        ),
        const SizedBox(height: Space.sm),
        OutlinedButton(onPressed: onCancel, child: const Text('Clear')),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: theme.textTheme.headlineSmall),
        Text(label,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }
}
