import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../domain/services/audit_formatter.dart';
import '../../format.dart';
import '../../state/database_provider.dart';
import '../../theme/tokens.dart';
import '../../widgets/page_scroll.dart';
import '../../widgets/state_views.dart';

enum _LogFilter {
  all('All', null),
  centers('Centers', AuditCategory.center),
  roads('Roads', AuditCategory.road),
  alarms('Alarms', AuditCategory.alarm);

  const _LogFilter(this.label, this.category);
  final String label;
  final AuditCategory? category;
}

IconData _iconFor(AuditCategory c) => switch (c) {
      AuditCategory.center => Icons.night_shelter_rounded,
      AuditCategory.road => Icons.route_rounded,
      AuditCategory.alarm => Icons.notifications_active_rounded,
      AuditCategory.other => Icons.history_rounded,
    };

/// Log: the full audit trail, newest first, in plain sentences.
class AdminLogTab extends StatefulWidget {
  const AdminLogTab({super.key});

  @override
  State<AdminLogTab> createState() => _AdminLogTabState();
}

class _AdminLogTabState extends State<AdminLogTab> {
  _LogFilter _filter = _LogFilter.all;

  @override
  Widget build(BuildContext context) {
    final db = context.watch<DatabaseProvider>();
    final theme = Theme.of(context);

    String? nameOf(int id) {
      for (final c in db.evacuationCenters) {
        if (c.centerId == id) return c.centerName;
      }
      return null;
    }

    final entries = [
      for (final u in db.recentUpdates)
        (update: u, entry: describeAudit(u, centerName: nameOf)),
    ];
    final shown = _filter.category == null
        ? entries
        : entries.where((e) => e.entry.category == _filter.category).toList();

    return PageScroll(
      onRefresh: db.loadRecentUpdates,
      children: [
        const ScreenTitle(
          title: 'Log',
          subtitle: 'Everything done from this dashboard, newest first.',
        ),
        const SizedBox(height: Space.lg),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final f in _LogFilter.values)
              ChoiceChip(
                label: Text(f.label),
                selected: _filter == f,
                onSelected: (_) => setState(() => _filter = f),
              ),
          ],
        ),
        const SizedBox(height: Space.lg),
        if (entries.isEmpty)
          const EmptyState(
            icon: Icons.history_rounded,
            title: 'Nothing recorded yet',
            message: 'Changes made from this dashboard appear here.',
          )
        else if (shown.isEmpty)
          EmptyState(
            icon: Icons.filter_list_off_rounded,
            title: 'Nothing under ${_filter.label}',
            actionLabel: 'Show all',
            onAction: () => setState(() => _filter = _LogFilter.all),
          )
        else
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, item) in shown.indexed) ...[
                  if (i > 0) const Divider(),
                  Semantics(
                    label: '${item.entry.text}, '
                        '${formatWhen(item.update.timestamp)}',
                    excludeSemantics: true,
                    child: Padding(
                      padding: const EdgeInsets.all(Space.lg),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(_iconFor(item.entry.category),
                              color: theme.colorScheme.primary),
                          const SizedBox(width: Space.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.entry.text,
                                    style: theme.textTheme.bodyMedium),
                                Text(
                                  '${formatWhen(item.update.timestamp)} · '
                                  'admin ${item.update.adminId}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                      color:
                                          theme.colorScheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
