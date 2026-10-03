import 'dart:convert';
import 'dart:io';

import 'package:evacuation_app/config/supabase_config.dart';
import 'package:evacuation_app/data/database/database_helper.dart';
import 'package:evacuation_app/data/sync/sync_remote.dart';
import 'package:evacuation_app/data/sync/sync_service.dart';
import 'package:evacuation_app/presentation/state/database_provider.dart';
import 'package:evacuation_app/presentation/state/geojson_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/sync_fakes.dart';

/// One real pull from the production Supabase project with the anon key, into
/// a throwaway SQLite database. Off by default, because it needs the network:
///
///     SMARTEVAC_LIVE=1 flutter test test/live_sync_test.dart
///
/// It reads `config/supabase.json` (the same gitignored file the app is run
/// with). Nothing is written to the server.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempDatabase();

  final config = File('config/supabase.json');
  final enabled = Platform.environment['SMARTEVAC_LIVE'] == '1' && config.existsSync();
  final skip = enabled
      ? false
      : 'set SMARTEVAC_LIVE=1 and provide config/supabase.json to run';

  test('a real pull from production', skip: skip, () async {
    final values = json.decode(config.readAsStringSync()) as Map<String, dynamic>;
    final url = values['SUPABASE_URL'] as String;
    final anonKey = values['SUPABASE_ANON_KEY'] as String;
    expect(SupabaseConfig.problemWith(url, anonKey), isNull,
        reason: 'the key in use must be the anon key');
    expect(SupabaseConfig.jwtRole(anonKey), 'anon');

    // flutter_test blocks real HTTP by default.
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});

    // What the app has before its first sync: a new install's 14 seeded centers
    // and the real road graph.
    final geo = GeoJsonProvider();
    while (geo.isLoading) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final db = DatabaseProvider();
    await db.syncEvacuationCentersFromLandmarks();
    expect(db.allCenters, hasLength(14));

    final client = SupabaseClient(url, anonKey);
    addTearDown(client.dispose);
    final service = SyncService(remote: SupabaseSyncRemote(client));
    final index = geo.geoService.edgeIndex;

    final result = await service.pull(hasSegment: index.containsKey);
    // ignore: avoid_print
    print('LIVE pull: ${result.outcome.name}, version ${result.version}, '
        'unmatched segments ${result.unmatchedSegments}, error ${result.error}');
    expect(result.error, isNull);
    expect(result.outcome, SyncOutcome.updated);
    expect(result.unmatchedSegments, 0);

    // The version stored is the one the server reports, read independently of
    // the Supabase client.
    final http = HttpClient();
    final request = await http.getUrl(Uri.parse(
        '$url/rest/v1/ledger_meta?select=current_version,graph_version'))
      ..headers.set('apikey', anonKey)
      ..headers.set('Authorization', 'Bearer $anonKey');
    final body = await (await request.close()).transform(utf8.decoder).join();
    http.close();
    final ledger = (json.decode(body) as List).single as Map<String, dynamic>;
    final database = await DatabaseHelper().database;
    final state = (await database.query(DatabaseHelper.tableSyncState)).single;
    expect(state['last_synced_version'], ledger['current_version']);
    expect(state['last_synced_at'], isNotNull);

    // Every seeded center was matched to its server row (by name), none added.
    await db.loadEvacuationCenters();
    expect(db.allCenters, hasLength(14));
    expect(db.allCenters.where((c) => c.isShelter).length, 11);
    final rows = await database.query(DatabaseHelper.tableEvacuationCenters);
    expect(rows.every((r) => r['server_id'] != null), isTrue);
    expect(
      {for (final c in db.allCenters.where((c) => !c.isShelter)) c.centerName},
      {'Saint Julian Academy', 'Janiuay Plaza', 'Janiuay Pilot Elementary School'},
    );
    // The app's casing, from the server's lower case.
    expect(db.allCenters.every((c) => const {'Open', 'Full', 'Closed'}.contains(c.currentStatus)),
        isTrue);

    // The cache the banner reads.
    final disaster = (await database.query(DatabaseHelper.tableDisasterState)).single;
    // ignore: avoid_print
    print('LIVE disaster_state: ${disaster['hazard_type']}/${disaster['level']}; '
        'closures: ${(await database.query(DatabaseHelper.tableRoadStatus)).length}; '
        'fires: ${(await database.query(DatabaseHelper.tableIncidentMarkers)).length}');

    // A second pull has nothing new to fetch.
    final again = await service.pull(hasSegment: index.containsKey);
    expect(again.outcome, SyncOutcome.upToDate);
  }, timeout: const Timeout(Duration(seconds: 60)));
}
