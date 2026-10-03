import 'package:evacuation_app/config/supabase_config.dart';
import 'package:evacuation_app/data/content/alert_status.dart';
import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/data/models/road_edge.dart';
import 'package:evacuation_app/data/sync/remote_models.dart';
import 'package:evacuation_app/data/sync/sync_remote.dart';
import 'package:evacuation_app/presentation/format.dart';
import 'package:flutter_test/flutter_test.dart';

/// The pure part of sync: turning server rows into the app's own types. No
/// network and no database.
void main() {
  group('center status casing (one place)', () {
    test('the server lower case becomes the app casing', () {
      expect(mapCenterStatus('open'), CenterStatus.open);
      expect(mapCenterStatus('full'), CenterStatus.full);
      expect(mapCenterStatus('closed'), CenterStatus.closed);
    });

    test('anything else is rejected, not guessed at', () {
      expect(() => mapCenterStatus('Open'), throwsFormatException);
      expect(() => mapCenterStatus('maintenance'), throwsFormatException);
    });
  });

  group('RemoteCenter', () {
    Map<String, dynamic> row() => {
          'center_id': 5,
          'center_name': 'Quipot National High School',
          'max_capacity': 100,
          'current_occupancy': 40,
          'current_status': 'full',
          'latitude': 10.95015,
          'longitude': 122.50009,
          'in_scope': true,
          'is_shelter': false,
          'updated_at': null,
          'updated_by': null,
        };

    test('reads every field the app stores, in the app casing', () {
      final c = RemoteCenter.fromRow(row());
      expect(c.serverId, 5);
      expect(c.name, 'Quipot National High School');
      expect(c.maxCapacity, 100);
      expect(c.currentOccupancy, 40);
      expect(c.status, CenterStatus.full);
      expect(c.isShelter, isFalse);
      expect(c.latitude, 10.95015);
    });

    test('a missing or mistyped column fails the row', () {
      expect(() => RemoteCenter.fromRow(row()..remove('is_shelter')),
          throwsFormatException);
      expect(() => RemoteCenter.fromRow(row()..['max_capacity'] = '100'),
          throwsFormatException);
      expect(() => RemoteCenter.fromRow(row()..['current_status'] = null),
          throwsFormatException);
    });
  });

  group('RemoteSegment (road closures)', () {
    Map<String, dynamic> row(String id, {String? name = 'Locsin Street'}) => {
          'segment_id': id,
          'road_name': name,
          'way_id': 'way/1',
          'status': 'blocked',
          'reason': 'Fallen tree',
          'updated_by': null,
          'updated_at': '2026-10-01T10:57:23.378+00:00',
          'expires_at': null,
        };

    test('normalizes with the app\'s own pair key, whichever way round', () {
      const a = '10.9488484_122.5018682';
      const b = '10.9490809_122.5009481';
      final forward = RemoteSegment.fromRow(row('$a|$b'));
      final reversed = RemoteSegment.fromRow(row('$b|$a'));
      expect(forward.pairKey, roadPairKey(a, b));
      expect(reversed.pairKey, forward.pairKey);
      expect(forward.pairKey.split('|'), hasLength(2));
    });

    test('keeps status, reason and time', () {
      final s = RemoteSegment.fromRow(row('x|y'));
      expect(s.status, 'blocked');
      expect(s.reason, 'Fallen tree');
      expect(s.updatedAt, DateTime.utc(2026, 10, 1, 10, 57, 23, 378));
    });

    test('an unnamed road has no name, and a blank reason is none', () {
      final s = RemoteSegment.fromRow(
          row('x|y', name: null)..['reason'] = '   ');
      expect(s.roadName, isNull);
      expect(s.reason, isNull);
    });

    test('a malformed id or unknown status fails the row', () {
      expect(() => RemoteSegment.fromRow(row('only-one-node')),
          throwsFormatException);
      expect(() => RemoteSegment.fromRow(row('a|b|c')), throwsFormatException);
      expect(() => RemoteSegment.fromRow(row('a|')), throwsFormatException);
      expect(() => RemoteSegment.fromRow(row('a|b')..['status'] = 'open'),
          throwsFormatException,
          reason: 'open segments have no row on the server');
    });
  });

  group('LedgerMeta, disaster and incident rows', () {
    test('ledger_meta', () {
      final l = LedgerMeta.fromRow({
        'current_version': 49,
        'graph_version': 'poblacion-v1',
        'last_published_at': null,
      });
      expect(l.currentVersion, 49);
      expect(l.graphVersion, kGraphVersion);
      expect(() => LedgerMeta.fromRow({'current_version': 1}),
          throwsFormatException);
    });

    test('an incident keeps its position, note and time', () {
      final i = RemoteIncident.fromRow({
        'marker_id': 7,
        'hazard_type': 'fire',
        'latitude': 10.949,
        'longitude': 122.502,
        'note': 'Smoke near the market',
        'active': true,
        'created_at': '2026-10-02T07:42:00+00:00',
      });
      expect(i.markerId, 7);
      expect(i.note, 'Smoke near the market');
      expect(i.createdAt, DateTime.utc(2026, 10, 2, 7, 42));
    });
  });

  group('the banner from disaster_state', () {
    AlertStatus alert(String hazard, String level, {String? message}) =>
        alertFromDisaster(hazardType: hazard, level: level, message: message);

    test('none / normal reads "No active alert"', () {
      final a = alert('none', 'normal');
      expect(a.level, AlertLevel.normal);
      expect(a.headline, 'No active alert');
    });

    test('a hazard at normal is also quiet', () {
      expect(alert('typhoon', 'normal').headline, 'No active alert');
    });

    test('hazard and level make the headline; the level maps one to one', () {
      expect(alert('typhoon', 'warning').headline, 'Typhoon warning');
      expect(alert('typhoon', 'warning').level, AlertLevel.warning);
      expect(alert('earthquake', 'advisory').headline, 'Earthquake advisory');
      expect(alert('earthquake', 'advisory').level, AlertLevel.advisory);
      expect(alert('fire', 'evacuate').headline, 'Fire evacuation');
      expect(alert('fire', 'evacuate').level, AlertLevel.evacuate);
    });

    test('the detail is the MDRRMO message, else the level default', () {
      expect(alert('typhoon', 'warning', message: 'Signal No. 2 raised.').detail,
          'Signal No. 2 raised.');
      expect(alert('typhoon', 'warning').detail, AlertLevel.warning.shortAdvice);
      expect(alert('typhoon', 'warning', message: '  ').detail,
          AlertLevel.warning.shortAdvice);
      expect(alert('none', 'normal').detail, AlertLevel.normal.shortAdvice);
    });

    test('an unknown level is rejected rather than shown as something else', () {
      expect(() => alert('typhoon', 'panic'), throwsFormatException);
    });

    test('it carries the time of the last good sync', () {
      final at = DateTime(2026, 10, 2, 8);
      expect(
        alertFromDisaster(
            hazardType: 'none', level: 'normal', syncedAt: at).updatedAt,
        at,
      );
      expect(alertNotYetSynced().updatedAt, isNull);
      expect(alertNotYetSynced().headline, isNot('No active alert'),
          reason: 'before a first sync the phone does not know that all is well');
    });
  });

  group('fetchAllPages (past the 1,000 row limit)', () {
    Future<List<Map<String, dynamic>>> Function(int, int) source(
      int total,
      List<(int, int)> calls,
    ) =>
        (from, to) async {
          calls.add((from, to));
          return [
            for (var i = from; i <= to && i < total; i++) {'n': i},
          ];
        };

    test('reads consecutive ranges until a short page', () async {
      final calls = <(int, int)>[];
      final rows = await fetchAllPages(source(2500, calls));
      expect(rows, hasLength(2500));
      expect([for (final r in rows) r['n']], List.generate(2500, (i) => i));
      expect(calls, [(0, 999), (1000, 1999), (2000, 2999)]);
    });

    test('an exact multiple of the page size needs one empty page', () async {
      final calls = <(int, int)>[];
      final rows = await fetchAllPages(source(2000, calls));
      expect(rows, hasLength(2000));
      expect(calls, hasLength(3));
    });

    test('a small table is one request', () async {
      final calls = <(int, int)>[];
      expect(await fetchAllPages(source(3, calls)), hasLength(3));
      expect(calls, [(0, 999)]);
    });
  });

  group('SupabaseConfig', () {
    // A JWT whose payload is {"role":"service_role"}; header and signature are
    // irrelevant to the check.
    const serviceRole =
        'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.sig';
    const anon = 'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.sig';

    test('accepts a URL with an anon key', () {
      expect(SupabaseConfig.problemWith('https://abc.supabase.co', anon), isNull);
    });

    test('is off, not broken, when nothing is configured', () {
      expect(SupabaseConfig.problemWith('', ''), isNotNull);
    });

    test('refuses a service_role key, however it is written', () {
      expect(SupabaseConfig.problemWith('https://abc.supabase.co', serviceRole),
          contains('service_role'));
      expect(SupabaseConfig.problemWith('https://abc.supabase.co', 'sb_secret_x'),
          contains('service_role'));
    });

    test('rejects a malformed URL', () {
      expect(SupabaseConfig.problemWith('not a url', anon), isNotNull);
    });
  });

  group('formatReportTime', () {
    final now = DateTime(2026, 10, 2, 16, 0);
    test('today is just the clock', () {
      expect(formatReportTime(DateTime(2026, 10, 2, 15, 42), now: now), '3:42 PM');
      expect(formatReportTime(DateTime(2026, 10, 2, 0, 5), now: now), '12:05 AM');
    });

    test('another day says which', () {
      expect(formatReportTime(DateTime(2026, 10, 1, 9, 5), now: now),
          'Yesterday 9:05 AM');
    });
  });
}
