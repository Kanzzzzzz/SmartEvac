// In-memory stand-ins so admin screens and the provider can be tested without
// SQLite or a network.
import 'package:evacuation_app/data/admin/admin_backend.dart';
import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/data/models/road_status_record.dart';
import 'package:evacuation_app/data/repositories/evacuation_center_repository.dart';
import 'package:evacuation_app/data/repositories/road_status_repository.dart';
import 'package:evacuation_app/presentation/state/database_provider.dart';
import 'package:latlong2/latlong.dart';

class FakeCenterRepo extends EvacuationCenterRepository {
  FakeCenterRepo(List<EvacuationCenter> centers, {this.positions = const {}})
      : centers = [for (final c in centers) c.copyWith()];

  final List<EvacuationCenter> centers;
  final Map<int, LatLng> positions;

  /// Set to make storing a server answer fail, like a database error.
  bool failWrites = false;

  @override
  Future<List<EvacuationCenter>> getAll() async =>
      [for (final c in centers) c.copyWith()];

  @override
  Future<Map<int, LatLng>> getNodePositions() async => positions;

  @override
  Future<int> applyServerValues(
    int serverId, {
    required String status,
    required int occupancy,
  }) async {
    if (failWrites) throw StateError('disk full');
    final i = centers.indexWhere((c) => c.serverId == serverId);
    if (i < 0) return 0;
    centers[i] =
        centers[i].copyWith(currentStatus: status, currentOccupancy: occupancy);
    return 1;
  }
}

/// A scripted Supabase: accounts, admin profiles, a few centers that follow
/// the server's own rules (clamping, status following occupancy, a full center
/// cannot be reopened) and an audit log. Everything it is asked is recorded in
/// [calls], so a test can say what reached the server and what did not.
class FakeAdminBackend implements AdminBackend {
  FakeAdminBackend({this.restoredUserId});

  /// email -> password, and email -> the auth user id.
  final Map<String, String> passwords = {};
  final Map<String, String> userIds = {};

  /// auth user id -> admin_profiles row. A user with no entry has no profile.
  final Map<String, AdminProfile> profiles = {};

  /// server center id -> state, for the two RPCs.
  final Map<int, ({String status, int occupancy, int max})> serverCenters = {};

  /// What `log_entries` holds, newest first.
  List<LogEntry> log = [];

  @override
  String? restoredUserId;

  /// Every call answers as if there were no network.
  bool offline = false;

  /// If set, the next calls throw this (once per call) instead of answering.
  AdminFailure? failWith;

  final List<String> calls = [];
  int signOuts = 0;

  /// The profile calls only, in case a test wants to count the reads.
  int get profileReads => calls.where((c) => c.startsWith('profile')).length;

  /// Registers an account that can sign in. [profile] false makes it a plain
  /// Supabase user with no `admin_profiles` row.
  void addAccount(
    String email,
    String password, {
    String id = '11111111-1111-4111-8111-111111111111',
    String? name,
    String role = 'operator',
    bool profile = true,
  }) {
    passwords[email] = password;
    userIds[email] = id;
    if (profile) profiles[id] = AdminProfile(id: id, name: name ?? 'Test Officer', role: role);
  }

  void _gate(String call) {
    calls.add(call);
    if (offline) throw const AdminOfflineFailure();
    final f = failWith;
    if (f != null) throw f;
  }

  @override
  Future<String> signIn(String email, String password) async {
    _gate('signIn $email');
    if (passwords[email] != password) throw const AdminCredentialsFailure();
    restoredUserId = userIds[email];
    return userIds[email]!;
  }

  @override
  Future<AdminProfile?> fetchProfile(String userId) async {
    _gate('profile $userId');
    return profiles[userId];
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    calls.add('signOut');
    restoredUserId = null;
  }

  int _nextLogId = 1000;

  void _audit(int serverId, String action, String from, String to) {
    log = [
      LogEntry(
        updateId: _nextLogId++,
        timestamp: DateTime.now(),
        adminId: restoredUserId,
        adminName: profiles[restoredUserId]?.name,
        targetType: 'center',
        targetId: '$serverId',
        action: action,
        oldValue: from,
        newValue: to,
      ),
      ...log,
    ];
  }

