# Map tiles: what SmartEvac uses and why

Checked **21 September 2026**. Re-check before release — tile policies change,
and one of them changed under this project already.

SmartEvac needs zoom **14–18** over a town of about 2.5 km across, from a
public Android app, with **no API key, no signup and no card**.

## What ships

| Layer | Source | Key needed | Attribution shown |
|---|---|---|---|
| **Default** | OpenStreetMap standard raster — `https://tile.openstreetmap.org/{z}/{x}/{y}.png` | No | `(c) OpenStreetMap contributors` |
| **Satellite** | Esri World Imagery — `https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}` | No | `Imagery (c) Esri, Maxar, Earthstar Geographics` |
| **Offline** | The road network bundled in the app. No tiles at all. | No | `Roads (c) OpenStreetMap contributors` |

All three are defined in `lib/presentation/screens/map/basemaps.dart`. Adding
or swapping one is a single entry in `Basemaps.all`.

### Conditions attached

**OpenStreetMap** is free but its [tile usage policy](https://operations.osmfoundation.org/policies/tiles/)
is binding, and the app follows it:

- An identifying `User-Agent` is sent (`kTileUserAgent`), not a library default.
- **No tile is ever pre-downloaded.** No prefetch, no "save this area" button,
  no offline tile archive. The policy forbids all of it.
- OSMF may block any app whose traffic degrades the service, without notice.

**Esri World Imagery** answers without a key, but Esri's terms require an
ArcGIS licence and **bar commercial use**. Acceptable for a thesis; **check
Esri's terms before publishing**. The layer switcher states this on screen
rather than hiding it. If it becomes a problem, delete the `satellite` entry —
nothing else depends on it.

## Rejected, with reasons

**CARTO** (`basemaps.cartocdn.com`) — *was this app's default.* CARTO began
enforcing API keys in **late August 2026** and now burns an
`API KEY REQUIRED` watermark into key-less tiles. Their free tier still exists
(about 5 million tiles/month) but needs a key, so it fails the brief. **This is
why the default changed.**

**OpenTopoMap** — the terrain option originally asked for. The public server is
in survival mode and is **dropping to zoom 13**. This app needs 16–18, so it
would show nothing useful. Not wired in.

**OpenFreeMap** — genuinely key-free, unlimited, commercial use allowed, no
watermark. It serves **vector** tiles for MapLibre. `flutter_map` renders
raster; adding a vector renderer (`vector_map_tiles`) means shipping a style
engine and paying for it in frames on exactly the low-end phones this app
targets. **Worth revisiting** if the map is ever rebuilt on `maplibre_gl`.

**MapTiler, Stadia, Thunderforest** — all require a key. Out by the brief.

## Why "Offline" replaced "Terrain"

Terrain contours add little over 2.5 km of flat town, and no key-free provider
serves them at the zooms needed. The third slot is far more useful as a layer
that **makes no network requests at all**: it draws the bundled road network,
the centers and the route on a plain background.

That means the map still works when the signal is gone, when a tile provider is
down, or when someone is rationing mobile data during a storm — which is when
this app gets opened. It also cannot be rate-limited or blocked.

## Load during a disaster

This is the real risk. If an advisory sends the whole town into the app at
once, every phone requests tiles from OSMF's donated servers at the same
moment, from a narrow set of IP ranges. Likely outcomes: slow tiles, then
rate-limiting, then blocking.

What protects the app today:

1. **Routing never touches the network.** A\* runs on the bundled graph, so a
   tile outage degrades the picture, not the directions.
2. **The Offline layer.** One tap and the app stops requesting tiles entirely.
3. **The area is tiny.** Poblacion at z14–18 is a few hundred tiles, and
   `flutter_map` caches in memory for the session.

If the app goes beyond a pilot, **self-host tiles**: run a small PMTiles or
`tileserver-gl` extract for Janiuay (a few hundred MB) behind a CDN, and point
`Basemaps.standard.urlTemplate` at it. That removes the dependency on donated
infrastructure, removes the policy risk, and would let the app legitimately
bundle tiles for offline use, which the OSMF policy currently forbids.
