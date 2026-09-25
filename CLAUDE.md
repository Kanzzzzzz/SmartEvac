# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

SmartEvac is a Flutter app (undergraduate thesis, WVSU Janiuay) for evacuation routing in Janiuay, Iloilo, Philippines. Residents get a road-network route to the nearest available evacuation center; MDRRMO admins manage centers, occupancy, road status and alarms. The thesis paper (`SmartEvac (Pre-Oral).docx`, one directory above this project) defines the goals: offline-first routing with A\*, admin-controlled road blocks, capacity-aware rerouting, and an audit trail. `THESIS_INCONSISTENCIES.md` lists where the paper and the app disagree; check it before claiming a thesis feature exists.

## Commands

Run from this directory (`evacuation_app/`). Flutter is installed at `C:\Users\HP\flutter` but is not on the default `PATH`; prefix commands with `$env:Path = "C:\Users\HP\flutter\bin;" + $env:Path` (PowerShell) or `export PATH="/c/Users/HP/flutter/bin:$PATH"` (Git Bash).

```
flutter pub get
flutter run                      # sqflite only supports Android/iOS/macOS (see below)
flutter analyze                  # clean: keep it at "No issues found"
flutter test                     # all tests (pure Dart / widget tests, no device needed)
flutter test test/road_graph_test.dart --plain-name "blocking a road"   # single test
```

