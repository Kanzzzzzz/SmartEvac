import 'dart:convert';
import 'dart:io';

import 'package:evacuation_app/data/help/help_backend.dart';
import 'package:evacuation_app/data/help/help_outbox.dart';
import 'package:evacuation_app/data/help/help_request.dart';
import 'package:evacuation_app/data/help/help_status.dart';
import 'package:evacuation_app/presentation/state/help_request_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/sync_fakes.dart';

/// The help request against the production Supabase project: a resident
/// submits as anon, the phone reads the status, the Test Admin operator
/// acknowledges it through `set_help_request_status`, the phone shows
/// "Received by MDRRMO", and the resident cancels. Off by default, because it
/// needs the network and WRITES to production:
///
///     SMARTEVAC_LIVE=1 flutter test test/live_help_test.dart
///
/// Needs `config/supabase.json` and `../smartevac-web/.env.test.local`
/// (`E2E_ADMIN_EMAIL` / `E2E_ADMIN_PASSWORD`). The credentials are read when
/// the test runs and never copied, logged or kept in this project.
///
/// What it leaves behind on the server: one `help_requests` row (note starts
/// with "TEST", status `cancelled`), one `admin_updates` audit row
/// (HELP_REQUEST_STATUS_CHANGED, new -> acknowledged, by Test Admin) and one
/// `help_request_submissions` row, which the server prunes after an hour.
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

  test('a resident asks for help, Test Admin acknowledges it, the phone shows '
      '"Received", the resident cancels', skip: skip, () async {
    final values = json.decode(config.readAsStringSync()) as Map<String, dynamic>;
    final url = values['SUPABASE_URL'] as String;
    final anonKey = values['SUPABASE_ANON_KEY'] as String;
    final env = readEnv(accounts);
    expect(env['E2E_ADMIN_EMAIL'], isNotNull);
    expect(env['E2E_ADMIN_PASSWORD'], isNotNull);

    // flutter_test blocks real HTTP by default.
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});

    // ── The resident's phone: anon key only, no sign-in, a real SQLite outbox
    final residentClient = SupabaseClient(url, anonKey);
    addTearDown(residentClient.dispose);
    expect(residentClient.auth.currentSession, isNull,
        reason: 'residents need no login');
    final backend = SupabaseHelpBackend(residentClient);
    final phone = HelpRequestProvider(
      store: SqliteHelpOutbox(),
      backend: backend,
    );
    await phone.load();

    // The real server's refusal is final, and is read as such. Nothing is
    // written: the function validates before it counts or stores anything.
    final outside = HelpRequestRecord(
      requestId: newUuid(),
      deviceId: newUuid(),
      tag: HelpTag.other,
      latitude: 14.5995,
      longitude: 120.9842,
      createdAt: DateTime.now(),
    );
    await expectLater(
      backend.submit(outside),
      throwsA(isA<HelpValidationFailure>().having(
          (f) => f.message, 'message', contains('outside the Janiuay area'))),
    );
    // ignore: avoid_print
    print('LIVE validation: the server refuses a position outside Janiuay, '
        'final');

    // An id the server has never seen has no status.
    expect(await backend.status(newUuid()), isNull);

    // ── Submit, as the resident ────────────────────────────────────────────
    final sent = await phone.submit(const HelpDraft(
      tag: HelpTag.other,
      // The Poblacion marker, marked by hand: a manual position.
      location: HelpLocation(
          latitude: 10.9500504, longitude: 122.5028526, manual: true),
      note: 'TEST: SmartEvac automated live test, please ignore',
      contact: 'TEST',
    ));
    final id = sent.requestId;
    // ignore: avoid_print
    print('LIVE submitted: request $id, server status ${sent.serverStatus}');
    expect(sent.rejected, isFalse, reason: sent.lastError ?? '');
    expect(sent.serverStatus, HelpStatus.newRequest);
    expect(sent.receivedAt, isNotNull);
    expect(phone.online, isTrue);
    expect(helpStatusView(sent, callNumber: '0930 920 0205').spoken,
        'Sent, not yet confirmed by MDRRMO. If life-threatening, also call '
        '0930 920 0205');
    expect((await SqliteHelpOutbox().all()).single.serverStatus, 'new',
        reason: 'the outbox keeps the confirmed status');

    // ── The status call ────────────────────────────────────────────────────
    await phone.refreshStatus();
    expect(phone.current!.serverStatus, HelpStatus.newRequest);
    expect(helpStatusView(phone.current!).helpIsComing, isFalse,
        reason: 'nobody at MDRRMO has said anything yet');

    // ── Test Admin acknowledges it ─────────────────────────────────────────
    final adminClient = SupabaseClient(url, anonKey);
    addTearDown(adminClient.dispose);
    final signIn = await adminClient.auth.signInWithPassword(
        email: env['E2E_ADMIN_EMAIL']!, password: env['E2E_ADMIN_PASSWORD']!);
    expect(signIn.user, isNotNull);
    try {
      final rows = await adminClient.rpc<List<dynamic>>(
          'set_help_request_status',
          params: {'p_request_id': id, 'p_status': 'acknowledged'});
      final row = (rows.single as Map).cast<String, dynamic>();
      expect(row['status'], 'acknowledged');
      expect(row['changed'], isTrue);
    } finally {
      await adminClient.auth.signOut();
    }

    // ── The phone shows it ─────────────────────────────────────────────────
    await phone.refreshStatus();
    expect(phone.current!.serverStatus, HelpStatus.acknowledged);
    final view = helpStatusView(phone.current!);
    expect(view.headline, 'Received by MDRRMO');
    expect(view.kind, HelpStatusKind.acknowledged);
    // ignore: avoid_print
    print('LIVE phone now shows: "${view.headline}"');

    // ── The resident cancels ───────────────────────────────────────────────
    final outcome = await phone.cancelActive();
    expect(outcome.kind, HelpCancelKind.cancelled, reason: outcome.message);
    expect(phone.current!.serverStatus, HelpStatus.cancelled);
    expect(phone.hasActive, isFalse);
    final after = await backend.status(id);
    expect(after!.status, 'cancelled', reason: 'the server agrees');
    // ignore: avoid_print
    print('LIVE cancelled: server status ${after.status}');

    // A cancelled request is not polled any more.
    await phone.refreshStatus();
    expect(phone.current!.serverStatus, HelpStatus.cancelled);
    phone.dispose();
  }, timeout: const Timeout(Duration(minutes: 3)));
}
