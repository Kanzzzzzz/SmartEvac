import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../domain/services/road_catalog.dart';
import '../../state/geojson_provider.dart';
import '../../state/road_status_provider.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/page_scroll.dart';
import '../../widgets/state_views.dart';
import '../../widgets/status_chip.dart';

/// Roads: a read-only view of which roads are currently open, blocked,
/// flooded or damaged. Status is set from the web dashboard; this tab exists
/// so field officers can still see it, not change it.
class AdminRoadsTab extends StatefulWidget {
  const AdminRoadsTab({super.key});

  @override
  State<AdminRoadsTab> createState() => _AdminRoadsTabState();
}

class _AdminRoadsTabState extends State<AdminRoadsTab> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  List<RoadEntry>? _catalog;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The road list only needs building once the network has loaded; statuses
  /// are read live from [RoadStatusProvider] so the list never goes stale.
  List<RoadEntry>? _ensureCatalog(GeoJsonProvider geo) {
    if (_catalog != null) return _catalog;
    if (geo.isLoading || geo.geoService.namedWays.isEmpty) return null;
    return _catalog =
        buildRoadCatalog(geo.geoService.namedWays, geo.landmarks);
  }

  @override
  Widget build(BuildContext context) {
    final geo = context.watch<GeoJsonProvider>();
    final roads = context.watch<RoadStatusProvider>();
    final catalog = _ensureCatalog(geo);

    if (catalog == null) {
      return PageScroll(
        children: [
          const ScreenTitle(title: 'Roads'),
          const SizedBox(height: Space.xl),
          if (geo.isLoading)
            const Center(child: CircularProgressIndicator())
          else
            const ErrorState(
              title: 'The road list is not available',
              message: 'The road network did not load. Close and reopen the '
                  'app.',
            ),
        ],
      );
    }

    final counts = {for (final s in RoadStatus.values) s: 0};
    for (final r in catalog) {
      counts[roads.getRoadStatus(r.id)] = counts[roads.getRoadStatus(r.id)]! + 1;
    }

    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? catalog
        : catalog
            .where((r) =>
                r.name.toLowerCase().contains(q) ||
                r.subtitle.toLowerCase().contains(q))
            .toList();

    // A lazy list: there are ~90 roads, so only the visible ones are built.
    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kMaxContentWidth),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(
                Space.gutter, Space.lg, Space.gutter, Space.xxl),
            itemCount: shown.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return _Header(
                  counts: counts,
                  controller: _search,
                  query: _query,
                  total: catalog.length,
                  shown: shown.length,
                  onChanged: (v) => setState(() => _query = v),
                );
              }
              final road = shown[i - 1];
              return Padding(
                padding: const EdgeInsets.only(bottom: Space.md),
                child: _RoadCard(
                  road: road,
                  status: roads.getRoadStatus(road.id),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.counts,
    required this.controller,
    required this.query,
    required this.total,
    required this.shown,
    required this.onChanged,
  });

  final Map<RoadStatus, int> counts;
  final TextEditingController controller;
  final String query;
  final int total;
  final int shown;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ScreenTitle(
          title: 'Roads',
          subtitle: 'Current road status, set by MDRRMO staff on the web '
              'dashboard.',
        ),
        const SizedBox(height: Space.lg),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final s in RoadStatus.values)
              StatusChip(
                tone: toneForRoad(s),
                label: '${counts[s]} ${labelForRoad(s).toLowerCase()}',
              ),
          ],
        ),
        const SizedBox(height: Space.lg),
        TextField(
          controller: controller,
          onChanged: onChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: 'Search roads',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                  ),
          ),
        ),
        const SizedBox(height: Space.md),
        if (shown == 0)
          EmptyState(
            icon: Icons.search_off_rounded,
            title: 'No road matches "$query"',
            actionLabel: 'Clear search',
            onAction: () {
              controller.clear();
              onChanged('');
            },
          )
        else
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: Text(
              query.isEmpty ? '$total roads' : '$shown of $total roads',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

class _RoadCard extends StatelessWidget {
  const _RoadCard({
    required this.road,
    required this.status,
  });

  final RoadEntry road;
  final RoadStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(road.name, style: theme.textTheme.titleSmall),
                Text(
                  road.subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          StatusChip(tone: toneForRoad(status), label: labelForRoad(status)),
        ],
      ),
    );
  }
}