  @override
  Future<CenterWriteResult> setCenterStatus(int serverId, String status) async {
    _gate('setCenterStatus $serverId $status');
    final c = serverCenters[serverId];
    if (c == null) throw AdminServerFailure('Unknown center_id: $serverId');
    final next = status == 'open' && c.occupancy >= c.max ? 'full' : status;
    if (next != c.status) {
      _audit(serverId, 'CENTER_STATUS_CHANGED', c.status, next);
    }
    serverCenters[serverId] = (status: next, occupancy: c.occupancy, max: c.max);
    return CenterWriteResult(
        serverId: serverId, status: next, occupancy: c.occupancy, maxCapacity: c.max);
  }

  @override
  Future<CenterWriteResult> adjustOccupancy(int serverId, int delta) async {
    _gate('adjustOccupancy $serverId $delta');
    final c = serverCenters[serverId];
    if (c == null) throw AdminServerFailure('Unknown center_id: $serverId');
    final occupancy = (c.occupancy + delta).clamp(0, c.max);
    final applied = occupancy - c.occupancy;
    final status = c.status == 'closed'
        ? 'closed'
        : occupancy >= c.max
            ? 'full'
            : 'open';
    if (applied != 0) {
      _audit(serverId, 'CENTER_OCCUPANCY_CHANGED', '${c.occupancy}', '$occupancy');
      if (status != c.status) {
        _audit(serverId, 'CENTER_AUTO_STATUS', c.status, status);
      }
    }
    serverCenters[serverId] = (status: status, occupancy: occupancy, max: c.max);
    return CenterWriteResult(
      serverId: serverId,
      status: status,
      occupancy: occupancy,
      maxCapacity: c.max,
      appliedDelta: applied,
    );
  }

  @override
  Future<List<LogEntry>> fetchLog({int limit = 100}) async {
    _gate('fetchLog $limit');
    return log.take(limit).toList();
  }
}

class FakeRoadStatusRepo extends RoadStatusRepository {
  final Map<String, RoadStatusRecord> rows = {};

  @override
  Future<List<RoadStatusRecord>> getAll() async => rows.values.toList();

  @override
  Future<void> upsert(RoadStatusRecord record) async {
    rows[record.roadId] = record;
  }

  @override
  Future<void> delete(String roadId) async {
    rows.remove(roadId);
  }
}

/// A provider on in-memory storage and a fake server that holds the same
/// centers. Signed in as `Test Officer`, an operator, unless [signedIn] is
/// false (then the account `officer@example.test` / `secret-pass` exists and
/// can sign in).
class AdminBed {
  AdminBed(List<EvacuationCenter> centers,
      {bool signedIn = true, Map<int, LatLng> positions = const {}})
      : centerRepo = FakeCenterRepo(centers, positions: positions),
        backend = FakeAdminBackend() {
    for (final c in centers) {
      final id = c.serverId;
      if (id != null) {
        backend.serverCenters[id] = (
          status: c.currentStatus.toLowerCase(),
          occupancy: c.currentOccupancy,
          max: c.maxCapacity,
        );
      }
    }
    backend.addAccount('officer@example.test', 'secret-pass');
    db = DatabaseProvider(evacRepo: centerRepo, backend: backend);
    db.pullFromServer = () async => pulls++;
    if (signedIn) {
      backend.restoredUserId = backend.userIds['officer@example.test'];
      db.debugSignIn(backend.profiles[backend.restoredUserId]);
    }
  }

  final FakeCenterRepo centerRepo;
  final FakeAdminBackend backend;
  late final DatabaseProvider db;

  /// How many times the provider asked for a pull after a write.
  int pulls = 0;

  /// What actually reached the server, without the reads that go with it.
  List<String> get writes => [
        for (final c in backend.calls)
          if (c.startsWith('setCenterStatus') || c.startsWith('adjustOccupancy')) c,
      ];
}
