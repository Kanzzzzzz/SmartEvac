import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Everything an officer does on the phone goes through this: signing in with
/// Supabase Auth, reading the officer's `admin_profiles` row and the audit log,
/// and the two center-writing RPCs. An interface so the provider can be tested
/// with a fake client and no network.

/// The user's `admin_profiles` row: who the officer is and what they may do.
class AdminProfile {
  const AdminProfile({required this.id, required this.name, required this.role});

  /// The Supabase auth user id (a UUID string).
  final String id;
  final String name;

  /// `operator` or `commander`, as the server stores it.
  final String role;

  /// "Operator", "Commander": the role written for people.
  String get roleLabel =>
      role.isEmpty ? role : '${role[0].toUpperCase()}${role.substring(1)}';

  factory AdminProfile.fromRow(Map<String, dynamic> row) {
    final id = row['admin_id'];
    final name = row['admin_name'];
    final role = row['role'];
    if (id is! String || name is! String || role is! String) {
      throw const FormatException('admin_profiles row is not what was expected');
    }
    return AdminProfile(id: id, name: name, role: role);
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'role': role};

  factory AdminProfile.fromJson(Map<String, dynamic> json) => AdminProfile(
        id: json['id'] as String,
        name: json['name'] as String,
        role: json['role'] as String,
      );
}

/// What `set_center_status` and `adjust_center_occupancy` return, reduced to
/// what the phone applies locally. [status] is the server's lower case.
class CenterWriteResult {
  const CenterWriteResult({
    required this.serverId,
    required this.status,
    required this.occupancy,
    required this.maxCapacity,
    this.appliedDelta,
  });

  final int serverId;
  final String status;
  final int occupancy;
  final int maxCapacity;

  /// How many people were really added (+) or removed (-) after the server
  /// clamped the request to 0..capacity. Null for a status change.
  final int? appliedDelta;
}

/// One row of `log_entries`: an audit row with the officer's name.
class LogEntry {
  const LogEntry({
    required this.updateId,
    required this.timestamp,
    required this.targetType,
    required this.targetId,
    required this.action,
    this.adminId,
    this.adminName,
    this.oldValue,
    this.newValue,
  });

  final int updateId;

  /// In the device's local time.
  final DateTime timestamp;
  final String? adminId;

  /// Null when the officer has no profile (the view left-joins) or none was
  /// recorded.
  final String? adminName;
  final String targetType;

  /// The server's id for the target, as text: a center id, a segment id...
  final String targetId;
  final String action;
  final String? oldValue;
  final String? newValue;

  factory LogEntry.fromRow(Map<String, dynamic> row) {
    final id = row['update_id'];
    final at = row['timestamp'];
    final type = row['target_type'];
    final target = row['target_id'];
    final action = row['update_action'];
    if (id is! num ||
        at is! String ||
        type is! String ||
        target is! String ||
        action is! String) {
      throw const FormatException('log_entries row is not what was expected');
    }
    return LogEntry(
      updateId: id.toInt(),
      timestamp: DateTime.parse(at).toLocal(),
      adminId: row['admin_id'] as String?,
      adminName: row['admin_name'] as String?,
      targetType: type,
      targetId: target,
      action: action,
      oldValue: row['old_value'] as String?,
      newValue: row['new_value'] as String?,
    );
  }

  /// The row as the server wrote it, so a cached copy decodes through
  /// [LogEntry.fromRow] like a fresh one.
  Map<String, dynamic> toRow() => {
        'update_id': updateId,
        'timestamp': timestamp.toUtc().toIso8601String(),
        'admin_id': adminId,
        'admin_name': adminName,
        'target_type': targetType,
        'target_id': targetId,
        'update_action': action,
        'old_value': oldValue,
        'new_value': newValue,
      };
}

/// Why an officer call failed. The message is written for the officer.
sealed class AdminFailure implements Exception {
  const AdminFailure(this.message);
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// No network, or none that answered in time.
class AdminOfflineFailure extends AdminFailure {
  const AdminOfflineFailure() : super('offline');
}

/// The email and password were not accepted.
class AdminCredentialsFailure extends AdminFailure {
  const AdminCredentialsFailure() : super('invalid credentials');
}

/// The server no longer accepts the stored session (an expired or revoked
/// token that could not be refreshed).
class AdminSessionFailure extends AdminFailure {
  const AdminSessionFailure() : super('session ended');
}

/// The server answered with an error (a refused RPC, a bad row, ...).
class AdminServerFailure extends AdminFailure {
  const AdminServerFailure(super.message);
}

/// How long one server call may take before it counts as being offline.
const Duration kAdminCallTimeout = Duration(seconds: 12);

/// True when [error] means the network, not the server, is the problem.
bool isOfflineError(Object error) {
  if (error is AdminOfflineFailure ||
      error is SocketException ||
      error is TimeoutException) {
    return true;
  }
  // Auth wraps a failed request in AuthRetryableFetchException: with no status
  // code the request never got an answer; with one (a 5xx) the server did.
  if (error is AuthRetryableFetchException) return error.statusCode == null;
  // `package:http`'s ClientException (what web and some failures throw) is
  // not importable here without a direct dependency.
  final name = error.runtimeType.toString();
  return name == 'ClientException' ||
      name == 'HandshakeException' ||
      name == '_ClientSocketException';
}

abstract class AdminBackend {
  /// The user the SDK still holds a session for (it survives restarts and
  /// works offline), or null.
  String? get restoredUserId;

