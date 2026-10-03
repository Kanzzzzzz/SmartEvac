import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:evacuation_app/config/supabase_config.dart';
import 'package:evacuation_app/data/admin/admin_backend.dart';
import 'package:evacuation_app/data/sync/live_sync.dart';
import 'package:evacuation_app/data/sync/sync_remote.dart';
import 'package:evacuation_app/data/sync/sync_service.dart';
import 'package:evacuation_app/presentation/state/database_provider.dart';
import 'package:evacuation_app/presentation/state/geojson_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/sync_fakes.dart';

/// Live updates against the production Supabase project: a phone that only
/// listens (anon key, real Realtime channel, real pull into SQLite) sees a
/// change made by an officer without any refresh. The officer's write is the
/// same RPC the web dashboard calls. Off by default, because it needs the
/// network and WRITES to production (one center's occupancy +1, then -1):
///
///     SMARTEVAC_LIVE=1 flutter test test/live_ledger_test.dart
///
/// Needs `config/supabase.json` and `../smartevac-web/.env.test.local`
/// (`E2E_ADMIN_EMAIL` / `E2E_ADMIN_PASSWORD`); the credentials are read when
/// the test runs and never copied anywhere.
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

  test('a change made by an officer reaches a listening phone by itself',
      skip: skip, () async {
    final values = json.decode(config.readAsStringSync()) as Map<String, dynamic>;
    final url = values['SUPABASE_URL'] as String;
    final anonKey = values['SUPABASE_ANON_KEY'] as String;
    expect(SupabaseConfig.jwtRole(anonKey), 'anon');
    final env = readEnv(accounts);

    HttpOverrides.global = null; // flutter_test blocks real HTTP by default
    SharedPreferences.setMockInitialValues({});

    final geo = GeoJsonProvider();
    while (geo.isLoading) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    // ── The phone: anon client, real channel, real pulls; nothing else ─────
    final phone = SupabaseClient(url, anonKey);
    addTearDown(phone.dispose);
    final service = SyncService(remote: SupabaseSyncRemote(phone));
    final localDb = DatabaseProvider();
    await localDb.syncEvacuationCentersFromLandmarks();

    final pulls = <({DateTime at, SyncOutcome outcome})>[];
    Future<void> pull() async {
      final result =
          await service.pull(hasSegment: geo.geoService.edgeIndex.containsKey);
      await localDb.loadEvacuationCenters();
      pulls.add((at: DateTime.now(), outcome: result.outcome));
    }

    await pull(); // the launch pull
    expect(pulls.single.outcome, SyncOutcome.updated);
    pulls.clear();

    const name = 'West Visayas State University - Janiuay Campus';
    int occupancyOnPhone() => localDb.allCenters
        .firstWhere((c) => c.centerName == name)
        .currentOccupancy;
    final start = occupancyOnPhone();
    expect(start, 0);

    final changes = <DateTime>[];
    final joined = Completer<void>();
    final feed = _Tapped(SupabaseLedgerFeed(phone),
        onChange: () => changes.add(DateTime.now()),
        onJoined: () {
          if (!joined.isCompleted) joined.complete();
        });
    final live = LiveSync(feed: feed, pull: pull)..start();
    addTearDown(live.stop);
    await joined.future.timeout(const Duration(seconds: 20),
        onTimeout: () => fail('the Realtime channel never joined '
            '(is ledger_meta in the supabase_realtime publication?)'));
    // ignore: avoid_print
    print('LIVE channel joined');

    // ── The officer: a separate client, as the web dashboard would be. The ──
    // write goes straight to the server and never touches the phone's SQLite,
    // so the phone can only learn of it through the channel.
    final officerClient = SupabaseClient(url, anonKey);
    addTearDown(officerClient.dispose);
    final officer = SupabaseAdminBackend(officerClient);
    await officer.signIn(env['E2E_ADMIN_EMAIL']!, env['E2E_ADMIN_PASSWORD']!);
    final serverId = localDb.allCenters
        .firstWhere((c) => c.centerName == name && c.isShelter)
        .serverId!;

    Future<void> expectPhoneFollows(int delta) async {
      final expected = occupancyOnPhone() + delta;
      final wroteAt = DateTime.now();
      final before = pulls.length;
      final written = await officer.adjustOccupancy(serverId, delta);
      expect(written.occupancy, expected);
      expect(occupancyOnPhone(), isNot(expected),
          reason: 'nothing has told the phone yet');

      // No refresh, no resume: just wait for the phone.
      for (var i = 0; i < 200 && occupancyOnPhone() != expected; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(occupancyOnPhone(), expected,
          reason: 'the phone updated without a refresh');
      final heard = changes.where((t) => !t.isBefore(wroteAt)).first;
      final pulled = pulls.skip(before).firstWhere((p) => p.at.isAfter(heard));
      final waited = pulled.at.difference(heard);
      // ignore: avoid_print
      print('LIVE ${delta > 0 ? '+1' : '-1'}: change heard '
          '${heard.difference(wroteAt).inMilliseconds} ms after the write; '
          'pulled ${waited.inMilliseconds} ms after hearing it '
          '(${pulled.outcome.name}); phone shows $expected');
      expect(waited, greaterThanOrEqualTo(LiveSync.minPullDelay));
      expect(waited, lessThan(LiveSync.maxPullDelay + const Duration(seconds: 3)));
    }

    await expectPhoneFollows(1);
    await expectPhoneFollows(-1); // and back: leaves the data as found

    await officer.signOut();
  }, timeout: const Timeout(Duration(minutes: 3)));
}

/// A [LedgerFeed] that also reports what it hears, for the test's own eyes.
class _Tapped implements LedgerFeed {
  _Tapped(this._inner, {required this.onChange, required this.onJoined});

  final LedgerFeed _inner;
  final void Function() onChange;
  final void Function() onJoined;

  @override
  LedgerSubscription listen({
    required void Function() onChange,
    required void Function(bool joined) onStatus,
  }) =>
      _inner.listen(
        onChange: () {
          this.onChange();
          onChange();
        },
        onStatus: (joined) {
          if (joined) onJoined();
          onStatus(joined);
        },
      );
}
