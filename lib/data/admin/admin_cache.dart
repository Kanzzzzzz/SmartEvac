import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'admin_backend.dart';

/// What an officer's phone remembers so the dashboard still opens without a
/// network: who is signed in (the SDK keeps the session itself) and the last
/// audit log read. Display copies only; the server decides what a signed-in
/// user may actually do.
///
/// Every read and write is best effort: a storage problem means the cache is
/// empty, never that the dashboard fails.
class AdminCache {
  const AdminCache();

  static const String _keyProfile = 'admin_profile_cache';
  static const String _keyLog = 'admin_log_cache';
  static const String _keyLogAt = 'admin_log_cache_at';

  /// The cached profile, only if it belongs to [userId].
  Future<AdminProfile?> loadProfile(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_keyProfile);
      if (raw == null) return null;
      final profile =
          AdminProfile.fromJson(json.decode(raw) as Map<String, dynamic>);
      return profile.id == userId ? profile : null;
    } catch (e) {
      debugPrint('Could not read the cached admin profile: $e');
      return null;
    }
  }

  Future<void> saveProfile(AdminProfile profile) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyProfile, json.encode(profile.toJson()));
    } catch (e) {
      debugPrint('Could not cache the admin profile: $e');
    }
  }

  /// The last log read and when it was read, or null if there is none.
  Future<({List<LogEntry> entries, DateTime fetchedAt})?> loadLog() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_keyLog);
      final at = prefs.getString(_keyLogAt);
      if (raw == null || at == null) return null;
      final rows = (json.decode(raw) as List).cast<Map<String, dynamic>>();
      return (
        entries: [for (final r in rows) LogEntry.fromRow(r)],
        fetchedAt: DateTime.parse(at).toLocal(),
      );
    } catch (e) {
      debugPrint('Could not read the cached log: $e');
      return null;
    }
  }

  Future<void> saveLog(List<LogEntry> entries, DateTime fetchedAt) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _keyLog, json.encode([for (final e in entries) e.toRow()]));
      await prefs.setString(_keyLogAt, fetchedAt.toUtc().toIso8601String());
    } catch (e) {
      debugPrint('Could not cache the log: $e');
    }
  }

  /// Removes the two preferences the old local sign-in kept (`is_logged_in`,
  /// `admin_id`), so an upgraded phone does not carry them forever.
  Future<void> removeLegacySession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('is_logged_in');
      await prefs.remove('admin_id');
    } catch (e) {
      debugPrint('Could not remove the old session keys: $e');
    }
  }

  /// Forgets everything: after sign-out nothing of the officer stays behind.
  Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyProfile);
      await prefs.remove(_keyLog);
      await prefs.remove(_keyLogAt);
    } catch (e) {
      debugPrint('Could not clear the admin cache: $e');
    }
  }
}
