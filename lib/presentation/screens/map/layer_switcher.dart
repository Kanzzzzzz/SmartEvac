import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../config/area_config.dart';
import '../../theme/status_colors.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import 'basemaps.dart';

/// Sent as the User-Agent for every tile request. The OSM tile usage policy
/// requires an agent that identifies the app, not a library default.
const String kTileUserAgent = 'com.smartevac.app';

/// The layers panel, in the shape people know from Google Maps: a row of
/// labelled thumbnails with the active one highlighted.
///
/// Switching only changes which tiles are drawn. The camera, the route and
/// every marker belong to the map screen and are left untouched.
class LayerSwitcherSheet extends StatelessWidget {
  const LayerSwitcherSheet({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final Basemap selected;
  final ValueChanged<Basemap> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SafeArea(
      child: SingleChildScrollView(
        padding:
            const EdgeInsets.fromLTRB(Space.xl, Space.xs, Space.xl, Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text('Map layers', style: theme.textTheme.titleLarge),
            ),
            const SizedBox(height: Space.lg),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final map in Basemaps.all) ...[
                  Expanded(
                    child: _LayerTile(
                      basemap: map,
                      isSelected: map.id == selected.id,
                      onTap: () => onSelected(map),
                    ),
                  ),
                  if (map != Basemaps.all.last) const SizedBox(width: Space.md),
                ],
              ],
            ),
            if (selected.licenceNote != null) ...[
              const SizedBox(height: Space.lg),
              _Note(text: selected.licenceNote!, tone: StatusTone.warning),
            ],
            if (selected.licence == BasemapLicence.bundled) ...[
              const SizedBox(height: Space.lg),
              const _Note(
                text: 'This layer uses no mobile data. Only the roads stored '
                    'on your phone are drawn, so it keeps working with no '
                    'signal.',
                tone: StatusTone.open,
              ),
            ],
            const SizedBox(height: Space.xl),
            Text('What the colors mean', style: theme.textTheme.titleMedium),
            const SizedBox(height: Space.md),
            const _Legend(),
            const SizedBox(height: Space.xl),
            Text(
              selected.attribution,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: Space.xs),
            Text(
              'Covers ${AreaConfig.current.name}.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// One thumbnail. For the tile layers the preview is a tiny live map of the
/// town center, so the choice shows the real imagery rather than a mock-up.
class _LayerTile extends StatelessWidget {
  const _LayerTile({
    required this.basemap,
    required this.isSelected,
    required this.onTap,
  });

  final Basemap basemap;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = isSelected ? '. Selected' : '';

    return Pressable(
      onTap: onTap,
      borderRadius: Radii.mdAll,
      semanticLabel: '${basemap.label}. ${basemap.description}$state',
      minSize: const Size(kMinTouch, kMinTouch),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: 76,
            decoration: BoxDecoration(
              borderRadius: Radii.mdAll,
              border: Border.all(
                color: isSelected ? scheme.primary : scheme.outlineVariant,
                width: isSelected ? 3 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _Preview(basemap: basemap),
                if (isSelected)
                  Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Icon(Icons.check_rounded,
                              size: 14, color: scheme.onPrimary),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Space.sm),
          Text(
            basemap.label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: isSelected ? scheme.primary : scheme.onSurface,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// A small non-interactive map showing the town center in this style.
class _Preview extends StatelessWidget {
  const _Preview({required this.basemap});

  final Basemap basemap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (!basemap.drawsTiles) {
      // The offline layer has nothing to fetch, so show what it looks like.
      return ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: Center(child: Icon(basemap.icon, color: scheme.onSurfaceVariant)),
      );
    }

    return ExcludeSemantics(
      child: FlutterMap(
        options: MapOptions(
          initialCenter: AreaConfig.current.center,
          initialZoom: 15,
          // A picture, not a map: no gestures.
          interactionOptions:
              const InteractionOptions(flags: InteractiveFlag.none),
        ),
        children: [
          TileLayer(
            urlTemplate: basemap.urlTemplate,
            subdomains: basemap.subdomains,
            userAgentPackageName: kTileUserAgent,
            maxNativeZoom: basemap.maxNativeZoom,
            errorTileCallback: (_, _, _) {},
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text, required this.tone});

  final String text;
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = StatusColors.of(context).tone(tone);
    return DecoratedBox(
      decoration:
          BoxDecoration(color: colors.background, borderRadius: Radii.mdAll),
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(tone.icon, size: 20, color: colors.foreground),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = StatusColors.of(context);
    return Column(
      children: [
        _LegendRow(color: scheme.primary, text: 'Your route'),
        _LegendRow(
          color: scheme.error,
          text: 'Road closed by the MDRRMO. Tap the sign on it to see which '
              'road and why.',
        ),
        _LegendRow(
          color: status.open.foreground,
          text: 'Center that can take people',
        ),
        _LegendRow(
          color: status.full.foreground,
          text: 'Center that is full or closed',
        ),
      ],
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs + 2),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 8,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}
