import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/admin/admin_backend.dart';
import '../../data/admin/admin_cache.dart';
import '../../data/database/database_helper.dart';
import '../../data/models/evacuation_center.dart';
import '../../data/repositories/evacuation_center_repository.dart';
import '../../data/sync/remote_models.dart';
import '../../domain/services/area_filter.dart';

/// Words the officer reads when something does not go through. One place, so
/// the sign-in form, the dashboard and the tests all say the same thing.
abstract final class AdminMessages {
  static const String offlineWrite =
      "You're offline. Changes can't be saved until you're connected.";
  static const String offlineSignIn =
      "You're offline. Connect to the internet to sign in.";
  static const String noProfile = 'No admin profile for this account';
  static const String badCredentials = 'That email or password is not right.';
  static const String signInFailed = 'Could not sign in. Please try again.';
  /// Shown when the build has no usable Supabase configuration (which also
  /// switches the sync off).
  static const String signInUnavailable =
      'Sign-in is not set up in this build of the app.';
  static const String signedOut =
      'You are not signed in. Sign in again to make changes.';
  static const String sessionEnded =
      'Your sign-in has expired. Sign out and sign in again.';
  static const String notAShelter =
      'That center is not a designated shelter, so it cannot be changed here.';
  static const String notSynced =
      'This center has not synced from the server yet. Connect, pull to '
      'refresh, then try again.';
  static const String writeFailed =
      'That change was not saved. Please try again.';
  static const String logOffline =
      "You're offline. Showing the log as last saved on this phone.";
  static const String logFailed =
      'The log could not be refreshed. Showing the last copy.';
}

/// How an officer action ended. When [ok] is false nothing changed, locally or
/// on the server, and [message] says why in words for the officer.
class AdminResult {
  const AdminResult.ok({this.applied}) : ok = true, message = null;
  const AdminResult.failed(String this.message) : ok = false, applied = null;

  final bool ok;
  final String? message;

  /// For a people change: how many were really added (+) or removed (-) once
  /// the server had clamped the request to 0..capacity.
  final int? applied;
}

/// Provider for evacuation centers and the officer session.
///
/// Centers live on the server; the phone holds a copy that the sync fills and
/// that a center write updates with the server's answer. Signing in, writing
/// and the audit log all go through [AdminBackend]: nothing an officer does is
/// recorded on the phone, and nothing is written while offline.
class DatabaseProvider extends ChangeNotifier {
  /// The repository defaults to the real SQLite-backed one. Tests pass an
  /// in-memory one, since sqflite is not available on the test host.
  /// [backend] is null when the app has no Supabase configuration: residents
  /// are unaffected, officers cannot sign in.
  DatabaseProvider({
    EvacuationCenterRepository? evacRepo,
    AdminBackend? backend,
    AdminCache? cache,
  })  : _evacRepo = evacRepo ?? EvacuationCenterRepository(),
        _backend = backend,
        _cache = cache ?? const AdminCache();

  final EvacuationCenterRepository _evacRepo;
  final AdminBackend? _backend;
  final AdminCache _cache;

  /// Pulls the server's state into SQLite and reloads from it: run after a
  /// center write succeeded and on the dashboard's pull-to-refresh. Wired to
  /// the sync in `main()`; unset in tests that do not care.
  Future<void> Function()? pullFromServer;

  // Set once the landmark centers have been seeded, so centers an admin later
  // deletes are not recreated on the next launch.
  static const String _keyCentersSeeded = 'landmark_centers_seeded';

  // State. Holds every stored center, shelter or not; screens read
  // [evacuationCenters], which applies the shelter rule.
  List<EvacuationCenter> _evacuationCenters = [];
  Map<int, LatLng> _centerPositions = {};
  bool _isLoading = false;
  String? _error;

  AdminProfile? _profile;
  List<LogEntry> _logEntries = const [];
  DateTime? _logFetchedAt;
  bool _logFromCache = false;
  bool _logLoading = false;
  String? _logNotice;

