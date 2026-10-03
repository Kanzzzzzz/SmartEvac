import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';

import '../../data/content/alert_status.dart';
import '../../data/models/incident_marker.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/sync/live_sync.dart';
import '../../data/sync/sync_service.dart';
import 'database_provider.dart';
import 'geojson_provider.dart';
import 'road_status_provider.dart';

/// Keeps the phone's copy of the shared data current and tells the UI what it
/// holds: the Home banner's alert, the fire markers and when it last synced.
///
/// Read-only and silent. A pull never blocks the app and never raises an error
/// to the resident: if the network is down, everything keeps showing the last
/// good copy from SQLite (also after a restart), with its "Updated ..." time.
///
/// A pull is started after the road graph has loaded (see the splash screen),
/// when the app returns to the foreground, on Home pull-to-refresh, and, while
/// the app is in the foreground, shortly after the server says its ledger
/// changed ([LiveSync]). Pulls stay version-gated whichever started them.
class SyncProvider extends ChangeNotifier with WidgetsBindingObserver {
  /// [service] is null when the app has no Supabase configuration or it could
  /// not start; the provider then only ever shows the cache.
  SyncProvider({
    required DatabaseProvider db,
    required RoadStatusProvider roads,
    required GeoJsonProvider geo,
    SyncService? service,
    SyncRepository? cache,
    LedgerFeed? feed,
    Random? random,
  })  : _db = db,
        _roads = roads,
        _geo = geo,
        _service = service,
        _cache = cache ?? SyncRepository() {
    // Live updates need a server to pull from as well as a feed.
    if (service != null && feed != null) {
      _live = LiveSync(feed: feed, pull: syncAnnounced, random: random);
    }
  }

  final DatabaseProvider _db;
  final RoadStatusProvider _roads;
  final GeoJsonProvider _geo;
  final SyncService? _service;
  final SyncRepository _cache;
  LiveSync? _live;

  AlertStatus _alert = alertNotYetSynced();
  List<IncidentMarker> _incidents = const [];
  DateTime? _lastSyncedAt;
  bool _isSyncing = false;
  SyncResult? _lastResult;
  bool _disposed = false;
  bool _liveRerun = false;

  /// What the Home banner shows.
  AlertStatus get alert => _alert;

  /// Active fire markers, newest first.
  List<IncidentMarker> get incidents => _incidents;

  /// When the phone last got fresh data (or confirmed it was current).
  DateTime? get lastSyncedAt => _lastSyncedAt;

  bool get isSyncing => _isSyncing;

  /// True when there is no server connection in this build (no usable
  /// configuration, or the client could not start): nothing will ever sync.
  bool get isOff => _service == null;

  /// How the last pull ended; null before the first.
  SyncResult? get lastResult => _lastResult;

  /// True while the live channel is subscribed (or retrying quietly).
  bool get isLive => _live?.isRunning ?? false;

  /// Registers for app-lifecycle events and, when the app is in the
  /// foreground, starts the live channel. Called once from `main()`.
  void attachToLifecycle() {
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) _live?.start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _live?.start();
      unawaited(sync());
    } else if (state == AppLifecycleState.paused) {
      unawaited(_live?.stop());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_live?.stop());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Reads the last good sync from SQLite. Needs no network; failures are
  /// logged and leave the banner as it was.
  Future<void> loadCache() async {
    try {
      final cache = await _cache.load();
      _applyCache(cache);
    } catch (e) {
      debugPrint('Could not read the sync cache: $e');
    }
  }

  void _applyCache(SyncCache cache) {
    final disaster = cache.disaster;
    var alert = alertNotYetSynced();
    if (disaster != null) {
      try {
        alert = alertFromDisaster(
          hazardType: disaster.hazardType,
          level: disaster.level,
          message: disaster.message,
          syncedAt: cache.lastSyncedAt,
        );
      } on FormatException catch (e) {
        debugPrint('Cached alert is not usable: $e');
      }
    }
    _alert = alert;
    _incidents = cache.incidents;
    _lastSyncedAt = cache.lastSyncedAt;
    _notify();
  }

  /// A pull for a change the server announced (the live channel or a push
  /// notification). One that arrives while a pull is running is not lost: it
  /// runs again once that pull ends.
  Future<void> syncAnnounced() async {
    if (_isSyncing) {
      _liveRerun = true;
      return;
    }
    await sync();
  }

  /// Pulls from the server, then reloads whatever changed. Never throws; a
  /// pull already in progress, a missing configuration or a road graph that
  /// has not loaded yet all make this a no-op.
  Future<void> sync() async {
    final service = _service;
    if (service == null || _isSyncing || _geo.isLoading) return;

    _isSyncing = true;
    _notify();
    try {
      final index = _geo.geoService.edgeIndex;
      final result = await service.pull(hasSegment: index.containsKey);
      _lastResult = result;

      if (result.changed) {
        // The tables are replaced; bring every in-memory copy in line.
        await _db.loadEvacuationCenters();
        await _roads.loadPersistedStatuses(
          _geo.geoService.namedWays,
          edgeIndex: index,
        );
      }
      if (result.changed || result.outcome == SyncOutcome.upToDate) {
        await loadCache();
      }
    } catch (e) {
      // pull() already catches its own failures; this is for the reloads.
      debugPrint('Sync follow-up failed: $e');
    } finally {
      _isSyncing = false;
      _notify();
      if (_liveRerun) {
        _liveRerun = false;
        unawaited(sync());
      }
    }
  }

  /// Sets what the UI shows, without SQLite or a server. For widget tests.
  @visibleForTesting
  void debugSet({
    AlertStatus? alert,
    List<IncidentMarker>? incidents,
    DateTime? lastSyncedAt,
  }) {
    if (alert != null) _alert = alert;
    if (incidents != null) _incidents = incidents;
    if (lastSyncedAt != null) _lastSyncedAt = lastSyncedAt;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}
