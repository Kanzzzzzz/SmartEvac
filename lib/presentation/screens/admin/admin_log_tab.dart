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

/// Log: the latest 100 rows of the server's audit trail, newest first, in
/// plain sentences. Read-only. When the server cannot be reached it shows the
/// copy saved by the last successful read, and says so.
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
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    String? nameOf(int serverId) {
      // Every stored center: an old audit row about a non-shelter keeps its name.
      for (final c in db.allCenters) {
        if (c.serverId == serverId) return c.centerName;
      }
      return null;
    }

    final entries = [
      for (final e in db.logEntries)
        (row: e, entry: describeLogEntry(e, centerName: nameOf)),
    ];
    final shown = _filter.category == null
        ? entries
        : entries.where((e) => e.entry.category == _filter.category).toList();

    final fetchedAt = db.logFetchedAt;
    final notice = db.logNotice;

    return PageScroll(
      onRefresh: db.loadLog,
      children: [
        const ScreenTitle(
          title: 'Log',
          subtitle: 'The latest 100 changes made by MDRRMO staff, newest first.',
        ),
        const SizedBox(height: Space.lg),
        if (notice != null || (db.logFromCache && fetchedAt != null)) ...[
          Semantics(
            liveRegion: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.cloud_off_rounded,
                    size: 20, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    [
                      ?notice,
                      if (db.logFromCache && fetchedAt != null)
                        'Last updated ${formatWhen(fetchedAt)}.',
                    ].join(' '),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.lg),
        ],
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
        if (entries.isEmpty && db.logLoading)
          const Padding(
            padding: EdgeInsets.all(Space.xl),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (entries.isEmpty && notice != null)
          EmptyState(
            icon: Icons.cloud_off_rounded,
            title: 'The log could not be loaded',
            message: 'It has not been saved on this phone yet. Connect and '
                'try again.',
            actionLabel: 'Try again',
            onAction: db.loadLog,
          )
        else if (entries.isEmpty)
          const EmptyState(
            icon: Icons.history_rounded,
            title: 'Nothing recorded yet',
            message: 'Changes made by MDRRMO staff appear here.',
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
                        '${formatWhen(item.row.timestamp)}, '
                        '${item.row.adminName ?? 'unknown officer'}',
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
                                  '${formatWhen(item.row.timestamp)} · '
                                  '${item.row.adminName ?? 'Unknown officer'}',
                                  style: muted,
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
