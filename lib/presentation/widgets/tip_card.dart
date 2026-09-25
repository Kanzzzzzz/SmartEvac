import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/content_provider.dart';
import '../state/settings_provider.dart';
import '../theme/tokens.dart';
import 'app_card.dart';

/// One short safety tip. It starts on a different tip each day, and "Another
/// tip" moves to the next one.
class TipCard extends StatefulWidget {
  const TipCard({super.key, this.now});

  /// Overrides the clock in tests.
  final DateTime? now;

  @override
  State<TipCard> createState() => _TipCardState();
}

class _TipCardState extends State<TipCard> {
  int? _offset;

  @override
  Widget build(BuildContext context) {
    final tips = context.watch<ContentProvider>().guides?.tips;
    if (tips == null || tips.isEmpty) return const SizedBox.shrink();
    final code = context.watch<SettingsProvider>().language.code;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final now = widget.now ?? DateTime.now();
    final today = now.difference(DateTime(now.year)).inDays;
    final index = ((_offset ?? today) % tips.length).abs();

    return AppCard(
      color: scheme.secondaryContainer,
      borderColor: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tips_and_updates_rounded,
                  color: scheme.onSecondaryContainer),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Safety tip',
                    style: theme.textTheme.labelLarge
                        ?.copyWith(color: scheme.onSecondaryContainer),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          AnimatedSwitcher(
            duration: Motion.of(context, Motion.base),
            child: Semantics(
              key: ValueKey(index),
              liveRegion: true,
              child: Text(
                tips[index].of(code),
                style: theme.textTheme.bodyLarge
                    ?.copyWith(color: scheme.onSecondaryContainer),
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
          Align(
            alignment: Alignment.centerRight,
            // A plain button with a Flexible label rather than
            // TextButton.icon: the icon variant lays its label out at its
            // natural width, which overflows at large text sizes.
            child: TextButton(
              style: TextButton.styleFrom(
                  foregroundColor: scheme.onSecondaryContainer),
              onPressed: () => setState(() => _offset = index + 1),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.refresh_rounded, size: 20),
                  const SizedBox(width: Space.sm),
                  Flexible(
                    child: Text(
                      'Another tip',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
