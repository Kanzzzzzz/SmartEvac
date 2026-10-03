import 'package:evacuation_app/data/admin/admin_backend.dart';
import 'package:evacuation_app/data/admin/admin_cache.dart';
import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/presentation/state/database_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthRetryableFetchException;

import 'support/admin_fakes.dart';
import 'support/fakes.dart';

const _email = 'officer@example.test';
const _password = 'secret-pass';
const _officerId = '11111111-1111-4111-8111-111111111111';

/// The provider against a fake Supabase: signing in, the officer session, the
/// center write path and the audit log. No widgets, no SQLite, no network.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  List<EvacuationCenter> centers() => [
        center(1, 'Alpha Gym', occupancy: 20),
        center(2, 'Bravo School', capacity: 50, occupancy: 50, status: CenterStatus.full),
        center(3, 'Saint Julian Academy', isShelter: false),
      ];

  /// A phone with nobody signed in.
  Future<AdminBed> signedOutBed() async {
    final bed = AdminBed(centers(), signedIn: false);
    await bed.db.loadEvacuationCenters();
    return bed;
  }

  /// A phone with the officer signed in through the real sign-in path.
  Future<AdminBed> signedInBed() async {
    final bed = await signedOutBed();
    expect((await bed.db.login(_email, _password)).ok, isTrue);
    bed.backend.calls.clear();
    return bed;
  }

  group('signing in', () {
    test('a good account with an admin profile signs in', () async {
      final bed = await signedOutBed();
      final result = await bed.db.login(_email, _password);

      expect(result.ok, isTrue);
      expect(bed.db.isLoggedIn, isTrue);
      expect(bed.db.currentAdminId, _officerId, reason: 'a UUID string');
      expect(bed.db.profile!.name, 'Test Officer');
      expect(bed.db.profile!.roleLabel, 'Operator');
      // The profile row is read after sign-in, for that user.
      expect(bed.backend.calls, ['signIn $_email', 'profile $_officerId']);
    });

    test('a wrong password is refused and no profile is read', () async {
      final bed = await signedOutBed();
      final result = await bed.db.login(_email, 'wrong');

      expect(result.ok, isFalse);
      expect(result.message, AdminMessages.badCredentials);
      expect(bed.db.isLoggedIn, isFalse);
      expect(bed.backend.profileReads, 0);
    });

    test('an account with no admin profile is signed out again', () async {
      final bed = await signedOutBed();
      bed.backend.addAccount('visitor@example.test', 'pw',
          id: '22222222-2222-4222-8222-222222222222', profile: false);

      final result = await bed.db.login('visitor@example.test', 'pw');

      expect(result.ok, isFalse);
      expect(result.message, 'No admin profile for this account');
      expect(bed.db.isLoggedIn, isFalse);
      expect(bed.backend.signOuts, 1);
      expect(bed.backend.restoredUserId, isNull, reason: 'no session is kept');
      expect(await const AdminCache().loadProfile('22222222-2222-4222-8222-222222222222'),
          isNull);
    });

    test('offline: says so, signs nobody in', () async {
      final bed = await signedOutBed();
      bed.backend.offline = true;
      final result = await bed.db.login(_email, _password);

      expect(result.message, AdminMessages.offlineSignIn);
      expect(bed.db.isLoggedIn, isFalse);
    });

    test('an unexpected error gives a plain message, not the error', () async {
      final bed = await signedOutBed();
      bed.backend.failWith = const AdminServerFailure('503 upstream connect error');
      final result = await bed.db.login(_email, _password);

      expect(result.message, AdminMessages.signInFailed);
      expect(result.message, isNot(contains('503')));
      expect(bed.db.isLoggedIn, isFalse);
    });

    test('if the profile cannot be read after sign-in, the officer is not '
        'trusted and the session is ended', () async {
      final bed = await signedOutBed();
      // Signing in works; the next call (the profile read) hits a dead network.
      final real = bed.backend;
      var calls = 0;
      final flaky = _FlakyProfileBackend(real, onProfile: () => calls++);
      final db = DatabaseProvider(evacRepo: bed.centerRepo, backend: flaky);

      final result = await db.login(_email, _password);

      expect(calls, 1);
      expect(result.ok, isFalse);
      expect(result.message, AdminMessages.offlineSignIn);
      expect(db.isLoggedIn, isFalse);
      expect(real.signOuts, 1);
    });

    test('with no Supabase configuration nobody can sign in', () async {
      final db = DatabaseProvider(evacRepo: FakeCenterRepo(centers()));
      final result = await db.login(_email, _password);
      expect(result.ok, isFalse);
      expect(result.message, AdminMessages.signInUnavailable);
    });

    test('signing in saves the profile for offline use; signing out forgets '
        'it', () async {
      final bed = await signedInBed();
      expect((await const AdminCache().loadProfile(_officerId))?.name,
          'Test Officer');

      await bed.db.logout();
      expect(bed.db.isLoggedIn, isFalse);
      expect(bed.backend.signOuts, 1);
      expect(await const AdminCache().loadProfile(_officerId), isNull);
    });
  });

  group('the saved session (the SDK keeps it)', () {
    test('a signed-in phone is still signed in after a restart, offline',
        () async {
      await signedInBed(); // saves the profile on this phone

      // A new process: same SDK session, same saved profile, no network.
      final bed = AdminBed(centers(), signedIn: false);
      bed.backend.restoredUserId = _officerId;
      bed.backend.offline = true;
      await bed.db.initialize();

      expect(bed.db.isLoggedIn, isTrue);
      expect(bed.db.profile!.name, 'Test Officer');
      expect(bed.db.currentAdminId, _officerId);
      expect(bed.backend.calls, isEmpty,
          reason: 'starting up asked the server nothing');
    });

    test('no session, nobody is signed in', () async {
      final bed = AdminBed(centers(), signedIn: false);
      await bed.db.initialize();
      expect(bed.db.isLoggedIn, isFalse);
    });

    test('a saved profile of another user is not used', () async {
      await const AdminCache().saveProfile(const AdminProfile(
          id: 'someone-else', name: 'Someone Else', role: 'commander'));
      final bed = AdminBed(centers(), signedIn: false);
      bed.backend.restoredUserId = _officerId;
      await bed.db.initialize();
      expect(bed.db.isLoggedIn, isFalse);
    });

    test('the old local session preferences are removed', () async {
      SharedPreferences.setMockInitialValues({
        'is_logged_in': true,
        'admin_id': 1,
        'landmark_centers_seeded': true,
      });
      final bed = AdminBed(centers(), signedIn: false);
      await bed.db.initialize();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('is_logged_in'), isFalse);
      expect(prefs.containsKey('admin_id'), isFalse);
      expect(prefs.getBool('landmark_centers_seeded'), isTrue,
          reason: 'unrelated preferences are left alone');
      expect(bed.db.isLoggedIn, isFalse,
          reason: 'an old local login does not carry over');
    });

    test('refreshing finds the profile gone: signed out, saved copies wiped',
        () async {
      final bed = await signedInBed();
      bed.backend.profiles.clear();

      await bed.db.refreshProfile();

      expect(bed.db.isLoggedIn, isFalse);
      expect(bed.backend.signOuts, 1);
      expect(await const AdminCache().loadProfile(_officerId), isNull);
    });

    test('refreshing offline keeps the officer signed in', () async {
      final bed = await signedInBed();
      bed.backend.offline = true;
      await bed.db.refreshProfile();
      expect(bed.db.isLoggedIn, isTrue);
      expect(bed.backend.signOuts, 0);
    });

    test('refreshing picks up a changed role', () async {
      final bed = await signedInBed();
      bed.backend.profiles[_officerId] =
          const AdminProfile(id: _officerId, name: 'Test Officer', role: 'commander');
      await bed.db.refreshProfile();
      expect(bed.db.profile!.roleLabel, 'Commander');
    });
  });

  group('center writes', () {
    test('send the server id, apply the answer locally, then pull', () async {
      final bed = await signedInBed();

      final result = await bed.db.addPeopleToCenter(1, 5);

      expect(result.ok, isTrue);
      expect(result.applied, 5);
      expect(bed.writes, ['adjustOccupancy 101 5'],
          reason: '101 is the server id; the local id is 1');
      final alpha = bed.db.evacuationCenters.firstWhere((c) => c.centerId == 1);
      expect(alpha.currentOccupancy, 25);
      expect(bed.centerRepo.centers.first.currentOccupancy, 25);
      await Future<void>.delayed(Duration.zero);
      expect(bed.pulls, 1, reason: 'a pull follows the write');
    });

    test('a status change applies the status the server answered with',
        () async {
      final bed = await signedInBed();

      // Reopening a center at capacity: the server keeps it full.
      final result = await bed.db.updateCenterStatus(2, CenterStatus.open);

      expect(result.ok, isTrue);
      expect(bed.writes, ['setCenterStatus 102 open']);
      expect(bed.db.evacuationCenters.firstWhere((c) => c.centerId == 2).currentStatus,
          CenterStatus.full);
    });

    test('the server clamps; what it really applied is reported and stored',
        () async {
      final bed = await signedInBed();
      bed.backend.serverCenters[101] = (status: 'open', occupancy: 98, max: 100);

      final result = await bed.db.addPeopleToCenter(1, 10);

      expect(result.applied, 2);
      final alpha = bed.db.evacuationCenters.firstWhere((c) => c.centerId == 1);
      expect(alpha.currentOccupancy, 100);
      expect(alpha.currentStatus, CenterStatus.full,
          reason: 'status follows occupancy, decided by the server');
    });

    test('removing people sends a negative delta', () async {
      final bed = await signedInBed();
      await bed.db.removePeopleFromCenter(1, 8);
      expect(bed.writes, ['adjustOccupancy 101 -8']);
      expect(bed.db.evacuationCenters.first.currentOccupancy, 12);
    });

    test('offline: the offline message, and nothing changes anywhere',
        () async {
      final bed = await signedInBed();
      bed.backend.offline = true;

      final result = await bed.db.addPeopleToCenter(1, 5);

      expect(result.ok, isFalse);
      expect(result.message,
          "You're offline. Changes can't be saved until you're connected.");
      expect(bed.db.evacuationCenters.first.currentOccupancy, 20);
      expect(bed.centerRepo.centers.first.currentOccupancy, 20);
      expect(bed.backend.serverCenters[101]!.occupancy, 20);
      expect(bed.pulls, 0);
    });

    test('a server refusal is passed on in words, and nothing changes',
        () async {
      final bed = await signedInBed();
      bed.backend.failWith = const AdminServerFailure('Not an admin');

      final result = await bed.db.updateCenterStatus(1, CenterStatus.closed);

      expect(result.message, 'That change was not saved: Not an admin');
      expect(bed.db.evacuationCenters.first.currentStatus, CenterStatus.open);
      expect(bed.pulls, 0);
    });

    test('an ended session says to sign in again', () async {
      final bed = await signedInBed();
      bed.backend.failWith = const AdminSessionFailure();
      final result = await bed.db.addPeopleToCenter(1, 1);
      expect(result.message, AdminMessages.sessionEnded);
    });

    test('an error nobody planned for is a plain message', () async {
      final bed = await signedInBed();
      final db = DatabaseProvider(
          evacRepo: bed.centerRepo, backend: _ThrowingBackend(bed.backend));
      await db.loadEvacuationCenters();
      db.debugSignIn();
      final result = await db.addPeopleToCenter(1, 1);
      expect(result.message, AdminMessages.writeFailed);
      expect(db.evacuationCenters.first.currentOccupancy, 20);
    });

    test('signed out: refused before the server is asked', () async {
      final bed = await signedOutBed();
      final result = await bed.db.addPeopleToCenter(1, 1);
      expect(result.message, AdminMessages.signedOut);
      expect(bed.backend.calls, isEmpty);
    });

    test('a center the phone has not matched to the server cannot be written',
        () async {
      final bed = AdminBed([
        EvacuationCenter(
            centerId: 9,
            nodeId: 9,
            centerName: 'Unsynced Hall',
            maxCapacity: 10),
      ], signedIn: false);
      await bed.db.loadEvacuationCenters();
      await bed.db.login(_email, _password);
      bed.backend.calls.clear();

      final result = await bed.db.addPeopleToCenter(9, 1);

      expect(result.message, AdminMessages.notSynced);
      expect(bed.backend.calls, isEmpty);
    });

    test('a count of zero or less never reaches the server', () async {
      final bed = await signedInBed();
      expect((await bed.db.addPeopleToCenter(1, 0)).ok, isFalse);
      expect((await bed.db.removePeopleFromCenter(1, -3)).ok, isFalse);
      expect(bed.backend.calls, isEmpty);
    });

    test('if storing the answer fails, the write still counts (the server '
        'has it) and the pull repairs the copy', () async {
      final bed = await signedInBed();
      bed.centerRepo.failWrites = true;

      final result = await bed.db.addPeopleToCenter(1, 5);

      expect(result.ok, isTrue);
      expect(bed.backend.serverCenters[101]!.occupancy, 25);
      await Future<void>.delayed(Duration.zero);
      expect(bed.pulls, 1);
    });

    test('the center write does not write a local audit row', () async {
      // There is no audit repository any more: the only record is the server's.
      final bed = await signedInBed();
      await bed.db.updateCenterStatus(1, CenterStatus.closed);
      expect(bed.backend.log.map((e) => e.action), ['CENTER_STATUS_CHANGED']);
    });
  });

  group('the audit log', () {
    LogEntry row(int id, String action) => LogEntry(
          updateId: id,
          timestamp: DateTime(2026, 10, 2, 9, id),
          targetType: 'center',
          targetId: '101',
          action: action,
          adminName: 'Chief Reyes',
          oldValue: 'open',
          newValue: 'full',
        );

    test('reads the latest 100 rows and keeps them for offline viewing',
        () async {
      final bed = await signedInBed();
      bed.backend.log = [for (var i = 150; i > 0; i--) row(i, 'CENTER_STATUS_CHANGED')];

      await bed.db.loadLog();

      expect(bed.backend.calls, ['fetchLog 100']);
      expect(bed.db.logEntries, hasLength(100));
      expect(bed.db.logEntries.first.updateId, 150, reason: 'newest first');
      expect(bed.db.logFromCache, isFalse);
      expect(bed.db.logNotice, isNull);
      expect((await const AdminCache().loadLog())!.entries, hasLength(100));
    });

    test('offline after a good read: the rows stay and a notice says so',
        () async {
      final bed = await signedInBed();
      bed.backend.log = [row(1, 'CENTER_STATUS_CHANGED')];
      await bed.db.loadLog();

      bed.backend.offline = true;
      await bed.db.loadLog();

      expect(bed.db.logEntries, hasLength(1));
      expect(bed.db.logFromCache, isTrue);
      expect(bed.db.logNotice, AdminMessages.logOffline);
    });

    test('a restart offline shows the copy saved by the last good read',
        () async {
      final first = await signedInBed();
      first.backend.log = [row(1, 'CENTER_STATUS_CHANGED'), row(2, 'CENTER_AUTO_STATUS')];
      await first.db.loadLog();

      final bed = AdminBed(centers(), signedIn: false);
      bed.backend.restoredUserId = _officerId;
      bed.backend.offline = true;
      await bed.db.initialize();

      expect(bed.db.logEntries.map((e) => e.updateId), [1, 2]);
      expect(bed.db.logEntries.first.adminName, 'Chief Reyes');
      expect(bed.db.logFromCache, isTrue);
      expect(bed.db.logFetchedAt, isNotNull);
    });

    test('offline with nothing saved: empty, with a notice', () async {
      final bed = await signedInBed();
      bed.backend.offline = true;
      await bed.db.loadLog();
      expect(bed.db.logEntries, isEmpty);
      expect(bed.db.logNotice, AdminMessages.logOffline);
    });

    test('a server error keeps the old rows and says the log was not '
        'refreshed', () async {
      final bed = await signedInBed();
      bed.backend.log = [row(1, 'CENTER_STATUS_CHANGED')];
      await bed.db.loadLog();
      bed.backend.failWith = const AdminServerFailure('permission denied');
      await bed.db.loadLog();
      expect(bed.db.logEntries, hasLength(1));
      expect(bed.db.logNotice, AdminMessages.logFailed);
    });

    test('is not read when signed out', () async {
      final bed = await signedOutBed();
      await bed.db.loadLog();
      expect(bed.backend.calls, isEmpty);
    });

    test('signing out forgets the log', () async {
      final bed = await signedInBed();
      bed.backend.log = [row(1, 'CENTER_STATUS_CHANGED')];
      await bed.db.loadLog();
      await bed.db.logout();
      expect(bed.db.logEntries, isEmpty);
      expect(await const AdminCache().loadLog(), isNull);
    });

    test('rows survive a round trip through the saved copy', () {
      final original = LogEntry(
        updateId: 7,
        timestamp: DateTime.utc(2026, 10, 2, 1, 57, 24).toLocal(),
        adminId: _officerId,
        adminName: 'Chief Reyes',
        targetType: 'road',
        targetId: 'a|b',
        action: 'SEGMENT_STATUS_CHANGED',
        oldValue: 'open',
        newValue: 'damaged',
      );
      final copy = LogEntry.fromRow(original.toRow());
      expect(copy.toRow(), original.toRow());
      expect(copy.timestamp, original.timestamp);
    });
  });

  group('refreshing from the server', () {
    test('pulls, reloads the centers and reads the log', () async {
      final bed = await signedInBed();
      bed.backend.log = [row0()];
      await bed.db.refreshFromServer();
      expect(bed.pulls, 1);
      expect(bed.db.logEntries, hasLength(1));
    });
  });

  group('isOfflineError', () {
    test('recognises the failures that mean no network', () {
      expect(isOfflineError(const AdminOfflineFailure()), isTrue);
      expect(isOfflineError(AuthRetryableFetchException()), isTrue,
          reason: 'a request that got no answer');
      expect(isOfflineError(AuthRetryableFetchException(statusCode: '503')),
          isFalse,
          reason: 'the server answered: that is an outage, not being offline');
      expect(isOfflineError(Exception('x')), isFalse);
      expect(isOfflineError(const AdminServerFailure('x')), isFalse);
      expect(isOfflineError(const AdminCredentialsFailure()), isFalse);
    });
  });
}

