import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../state/content_provider.dart';
import '../../state/preparedness_provider.dart';
import '../../state/settings_provider.dart';
import '../../theme/tokens.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/page_scroll.dart';
import '../../widgets/progress_ring.dart';

/// The go-bag checklist. Each item is a large, tappable row; the ring fills as
/// the bag gets packed.
class GoBagScreen extends StatelessWidget {
  const GoBagScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final guides = context.watch<ContentProvider>().guides;
    final prep = context.watch<PreparednessProvider>();
    final code = context.watch<SettingsProvider>().language.code;
    final items = guides?.goBag ?? const [];

    final total = items.length;
    final packed = prep.packedCount(items.map((i) => i.id));
    final done = total > 0 && packed == total;

    return Scaffold(
      appBar: AppBar(title: const Text('Go-bag checklist')),
      body: PageScroll(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, Space.sm, Space.gutter, Space.xxl),
        children: [
          Row(
            children: [
              ProgressRing(
                value: total == 0 ? 0 : packed / total,
                size: 96,
                strokeWidth: 10,
                label: '$packed/$total',
                semanticLabel: 'Go-bag packed',
              ),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      done ? 'Your bag is ready' : '$packed of $total packed',
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: Space.xs),
                    Text(
                      'Keep it where you can grab it fast. Check it every few '
                      'months.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xl),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, item) in items.indexed) ...[
                  if (i > 0) const Divider(),
                  CheckboxListTile(
                    minTileHeight: 56,
                    value: prep.isPacked(item.id),
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      prep.setPacked(item.id, v ?? false);
                    },
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(item.label.of(code)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: Space.lg),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: packed == 0
                  ? null
                  : () async {
                      final ok = await showConfirmDialog(
                        context,
                        title: 'Start the checklist over?',
                        message: 'All items will be marked as not packed.',
                        confirmLabel: 'Start over',
                        destructive: true,
                      );
                      if (ok) prep.resetGoBag();
                    },
              icon: const Icon(Icons.restart_alt_rounded),
              label: const Text('Start over'),
            ),
          ),
        ],
      ),
    );
  }
}