  /// Signs in and returns the user id. Throws an [AdminFailure].
  Future<String> signIn(String email, String password);

  /// The user's `admin_profiles` row, or null when there is none.
  Future<AdminProfile?> fetchProfile(String userId);

  /// Ends the session on this phone. Never throws: the local session goes
  /// first, so an unreachable server cannot keep an officer signed in.
  Future<void> signOut();

  /// `set_center_status`. [status] is the server's lower case.
  Future<CenterWriteResult> setCenterStatus(int serverId, String status);

  /// `adjust_center_occupancy`.
  Future<CenterWriteResult> adjustOccupancy(int serverId, int delta);

  /// The latest [limit] rows of `log_entries`, newest first.
  Future<List<LogEntry>> fetchLog({int limit = 100});
}

/// [AdminBackend] over a [SupabaseClient]. The SDK keeps the session.
class SupabaseAdminBackend implements AdminBackend {
  SupabaseAdminBackend(this._client);

  final SupabaseClient _client;

  @override
  String? get restoredUserId =>
      _client.auth.currentSession?.user.id ?? _client.auth.currentUser?.id;

  @override
  Future<String> signIn(String email, String password) async {
    try {
      final response = await _client.auth
          .signInWithPassword(email: email, password: password)
          .timeout(kAdminCallTimeout);
      final user = response.user;
      if (user == null) throw const AdminServerFailure('no user returned');
      return user.id;
    } on AdminFailure {
      rethrow;
    } on AuthException catch (e) {
      if (isOfflineError(e)) throw const AdminOfflineFailure();
      if (e.code == 'invalid_credentials' ||
          e.message.toLowerCase().contains('invalid login credentials')) {
        throw const AdminCredentialsFailure();
      }
      throw AdminServerFailure(e.message);
    } catch (e) {
      throw _classify(e);
    }
  }

  @override
  Future<AdminProfile?> fetchProfile(String userId) async {
    try {
      final rows = await _client
          .from('admin_profiles')
          .select('admin_id, admin_name, role')
          .eq('admin_id', userId)
          .limit(1)
          .timeout(kAdminCallTimeout);
      return rows.isEmpty ? null : AdminProfile.fromRow(rows.first);
    } catch (e) {
      throw _classify(e);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } catch (_) {
      // The session is already gone locally; only the server-side revoke
      // failed.
    }
  }

  @override
  Future<CenterWriteResult> setCenterStatus(int serverId, String status) =>
      _write(
        'set_center_status',
        {'p_center_id': serverId, 'p_status': status},
        (row) => CenterWriteResult(
          serverId: serverId,
          status: row['status'] as String,
          occupancy: (row['current_occupancy'] as num).toInt(),
          maxCapacity: (row['max_capacity'] as num).toInt(),
        ),
      );

  @override
  Future<CenterWriteResult> adjustOccupancy(int serverId, int delta) => _write(
        'adjust_center_occupancy',
        {'p_center_id': serverId, 'p_delta': delta},
        (row) => CenterWriteResult(
          serverId: serverId,
          status: row['status'] as String,
          occupancy: (row['current_occupancy'] as num).toInt(),
          maxCapacity: (row['max_capacity'] as num).toInt(),
          appliedDelta: (row['applied_delta'] as num).toInt(),
        ),
      );

  Future<CenterWriteResult> _write(
    String function,
    Map<String, dynamic> params,
    CenterWriteResult Function(Map<String, dynamic> row) read,
  ) async {
    try {
      final rows = await _client
          .rpc<List<dynamic>>(function, params: params)
          .timeout(kAdminCallTimeout);
      if (rows.isEmpty) throw const FormatException('the RPC returned no row');
      return read((rows.first as Map).cast<String, dynamic>());
    } catch (e) {
      throw _classify(e);
    }
  }

  @override
  Future<List<LogEntry>> fetchLog({int limit = 100}) async {
    try {
      final rows = await _client
          .from('log_entries')
          .select()
          .order('timestamp', ascending: false)
          .order('update_id', ascending: false)
          .limit(limit)
          .timeout(kAdminCallTimeout);
      return [for (final r in rows) LogEntry.fromRow(r)];
    } catch (e) {
      throw _classify(e);
    }
  }

  AdminFailure _classify(Object e) {
    if (e is AdminFailure) return e;
    if (isOfflineError(e)) return const AdminOfflineFailure();
    if (e is PostgrestException) {
      // PostgREST answers 401 with PGRST30x when the JWT is expired or invalid.
      if ((e.code ?? '').startsWith('PGRST30') ||
          e.message.toLowerCase().contains('jwt')) {
        return const AdminSessionFailure();
      }
      // The RPCs raise short sentences ("Not an admin", "Unknown center_id: 9").
      return AdminServerFailure(e.message);
    }
    if (e is AuthException) return AdminServerFailure(e.message);
    return AdminServerFailure(e.toString());
  }
}
