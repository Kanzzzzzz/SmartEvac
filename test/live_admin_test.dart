import 'dart:convert';
import 'dart:io';

import 'package:evacuation_app/config/supabase_config.dart';
import 'package:evacuation_app/data/admin/admin_backend.dart';
import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/data/sync/sync_remote.dart';
import 'package:evacuation_app/data/sync/sync_service.dart';
import 'package:evacuation_app/presentation/state/database_provider.dart';
import 'package:evacuation_app/presentation/state/geojson_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/sync_fakes.dart';

/// The officer path against the production Supabase project, with the real
/// accounts. Off by default, because it needs the network and WRITES to
/// production (one center's occupancy goes up by one and straight back down):
///
///     SMARTEVAC_LIVE=1 flutter test test/live_admin_test.dart
///
/// Needs `config/supabase.json` (the same gitignored file the app runs with)
/// and `../smartevac-web/.env.test.local` for the accounts
/// (`E2E_ADMIN_EMAIL` / `E2E_ADMIN_PASSWORD`, the operator test account, and
/// `E2E_NONADMIN_EMAIL` / `E2E_NONADMIN_PASSWORD`, a user with no admin
/// profile). The credentials are read from that file when the test runs and are
/// never copied, logged or kept anywhere in this project.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempDatabase();

  final config = File('config/supabase.json');
  final accounts = File('../smartevac-web/.env.test.local');
  final enabled = Platform.environment['SMARTEVAC_LIVE'] == '1' &&
      config.existsSync() &&
      accounts.existsSync();
  final skip = enabled
      ? false
      : 'set SMARTEVAC_LIVE=1 and provide config/supabase.json and '
          '../smartevac-web/.env.test.local to run';

  Map<String, String> readEnv(File file) => {
        for (final line in file.readAsLinesSync())
          if (line.contains('=') && !line.trimLeft().startsWith('#'))
            line.substring(0, line.indexOf('=')).trim():
                line.substring(line.indexOf('=') + 1).trim().replaceAll(
                    RegExp('^["\']|["\']\$'), ''),
      };

  test('an operator signs in, changes a center and reverts it; a non-admin is '
      'refused', skip: skip, () async {
    final values = json.decode(config.readAsStringSync()) as Map<String, dynamic>;
    final url = values['SUPABASE_URL'] as String;
    final anonKey = values['SUPABASE_ANON_KEY'] as String;
    expect(SupabaseConfig.problemWith(url, anonKey), isNull);
    expect(SupabaseConfig.jwtRole(anonKey), 'anon');

    final env = readEnv(accounts);
    for (final key in const [
      'E2E_ADMIN_EMAIL',
      'E2E_ADMIN_PASSWORD',
      'E2E_NONADMIN_EMAIL',
      'E2E_NONADMIN_PASSWORD',
    ]) {
      expect(env[key], isNotNull, reason: '$key is in the accounts file');
    }

    // flutter_test blocks real HTTP by default.
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});

    // ── The phone: the real road graph, the 14 seeded centers, one pull ────
    final geo = GeoJsonProvider();
    while (geo.isLoading) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final client = SupabaseClient(url, anonKey);
    addTearDown(client.dispose);
    final service = SyncService(remote: SupabaseSyncRemote(client));
    final index = geo.geoService.edgeIndex;
    final pulls = <SyncOutcome>[];

    final db = DatabaseProvider(backend: SupabaseAdminBackend(client));
    db.pullFromServer = () async {
      final result = await service.pull(hasSegment: index.containsKey);
      await db.loadEvacuationCenters();
      pulls.add(result.outcome);
    };
    await db.syncEvacuationCentersFromLandmarks();
    await db.pullFromServer!();
    expect(pulls.single, SyncOutcome.updated);
    pulls.clear();

    // The center the run changes: a shelter nobody is in.
    const name = 'West Visayas State University - Janiuay Campus';
    EvacuationCenter center() =>
        db.allCenters.firstWhere((c) => c.centerName == name);
    final before = center();
    expect(before.isShelter, isTrue);
    expect(before.serverId, isNotNull, reason: 'matched to its server row');
    final serverId = before.serverId!;
    expect(before.currentStatus, 'Open');
    expect(before.currentOccupancy, 0);

    // What the server itself says, read independently of the app's own paths.
    Future<Map<String, dynamic>> serverRow() async {
      final http = HttpClient();
      final request = await http.getUrl(Uri.parse('$url/rest/v1/'
          'map_evacuation_centers?select=center_id,current_occupancy,'
          'current_status,updated_at,updated_by&center_id=eq.$serverId'))
        ..headers.set('apikey', anonKey)
        ..headers.set('Authorization', 'Bearer $anonKey');
      final body = await (await request.close()).transform(utf8.decoder).join();
      http.close();
      return (json.decode(body) as List).single as Map<String, dynamic>;
    }

    final serverBefore = await serverRow();
    // ignore: avoid_print
    print('LIVE before: center $serverId = $serverBefore');

    Future<void> untilPulled(int count) async {
      for (var i = 0; i < 300 && pulls.length < count; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(pulls.length, greaterThanOrEqualTo(count),
          reason: 'a pull follows the write');
    }

    // ── Signed out: nothing is allowed ─────────────────────────────────────
    expect(db.isLoggedIn, isFalse);
    expect((await db.addPeopleToCenter(before.centerId!, 1)).message,
        AdminMessages.signedOut);

    // ── The operator ───────────────────────────────────────────────────────
    final signIn = await db.login(env['E2E_ADMIN_EMAIL']!, env['E2E_ADMIN_PASSWORD']!);
    expect(signIn.ok, isTrue, reason: signIn.message);
    expect(db.profile!.name, 'Test Admin');
    expect(db.profile!.role, 'operator');
    expect(db.currentAdminId, matches(RegExp(r'^[0-9a-f-]{36}$')),
        reason: 'the admin id is the auth user id, a UUID string');
    // ignore: avoid_print
    print('LIVE operator: ${db.profile!.name} / ${db.profile!.roleLabel}');

    // The write path: +1 person, applied locally from the server's answer...
    final up = await db.addPeopleToCenter(before.centerId!, 1);
    expect(up.ok, isTrue, reason: up.message);
    expect(up.applied, 1);
    expect(center().currentOccupancy, 1, reason: "the server's answer is applied");
    expect((await serverRow())['current_occupancy'], 1);
    await untilPulled(1);
    expect(pulls.last, SyncOutcome.updated, reason: 'the pull saw the change');
    expect(center().currentOccupancy, 1);

    // ...and straight back.
    final down = await db.removePeopleFromCenter(before.centerId!, 1);
    expect(down.ok, isTrue, reason: down.message);
    expect(down.applied, -1);
    expect(center().currentOccupancy, before.currentOccupancy);
    expect(center().currentStatus, before.currentStatus);
    await untilPulled(2);

    final serverAfter = await serverRow();
    expect(serverAfter['current_occupancy'], serverBefore['current_occupancy']);
    expect(serverAfter['current_status'], serverBefore['current_status']);

    // The log: the latest rows, newest first, include the two writes.
    await db.loadLog();
    expect(db.logFromCache, isFalse);
    expect(db.logEntries.length, lessThanOrEqualTo(100));
    final mine = db.logEntries
        .where((e) =>
            e.action == 'CENTER_OCCUPANCY_CHANGED' &&
            e.targetId == '$serverId' &&
            e.adminId == db.currentAdminId)
        .take(2)
        .toList();
    expect(mine.map((e) => '${e.oldValue}->${e.newValue}'), ['1->0', '0->1'],
        reason: 'newest first: the removal, then the addition');
    // ignore: avoid_print
    print('LIVE log rows written by this run: ${mine.map((e) => e.updateId).toList()}'
        ' (log has ${db.logEntries.length} rows)');

    // Signing out ends the session on the phone.
    await db.logout();
    expect(db.isLoggedIn, isFalse);
    expect(client.auth.currentSession, isNull);
    expect(db.logEntries, isEmpty);

    // ── The non-admin ──────────────────────────────────────────────────────
    final other = SupabaseClient(url, anonKey);
    addTearDown(other.dispose);
    final guest = DatabaseProvider(backend: SupabaseAdminBackend(other));
    final refused =
        await guest.login(env['E2E_NONADMIN_EMAIL']!, env['E2E_NONADMIN_PASSWORD']!);
    expect(refused.ok, isFalse);
    expect(refused.message, 'No admin profile for this account');
    expect(guest.isLoggedIn, isFalse);
    expect(other.auth.currentSession, isNull, reason: 'signed out again');
    // ignore: avoid_print
    print('LIVE non-admin: "${refused.message}"');

    // Nothing else moved.
    final serverFinal = await serverRow();
    expect(serverFinal['current_occupancy'], serverBefore['current_occupancy']);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
