import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/area_config.dart';
import '../../data/content/alert_status.dart';
import '../../domain/services/area_filter.dart';
import '../../domain/services/center_ranking.dart';
import '../../domain/services/location_service.dart';
import '../state/database_provider.dart';
import '../state/geojson_provider.dart';
import '../state/help_request_provider.dart';
import '../state/shell_controller.dart';
import '../state/sync_provider.dart';
import '../state/user_location_provider.dart';
import '../theme/status_colors.dart';
import '../theme/tokens.dart';
import '../widgets/area_notice.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/hotlines_card.dart';
import '../widgets/sync_off_notice.dart';
import '../widgets/location_banner.dart';
import '../widgets/page_scroll.dart';
import '../widgets/primary_action_card.dart';
import '../widgets/readiness_card.dart';
import '../widgets/section_header.dart';
import '../widgets/state_views.dart';
import '../widgets/status_chip.dart';
import '../widgets/tip_card.dart';
import 'help/request_help_card.dart';
import 'home/alert_banner.dart';
import 'home/nearest_centers.dart';
import 'home/quick_actions.dart';
import 'prepare/family_plan_screen.dart';
import 'prepare/gobag_screen.dart';
import 'search/search_screen.dart';

/// Home tab. It answers three questions in this order: is there danger, where
/// do I go, and who do I call.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _primerDeclined = false;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    // Learn the permission state and, if allowed, the position, without
    // showing any system dialog yet.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<UserLocationProvider>().refresh();
    });
  }

  Future<void> _findShelter() async {
    final location = context.read<UserLocationProvider>();
    final shell = context.read<ShellController>();

    final undecided = location.status == LocationStatus.permissionDenied ||
        location.status == LocationStatus.unknown;
    if (undecided && !_primerDeclined) {
      final allow = await showConfirmDialog(
        context,
        icon: Icons.my_location_rounded,
        title: 'Allow location?',
        message: 'SmartEvac uses your location to find the closest open '
            'evacuation center and show you the way. Your position stays on '
            'this phone.',
        confirmLabel: 'Allow',
        cancelLabel: 'Not now',
      );
      if (!mounted) return;
      if (allow) {
        setState(() => _starting = true);
        // Only the permission answer is awaited; the map reads its own fix, so
        // the resident is not held on this screen waiting for GPS.
        await location.refresh(requestPermission: true, readPosition: false);
        if (!mounted) return;
        setState(() => _starting = false);
        location.refresh(); // fills in distances in the background
      } else {
        _primerDeclined = true;
      }
    }

    shell.showMap(autoRoute: true);
  }

  Future<void> _refresh() async {
    await Future.wait([
      context.read<DatabaseProvider>().loadEvacuationCenters(),
      context.read<UserLocationProvider>().refresh(),
      // Never throws and never waits long: offline it is a no-op.
      context.read<SyncProvider>().sync(),
    ]);
  }

  void _push(Widget screen) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  void _showAlertDetail(AlertStatus status) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => AlertDetailSheet(status: status),
    );
  }

  List<QuickAction> _quickActions(ShellController shell) {
    final scheme = Theme.of(context).colorScheme;
    return [
      QuickAction(
        icon: Icons.night_shelter_rounded,
        label: 'Evacuation centers',
        color: scheme.primary,
        onTap: () => shell.select(AppTab.centers),
      ),
      QuickAction(
        icon: Icons.route_rounded,
        label: 'Evacuation routes',
        color: scheme.tertiary,
        onTap: () => shell.showMap(),
      ),
      QuickAction(
        icon: Icons.call_rounded,
        label: 'Emergency hotlines',
        color: scheme.primary,
        onTap: () => shell.select(AppTab.prepare),
      ),
      QuickAction(
        icon: Icons.menu_book_rounded,
        label: 'Preparedness guide',
        color: scheme.tertiary,
        onTap: () => shell.select(AppTab.prepare),
      ),
      QuickAction(
        icon: Icons.backpack_rounded,
        label: 'Go-bag checklist',
        color: scheme.primary,
        onTap: () => _push(const GoBagScreen()),
      ),
      QuickAction(
        icon: Icons.family_restroom_rounded,
        label: 'Family plan',
        color: scheme.tertiary,
        onTap: () => _push(const FamilyPlanScreen()),
      ),
      // Not built yet. Shown as disabled rather than omitted, so the roadmap
      // is visible and nothing here pretends to work.
      QuickAction(
        icon: Icons.layers_rounded,
        label: 'Hazard map',
        color: scheme.primary,
      ),
      QuickAction(
        icon: Icons.report_rounded,
        label: 'Report incident',
        color: scheme.tertiary,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final db = context.watch<DatabaseProvider>();
    final location = context.watch<UserLocationProvider>();
    final geo = context.watch<GeoJsonProvider>();
    final shell = context.read<ShellController>();

    // Scope: only centers inside the covered area, with the rest counted so
    // the notice can say how many are left out.
    final split = splitByArea(db.evacuationCenters, db.positionOf);
    final visible = split.visible;
    final nearest = rankCenters(
      visible,
      from: location.position,
      positionOf: db.positionOf,
      onlyAvailable: true,
    );
    final openCount = visible.where((c) => c.isAvailable).length;
    final sync = context.watch<SyncProvider>();
    final alert = sync.alert;
    final syncOff = sync.isOff;
    // Help is offered only while an earthquake or typhoon alert is active (a
    // request still open stays visible). In an earthquake it comes before
    // finding a shelter: people can be trapped or hurt where they are.
    final helpActive = alert.allowsHelpRequest;
    final showHelp =
        helpActive || context.watch<HelpRequestProvider>().hasActive;
    final helpFirst = alert.hazardType == 'earthquake' && helpActive;

    return PageScroll(
      onRefresh: _refresh,
      padding: const EdgeInsets.only(bottom: Space.xxl),
      children: [
        _Header(onSearch: () => _push(const SearchScreen())),
        const SizedBox(height: Space.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AlertBanner(
                status: alert,
                onDetails: () => _showAlertDetail(alert),
              ),
              if (syncOff) ...[
                const SizedBox(height: Space.md),
                const SyncOffNotice(),
              ],
              const SizedBox(height: Space.lg),
              if (showHelp && helpFirst) ...[
                RequestHelpCard(alertActive: helpActive),
                const SizedBox(height: Space.lg),
              ],
              PrimaryActionCard(
                icon: Icons.shield_rounded,
                title: 'Find nearest evacuation center',
                subtitle: 'We pick the closest open center and show you the '
                    'way.',
                isBusy: _starting,
                onTap: _findShelter,
              ),
              const SizedBox(height: Space.lg),
              if (showHelp && !helpFirst) ...[
                RequestHelpCard(alertActive: helpActive),
                const SizedBox(height: Space.lg),
              ],
              const LocationBanner(),
              _StatusStrip(
                roadsLoading: geo.isLoading,
                roadsFailed: geo.error != null,
                openCount: openCount,
                totalCount: visible.length,
                centersLoaded: !db.isLoading || db.evacuationCenters.isNotEmpty,
              ),
              const SizedBox(height: Space.lg),
              QuickActionGrid(actions: _quickActions(shell)),
              const SizedBox(height: Space.xl),
              SectionHeader(
                title: 'Nearest evacuation centers',
                subtitle: location.hasPosition
                    ? 'Straight-line distance from you'
                    : null,
                actionLabel: 'See all',
                onAction: () => shell.select(AppTab.centers),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.md),
        // Full-bleed so the cards can scroll past the screen edge.
        NearestCenters(
          ranked: nearest,
          isLoading: db.isLoading && db.evacuationCenters.isEmpty,
          onRoute: (center) => shell.showMap(center: center),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: Space.md),
              AreaNotice(hiddenCount: split.hiddenCount),
              if (visible.isEmpty && !db.isLoading) ...[
                const EmptyState(
                  icon: Icons.night_shelter_outlined,
                  title: 'No evacuation centers yet',
                  message: 'Centers will appear here once the MDRRMO adds '
                      'them.',
                ),
                const SizedBox(height: Space.md),
              ],
              const SizedBox(height: Space.lg),
              const SectionHeader(title: 'Emergency numbers'),
              const SizedBox(height: Space.md),
              const HotlinesCard(),
              const SizedBox(height: Space.sm),
              _HotlineFootnote(),
              const SizedBox(height: Space.xl),
              SectionHeader(
                title: 'Be ready',
                actionLabel: 'More',
                onAction: () => shell.select(AppTab.prepare),
              ),
              const SizedBox(height: Space.md),
              ReadinessCard(onTap: () => shell.select(AppTab.prepare)),
              const SizedBox(height: Space.md),
              const TipCard(),
            ],
          ),
        ),
      ],
    );
  }
}