`flutter build apk` can fail with "Unable to delete directory ...\build\app\intermediates\flutter\debug" because the project sits inside OneDrive and locks files in `build\`. If that happens, pause OneDrive sync or build from a copy outside OneDrive. `flutter build apk --debug` was last verified to build.

`sqflite` has no Windows/Linux support without `sqflite_common_ffi`, which is not a dependency, so tests never touch SQLite. `DatabaseProvider` takes optional `evacRepo` / `adminRepo` / `auditRepo` arguments; tests pass the in-memory subclasses in `test/support/admin_fakes.dart` and call `debugSignIn` / `debugSetCenters`. Widget-test helpers (fake location source, fake launcher, `pumpScreen`) are in `test/support/fakes.dart`. In widget tests `ListView`s build lazily, so use a tall window (`Size(360, 1800)`+) to find every card, and note the test font (Ahem) is about twice as wide as the real one.

## Covered area (MVP scope)

The MVP covers **Poblacion, Janiuay** only, on the thesis panel's advice.
`lib/config/area_config.dart` is the single source for the area name, centre,
bounds and zoom limits; `AreaConfig.current` is the one line to change to
expand (`AreaConfig.janiuay` is prepared for the whole municipality).

OSM has **no boundary polygon** for Poblacion, only a `place=suburb` node
(8292536127); the box is a documented 1.25 km half-width square around it, not
a surveyed boundary. `splitByArea` (`domain/services/area_filter.dart`) filters
centers, and **6 of the 14 bundled landmarks fall outside** (Madong, Matag-ub,
Damires, Jibolo and their schools, 2.1-4.2 km out). They are hidden, never
silently: `AreaNotice` states the count on Home and Centers. Set
`showPlacesOutside: true` to list them again.

The map camera uses `CameraConstraint.containCenter`, not `contain`: the area
is smaller than the viewport at `minZoom`, and `contain` asserts when it cannot
be satisfied.

## Architecture

Layered under `lib/`: `data/` (models, SQLite, repositories, GeoJSON source, bundled `content/` models) → `domain/services/` (pathfinding, `RoutePlanner`, center ranking, audit/road formatting, location and launcher seams) → `presentation/` (`theme/`, `widgets/`, `screens/`, `state/`). Providers wired in `main.dart`:

- `DatabaseProvider`: evacuation centers (plus `positionOf(center)` from the `Nodes` table), admin session, audit log. Admin mutations return `false` unless `_currentAdminId != null`, and each writes an `Admin_Updates` audit row; the UI must check that `bool` (`adminSave`). The admin session is persisted in `SharedPreferences` (`is_logged_in`, `admin_id`).
- `GeoJsonProvider`: owns `GeoJsonService` (the in-memory road graph) and the landmark list. It starts loading in its constructor; consumers check `isLoading` (`SplashScreen` waits on it rather than loading the graph itself).
- `RoadStatusProvider`: which roads/edges are blocked, shared by the admin dashboard and the user map. `revision` increments on every change so `MapScreen` can re-plan an active route.
- `SettingsProvider` (theme mode, text size, reduce motion, tips language, travel mode / ETA pace), `UserLocationProvider` (last known position and permission status; never invents a position), `ContentProvider` (loads `assets/content/guides.json` and `hotlines.json`), `PreparednessProvider` (go-bag, family plan, readiness score, all in `SharedPreferences`), and a `Launcher` (`tel:` / `sms:` via `url_launcher`). `ShellController` (owned by `AppShell`) holds the selected tab and passes "route to X" requests to the map (`showMap`).

### UI system

`presentation/theme/` is the only place colors, type and spacing are defined: `AppTheme` (Material 3, light + dark, bundled Atkinson Hyperlegible), `StatusColors` (a `ThemeExtension`: open/full/closed/blocked/flooded/damaged/info/warning/critical, always shown with an icon and a label) and `tokens.dart` (`Space`, `Radii`, `Motion`, `kMinTouch` = 48). `presentation/widgets/` holds the shared components (`AppCard`, `Pressable`, `StatusChip`, `CapacityMeter`, `CenterCard`, `ProgressRing`, `showConfirmDialog`, `showAppSnack`, `PageScroll`, ...). `test/status_colors_test.dart` enforces WCAG contrast (4.5:1 text, 3:1 UI) for every color pair in both themes.

### Two separate data stores

The road graph and the evacuation-center data live in different places and are joined only by coordinates:

1. **Road graph (in memory, from GeoJSON).** `GeoJsonService.parseGeoJson` (called by `loadJaniuayData`) reads `assets/data/updated_janiuay_road_network.geojson` (not `janiuay_road_network.geojson`, although both are bundled). Each LineString vertex becomes a `RoadNode` whose `id` is the string `"<lat>_<lng>"`; consecutive vertices become **two directed `RoadEdge`s** (one per direction) linked to each other through `RoadEdge.reverse`, weighted in meters. Roads join wherever identical coordinates produce identical ids. `nodes` is not deduplicated. Features with a `name` also become `RoadWay`s (`namedWays`, keyed by the OSM `@id`); that is the set of roads the dashboard can block (28 names, 92 ways; unnamed roads stay routable but cannot be blocked).
2. **SQLite (`smartevac.db`, schema version 2 in `DatabaseHelper`, foreign keys enforced via `PRAGMA foreign_keys = ON`).** Tables `Nodes`, `Edges`, `Evacuation_Centers`, `Admin_Accounts`, `Admin_Updates`. In practice `Nodes` only holds shelter points (one per center) and `Edges` is unused. Schema changes need a version bump plus an `_onUpgrade` step. Audit timestamps are stored as UTC ISO strings and converted to local time on read.

Startup in `main()`: `DatabaseProvider.initialize()` (creates the default admin `admin` / `admin123` if none exists, restores the session, loads centers and the audit log), then `syncEvacuationCentersFromLandmarks()`. That seeding runs **once per installation** (guarded by the `landmark_centers_seeded` preference) so centers an admin deletes are not recreated; landmark types `gym`, `school`, `plaza`, `court`, `center`, `evacuation` qualify, `Janiuay Plaza` is deliberately skipped in favor of `Janiuay Plaza Dome`, capacity depends on type, and each node + center pair is inserted in one transaction. Deleting a center also deletes its node.

### Routing, road blocking and capacity

`PathfindingService.findPath(start, end)` is a real A\* (priority = cost so far + straight-line distance, both measured with `latlong2`'s `Distance`, so the heuristic is consistent). It returns `List<RoadNode>` (empty if unreachable) and skips any edge whose `isAccessible` is false. Blocking is expressed by flipping that flag on live graph objects, never by rebuilding the graph.

- `RoadStatusProvider.setRoadStatus(roadId, status, edges: way.edges)` blocks/unblocks a whole road; `blockEdge`/`unblockEdge` do one segment. Both flag `edge.reverse` too, which is what makes a block work in both directions. Any new code that toggles `isAccessible` must do the same.
- The admin Roads tab builds its list once from `namedWays` with `buildRoadCatalog` and reads each road's status live from `RoadStatusProvider`, so changing a road there changes what the pathfinder uses. Block state is in memory only and resets when the app restarts.
- `RoutePlanner` (`domain/services/route_planner.dart`) wraps A\*: `plan(from, target)` and `planNearest(from, targets)` (shortest by road distance). `PlannedRoute.signature` changes when the sequence of roads changes.
- **Capacity-aware:** center status strings are `CenterStatus.open/full/closed`. `EvacuationCenter.isAvailable` = Open and not at capacity; auto-route only targets available centers, asking for a Full/Closed one routes to the nearest available instead, and a route in progress moves to another center if its target fills up or closes. `DatabaseProvider` flips a center to Full when occupancy reaches capacity and back to Open when there is room (Closed is never overridden, and a center at capacity cannot be reopened), logging an `AUTO_STATUS` audit row.

`MapScreen` (`presentation/screens/map_screen.dart` plus `screens/map/`) is a tab. Tapping "Find nearest safe shelter" on Home calls `ShellController.showMap(autoRoute: true)`; the map picks the request up even if it was not built yet. It gets its position from `UserLocationProvider` and never routes from a made-up spot: if GPS is unavailable the resident taps the map to say where they are. The bottom `RouteCard` has idle / locating / active / arrived / no-route states; arrival is within 40 m. ETA uses the pace from `SettingsProvider.travelMode` (83 / 60 / 50 m/min). Basemaps are defined in `screens/map/basemaps.dart` and picked with the layer
switcher (`screens/map/layer_switcher.dart`), which persists the choice through
`SettingsProvider.basemapId`. **CARTO was removed in September 2026 when it
began requiring an API key**; the default is now OpenStreetMap standard raster,
satellite is Esri (licence-restricted, labelled in the UI), and "Offline" draws
no tiles at all. Tiles are never pre-downloaded: the OSM tile policy forbids it.
See `docs/basemaps.md` before changing any of this.

### Preparedness content

Safety guides live in `assets/content/guides.json` (hazards, tips, go-bag, PAGASA wind signals and rainfall warnings) and `hotlines.json` (`national` 911 and 143; `local` is empty until the MDRRMO supplies verified numbers). Every string needs English, Filipino (`fil`) and Hiligaynon (`hil`); `test/content_test.dart` fails on a missing translation, a tip over 220 characters or a bad phone number. `reviewStatus` is `"draft"`: the text is drafted from public NDRRMC/PAGASA/PHIVOLCS/BFP guidance and the Filipino/Hiligaynon has not been reviewed by a native speaker or the MDRRMO. Set it to `"approved"` after review to remove the "translation not reviewed" notice.

## Known gaps

- No server or sync: admin and resident share one local database on one device (thesis FR-05 is not implemented).
- Residents get no hazard-alert screen; admin alarms are only recorded in the audit log and shown on the admin dashboard (the UI says so). They are lost when the dashboard closes.
- Road/alarm audit rows use `target_id = 0`; the road name and OSM way id are inside `update_action`. The log tab turns these into sentences with `describeAudit`.
- Road blocks are not persisted across restarts.
- Admins cannot create, edit or delete centers from the UI (the provider methods exist); centers are seeded from the landmarks file.
- The Filipino and Hiligaynon guide text is an unreviewed draft, and no local (Janiuay) hotline numbers are configured yet.
- `assets/data/smartevaclogo.png` has an opaque black background; the splash shows it as a rounded app-icon tile.

## Conventions

- Home is the landing screen and answers three questions in order: is there danger (`AlertBanner`), where do I go (the primary action, then `NearestCenters`), who do I call (`HotlinesCard`). The alert content is placeholder data behind one function, `AlertSource.current()` in `data/content/alert_status.dart`; nothing fetches a feed.
- Search (`screens/search/search_screen.dart`) covers centers, landmarks and named streets from data already on the phone, scoped to the covered area.
- Center photos are optional: drop a slugged JPEG into `assets/images/centers/` and `CenterPhoto` picks it up, otherwise it draws a placeholder. No stock images are bundled.
- Navigation: `SplashScreen` → `OnboardingScreen` (first run only) → `AppShell`, a bottom `NavigationBar` with Home / Map / Centers / Prepare / More (Settings). Tabs are built on first visit and kept alive; system back from another tab goes to Home. Admin: More → `AdminLoginScreen` → `AdminDashboardScreen` (Overview / Roads / Alerts / Log). Sub-pages use plain `Navigator` + `MaterialPageRoute` (no named routes).
- Screens must not define colors, font sizes or spacing literals: use `Theme.of(context)`, `StatusColors.of(context)` and `tokens.dart`. Body text is 16sp, nothing under 12sp, touch targets at least 48dp, and state is never carried by color alone (icon + label). Anything tappable needs a ripple (`InkWell`/`Pressable`/Material buttons), not a bare `GestureDetector`. Give controls a tooltip or `Semantics` label.
- Durations go through `Motion.of(context, ...)` so the system "remove animations" setting and the in-app "Reduce motion" switch both work; do not add `repeat()` animations.
- Actions that residents would feel (closing a road or center, alarms, sign out) ask with `showConfirmDialog` and, where reversible, offer Undo in `showAppSnack`. A save that returns `false` must be shown as an error.
- Use `CenterStatus` constants rather than `'Open'`/`'Full'`/`'Closed'` literals.
- Passwords are bcrypt-hashed via `AdminRepository`; never store or compare plaintext.
- `applicationId` is still `com.example.evacuation_app` and the tile user agent says `com.smartevac.app`; renaming the package is a separate change that touches the Kotlin sources.
