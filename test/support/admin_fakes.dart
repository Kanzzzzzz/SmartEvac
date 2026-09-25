// In-memory repositories so admin screens can be tested without SQLite.
import 'package:evacuation_app/data/models/admin_account.dart';
import 'package:evacuation_app/data/models/admin_update.dart';
import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/data/models/road_status_record.dart';
import 'package:evacuation_app/data/repositories/admin_repository.dart';
import 'package:evacuation_app/data/repositories/audit_repository.dart';
import 'package:evacuation_app/data/repositories/evacuation_center_repository.dart';
import 'package:evacuation_app/data/repositories/road_status_repository.dart';
import 'package:evacuation_app/presentation/state/database_provider.dart';
import 'package:latlong2/latlong.dart';

class FakeCenterRepo extends EvacuationCenterRepository {
  FakeCenterRepo(List<EvacuationCenter> centers, {this.positions = const {}})
      : centers = [for (final c in centers) c.copyWith()];

  final List<EvacuationCenter> centers;
  final Map<int, LatLng> positions;

  /// Set to make the next writes fail, like a database error.
  bool failWrites = false;

  @override
  Future<List<EvacuationCenter>> getAll() async =>
      [for (final c in centers) c.copyWith()];

  @override
  Future<Map<int, LatLng>> getNodePositions() async => positions;

  int _index(int centerId) => centers.indexWhere((c) => c.centerId == centerId);

  @override
  Future<int> updateStatus(int centerId, String status) async {
    if (failWrites) throw StateError('disk full');
    final i = _index(centerId);
    centers[i] = centers[i].copyWith(currentStatus: status);
    return 1;
  }

  @override
  Future<int> updateOccupancy(int centerId, int occupancy) async {
    if (failWrites) throw StateError('disk full');
    final i = _index(centerId);
    centers[i] = centers[i].copyWith(currentOccupancy: occupancy);
    return 1;
  }
}

class FakeAuditRepo extends AuditRepository {
  final List<AdminUpdate> rows = [];

  /// The stored action strings, oldest first.
  List<String> get actions => [for (final r in rows) r.updateAction];

  @override
  Future<int> logAction({
    required int adminId,
    required int targetId,
    required String action,
  }) async {
    rows.add(AdminUpdate(
      updateId: rows.length + 1,
      adminId: adminId,
      targetId: targetId,
      updateAction: action,
      timestamp: DateTime.now(),
    ));
    return rows.length;
  }

  @override
  Future<List<AdminUpdate>> getRecent({int limit = 50}) async =>
      rows.reversed.take(limit).toList();
}

class FakeAdminRepo extends AdminRepository {
  final Map<String, String> passwords = {'admin': 'admin123'};

  @override
  Future<AdminAccount?> authenticate(String username, String password) async {
    if (passwords[username] != password) return null;
    return AdminAccount(
      adminId: 1,
      adminName: 'Admin',
      username: username,
      passwordHash: '',
    );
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

/// A signed-in provider on in-memory storage.
class AdminBed {
  AdminBed(List<EvacuationCenter> centers, {bool signedIn = true})
      : centerRepo = FakeCenterRepo(centers),
        auditRepo = FakeAuditRepo(),
        adminRepo = FakeAdminRepo() {
    db = DatabaseProvider(
      evacRepo: centerRepo,
      auditRepo: auditRepo,
      adminRepo: adminRepo,
    );
    if (signedIn) db.debugSignIn(1);
  }

  final FakeCenterRepo centerRepo;
  final FakeAuditRepo auditRepo;
  final FakeAdminRepo adminRepo;
  late final DatabaseProvider db;
}