  // Getters

  /// The designated shelters: the only centers residents may be routed to,
  /// shown in a list or drawn on the map, and the only ones the totals count.
  /// Officers work on this same list: a non-shelter is not offered, shown or
  /// changed anywhere.
  List<EvacuationCenter> get evacuationCenters => _evacuationCenters.shelters;

  /// Every stored center including non-shelters. Only for resolving a name
  /// behind an old audit row or a route that was in progress; never for
  /// anything a resident sees.
  List<EvacuationCenter> get allCenters => _evacuationCenters;
  bool get isLoading => _isLoading;
  String? get error => _error;

  /// False when the build has no server connection: nobody can sign in.
  bool get canSignIn => _backend != null;

  bool get isLoggedIn => _profile != null;

  /// The signed-in officer's auth user id (a UUID string), or null.
  String? get currentAdminId => _profile?.id;

  /// Name and role of the signed-in officer, for the dashboard header.
  AdminProfile? get profile => _profile;

  /// The latest audit rows, newest first: fresh from the server, or the copy
  /// saved on this phone when the last refresh could not reach it.
  List<LogEntry> get logEntries => _logEntries;
  bool get logLoading => _logLoading;

  /// True while [logEntries] is the saved copy, not a fresh read.
  bool get logFromCache => _logFromCache;

  /// When [logEntries] was read from the server.
  DateTime? get logFetchedAt => _logFetchedAt;

  /// Why the log is not fresh, in words; null when it is.
  String? get logNotice => _logNotice;

  /// Initialize database and load data
  Future<void> initialize() async {
    _setLoading(true);
    try {
      await _cache.removeLegacySession();
      await _restoreSession();

      await loadEvacuationCenters();

      _error = null;
    } catch (e) {
      _error = 'Failed to initialize database: $e';
    } finally {
      _setLoading(false);
    }
  }

  /// The SDK keeps the officer's session across restarts, so a phone that was
  /// signed in still is, offline too. The name and role come from the saved
  /// copy; [refreshProfile] confirms them when there is a network.
  Future<void> _restoreSession() async {
    final id = _backend?.restoredUserId;
    if (id == null) return;
    final cached = await _cache.loadProfile(id);
    if (cached == null) return;
    _profile = cached;
    final log = await _cache.loadLog();
    if (log != null) {
      _logEntries = log.entries;
      _logFetchedAt = log.fetchedAt;
      _logFromCache = true;
    }
    notifyListeners();
  }

  /// Reads the signed-in user's `admin_profiles` row again. A user whose row is
  /// gone is signed out; with no network, or on any other error, what the phone
  /// already knows stays. Never throws.
  Future<void> refreshProfile() async {
    final backend = _backend;
    final id = _profile?.id ?? backend?.restoredUserId;
    if (backend == null || id == null) return;
    try {
      final fresh = await backend.fetchProfile(id);
      if (fresh == null) {
        await backend.signOut();
        await _endSession();
        return;
      }
      _profile = fresh;
      await _cache.saveProfile(fresh);
      notifyListeners();
    } catch (e) {
      debugPrint('Could not confirm the admin profile: $e');
    }
  }

  /// Where [center] is, or null if its shelter node is unknown. Lets screens
  /// show distances without querying SQLite themselves.
  LatLng? positionOf(EvacuationCenter center) => _centerPositions[center.nodeId];

  /// Pretends an officer is signed in, without a server. For tests.
  @visibleForTesting
  void debugSignIn([AdminProfile? profile]) {
    _profile = profile ??
        const AdminProfile(
            id: '00000000-0000-4000-8000-000000000001',
            name: 'Test Officer',
            role: 'operator');
    notifyListeners();
  }

