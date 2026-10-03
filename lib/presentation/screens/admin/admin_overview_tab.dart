import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../data/models/evacuation_center.dart';
import '../../state/database_provider.dart';
import '../../state/road_status_provider.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/area_notice.dart';
import '../../widgets/capacity_meter.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/page_scroll.dart';
import '../../widgets/section_header.dart';
import '../../widgets/state_views.dart';
import '../../widgets/status_chip.dart';
import '../../widgets/toast.dart';
import 'admin_shared.dart';

/// Overview: the numbers that matter right now, and every center with the
/// controls to change its status and how many people are in it.
class AdminOverviewTab extends StatefulWidget {
  const AdminOverviewTab({super.key});

  @override
  State<AdminOverviewTab> createState() => _AdminOverviewTabState();
}

class _AdminOverviewTabState extends State<AdminOverviewTab> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() => context.read<DatabaseProvider>().refreshFromServer();

  @override
  Widget build(BuildContext context) {
    final db = context.watch<DatabaseProvider>();
    final roads = context.watch<RoadStatusProvider>();

    // Home's rule: shelters inside the covered area, nothing else.
    final split = db.areaSplit;
    final all = split.visible;
    final occupied = db.getTotalCurrentOccupancy();
    final free = all
        .where((c) => c.currentStatus != CenterStatus.closed)
        .fold<int>(0, (sum, c) => sum + (c.maxCapacity - c.currentOccupancy));
    final openCount = all.where((c) => c.isAvailable).length;

    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? all
        : all.where((c) => c.centerName.toLowerCase().contains(q)).toList();

    return PageScroll(
      onRefresh: _refresh,
      children: [
        const ScreenTitle(
          title: 'Overview',
          subtitle: 'Pull down to refresh.',
        ),
        const SizedBox(height: Space.lg),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.maxWidth - Space.md) / 2;
            return Wrap(
              spacing: Space.md,
              runSpacing: Space.md,
              children: [
                SizedBox(
                  width: width,
                  child: StatCard(
                    icon: Icons.groups_rounded,
                    label: 'People sheltered',
                    value: occupied,
                    caption: 'of ${db.getTotalMaxCapacity()} places',
                  ),
                ),
                SizedBox(
                  width: width,
                  child: StatCard(
                    icon: Icons.event_seat_rounded,
                    label: 'Free places',
                    value: free,
                    caption: 'in centers not closed',
                  ),
                ),
                SizedBox(
                  width: width,
                  child: StatCard(
                    icon: Icons.night_shelter_rounded,
                    label: 'Centers open',
                    value: openCount,
                    caption: 'of ${all.length}',
                  ),
                ),
                SizedBox(
                  width: width,
                  child: StatCard(
                    icon: Icons.block_rounded,
                    label: 'Roads not open',
                    value: roads.blockedRoadCount,
                    caption: 'blocked, flooded or damaged',
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: Space.xl),
        SectionHeader(
          title: 'Evacuation centers',
          subtitle: '${all.length} in total',
        ),
        AreaNotice(hiddenCount: split.hiddenCount),
        const SizedBox(height: Space.md),
        TextField(
          controller: _search,
          onChanged: (v) => setState(() => _query = v),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: 'Search centers',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      _search.clear();
                      setState(() => _query = '');
                    },
                  ),
          ),
        ),
        const SizedBox(height: Space.lg),
        if (all.isEmpty && db.isLoading)
          const Padding(
            padding: EdgeInsets.all(Space.xl),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (all.isEmpty)
          db.error != null
              ? ErrorState(
                  message: 'The centers could not be loaded.',
                  onRetry: db.loadEvacuationCenters,
                )
              : const EmptyState(
                  icon: Icons.night_shelter_outlined,
                  title: 'No evacuation centers',
                  message: 'Centers are added from the landmark list when the '
                      'app first starts.',
                )
        else if (shown.isEmpty)
          EmptyState(
            icon: Icons.search_off_rounded,
            title: 'No center matches "$_query"',
            actionLabel: 'Clear search',
            onAction: () {
              _search.clear();
              setState(() => _query = '');
            },
          )
        else
          for (final c in shown) ...[
            _CenterAdminCard(center: c),
            const SizedBox(height: Space.md),
          ],
      ],
    );
  }
}

class _CenterAdminCard extends StatelessWidget {
  const _CenterAdminCard({required this.center});

  final EvacuationCenter center;

  Future<void> _setStatus(BuildContext context, String status) async {
    if (status == center.currentStatus) return;
    final db = context.read<DatabaseProvider>();
    final previous = center.currentStatus;

    if (status == CenterStatus.closed) {
      final ok = await showConfirmDialog(
        context,
        icon: Icons.do_not_disturb_on_rounded,
        title: 'Close ${center.centerName}?',
        message: 'Residents will no longer be routed here. This is recorded '
            'in the audit log.',
        confirmLabel: 'Close center',
        destructive: true,
      );
      if (!ok || !context.mounted) return;
    }

    final saved = await adminSave(
        context, db.updateCenterStatus(center.centerId!, status));
    if (!saved.ok || !context.mounted) return;

    // The provider keeps a full center Full, so report what actually happened.
    final actual = db.evacuationCenters
        .firstWhere((c) => c.centerId == center.centerId,
            orElse: () => center)
        .currentStatus;
    showAppSnack(
      context,
      actual == status
          ? '${center.centerName} is now $actual'
          : '${center.centerName} is at capacity, so it stays $actual',
      actionLabel: actual == previous ? null : 'Undo',
      onAction: actual == previous
          ? null
          : () => adminSave(
              context, db.updateCenterStatus(center.centerId!, previous)),
    );
  }

