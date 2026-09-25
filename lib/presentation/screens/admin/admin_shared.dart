import 'package:flutter/material.dart';

import '../../widgets/toast.dart';

/// Awaits a save and, if it did not go through, says so. The old dashboard
/// logged "done" even when the change failed; this never does.
Future<bool> adminSave(BuildContext context, Future<bool> save) async {
  final ok = await save;
  if (!ok && context.mounted) {
    showAppSnack(
      context,
      'That was not saved. Your admin session may have ended: sign out and '
      'sign in again.',
      isError: true,
    );
  }
  return ok;
}

/// A big number with a label, for the overview.
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    this.caption,
  });

  final IconData icon;
  final int value;
  final String label;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Semantics(
      label: '$label: $value${caption == null ? '' : ', $caption'}',
      excludeSemantics: true,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 20, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(label,
                        style: theme.textTheme.labelMedium
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _CountUp(value: value, style: theme.textTheme.headlineMedium),
              if (caption != null)
                Text(caption!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Counts up to [value] the first time it shows, and between values after that.
class _CountUp extends StatelessWidget {
  const _CountUp({required this.value, this.style});

  final int value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<int>(
      tween: IntTween(begin: reduced ? value : 0, end: value),
      duration: reduced ? Duration.zero : const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text('$v', style: style),
    );
  }
}