LogEntry row0() => LogEntry(
      updateId: 1,
      timestamp: DateTime(2026, 10, 2),
      targetType: 'center',
      targetId: '101',
      action: 'CENTER_STATUS_CHANGED',
    );

/// Signs in fine, then loses the network for the profile read.
class _FlakyProfileBackend implements AdminBackend {
  _FlakyProfileBackend(this._inner, {required this.onProfile});
  final FakeAdminBackend _inner;
  final void Function() onProfile;

  @override
  String? get restoredUserId => _inner.restoredUserId;
  @override
  Future<String> signIn(String email, String password) =>
      _inner.signIn(email, password);
  @override
  Future<AdminProfile?> fetchProfile(String userId) async {
    onProfile();
    throw const AdminOfflineFailure();
  }

  @override
  Future<void> signOut() => _inner.signOut();
  @override
  Future<CenterWriteResult> setCenterStatus(int serverId, String status) =>
      _inner.setCenterStatus(serverId, status);
  @override
  Future<CenterWriteResult> adjustOccupancy(int serverId, int delta) =>
      _inner.adjustOccupancy(serverId, delta);
  @override
  Future<List<LogEntry>> fetchLog({int limit = 100}) => _inner.fetchLog(limit: limit);
}

/// Every write throws something the provider has no special case for.
class _ThrowingBackend extends _FlakyProfileBackend {
  _ThrowingBackend(super.inner) : super(onProfile: () {});

  @override
  Future<CenterWriteResult> adjustOccupancy(int serverId, int delta) =>
      throw StateError('something nobody planned for');
}
