import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../domain/services/area_filter.dart';
import '../../../domain/services/center_ranking.dart';
import '../../../domain/services/location_service.dart';
import '../../state/database_provider.dart';
import '../../state/preparedness_provider.dart';
import '../../state/shell_controller.dart';
import '../../state/user_location_provider.dart';
import '../../theme/tokens.dart';
import '../../widgets/area_notice.dart';
import '../../widgets/center_card.dart';
import '../../widgets/location_banner.dart';
import '../../widgets/page_scroll.dart';
import '../../widgets/state_views.dart';

enum _CenterFilter { all, open }

/// Centers tab: every evacuation center with its status and how full it is,
/// nearest first when the user's position is known.
class CentersScreen extends StatefulWidget {
  const CentersScreen({super.key});

  @override
  State<CentersScreen> createState() => _CentersScreenState();
}

class _CentersScreenState extends State<CentersScreen> {
  _CenterFilter _filter = _CenterFilter.all;

  @override
  void initState() {
    super.initState();
    // Home normally has learned the position already; this covers a direct
    // open. It never shows a permission dialog.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final location = context.read<UserLocationProvider>();
      if (location.status == LocationStatus.unknown) location.refresh();
      // Counts toward "know your nearest center" in the readiness score.
      context.read<PreparednessProvider>().markCentersViewed();
    });
  }

  Future<void> _refresh() async {
    await Future.wait([
      context.read<DatabaseProvider>().loadEvacuationCenters(),
      context.read<UserLocationProvider>().refresh(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final db = context.watch<DatabaseProvider>();
    final location = context.watch<UserLocationProvider>();
    final shell = context.read<ShellController>();

    final split = splitByArea(db.evacuationCenters, db.positionOf);
    final all = split.visible;
    final openCount = all.where((c) => c.isAvailable).length;
    final ranked = rankCenters(
      all,
      from: location.position,
      positionOf: db.positionOf,
      onlyAvailable: _filter == _CenterFilter.open,
    );

    return PageScroll(
      onRefresh: _refresh,
      children: [
        ScreenTitle(
          title: 'Evacuation centers',
          subtitle: all.isEmpty
              ? null
              : '$openCount open · ${all.length} total'
                  '${location.hasPosition ? ' · nearest first' : ''}',
        ),
        const SizedBox(height: Space.lg),
        const LocationBanner(),
        AreaNotice(hiddenCount: split.hiddenCount),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            ChoiceChip(
              label: Text('All (${all.length})'),
              selected: _filter == _CenterFilter.all,
              onSelected: (_) => setState(() => _filter = _CenterFilter.all),
            ),
            ChoiceChip(
              label: Text('Open now ($openCount)'),
              selected: _filter == _CenterFilter.open,
              onSelected: (_) => setState(() => _filter = _CenterFilter.open),
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        if (all.isEmpty && db.isLoading)
          const Padding(
            padding: EdgeInsets.all(Space.xl),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (all.isEmpty && db.error != null)
          ErrorState(
            message: 'The list of evacuation centers could not be loaded.',
            onRetry: db.loadEvacuationCenters,
          )
        else if (all.isEmpty)
          const EmptyState(
            icon: Icons.night_shelter_outlined,
            title: 'No evacuation centers yet',
            message: 'Centers will appear here once the MDRRMO adds them.',
          )
        else if (ranked.isEmpty)
          EmptyState(
            icon: Icons.do_not_disturb_on_outlined,
            title: 'No center is open right now',
            message: 'Follow instructions from the MDRRMO.',
            actionLabel: 'Show all centers',
            onAction: () => setState(() => _filter = _CenterFilter.all),
          )
        else
          for (final item in ranked) ...[
            CenterCard(
              center: item.center,
              distanceMeters: item.distanceMeters,
              onRoute: () => shell.showMap(center: item.center),
            ),
            const SizedBox(height: Space.md),
          ],
      ],
    );
  }
}