/// App name, greeting, where the resident is, and the search bar.
class _Header extends StatelessWidget {
  const _Header({required this.onSearch});

  final VoidCallback onSearch;

  /// A greeting that matches the time of day, so the screen feels current
  /// without pretending to know anything it does not.
  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primaryContainer, scheme.surface],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, Space.lg, Space.gutter, Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ExcludeSemantics(
                  child: Icon(Icons.shield_rounded,
                      color: scheme.onPrimaryContainer),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'SmartEvac',
                      style: theme.textTheme.titleLarge
                          ?.copyWith(color: scheme.onPrimaryContainer),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            Text(_greeting, style: theme.textTheme.headlineSmall),
            const SizedBox(height: Space.xs),
            Row(
              children: [
                Icon(Icons.place_rounded,
                    size: 16, color: scheme.onSurfaceVariant),
                const SizedBox(width: Space.xs),
                Expanded(
                  child: Text(
                    AreaConfig.current.name,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.lg),
            _SearchBar(onTap: onSearch),
          ],
        ),
      ),
    );
  }
}

/// Looks like a search field but is a button: tapping opens the search screen,
/// which owns the real field. Keeps the home screen free of keyboard state.
class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Semantics(
      button: true,
      label: 'Search evacuation centers, places and streets',
      excludeSemantics: true,
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.xl),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: Space.lg, vertical: Space.md + 2),
            child: Row(
              children: [
                Icon(Icons.search_rounded, color: scheme.onSurfaceVariant),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Text(
                    'Search centers, places, streets',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What the app actually knows right now. Only real values.
class _StatusStrip extends StatelessWidget {
  const _StatusStrip({
    required this.roadsLoading,
    required this.roadsFailed,
    required this.openCount,
    required this.totalCount,
    required this.centersLoaded,
  });

  final bool roadsLoading;
  final bool roadsFailed;
  final int openCount;
  final int totalCount;
  final bool centersLoaded;

  @override
  Widget build(BuildContext context) {
    final StatusChip roads;
    if (roadsFailed) {
      roads = const StatusChip(
        tone: StatusTone.critical,
        label: 'Road map unavailable',
      );
    } else if (roadsLoading) {
      roads = const StatusChip(
        tone: StatusTone.info,
        label: 'Loading road map…',
        icon: Icons.sync_rounded,
      );
    } else {
      roads = const StatusChip(
        tone: StatusTone.open,
        label: 'Roads ready offline',
        icon: Icons.route_rounded,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: Wrap(
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [
          roads,
          if (centersLoaded)
            StatusChip(
              tone: openCount > 0 ? StatusTone.open : StatusTone.full,
              label: '$openCount of $totalCount centers open',
              icon: Icons.night_shelter_rounded,
            ),
        ],
      ),
    );
  }
}

class _HotlineFootnote extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      'Local Janiuay numbers are not set up yet. See '
      'assets/content/hotlines.json.',
      style: theme.textTheme.bodySmall
          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
    );
  }
}
