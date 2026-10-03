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

`sqflite` has no Windows/Linux support without `sqflite_common_ffi`, which is not a dependency, so tests never touch SQLite. `DatabaseProvider` takes optional `evacRepo` / `backend` (an `AdminBackend`) / `cache` arguments; tests pass `FakeCenterRepo` and the scripted `FakeAdminBackend` from `test/support/admin_fakes.dart` (bundled as `AdminBed`, which also mimics the server's clamping and audit rows) and call `debugSignIn` / `debugSetCenters`. Widget-test helpers (fake location source, fake launcher, `pumpScreen`) are in `test/support/fakes.dart`. In widget tests `ListView`s build lazily, so use a tall window (`Size(360, 1800)`+) to find every card, and note the test font (Ahem) is about twice as wide as the real one.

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

- `DatabaseProvider`: evacuation centers (plus `positionOf(center)` from the `Nodes` table), the officer session and the audit log. Officers sign in with Supabase Auth through an `AdminBackend` (`data/admin/admin_backend.dart`); see "Officer sign-in and center writes" below. Center writes return an `AdminResult` (`ok` + a message in words for the officer); the UI shows that message (`adminSave`). Nothing an officer does is recorded on the phone.
- `GeoJsonProvider`: owns `GeoJsonService` (the in-memory road graph) and the landmark list. It starts loading in its constructor; consumers check `isLoading` (`SplashScreen` waits on it rather than loading the graph itself).
- `RoadStatusProvider`: which roads/edges are blocked, shared by the admin dashboard and the user map. `revision` increments on every change so `MapScreen` can re-plan an active route.
- `SettingsProvider` (theme mode, text size, reduce motion, tips language, travel mode / ETA pace), `UserLocationProvider` (last known position and permission status; never invents a position), `ContentProvider` (loads `assets/content/guides.json` and `hotlines.json`), `PreparednessProvider` (go-bag, family plan, readiness score, all in `SharedPreferences`), and a `Launcher` (`tel:` / `sms:` via `url_launcher`). `ShellController` (owned by `AppShell`) holds the selected tab and passes "route to X" requests to the map (`showMap`).

### UI system

`presentation/theme/` is the only place colors, type and spacing are defined: `AppTheme` (Material 3, light + dark, bundled Atkinson Hyperlegible), `StatusColors` (a `ThemeExtension`: open/full/closed/blocked/flooded/damaged/info/warning/critical, always shown with an icon and a label) and `tokens.dart` (`Space`, `Radii`, `Motion`, `kMinTouch` = 48). `presentation/widgets/` holds the shared components (`AppCard`, `Pressable`, `StatusChip`, `CapacityMeter`, `CenterCard`, `ProgressRing`, `showConfirmDialog`, `showAppSnack`, `PageScroll`, ...). `test/status_colors_test.dart` enforces WCAG contrast (4.5:1 text, 3:1 UI) for every color pair in both themes.

### Two separate data stores

The road graph and the evacuation-center data live in different places and are joined only by coordinates:

1. **Road graph (in memory, from GeoJSON).** `GeoJsonService.parseGeoJson` (called by `loadJaniuayData`) reads `assets/data/updated_janiuay_road_network.geojson` (not `janiuay_road_network.geojson`, although both are bundled). Each LineString vertex becomes a `RoadNode` whose `id` is the string `"<lat>_<lng>"`; consecutive vertices become **two directed `RoadEdge`s** (one per direction) linked to each other through `RoadEdge.reverse`, weighted in meters. Roads join wherever identical coordinates produce identical ids. `nodes` is not deduplicated. Features with a `name` also become `RoadWay`s (`namedWays`, keyed by the OSM `@id`); that is the set of roads the dashboard can block (28 names, 92 ways; unnamed roads stay routable but cannot be blocked).
2. **SQLite (`smartevac.db`, schema version 7 in `DatabaseHelper`, foreign keys enforced via `PRAGMA foreign_keys = ON`).** Tables `Nodes`, `Edges`, `Evacuation_Centers` (with `is_shelter` and `server_id`), `Admin_Accounts` (unused and always empty since version 6; kept so fresh and upgraded installs match), `Admin_Updates` (old local audit rows, kept, never written; `admin_id` is text), `Road_Status`, `Sync_State`, `Disaster_State`, `Incident_Markers` (these four belong to the sync below) and `Help_Outbox` (version 7: the help requests below). In practice `Nodes` only holds shelter points (one per center) and `Edges` is unused. Schema changes need a version bump plus an `_onUpgrade` step. Audit timestamps are stored as UTC ISO strings and converted to local time on read.

Startup in `main()`: the Supabase client first (it holds the officer session), then `DatabaseProvider.initialize()` (removes the old `is_logged_in` / `admin_id` preferences, restores the officer from the SDK session plus the cached profile, loads centers), then `syncEvacuationCentersFromLandmarks()`. That seeding runs **once per installation** (guarded by the `landmark_centers_seeded` preference) so centers an admin deletes are not recreated; landmark types `gym`, `school`, `plaza`, `court`, `center`, `evacuation` qualify, `Janiuay Plaza` is deliberately skipped in favor of `Janiuay Plaza Dome`, capacity depends on type, and each node + center pair is inserted in one transaction. Deleting a center also deletes its node.

### Routing, road blocking and capacity

`PathfindingService.findPath(start, end)` is a real A\* (priority = cost so far + straight-line distance, both measured with `latlong2`'s `Distance`, so the heuristic is consistent). It returns `List<RoadNode>` (empty if unreachable) and skips any edge whose `isAccessible` is false. Blocking is expressed by flipping that flag on live graph objects, never by rebuilding the graph.

- `RoadStatusProvider.setRoadStatus(roadId, status, edges: way.edges)` blocks/unblocks a whole road; `blockEdge`/`unblockEdge` do one segment. Both flag `edge.reverse` too, which is what makes a block work in both directions. Any new code that toggles `isAccessible` must do the same. Admin ids passed to these are Supabase user ids (`String?`).
- The admin Roads tab is "Active closures": a read-only list of `RoadStatusProvider.closures` (road name or "Unnamed road", icon + label, reason, updated time). Closures come only from the sync, one per road *segment*: `Road_Status` rows keyed by `roadPairKey(a, b)` (the sorted node pair, the same key as the server's `segment_id`), restored into the graph by `loadPersistedStatuses(namedWays, edgeIndex: geoService.edgeIndex)` at startup and after every sync. Both directions of a segment are flagged; `revision` is bumped so a route in progress re-plans. On the map every closed segment (`RoadStatusProvider.segmentClosures`) gets a `RoadClosureMarker` at its midpoint, with the icon and word of its status (block / water / construction for blocked / flooded / damaged), so the red line is never the only sign.
- `RoutePlanner` (`domain/services/route_planner.dart`) wraps A\*: `plan(from, target)` and `planNearest(from, targets)` (shortest by road distance). `PlannedRoute.signature` changes when the sequence of roads changes.
- **Capacity-aware:** center status strings are `CenterStatus.open/full/closed`. `EvacuationCenter.isAvailable` = Open and not at capacity; auto-route only targets available centers, asking for a Full/Closed one routes to the nearest available instead, and a route in progress moves to another center if its target fills up or closes. The server's `adjust_center_occupancy` flips a center to Full when occupancy reaches capacity and back to Open when there is room (Closed is never overridden, and a center at capacity cannot be reopened); the phone just applies the status the server returns.

`MapScreen` (`presentation/screens/map_screen.dart` plus `screens/map/`) is a tab. Tapping "Find nearest safe shelter" on Home calls `ShellController.showMap(autoRoute: true)`; the map picks the request up even if it was not built yet. It gets its position from `UserLocationProvider` and never routes from a made-up spot: if GPS is unavailable the resident taps the map to say where they are. The bottom `RouteCard` has idle / locating / active / arrived / no-route states; arrival is within 40 m. ETA uses the pace from `SettingsProvider.travelMode` (83 / 60 / 50 m/min). Basemaps are defined in `screens/map/basemaps.dart` and picked with the layer
switcher (`screens/map/layer_switcher.dart`), which persists the choice through
`SettingsProvider.basemapId`. **CARTO was removed in September 2026 when it
began requiring an API key**; the default is now OpenStreetMap standard raster,
satellite is Esri (licence-restricted, labelled in the UI), and "Offline" draws
no tiles at all. Tiles are never pre-downloaded: the OSM tile policy forbids it.
See `docs/basemaps.md` before changing any of this.

### Preparedness content

Safety guides live in `assets/content/guides.json` (hazards, tips, go-bag, PAGASA wind signals and rainfall warnings) and `hotlines.json` (`national` 911 and 143; `local` holds the MDRRMO, PNP, BFP and RHU Janiuay numbers, listed first; `help` names the one the Help button calls (the MDRRMO). Numbers are shown as written (`0930 920 0205`) and `telUri` dials them as `+63...`). Every string needs English, Filipino (`fil`) and Hiligaynon (`hil`); `test/content_test.dart` fails on a missing translation, a tip over 220 characters or a bad phone number. `reviewStatus` is `"draft"`: the text is drafted from public NDRRMC/PAGASA/PHIVOLCS/BFP guidance and the Filipino/Hiligaynon has not been reviewed by a native speaker or the MDRRMO. Set it to `"approved"` after review to remove the "translation not reviewed" notice.

## Read-only sync for residents (Supabase, no sign-in)

The phone pulls shared data from the same Supabase project the web dashboard writes to, using the **anon** key (never service_role; `SupabaseConfig` refuses one). Residents need no login and the sync itself never writes to the server (officers' writes are in the next section).

- **Config.** `SupabaseConfig.load()` (`config/supabase_config.dart`) reads `--dart-define` `SUPABASE_URL` + `SUPABASE_ANON_KEY` first (only as a pair), else the bundled asset `config/supabase.json` (gitignored; copy `config/supabase.example.json` once). `pubspec.yaml` declares the `config/` directory, not the file, so a clone without it still builds. Nothing usable (no file, bad JSON, example placeholders, a service_role key from either source) means `SupabaseSettings.problem` is set, no client is created, sync and officer sign-in are off, and Home (`SyncProvider.isOff`) and the sign-in screen (`DatabaseProvider.canSignIn`) show `SyncOffNotice` ("Sync is off in this build") in every build type. A missing config, an offline start or a failed `Supabase.initialize` can never block or crash startup. Tests: `supabase_config_test`.
- **`SyncService.pull()`** (`data/sync/`): 10 s timeout on the server conversation. Reads `ledger_meta`; does nothing if its `graph_version` differs from `kGraphVersion` (`poblacion-v1`) and only refreshes the "last synced" time if `current_version` equals `Sync_State.last_synced_version`. Otherwise it fetches `segment_status`, `map_evacuation_centers`, `disaster_state` and active `incident_markers` (paged past the 1,000-row limit), validates every row (`remote_models.dart`, pure and unit-tested; a bad row fails the pull), then replaces the local copies and `Sync_State` in **one transaction**. Any failure leaves the existing data untouched.
- **Centers** are matched by `server_id`, or by name the first time (rows with no `server_id`), and take status (lower case on the server, `Open/Full/Closed` here, mapped only in `mapCenterStatus`), occupancy, capacity and `is_shelter` from the server; server centers missing locally are inserted; local-only centers are left alone.
- **Closures** replace every `Road_Status` row (a segment absent from the server is open). Segments the phone's graph does not contain are counted in `SyncResult.unmatchedSegments`, logged and not applied.
- **`SyncProvider`** owns what the UI reads (`alert`, `incidents`, `lastSyncedAt`) and reloads centers and road closures after a pull. It pulls after the splash screen (not awaited), on app resume, on Home pull-to-refresh, and live: while the app is in the foreground `LiveSync` (`data/sync/live_sync.dart`) keeps an anon Realtime subscription on `ledger_meta` (`SupabaseLedgerFeed`) and starts a pull 0.5 to 2 s (random) after a change; a burst is one pull, a change during a pull runs once more after it. Paused unsubscribes, resumed resubscribes and pulls. A lost channel is retried quietly (1 s doubling to 30 s, plus jitter) and pulls once back; nothing is shown to the resident. Needs `ledger_meta` in the `supabase_realtime` publication. Banner and fire pins come from the SQLite cache, so they survive an offline restart.
- **Fire pins** (`FireMarker`) show a flame icon and "Fire reported at <time>" for each active incident; tapping shows the note. Display only: routing never reads them.
- Tests: `live_sync_fake_test` (fake channel, fake clock; `test/support/live_fakes.dart`), `sync_mapping_test`, `sync_service_test` (real SQLite via ffi, scripted server), `road_closure_sync_test`, `sync_provider_test`; `SMARTEVAC_LIVE=1 flutter test test/live_sync_test.dart` makes one real pull from production with the anon key; `SMARTEVAC_LIVE=1 flutter test test/live_ledger_test.dart` has an officer change a center (+1, -1) and checks a listening phone follows without a refresh (WRITES: two audit rows and two ledger versions).

## Officer sign-in and center writes (Supabase Auth)

- **Sign-in.** More → `AdminLoginScreen`: email + password through `supabase_flutter` (`SupabaseAdminBackend.signIn`). Right after, the user's `admin_profiles` row is read; no row → the session is ended again and the form says "No admin profile for this account" (offline, wrong password and any other error each get a plain message). The SDK keeps the session, so a restart, offline too, is still signed in: `main()` starts Supabase before `DatabaseProvider` and no longer disables token refresh. Name and role are cached in `SharedPreferences` (`AdminCache`, display only) and shown in the dashboard header; `refreshProfile()` (app start and dashboard open) re-reads the row and signs out a user whose row is gone. Admin ids are the auth user id, a UUID string. There are no local accounts, no bcrypt and no default `admin` / `admin123`; the v6 schema upgrade empties `Admin_Accounts` on existing installs.
- **Writes are online only.** Status, add people and remove people call `set_center_status` / `adjust_center_occupancy` with the center's `server_id` (`EvacuationCenter.serverId`). Only after the server answers are its values applied locally (`EvacuationCenterRepository.applyServerValues`) and a pull started (`DatabaseProvider.pullFromServer`, wired to `SyncProvider.sync` in `main()`). Offline, timed out or any error: nothing changes locally and the officer gets a message ("You're offline. Changes can't be saved until you're connected." for no network). There is no write queue. The server decides clamping and status; Undo is just another write. Writes look the center up among the **shelters** only, so a non-shelter can never be changed from the phone, like every other admin surface.
- **Log tab.** The latest 100 rows of `log_entries` (RLS lets only admins read it), newest first, turned into sentences by `describeLogEntry` (`domain/services/audit_formatter.dart`: the server's `CENTER_*` / `SEGMENT_*` / `DISASTER_*` / `INCIDENT_*` codes, then the older `UPDATE_STATUS: ...` patterns, then a readable fallback with the raw values for unknown codes). The last good read is cached for offline viewing and cleared at sign-out. The phone writes no audit rows.
- **Roads tab** stays read-only (closures arrive by sync).
- **Tests.** `admin_session_test` (provider against `FakeAdminBackend`: sign-in states, restore, write path, log cache), `supabase_admin_backend_test` (the real backend over a mocked HTTP client), `admin_dashboard_test`, `database_migration_test` (v5 to v6 with real SQLite). `SMARTEVAC_LIVE=1 flutter test test/live_admin_test.dart` runs the officer path against production with the accounts in `../smartevac-web/.env.test.local` (`E2E_ADMIN_*`, `E2E_NONADMIN_*`; never copy them into mobile files). It WRITES: one center's occupancy +1 then -1, which leaves two audit rows and two ledger versions on the server.

## Help requests (residents, anon key, no login)

"Request help" and the "Call MDRRMO" button under it appear on Home **only while an earthquake or typhoon alert is active** (`AlertStatus.allowsHelpRequest`: synced `hazard_type` earthquake/typhoon and level above normal); otherwise Home shows neither (the MDRRMO number stays in the emergency numbers). A request still open stays visible as its status tile even with no alert (`RequestHelpCard(alertActive: false)`). `HomeScreen` puts the card above "Find nearest evacuation center" for an earthquake. Server side is `supabase/migrations/20261002100000_help_requests.sql` (`submit_help_request`, `get_help_request_status`, `cancel_help_request`; admins use `set_help_request_status` on the web).

- **Flow.** `HoldToConfirmButton` (press and hold 2 s, visible fill; the hold ignores "reduce motion"; a screen-reader action opens the form instead) → `HelpRequestSheet` (tag chips, note ≤ 280, contact ≤ 30, GPS with accuracy and age, or "Mark on the map" via `PickLocationScreen` which sends `manual_location = true`; **never a made-up position**, and a position outside the server's Janiuay extent is not sendable) → a one-time privacy notice before the first send (`HelpIdentity.privacyAcknowledged`) → `HelpStatusScreen`. Under the button: the MDRRMO number (`hotlines.json` `help`), tap to call, and "This does not replace calling emergency services." With no Supabase config the card says "Sync is off in this build…" and keeps only the call.
- **Identity.** `HelpIdentity`: a random v4 `device_id` made once (SharedPreferences `help_device_id`); a new `request_id` per request. No account, no name.
- **Outbox.** `Help_Outbox` (`SqliteHelpOutbox`, `HelpOutboxStore`) is written *before* sending (attempt counted first), so a request survives restarts. `HelpRequestProvider` sends at once; failures are retried at launch (`start()`), on resume and every 15 s while the app is open, until the server confirms (`server_status` set) or refuses it for good. Only SQLSTATE `P0001`/`22xxx`/`23514` from the functions (minus the "Too many requests" rate limit) are final (`classifyHelpError`) and are shown as "Not sent" with the server's sentence; everything else retries. If `submit_help_request` answers with a different `request_id` (a merge into the device's open request) the row is re-keyed to it (`HelpOutboxStore.replace`).
- **Status.** `helpStatusView` maps the *server's* status: not confirmed → "Queued, not sent yet"; `new` → "Sent, not yet confirmed by MDRRMO. If life-threatening, also call <number>"; `acknowledged` → "Received by MDRRMO"; `responding` → "MDRRMO is responding"; `resolved`; `cancelled`. Nothing says help is coming before the server does. The status screen polls `get_help_request_status` every 10 s while open; a request the server does not know goes back to queued and is sent again.
- **"I'm okay now".** Never-tried request: removed locally. Sent request: `cancel_help_request`; offline it changes nothing and says so. A request sent but never confirmed (the server may have it) gets `cancel_requested` and is cancelled on the next contact, never re-sent.
- **Tests.** `help_request_provider_test` (outbox, retry cadence, merge adoption, errors, status mapping, cancel), `help_backend_test` (real client over mocked HTTP), `help_outbox_test` (real SQLite, restart), `hold_to_confirm_test`, `help_ui_test`, the v6 → v7 group in `database_migration_test`. `SMARTEVAC_LIVE=1 flutter test test/live_help_test.dart` runs the whole path against production (anon submit with "TEST" in the note, status, Test Admin acknowledges through `set_help_request_status` using `../smartevac-web/.env.test.local`, phone shows "Received", resident cancels). It WRITES: one cancelled `help_requests` row, one `admin_updates` audit row and one `help_request_submissions` row.
- **Out of scope:** SMS, push, background sending, any account UI.

## Alert notifications (push)

Firebase Cloud Messaging topic push, Android only. A push never carries the alert: the banner and screens read only synced data; a push shows its notification and starts a pull (`SyncProvider.syncAnnounced`).

- **Build.** Needs `android/app/google-services.json` (gitignored, per developer). `app/build.gradle.kts` applies the Google services plugin only if the file exists, so a fresh clone still builds and push is simply off ("Notifications are off in this build" in Settings > Alerts). Core library desugaring is on for `flutter_local_notifications`. `permission_handler` is held at ^12 and `connectivity_plus` at ^6 (newer ones break the Gradle build / conflict on `dbus`).
- **`PushProvider`** (`presentation/state/push_provider.dart`) over seams `PushMessaging` (`data/push/push_messaging.dart`, FCM), `AlertNotifier` (`alert_notifier.dart`, channel `alerts`, high importance, created at launch; the manifest default FCM channel is `alerts` too), `ConnectivityMonitor` and `NotificationPermission`. `start()` is not awaited and never throws; any failure only sets `isAvailable` false. `ready` completes once availability and the permission are known, before any network wait.
- **Topic.** `alerts`, or `pushTopic` in `config/supabase.json` (validated, falls back to `alerts`; read even when sync is not configured). Subscribed when the permission is granted, the "Alert notifications" switch (SharedPreferences `alert_notifications_enabled`, default on) is on and the phone is online; retried quietly at launch, on resume and when connectivity returns. Switch off unsubscribes (retried until it works); a changed topic leaves the old one.
- **Messages.** Foreground: heads-up local notification plus a pull. Background/closed: the system shows it (send a `notification` payload with Android channel `alerts`); tapping it, or opening the app from it, pulls. Ignored while the switch is off.
- **Permission prompt.** `AppShell` (right after onboarding, and at each launch while still off) asks "Turn on notifications?" ("Get alerts from MDRRMO about typhoons, earthquakes and fires.") only when push works and the switch is on. Turn on shows the system question on Android 13+; where it will not ask (older Android, refused for good) it opens the app's settings. Settings > Alerts shows "Notifications are off" with "Open settings" while the phone blocks them.
- **Tests.** `push_provider_test`, `push_settings_test` (UI rows and `pushTopic`), the prompt group in `shell_settings_test`, with `test/support/push_fakes.dart`. Delivery needs a real phone with a real `google-services.json` and a server that sends to the topic. iOS is not set up (needs a Podfile with `PERMISSION_NOTIFICATIONS=1`, APNs and a Firebase iOS app).

## Known gaps

- Officers can change a center's status and occupancy only while online: no offline write queue, no account management, no create / edit / delete of centers on the phone (centers come from the server by sync), and no alarm or road-blocking controls (those are on the web dashboard).
- A long road closed segment by segment shows one sign per segment on the map.
- The Filipino and Hiligaynon guide text (and the translated hotline descriptions) is an unreviewed draft.
- `assets/data/smartevaclogo.png` has an opaque black background; the splash shows it as a rounded app-icon tile.

## Conventions

- Home is the landing screen and answers three questions in order: is there danger (`AlertBanner`), where do I go (the primary action, then `NearestCenters`), who do I call (`HotlinesCard`). The banner reads `SyncProvider.alert`, built by `alertFromDisaster` (in `data/content/alert_status.dart`) from the cached `disaster_state`; it shows "Updated <time>" from the last good sync and, before any sync, says it has no information rather than "all clear".
- Search (`screens/search/search_screen.dart`) covers centers, landmarks and named streets from data already on the phone, scoped to the covered area.
- Center photos are optional: drop a slugged JPEG into `assets/images/centers/` and `CenterPhoto` picks it up, otherwise it draws a placeholder. No stock images are bundled.
- Navigation: `SplashScreen` → `OnboardingScreen` (first run only) → `AppShell`, a bottom `NavigationBar` with Home / Map / Centers / Prepare / More (Settings). Tabs are built on first visit and kept alive; system back from another tab goes to Home. Admin: More → `AdminLoginScreen` → `AdminDashboardScreen` (Overview / Roads / Alerts / Log). Sub-pages use plain `Navigator` + `MaterialPageRoute` (no named routes).
- Screens must not define colors, font sizes or spacing literals: use `Theme.of(context)`, `StatusColors.of(context)` and `tokens.dart`. Body text is 16sp, nothing under 12sp, touch targets at least 48dp, and state is never carried by color alone (icon + label). Anything tappable needs a ripple (`InkWell`/`Pressable`/Material buttons), not a bare `GestureDetector`. Give controls a tooltip or `Semantics` label.
- Durations go through `Motion.of(context, ...)` so the system "remove animations" setting and the in-app "Reduce motion" switch both work; do not add `repeat()` animations.
- Actions that residents would feel (closing a road or center, alarms, sign out) ask with `showConfirmDialog` and, where reversible, offer Undo in `showAppSnack`. A save whose `AdminResult.ok` is false must be shown as an error, with its message.
- Use `CenterStatus` constants rather than `'Open'`/`'Full'`/`'Closed'` literals.
- Officer credentials only ever go to Supabase Auth; the phone stores no password or hash. Never copy test credentials into mobile files.
- `applicationId` is `com.mobile.smartevac` (it must match `google-services.json`); the Kotlin `namespace` and `MainActivity` package are still `com.example.evacuation_app`, so launch with `-n com.mobile.smartevac/com.example.evacuation_app.MainActivity`. The Google services plugin is declared once, in `android/settings.gradle.kts` (4.5.0); declaring it again with another version in `app/build.gradle.kts` fails the build.