  /// Replaces centers and their positions without touching SQLite, for widget
  /// tests (there is no sqflite on the test host).
  @visibleForTesting
  void debugSetCenters(
    List<EvacuationCenter> centers, {
    Map<int, LatLng> positions = const {},
  }) {
    _evacuationCenters = centers;
    _centerPositions = positions;
    notifyListeners();
  }

  /// Load all evacuation centers
  Future<void> loadEvacuationCenters() async {
    _setLoading(true);
    try {
      _evacuationCenters = await _evacRepo.getAll();
      try {
        _centerPositions = await _evacRepo.getNodePositions();
      } catch (e) {
        // Positions only add distances to the UI; centers still work without.
        debugPrint('Failed to load center positions: $e');
      }
      _error = null;
      notifyListeners();
    } catch (e) {
      _error = 'Failed to load evacuation centers: $e';
    } finally {
      _setLoading(false);
    }
  }

  // ── Officer session ─────────────────────────────────────────────────────

  /// Signs an officer in with Supabase Auth, then reads their `admin_profiles`
  /// row. A user with no row is signed out again: having an account is not
  /// enough to be an officer.
  Future<AdminResult> login(String email, String password) async {
    final backend = _backend;
    if (backend == null) {
      return const AdminResult.failed(AdminMessages.signInUnavailable);
    }

    _setLoading(true);
    try {
      final id = await backend.signIn(email, password);

      final AdminProfile? found;
      try {
        found = await backend.fetchProfile(id);
      } catch (_) {
        // Could not check, so the account is not trusted: sign back out.
        await backend.signOut();
        rethrow;
      }
      if (found == null) {
        await backend.signOut();
        await _cache.clear();
        return const AdminResult.failed(AdminMessages.noProfile);
      }

      _profile = found;
      _logEntries = const [];
      _logFromCache = false;
      _logNotice = null;
      _error = null;
      await _cache.saveProfile(found);
      notifyListeners();
      return const AdminResult.ok();
    } on AdminOfflineFailure {
      return const AdminResult.failed(AdminMessages.offlineSignIn);
    } on AdminCredentialsFailure {
      return const AdminResult.failed(AdminMessages.badCredentials);
    } catch (e) {
      debugPrint('Sign-in failed: $e');
      return const AdminResult.failed(AdminMessages.signInFailed);
    } finally {
      _setLoading(false);
    }
  }

  /// Signs out on this phone (the server is told when it can be reached) and
  /// forgets the officer's saved profile and log.
  Future<void> logout() async {
    await _backend?.signOut();
    await _endSession();
  }

  Future<void> _endSession() async {
    _profile = null;
    _logEntries = const [];
    _logFetchedAt = null;
    _logFromCache = false;
    _logNotice = null;
    await _cache.clear();
    notifyListeners();
  }

  // ── Center writes (online only) ─────────────────────────────────────────

  /// Sets a center's status through `set_center_status`. A center at capacity
  /// stays Full; the server decides, and the answer is what is applied.
  Future<AdminResult> updateCenterStatus(int centerId, String newStatus) =>
      _writeCenter(
        centerId,
        (backend, serverId) =>
            backend.setCenterStatus(serverId, newStatus.toLowerCase()),
      );

  /// Add people to evacuation center
  Future<AdminResult> addPeopleToCenter(int centerId, int count) {
    if (count <= 0) {
      return Future.value(
          const AdminResult.failed('Enter a number of people, 1 or more.'));
    }
    return _writeCenter(centerId,
        (backend, serverId) => backend.adjustOccupancy(serverId, count));
  }

  /// Remove people from evacuation center
  Future<AdminResult> removePeopleFromCenter(int centerId, int count) {
    if (count <= 0) {
      return Future.value(
          const AdminResult.failed('Enter a number of people, 1 or more.'));
    }
    return _writeCenter(centerId,
        (backend, serverId) => backend.adjustOccupancy(serverId, -count));
  }

