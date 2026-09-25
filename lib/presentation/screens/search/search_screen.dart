import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../../config/area_config.dart';
import '../../../data/models/evacuation_center.dart';
import '../../../domain/services/area_filter.dart';
import '../../format.dart';
import '../../state/database_provider.dart';
import '../../state/geojson_provider.dart';
import '../../state/shell_controller.dart';
import '../../state/user_location_provider.dart';
import '../../theme/tokens.dart';
import '../../widgets/state_views.dart';
import '../../widgets/status_chip.dart';

/// What a search result points at.
enum ResultKind { center, place, street }

class SearchResult {
  const SearchResult({
    required this.kind,
    required this.title,
    required this.subtitle,
    this.center,
    this.position,
  });

  final ResultKind kind;
  final String title;
  final String subtitle;

  /// Set when this result is an evacuation center, so it can be routed to.
  final EvacuationCenter? center;

  /// Where to move the map. Null for a center without a known position.
  final LatLng? position;

  IconData get icon => switch (kind) {
        ResultKind.center => Icons.night_shelter_rounded,
        ResultKind.place => Icons.place_rounded,
        ResultKind.street => Icons.signpost_rounded,
      };
}

/// Searches evacuation centers, landmarks and street names.
///
/// Everything comes from data already on the phone — the SQLite centers, the
/// bundled landmarks and the named ways of the road graph — so search works
/// with no signal. Results are limited to the covered area (see [AreaConfig]).
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<SearchResult> _search(String raw) {
    final q = raw.trim().toLowerCase();
    if (q.isEmpty) return const [];

    final db = context.read<DatabaseProvider>();
    final geo = context.read<GeoJsonProvider>();
    final area = AreaConfig.current;
    final results = <SearchResult>[];

    // Centers first: they are what someone in a hurry is looking for.
    final split = splitByArea(db.evacuationCenters, db.positionOf);
    for (final c in split.visible) {
      if (!c.centerName.toLowerCase().contains(q)) continue;
      results.add(SearchResult(
        kind: ResultKind.center,
        title: c.centerName,
        subtitle: '${labelForCenter(c)} · '
            '${c.currentOccupancy} of ${c.maxCapacity} places taken',
        center: c,
        position: db.positionOf(c),
      ));
    }

    // Landmarks, skipping any that are already listed as a center.
    final named = {for (final r in results) r.title.toLowerCase()};
    for (final l in geo.landmarks) {
      if (!l.name.toLowerCase().contains(q)) continue;
      if (named.contains(l.name.toLowerCase())) continue;
      if (!area.contains(l.position)) continue;
      results.add(SearchResult(
        kind: ResultKind.place,
        title: l.name,
        subtitle: l.address,
        position: l.position,
      ));
    }

    // Streets, one entry per name even when the road is several ways.
    final seenStreets = <String>{};
    for (final way in geo.geoService.namedWays) {
      if (!way.name.toLowerCase().contains(q)) continue;
      if (!seenStreets.add(way.name.toLowerCase())) continue;
      if (!area.contains(way.midpoint)) continue;
      results.add(SearchResult(
        kind: ResultKind.street,
        title: way.name,
        subtitle: way.highway,
        position: way.midpoint,
      ));
    }
    return results;
  }

  void _open(SearchResult result) {
    final shell = context.read<ShellController>();
    if (result.center != null) {
      shell.showMap(center: result.center);
    } else if (result.position != null) {
      shell.showMapAt(result.position!, label: result.title);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final me = context.watch<UserLocationProvider>().position;
    final results = _search(_query.text);
    const distance = Distance();

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Search centers, places, streets',
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            suffixIcon: _query.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      _query.clear();
                      setState(() {});
                    },
                  ),
          ),
        ),
      ),
      body: _query.text.trim().isEmpty
          ? const EmptyState(
              icon: Icons.search_rounded,
              title: 'Search SmartEvac',
              message: 'Find an evacuation center, a landmark or a street in '
                  'Poblacion. Works without internet.',
            )
          : results.isEmpty
              ? EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Nothing matches "${_query.text.trim()}"',
                  message: 'This version only covers '
                      '${AreaConfig.current.name}.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: Space.sm),
                  itemCount: results.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final r = results[i];
                    final away = (me != null && r.position != null)
                        ? formatDistance(
                            distance.as(LengthUnit.Meter, me, r.position!))
                        : null;
                    return ListTile(
                      minTileHeight: 64,
                      leading: Icon(r.icon, color: theme.colorScheme.primary),
                      title: Text(r.title),
                      subtitle: Text(
                        away == null ? r.subtitle : '${r.subtitle} · $away away',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _open(r),
                    );
                  },
                ),
    );
  }
}
