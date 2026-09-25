import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'package:latlong2/latlong.dart';
import '../../data/models/evacuation_center.dart';
import '../../data/models/admin_update.dart';
import '../../data/repositories/evacuation_center_repository.dart';
import '../../data/repositories/admin_repository.dart';
import '../../data/repositories/audit_repository.dart';
import '../../data/database/database_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Provider for database operations and state management
class DatabaseProvider extends ChangeNotifier {
  /// The repositories default to the real SQLite-backed ones. Tests pass
  /// in-memory ones, since sqflite is not available on the test host.
  DatabaseProvider({
    EvacuationCenterRepository? evacRepo,
    AdminRepository? adminRepo,
    AuditRepository? auditRepo,
  })  : _evacRepo = evacRepo ?? EvacuationCenterRepository(),
        _adminRepo = adminRepo ?? AdminRepository(),
        _auditRepo = auditRepo ?? AuditRepository();

  final EvacuationCenterRepository _evacRepo;
  final AdminRepository _adminRepo;
  final AuditRepository _auditRepo;

  // SharedPreferences keys
  static const String _keyAdminId = 'admin_id';
  static const String _keyIsLoggedIn = 'is_logged_in';
  // Set once the landmark centers have been seeded, so centers an admin later
  // deletes are not recreated on the next launch.
  static const String _keyCentersSeeded = 'landmark_centers_seeded';

  // State
  List<EvacuationCenter> _evacuationCenters = [];
  Map<int, LatLng> _centerPositions = {};
  List<AdminUpdate> _recentUpdates = [];
  bool _isLoading = false;
  String? _error;
  int? _currentAdminId;

  // Getters
  List<EvacuationCenter> get evacuationCenters => _evacuationCenters;
  List<AdminUpdate> get recentUpdates => _recentUpdates;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get isLoggedIn => _currentAdminId != null;
  int? get currentAdminId => _currentAdminId;

  /// Initialize database and load data
  Future<void> initialize() async {
    _setLoading(true);
    try {
      // Create default admin if needed
      await _adminRepo.createDefaultAdminIfNeeded();

      // Check for saved session
      await _checkSavedSession();

      // Load evacuation centers
      await loadEvacuationCenters();

      // Load recent updates
      await loadRecentUpdates();

      _error = null;
    } catch (e) {
      _error = 'Failed to initialize database: $e';
    } finally {
      _setLoading(false);
    }
  }

  /// Check for saved session from SharedPreferences
  Future<void> _checkSavedSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final isLoggedIn = prefs.getBool(_keyIsLoggedIn) ?? false;
      final savedAdminId = prefs.getInt(_keyAdminId);

