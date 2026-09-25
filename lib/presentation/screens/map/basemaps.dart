import 'package:flutter/material.dart';

/// How a basemap is licensed, so the UI can be honest about it and so a
/// reviewer can see the trade-off at a glance.
enum BasemapLicence {
  /// No key, no signup, clear public usage policy.
  free,

  /// Reachable without a key, but the provider's terms restrict use.
  restricted,

  /// Ships inside the app. No requests, no limits.
  bundled,
}

/// One entry in the layer switcher.
///
/// Every provider here was checked for: a working key-free tile URL, the
/// zoom range this app needs (z14-18 over a town proper), and the attribution
/// the provider requires. See `docs/basemaps.md` for the findings and dates.
@immutable
class Basemap {
  const Basemap({
    required this.id,
    required this.label,
    required this.description,
    required this.icon,
    required this.licence,
    this.urlTemplate,
    this.subdomains = const [],
    this.maxNativeZoom = 19,
    required this.attribution,
    this.licenceNote,
  });

  /// Stored in preferences, so it must stay stable.
  final String id;

  final String label;
  final String description;
  final IconData icon;
  final BasemapLicence licence;

  /// Null for [BasemapLicence.bundled], which draws no tiles at all.
  final String? urlTemplate;
  final List<String> subdomains;

  /// Above this the tiles are upscaled instead of requested, which keeps the
  /// app inside each provider's zoom range.
  final int maxNativeZoom;

  /// Shown on the map whenever this basemap is active. Required by every
  /// provider below.
  final String attribution;

  /// Set when [licence] is not [BasemapLicence.free]: what the catch is.
  final String? licenceNote;

  bool get drawsTiles => urlTemplate != null;
}

/// The basemaps offered in the layer switcher.
///
/// Deliberately excluded, checked 2026-09-21:
///
/// - **CARTO** (`basemaps.cartocdn.com`) was this app's default. CARTO began
///   enforcing API keys in late August 2026 and now burns an
///   "API KEY REQUIRED" watermark into key-less tiles, so it had to go.
/// - **OpenTopoMap** is in survival mode and is dropping to zoom 13, which is
///   far too coarse for a town proper (this app needs z16-18).
/// - **OpenFreeMap** is genuinely key-free and unlimited, but serves *vector*
///   tiles. flutter_map renders raster; a vector renderer would add a heavy
///   dependency and cost frames on the low-end phones this app targets.
abstract final class Basemaps {
  /// OpenStreetMap's standard raster tiles. Key-free under the OSMF tile
  /// usage policy: an identifying User-Agent is required, and bulk or
  /// pre-seeded downloading is forbidden (which is why this app never
  /// prefetches tiles — see [offline] for the offline story).
  static const Basemap standard = Basemap(
    id: 'standard',
    label: 'Default',
    description: 'Streets and place names',
    icon: Icons.map_rounded,
    licence: BasemapLicence.free,
    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    maxNativeZoom: 19,
    attribution: '(c) OpenStreetMap contributors',
  );

  /// Esri World Imagery. It answers without a key, but Esri's terms require an
  /// ArcGIS licence and bar commercial use, so it is labelled in the UI.
  static const Basemap satellite = Basemap(
    id: 'satellite',
    label: 'Satellite',
    description: 'Aerial photos',
    icon: Icons.satellite_alt_rounded,
    licence: BasemapLicence.restricted,
    urlTemplate:
        'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
    maxNativeZoom: 18,
    attribution: 'Imagery (c) Esri, Maxar, Earthstar Geographics',
    licenceNote: 'Esri allows this for non-commercial use under an ArcGIS '
        'licence. Check their terms before publishing the app.',
  );

  /// No tiles at all: the bundled road network drawn on a plain background.
  ///
  /// This is the honest answer to "what happens in a storm with no signal".
  /// It uses no data, has no usage limit, and cannot be rate-limited, so it
  /// keeps working when a tile provider is unreachable or overloaded.
  static const Basemap offline = Basemap(
    id: 'offline',
    label: 'Offline',
    description: 'No data used. Roads stored on your phone',
    icon: Icons.wifi_off_rounded,
    licence: BasemapLicence.bundled,
    attribution: 'Roads (c) OpenStreetMap contributors',
  );

  static const List<Basemap> all = [standard, satellite, offline];

  /// The basemap saved under [id], or [standard] if it is unknown.
  static Basemap byId(String? id) {
    for (final b in all) {
      if (b.id == id) return b;
    }
    return standard;
  }
}