  /// One center write: look the center up among the shelters, call the server
  /// with its `server_id`, apply the values it returned locally, then pull.
  /// Until the server has answered nothing is touched, so a failure of any
  /// kind (offline, refused, timed out) leaves the phone exactly as it was.
  Future<AdminResult> _writeCenter(
    int centerId,
    Future<CenterWriteResult> Function(AdminBackend backend, int serverId) write,
  ) async {
    final backend = _backend;
    if (!isLoggedIn || backend == null) {
      return const AdminResult.failed(AdminMessages.signedOut);
    }

    // The shelter rule applies to writes too: a non-shelter is not an option.
    final center = evacuationCenters
        .where((c) => c.centerId == centerId)
        .firstOrNull;
    if (center == null) {
      return const AdminResult.failed(AdminMessages.notAShelter);
    }
    final serverId = center.serverId;
    if (serverId == null) {
      return const AdminResult.failed(AdminMessages.notSynced);
    }

    final CenterWriteResult result;
    try {
      result = await write(backend, serverId);
    } on AdminOfflineFailure {
      return const AdminResult.failed(AdminMessages.offlineWrite);
    } on AdminSessionFailure {
      return const AdminResult.failed(AdminMessages.sessionEnded);
    } on AdminServerFailure catch (e) {
      return AdminResult.failed('That change was not saved: ${e.message}');
    } catch (e) {
      debugPrint('Center write failed: $e');
      return const AdminResult.failed(AdminMessages.writeFailed);
    }

    // The server has the change. A problem storing it here must not look like
    // a failed write: the pull below brings the same values.
    try {
      await _evacRepo.applyServerValues(
        result.serverId,
        status: mapCenterStatus(result.status),
        occupancy: result.occupancy,
      );
    } catch (e) {
      debugPrint('Could not store the server answer locally: $e');
    }
    await loadEvacuationCenters();

    final pull = pullFromServer;
    if (pull != null) unawaited(pull().catchError((Object e) => debugPrint('Pull after write failed: $e')));
    unawaited(loadLog());
    return AdminResult.ok(applied: result.appliedDelta);
  }

  /// What the dashboard does on open and on pull-to-refresh: pull the server's
  /// state, reload the centers from it and read the log again. Every part is
  /// best effort and quiet when offline; the dashboard keeps what it has.
  Future<void> refreshFromServer() async {
    final pull = pullFromServer;
    if (pull != null) {
      try {
        await pull();
      } catch (e) {
        debugPrint('Pull failed: $e');
      }
    }
    await loadEvacuationCenters();
    await loadLog();
  }

  // ── Audit log ───────────────────────────────────────────────────────────

  /// Reads the latest [limit] audit rows from the server and saves them for
  /// offline viewing. When the server cannot be reached the rows already held
  /// (the saved copy) stay, with a notice saying so. Never throws.
  Future<void> loadLog({int limit = 100}) async {
    final backend = _backend;
    if (!isLoggedIn || backend == null || _logLoading) return;

    _logLoading = true;
    notifyListeners();
    try {
      final rows = await backend.fetchLog(limit: limit);
      final at = DateTime.now();
      _logEntries = rows;
      _logFetchedAt = at;
      _logFromCache = false;
      _logNotice = null;
      await _cache.saveLog(rows, at);
    } on AdminOfflineFailure {
      _logFromCache = _logEntries.isNotEmpty;
      _logNotice = AdminMessages.logOffline;
    } catch (e) {
      debugPrint('Could not load the log: $e');
      _logFromCache = _logEntries.isNotEmpty;
      _logNotice = AdminMessages.logFailed;
    } finally {
      _logLoading = false;
      notifyListeners();
    }
  }

  // ── Landmark seeding ────────────────────────────────────────────────────

