import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';

/// One choice in an [OptionList].
class Option<T> {
  const Option({required this.value, required this.title, this.subtitle});

  final T value;
  final String title;
  final String? subtitle;
}

/// A single-choice list: every row is at least 56dp tall, shows a check when
/// selected and is announced to screen readers as selected / not selected.
/// Used for settings such as theme, text size and language.
class OptionList<T> extends StatelessWidget {
  const OptionList({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<Option<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const Divider(),
            Semantics(
              inMutuallyExclusiveGroup: true,
              child: ListTile(
                minTileHeight: 56,
                selected: options[i].value == selected,
                selectedColor: scheme.onSurface,
                selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.5),
                title: Text(options[i].title),
                subtitle: options[i].subtitle == null
                    ? null
                    : Text(options[i].subtitle!),
                trailing: options[i].value == selected
                    ? Icon(Icons.check_circle_rounded, color: scheme.primary)
                    : const SizedBox(width: 24),
                shape: const RoundedRectangleBorder(),
                onTap: () {
                  if (options[i].value == selected) return;
                  HapticFeedback.selectionClick();
                  onChanged(options[i].value);
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Small helper so option lists line up with other settings rows.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    required this.title,
    this.description,
    required this.child,
  });

  final String title;
  final String? description;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: theme.textTheme.titleMedium),
        ),
        if (description != null)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text(
              description!,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        const SizedBox(height: Space.md),
        child,
      ],
    );
  }
}