      if (isLoggedIn && savedAdminId != null) {
        _currentAdminId = savedAdminId;
        notifyListeners();
      }
    } catch (e) {
      // Ignore session restore errors
      debugPrint('Failed to restore session: $e');
    }
  }

  /// Save session to SharedPreferences
  Future<void> _saveSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_currentAdminId != null) {
        await prefs.setBool(_keyIsLoggedIn, true);
        await prefs.setInt(_keyAdminId, _currentAdminId!);
      } else {
        await prefs.setBool(_keyIsLoggedIn, false);
        await prefs.remove(_keyAdminId);
      }
    } catch (e) {
      debugPrint('Failed to save session: $e');
    }
  }

  /// Clear saved session
  Future<void> _clearSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyIsLoggedIn, false);
      await prefs.remove(_keyAdminId);
    } catch (e) {
      debugPrint('Failed to clear session: $e');
    }
  }

  /// Where [center] is, or null if its shelter node is unknown. Lets screens
  /// show distances without querying SQLite themselves.
  LatLng? positionOf(EvacuationCenter center) => _centerPositions[center.nodeId];

  /// Pretends an admin is signed in, without touching SQLite. For tests.
  @visibleForTesting
  void debugSignIn(int adminId) {
    _currentAdminId = adminId;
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

  /// Load recent audit updates
  Future<void> loadRecentUpdates({int limit = 100}) async {
    try {
      _recentUpdates = await _auditRepo.getRecent(limit: limit);
      notifyListeners();
    } catch (e) {
      _error = 'Failed to load updates: $e';
    }
  }

  /// Admin login
  Future<bool> login(String username, String password) async {
    _setLoading(true);
    try {
      final admin = await _adminRepo.authenticate(username, password);
      if (admin != null) {
        _currentAdminId = admin.adminId;
        _error = null;
        // Save session for persistence
        await _saveSession();
        notifyListeners();
        return true;
      } else {
        _error = 'Invalid username or password';
        notifyListeners();
        return false;
      }
    } catch (e) {
      _error = 'Login failed: $e';
      notifyListeners();
      return false;
    } finally {
      _setLoading(false);
    }
  }

  /// Admin logout
  Future<void> logout() async {
    _currentAdminId = null;
    // Clear saved session
    await _clearSession();
    notifyListeners();
  }

  /// Add evacuation center
  Future<bool> addEvacuationCenter(EvacuationCenter center) async {
    if (_currentAdminId == null) return false;

    _setLoading(true);
    try {
      final id = await _evacRepo.insert(center);

      // Log the action
      await _auditRepo.logAction(
        adminId: _currentAdminId!,
        targetId: id,
        action: 'CREATE_EVACUATION_CENTER: ${center.centerName}',
      );

      await loadEvacuationCenters();
      await loadRecentUpdates();
      return true;
    } catch (e) {
      _error = 'Failed to add center: $e';
      _setLoading(false);
      return false;
    }
  }

  /// Update evacuation center status
  Future<bool> updateCenterStatus(int centerId, String newStatus) async {
    if (_currentAdminId == null) return false;

    _setLoading(true);
    try {
      // A center already at capacity cannot be reopened: it stays Full.
      final center = _evacuationCenters.where((c) => c.centerId == centerId).firstOrNull;
      final status = (newStatus == CenterStatus.open && center != null && center.isAtCapacity)
          ? CenterStatus.full
          : newStatus;

      await _evacRepo.updateStatus(centerId, status);

      // Log the action
      await _auditRepo.logAction(
        adminId: _currentAdminId!,
        targetId: centerId,
        action: 'UPDATE_STATUS: $status',
      );

      await loadEvacuationCenters();
      await loadRecentUpdates();
      return true;
    } catch (e) {
      _error = 'Failed to update status: $e';
      _setLoading(false);
      return false;
    }
  }

  /// Delete evacuation center
  Future<bool> deleteEvacuationCenter(int centerId) async {
    if (_currentAdminId == null) return false;

    _setLoading(true);
    try {
      // Log before delete so we have the reference
      await _auditRepo.logAction(
        adminId: _currentAdminId!,
        targetId: centerId,
        action: 'DELETE_EVACUATION_CENTER',
      );

      await _evacRepo.delete(centerId);
      await loadEvacuationCenters();
      await loadRecentUpdates();
      return true;
    } catch (e) {
      _error = 'Failed to delete center: $e';
      _setLoading(false);
      return false;
    }
  }

  /// Seed evacuation centers from the landmarks geojson.
  ///
  /// Runs once per installation: afterwards the database is the source of
  /// truth, so a center an admin deletes stays deleted. Pass [force] to run
  /// the seeding again; centers are matched by name, so it never duplicates.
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

        // Skip duplicate/secondary entries
        if (name == 'Janiuay Plaza') continue; // Skip second plaza, keep Janiuay Plaza Dome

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
            });
          });

          debugPrint('Created evacuation center: $name (capacity: $capacity)');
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

  /// Add people to evacuation center
  Future<bool> addPeopleToCenter(int centerId, int count) {
    if (count <= 0) return Future.value(false);
    return _changeOccupancy(centerId, count);
  }

  /// Remove people from evacuation center
  Future<bool> removePeopleFromCenter(int centerId, int count) {
    if (count <= 0) return Future.value(false);
    return _changeOccupancy(centerId, -count);
  }

  /// Applies [delta] to a center's occupancy (clamped to 0..capacity), logs
  /// the change that was actually applied, and keeps the status in step.
  Future<bool> _changeOccupancy(int centerId, int delta) async {
    if (_currentAdminId == null) return false;

    _setLoading(true);
    try {
      final center = _evacuationCenters.firstWhere((c) => c.centerId == centerId);
      final newOccupancy = (center.currentOccupancy + delta).clamp(0, center.maxCapacity);
      final applied = newOccupancy - center.currentOccupancy;

      await _evacRepo.updateOccupancy(centerId, newOccupancy);

      // Log the action
      await _auditRepo.logAction(
        adminId: _currentAdminId!,
        targetId: centerId,
        action: applied >= 0
            ? 'ADD_PEOPLE: +$applied (total: $newOccupancy)'
            : 'REMOVE_PEOPLE: -${applied.abs()} (total: $newOccupancy)',
      );

      await _syncStatusWithOccupancy(center, newOccupancy);

      await loadEvacuationCenters();
      await loadRecentUpdates();
      return true;
    } catch (e) {
      _error = 'Failed to update occupancy: $e';
      _setLoading(false);
      return false;
    }
  }

  /// Capacity-aware status: a center that reaches its maximum capacity becomes
  /// Full (so routing bypasses it) and reopens once there is room again.
  /// Closed is an explicit admin decision and is never overridden here.
  Future<void> _syncStatusWithOccupancy(EvacuationCenter center, int newOccupancy) async {
    if (center.currentStatus == CenterStatus.closed) return;

    final target = newOccupancy >= center.maxCapacity ? CenterStatus.full : CenterStatus.open;
    if (target == center.currentStatus) return;

    await _evacRepo.updateStatus(center.centerId!, target);
    await _auditRepo.logAction(
      adminId: _currentAdminId!,
      targetId: center.centerId!,
      action: 'AUTO_STATUS: $target (${center.centerName}: $newOccupancy/${center.maxCapacity})',
    );
  }

  /// Get total current occupancy across all centers
  int getTotalCurrentOccupancy() {
    return _evacuationCenters.fold(0, (sum, c) => sum + c.currentOccupancy);
  }

  /// Get total max capacity across all centers
  int getTotalMaxCapacity() {
    return _evacuationCenters.fold(0, (sum, c) => sum + c.maxCapacity);
  }
  Map<String, int> getCenterStats() {
    final total = _evacuationCenters.length;
    final open = _evacuationCenters.where((c) => c.currentStatus == CenterStatus.open).length;
    final full = _evacuationCenters.where((c) => c.currentStatus == CenterStatus.full).length;
    final closed = _evacuationCenters.where((c) => c.currentStatus == CenterStatus.closed).length;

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