  /// Seed evacuation centers from the landmarks geojson.
  ///
  /// Runs once per installation: afterwards the database is the source of
  /// truth, so a center an admin deletes stays deleted. Pass [force] to run
  /// the seeding again; centers are matched by name, so it never duplicates.
  /// Every qualifying landmark is seeded; a feature with
  /// `"is_shelter": false` becomes a non-shelter, anything else a shelter.
  Future<void> syncEvacuationCentersFromLandmarks({bool force = false}) async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (e) {
      debugPrint('Could not read seeding flag: $e');
    }
    if (!force && (prefs?.getBool(_keyCentersSeeded) ?? false)) return;

    try {
      // Load landmarks geojson
      final String jsonString = await rootBundle.loadString('assets/data/landmarks.geojson');
      final data = json.decode(jsonString);

      final db = await DatabaseHelper().database;

      // Types that can be evacuation centers
      const evacTypes = ['gym', 'school', 'plaza', 'court', 'center', 'evacuation'];

      for (var feature in data['features']) {
        final props = feature['properties'] ?? {};
        final type = (props['type'] ?? 'other').toString().toLowerCase();
        final name = props['name'] ?? 'Unknown';

        // Only process potential evacuation centers
        if (!evacTypes.contains(type)) continue;

        final isShelter = props['is_shelter'] != false;

        // Get coordinates
        if (feature['geometry']['type'] == 'Point') {
          List coords = feature['geometry']['coordinates'];
          final lat = coords[1].toDouble();
          final lng = coords[0].toDouble();

          // Check if center with this name already exists
          final existing = await db.query(
            DatabaseHelper.tableEvacuationCenters,
            where: 'center_name = ?',
            whereArgs: [name],
          );

          if (existing.isNotEmpty) {
            debugPrint('Evacuation center "$name" already exists, skipping...');
            continue;
          }

          // Determine capacity based on type
          int capacity = switch (type) {
            'gym' => 500,
            'school' => 300,
            'plaza' => 400,
            _ => 250,
          };

          // The node and its center are created together or not at all.
          await db.transaction((txn) async {
            final nodeId = await txn.insert(DatabaseHelper.tableNodes, {
              'latitude': lat,
              'longitude': lng,
              'is_shelter': 1,
            });
            await txn.insert(DatabaseHelper.tableEvacuationCenters, {
              'node_id': nodeId,
              'center_name': name,
              'max_capacity': capacity,
              'current_occupancy': 0,
              'current_status': CenterStatus.open,
              'is_shelter': isShelter ? 1 : 0,
            });
          });

          debugPrint('Created evacuation center: $name (capacity: $capacity, '
              'shelter: $isShelter)');
        }
      }

      await prefs?.setBool(_keyCentersSeeded, true);

      // Reload evacuation centers
      await loadEvacuationCenters();

    } catch (e) {
      debugPrint('Failed to sync evacuation centers: $e');
      _error = 'Failed to sync evacuation centers: $e';
    }
  }

  /// The shelters split by the covered area, exactly as Home and Centers do
  /// it. Every list, count and total that people see, officers included, is
  /// built from [AreaSplit.visible]; [AreaSplit.hiddenCount] feeds the
  /// `AreaNotice`.
  AreaSplit get areaSplit => splitByArea(evacuationCenters, positionOf);

  /// Total current occupancy across the centers shown (shelters in the area).
  int getTotalCurrentOccupancy() {
    return areaSplit.visible.fold(0, (sum, c) => sum + c.currentOccupancy);
  }

  /// Total max capacity across the centers shown (shelters in the area).
  int getTotalMaxCapacity() {
    return areaSplit.visible.fold(0, (sum, c) => sum + c.maxCapacity);
  }

  Map<String, int> getCenterStats() {
    final shelters = areaSplit.visible;
    final total = shelters.length;
    final open = shelters.where((c) => c.currentStatus == CenterStatus.open).length;
    final full = shelters.where((c) => c.currentStatus == CenterStatus.full).length;
    final closed = shelters.where((c) => c.currentStatus == CenterStatus.closed).length;

    return {
      'total': total,
      'open': open,
      'full': full,
      'closed': closed,
    };
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}
