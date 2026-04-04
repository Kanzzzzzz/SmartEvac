import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import '../../data/models/evacuation_center.dart';
import '../../data/models/admin_update.dart';
import '../../data/repositories/evacuation_center_repository.dart';
import '../../data/repositories/admin_repository.dart';
import '../../data/repositories/audit_repository.dart';
import '../../data/database/database_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Provider for database operations and state management
class DatabaseProvider extends ChangeNotifier {
  final EvacuationCenterRepository _evacRepo = EvacuationCenterRepository();
  final AdminRepository _adminRepo = AdminRepository();
  final AuditRepository _auditRepo = AuditRepository();

  // SharedPreferences keys
  static const String _keyAdminId = 'admin_id';
  static const String _keyIsLoggedIn = 'is_logged_in';

  // State
  List<EvacuationCenter> _evacuationCenters = [];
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

  /// Load all evacuation centers
  Future<void> loadEvacuationCenters() async {
    _setLoading(true);
    try {
      _evacuationCenters = await _evacRepo.getAll();
      _error = null;
      notifyListeners();
    } catch (e) {
      _error = 'Failed to load evacuation centers: $e';
    } finally {
      _setLoading(false);
    }
  }

  /// Load recent audit updates
  Future<void> loadRecentUpdates() async {
    try {
      _recentUpdates = await _auditRepo.getRecent(limit: 20);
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
      await _evacRepo.updateStatus(centerId, newStatus);

      // Log the action
      await _auditRepo.logAction(
        adminId: _currentAdminId!,
        targetId: centerId,
        action: 'UPDATE_STATUS: $newStatus',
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

  /// Log road status change
  Future<void> logRoadStatusChange(String roadId, String action) async {
    if (_currentAdminId == null) return;

    try {
      await _auditRepo.logAction(
        adminId: _currentAdminId!,
        targetId: 0, // Road ID as string not int, using 0 as placeholder
        action: 'ROAD_$action: $roadId',
      );
      await loadRecentUpdates();
    } catch (e) {
      _error = 'Failed to log action: $e';
    }
  }

  /// Log alarm trigger
  Future<void> logAlarmTrigger(String alarmType, String level) async {
    if (_currentAdminId == null) return;

    try {
      await _auditRepo.logAction(
        adminId: _currentAdminId!,
        targetId: 0,
        action: 'ALARM_TRIGGER: $alarmType ($level)',
      );
      await loadRecentUpdates();
    } catch (e) {
      _error = 'Failed to log alarm: $e';
    }
  }

  /// Sync evacuation centers from landmarks geojson
  /// This reads the landmarks.geojson file and populates the database
  Future<void> syncEvacuationCentersFromLandmarks() async {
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
          
          // Insert node first
          final nodeId = await db.insert(DatabaseHelper.tableNodes, {
            'latitude': lat,
            'longitude': lng,
            'is_shelter': 1,
          });
          
          // Determine capacity based on type
          int capacity = switch (type) {
            'gym' => 500,
            'school' => 300,
            'plaza' => 400,
            _ => 250,
          };
          
          // Insert evacuation center
          await db.insert(DatabaseHelper.tableEvacuationCenters, {
            'node_id': nodeId,
            'center_name': name,
            'max_capacity': capacity,
            'current_occupancy': 0,
            'current_status': 'Open',
          });
          
          debugPrint('Created evacuation center: $name (capacity: $capacity)');
        }
      }
      
      // Reload evacuation centers
      await loadEvacuationCenters();
      
    } catch (e) {
      debugPrint('Failed to sync evacuation centers: $e');
      _error = 'Failed to sync evacuation centers: $e';
    }
  }

  /// Add people to evacuation center
  Future<bool> addPeopleToCenter(int centerId, int count) async {
    if (_currentAdminId == null) return false;
    if (count <= 0) return false;

    _setLoading(true);
    try {
      final center = _evacuationCenters.firstWhere((c) => c.centerId == centerId);
      final newOccupancy = (center.currentOccupancy + count).clamp(0, center.maxCapacity);
      
      await _evacRepo.updateOccupancy(centerId, newOccupancy);

      // Log the action
      await _auditRepo.logAction(
        adminId: _currentAdminId!,
        targetId: centerId,
        action: 'ADD_PEOPLE: +$count (total: $newOccupancy)',
      );

      await loadEvacuationCenters();
      await loadRecentUpdates();
      return true;
    } catch (e) {
      _error = 'Failed to add people: $e';
      _setLoading(false);
      return false;
    }
  }

  /// Remove people from evacuation center
  Future<bool> removePeopleFromCenter(int centerId, int count) async {
    if (_currentAdminId == null) return false;
    if (count <= 0) return false;

    _setLoading(true);
    try {
      final center = _evacuationCenters.firstWhere((c) => c.centerId == centerId);
      final newOccupancy = (center.currentOccupancy - count).clamp(0, center.maxCapacity);
      
      await _evacRepo.updateOccupancy(centerId, newOccupancy);

      // Log the action
      await _auditRepo.logAction(
        adminId: _currentAdminId!,
        targetId: centerId,
        action: 'REMOVE_PEOPLE: -$count (total: $newOccupancy)',
      );

      await loadEvacuationCenters();
      await loadRecentUpdates();
      return true;
    } catch (e) {
      _error = 'Failed to remove people: $e';
      _setLoading(false);
      return false;
    }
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
    final open = _evacuationCenters.where((c) => c.currentStatus == 'Open').length;
    final full = _evacuationCenters.where((c) => c.currentStatus == 'Full').length;
    final closed = _evacuationCenters.where((c) => c.currentStatus == 'Closed').length;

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
