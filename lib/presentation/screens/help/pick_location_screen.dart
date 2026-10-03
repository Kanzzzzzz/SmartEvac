import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../../config/area_config.dart';
import '../../state/geojson_provider.dart';
import '../../state/settings_provider.dart';
import '../../theme/tokens.dart';
import '../map/basemaps.dart';
import '../map/layer_switcher.dart' show kTileUserAgent;

/// A full-screen map where the resident taps the spot they are at. Used when
/// there is no GPS fix (or the fix is wrong): the request is then marked as a
/// manual position. Pops with the chosen [LatLng], or null when dismissed.
class PickLocationScreen extends StatefulWidget {
  const PickLocationScreen({super.key, this.initial, this.tileProvider});

  /// Where the marker starts, if the resident already has a position to adjust.
  final LatLng? initial;

  /// For tests, so no tile is fetched.
  final TileProvider? tileProvider;

  @override
  State<PickLocationScreen> createState() => _PickLocationScreenState();
}

class _PickLocationScreenState extends State<PickLocationScreen> {
  static const AreaConfig _area = AreaConfig.current;

  LatLng? _picked;
  List<Polyline>? _roads;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null && _area.contains(initial)) _picked = initial;
  }

  List<Polyline> _roadLines(GeoJsonProvider geo, Color color) {
    // Each road segment exists as two directed edges; draw it once.
    return _roads ??= [
      for (final edge in geo.geoService.edges)
        if (edge.start.id.compareTo(edge.end.id) < 0)
          Polyline(
            points: [
              LatLng(edge.start.latitude, edge.start.longitude),
              LatLng(edge.end.latitude, edge.end.longitude),
            ],
            color: color,
            strokeWidth: 2,
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final geo = context.watch<GeoJsonProvider>();
    final basemap = Basemaps.byId(context.watch<SettingsProvider>().basemapId);
    final url = basemap.urlTemplate;
    final picked = _picked;

    return Scaffold(
      appBar: AppBar(title: const Text('Mark where you are')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(Space.lg),
            child: Text(
              picked == null
                  ? 'Tap the map where you are. Zoom in to be exact.'
                  : 'Tap again to move the marker.',
              style: theme.textTheme.bodyLarge,
            ),
          ),
          Expanded(
            child: Semantics(
              label: 'Map. Tap where you are.',
              child: FlutterMap(
                options: MapOptions(
                  initialCenter: picked ?? _area.center,
                  initialZoom: _area.defaultZoom,
                  minZoom: _area.minZoom,
                  maxZoom: _area.maxZoom,
                  backgroundColor: scheme.surfaceContainerHighest,
                  cameraConstraint: CameraConstraint.containCenter(
                      bounds: _area.cameraBounds),
                  interactionOptions: InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                  onTap: (_, point) => setState(() => _picked = point),
                ),
                children: [
                  if (url != null)
                    TileLayer(
                      urlTemplate: url,
                      subdomains: basemap.subdomains,
                      userAgentPackageName: kTileUserAgent,
                      tileProvider: widget.tileProvider,
                      maxNativeZoom: basemap.maxNativeZoom,
                      errorTileCallback: (_, _, _) {},
                    ),
                  // The bundled roads, so the map still says something when
                  // no tile can be loaded.
                  if (!geo.isLoading && geo.error == null)
                    PolylineLayer(
                      polylines: _roadLines(
                          geo,
                          theme.brightness == Brightness.dark
                              ? Colors.white.withValues(alpha: 0.28)
                              : scheme.primary.withValues(alpha: 0.32)),
                    ),
                  if (picked != null)
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: picked,
                          width: kMinTouch,
                          height: kMinTouch,
                          alignment: Alignment.topCenter,
                          child: Semantics(
                            label: 'Your marked position',
                            child: Icon(Icons.location_on_rounded,
                                size: 44, color: scheme.error),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(Space.lg),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed:
                      picked == null ? null : () => Navigator.pop(context, picked),
                  style: FilledButton.styleFrom(
                    minimumSize:
                        const Size(kMinTouch, kPrimaryButtonHeight),
                  ),
                  child: const Text('Use this spot'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