  Future<void> _change(BuildContext context, int delta) async {
    final db = context.read<DatabaseProvider>();
    final id = center.centerId!;
    final saved = await adminSave(
      context,
      delta > 0
          ? db.addPeopleToCenter(id, delta)
          : db.removePeopleFromCenter(id, -delta),
    );
    if (!saved.ok || !context.mounted) return;

    // The server clamps to 0..capacity, so report what it really did.
    final n = (saved.applied ?? delta).abs();
    if (n == 0) {
      showAppSnack(
        context,
        delta > 0
            ? '${center.centerName} is already full, so nobody was added'
            : '${center.centerName} is already empty, so nobody was removed',
      );
      return;
    }
    final who = n == 1 ? '1 person' : '$n people';
    showAppSnack(
      context,
      delta > 0
          ? 'Added $who to ${center.centerName}'
          : 'Removed $who from ${center.centerName}',
      actionLabel: 'Undo',
      onAction: () => adminSave(
        context,
        delta > 0
            ? db.removePeopleFromCenter(id, n)
            : db.addPeopleToCenter(id, n),
      ),
    );
  }

  Future<void> _bulk(BuildContext context) async {
    final result = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _BulkSheet(center: center),
    );
    if (result == null || result == 0 || !context.mounted) return;
    await _change(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final atCapacity = center.currentOccupancy >= center.maxCapacity;
    final empty = center.currentOccupancy <= 0;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(center.centerName,
                    style: theme.textTheme.titleMedium),
              ),
              const SizedBox(width: Space.sm),
              StatusChip(
                tone: toneForCenter(center),
                label: labelForCenter(center),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          CapacityMeter(
            current: center.currentOccupancy,
            max: center.maxCapacity,
          ),
          const SizedBox(height: Space.lg),
          Text('Status', style: theme.textTheme.labelLarge),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final s in [
                CenterStatus.open,
                CenterStatus.full,
                CenterStatus.closed,
              ])
                ChoiceChip(
                  label: Text(s),
                  selected: center.currentStatus == s,
                  onSelected: (_) => _setStatus(context, s),
                ),
            ],
          ),
          const SizedBox(height: Space.lg),
          Text('People inside', style: theme.textTheme.labelLarge),
          const SizedBox(height: Space.sm),
          Row(
            children: [
              IconButton.filledTonal(
                tooltip: 'Remove 1 person from ${center.centerName}',
                onPressed: empty ? null : () => _change(context, -1),
                icon: const Icon(Icons.remove_rounded),
              ),
              Expanded(
                child: Text(
                  '${center.currentOccupancy}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall,
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Add 1 person to ${center.centerName}',
                onPressed: atCapacity ? null : () => _change(context, 1),
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => _bulk(context),
              child: const Text('Add or remove many'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks how many people to add or remove, and says plainly when the number is
/// not possible instead of quietly changing it.
class _BulkSheet extends StatefulWidget {
  const _BulkSheet({required this.center});

  final EvacuationCenter center;

  @override
  State<_BulkSheet> createState() => _BulkSheetState();
}

class _BulkSheetState extends State<_BulkSheet> {
  final TextEditingController _count = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  void _submit({required bool add}) {
    final n = int.tryParse(_count.text.trim());
    final c = widget.center;
    final room = c.maxCapacity - c.currentOccupancy;

    String? error;
    if (n == null || n <= 0) {
      error = 'Enter a number of people, 1 or more.';
    } else if (add && n > room) {
      error = room <= 0
          ? 'This center is full.'
          : 'Only $room ${room == 1 ? 'place is' : 'places are'} free.';
    } else if (!add && n > c.currentOccupancy) {
      error = c.currentOccupancy == 0
          ? 'No people are recorded here.'
          : 'Only ${c.currentOccupancy} '
              '${c.currentOccupancy == 1 ? 'person is' : 'people are'} '
              'recorded here.';
    }
    if (error != null) {
      setState(() => _error = error);
      HapticFeedback.mediumImpact();
      return;
    }
    Navigator.of(context).pop(add ? n : -n!);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.xl,
        Space.xs,
        Space.xl,
        Space.xl + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(widget.center.centerName,
                style: theme.textTheme.titleLarge),
          ),
          Text(
            '${widget.center.currentOccupancy} of '
            '${widget.center.maxCapacity} places taken',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: Space.lg),
          TextField(
            controller: _count,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            textInputAction: TextInputAction.done,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: 'Number of people',
              errorText: _error,
            ),
          ),
          const SizedBox(height: Space.lg),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _submit(add: false),
                  icon: const Icon(Icons.remove_rounded),
                  label: const Text('Remove'),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _submit(add: true),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
