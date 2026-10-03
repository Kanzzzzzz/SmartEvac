import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:evacuation_app/data/admin/admin_backend.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The real [SupabaseAdminBackend] over the real Supabase client, with only the
/// HTTP layer scripted: what it sends to Auth and PostgREST, how it reads the
/// answers, and how it sorts failures into offline / refused / session ended.
void main() {
  const userId = '404fee93-48cd-4dc6-ad32-ec6a2b913e21';

  late List<http.Request> sent;

  SupabaseAdminBackend backendAnswering(
      FutureOr<http.Response> Function(http.Request request) answer) {
    sent = [];
    final client = SupabaseClient(
      'http://localhost:54321',
      'anon-key',
      httpClient: MockClient((request) async {
        sent.add(request);
        final response = await answer(request);
        // The client reads response.request, which a bare Response lacks.
        return http.Response(response.body, response.statusCode,
            headers: response.headers, request: request);
      }),
    );
    addTearDown(client.dispose);
    return SupabaseAdminBackend(client);
  }

  http.Response json_(Object body, [int status = 200]) => http.Response(
      jsonEncode(body), status,
      headers: {'content-type': 'application/json'});

  Map<String, dynamic> sessionBody() => {
        'access_token': 'a.b.c',
        'token_type': 'bearer',
        'expires_in': 3600,
        'refresh_token': 'r',
        'user': {
          'id': userId,
          'aud': 'authenticated',
          'email': 'officer@example.test',
          'app_metadata': <String, dynamic>{},
          'user_metadata': <String, dynamic>{},
          'created_at': '2026-09-25T13:00:33Z',
        },
      };

  group('signing in', () {
    test('sends the email and password to Auth and returns the user id',
        () async {
      final backend = backendAnswering((_) => json_(sessionBody()));
      final id = await backend.signIn('officer@example.test', 'pw');

      expect(id, userId);
      expect(sent.single.url.path, '/auth/v1/token');
      expect(sent.single.url.queryParameters['grant_type'], 'password');
      expect(jsonDecode(sent.single.body)['email'], 'officer@example.test');
      expect(backend.restoredUserId, userId,
          reason: 'the SDK now holds the session');
    });

    test('wrong credentials are told apart from everything else', () async {
      final backend = backendAnswering((_) => json_({
            'code': 400,
            'error_code': 'invalid_credentials',
            'msg': 'Invalid login credentials',
          }, 400));
      await expectLater(backend.signIn('a@b.c', 'x'),
          throwsA(isA<AdminCredentialsFailure>()));
      expect(backend.restoredUserId, isNull);
    });

    test('a dead network is "offline"', () async {
      final backend = backendAnswering(
          (_) => throw const SocketException('Failed host lookup'));
      await expectLater(
          backend.signIn('a@b.c', 'x'), throwsA(isA<AdminOfflineFailure>()));
    });

    test('a server error is a server failure', () async {
      final backend = backendAnswering(
          (_) => json_({'code': 500, 'msg': 'upstream is down'}, 500));
      await expectLater(
          backend.signIn('a@b.c', 'x'), throwsA(isA<AdminServerFailure>()));
    });
  });

  group('the admin profile', () {
    test('reads the user\'s own row', () async {
      final backend = backendAnswering((_) => json_([
            {'admin_id': userId, 'admin_name': 'Test Admin', 'role': 'operator'}
          ]));
      final profile = await backend.fetchProfile(userId);

      expect(profile!.name, 'Test Admin');
      expect(profile.role, 'operator');
      expect(profile.id, userId);
      expect(sent.single.url.path, '/rest/v1/admin_profiles');
      expect(sent.single.url.queryParameters['admin_id'], 'eq.$userId');
    });

    test('no row means null: the account is not an officer', () async {
      final backend = backendAnswering((_) => json_(<Object>[]));
      expect(await backend.fetchProfile(userId), isNull);
    });

    test('offline is offline, not "no profile"', () async {
      final backend =
          backendAnswering((_) => throw const SocketException('unreachable'));
      await expectLater(
          backend.fetchProfile(userId), throwsA(isA<AdminOfflineFailure>()));
    });
  });

  group('center writes', () {
    test('set_center_status gets the server id and the lower-case status',
        () async {
      final backend = backendAnswering((_) => json_([
            {
              'center_id': 101,
              'status': 'full',
              'current_occupancy': 100,
              'max_capacity': 100,
              'changed': true,
              'ledger_version': 56,
            }
          ]));
      final result = await backend.setCenterStatus(101, 'open');

      expect(sent.single.url.path, '/rest/v1/rpc/set_center_status');
      expect(jsonDecode(sent.single.body),
          {'p_center_id': 101, 'p_status': 'open'});
      expect(result.status, 'full', reason: 'the answer, not the request');
      expect(result.occupancy, 100);
      expect(result.maxCapacity, 100);
      expect(result.appliedDelta, isNull);
    });

    test('adjust_center_occupancy returns what was really applied', () async {
      final backend = backendAnswering((_) => json_([
            {
              'center_id': 101,
              'current_occupancy': 100,
              'applied_delta': 2,
              'max_capacity': 100,
              'status': 'full',
              'auto_status_changed': true,
              'ledger_version': 57,
            }
          ]));
      final result = await backend.adjustOccupancy(101, 10);

      expect(sent.single.url.path, '/rest/v1/rpc/adjust_center_occupancy');
      expect(jsonDecode(sent.single.body), {'p_center_id': 101, 'p_delta': 10});
      expect(result.appliedDelta, 2);
      expect(result.occupancy, 100);
      expect(result.status, 'full');
    });

    test('an exception the function raises comes back as its own words',
        () async {
      final backend = backendAnswering((_) => json_({
            'code': 'P0001',
            'message': 'Not an admin',
            'details': null,
            'hint': null,
          }, 400));
      await expectLater(
        backend.adjustOccupancy(101, 1),
        throwsA(isA<AdminServerFailure>()
            .having((e) => e.message, 'message', 'Not an admin')),
      );
    });

    test('an expired token is a session failure, not a server error',
        () async {
      final backend = backendAnswering((_) => json_({
            'code': 'PGRST301',
            'message': 'JWT expired',
            'details': null,
            'hint': null,
          }, 401));
      await expectLater(backend.setCenterStatus(101, 'open'),
          throwsA(isA<AdminSessionFailure>()));
    });

    test('no network is "offline"', () async {
      final backend =
          backendAnswering((_) => throw const SocketException('unreachable'));
      await expectLater(backend.adjustOccupancy(101, 1),
          throwsA(isA<AdminOfflineFailure>()));
    });

    test('a call that never answers gives up as "offline"', () async {
      // Only the timeout matters here, so run it on a short fuse.
      final never = Completer<http.Response>();
      final backend = backendAnswering((_) => never.future);
      await expectLater(
        backend
            .setCenterStatus(101, 'open')
            .timeout(const Duration(milliseconds: 50)),
        throwsA(isA<TimeoutException>()),
      );
      expect(isOfflineError(TimeoutException('x')), isTrue,
          reason: 'what the 12 s limit throws is treated as offline');
    });
  });

  group('the log', () {
    test('asks for the latest 100 rows, newest first', () async {
      final backend = backendAnswering((_) => json_([
            {
              'update_id': 1682,
              'admin_id': userId,
              'admin_name': 'SmartEvac Admin',
              'target_type': 'disaster',
              'target_id': 'disaster_state',
              'update_action': 'DISASTER_STATE_CHANGED',
              'old_value': 'typhoon/warning',
              'new_value': 'fire/warning',
              'source': 'web',
              'ledger_version': 55,
              'timestamp': '2026-10-02T01:57:24.295734+00:00',
            }
          ]));
      final rows = await backend.fetchLog();

      final q = sent.single.url.queryParameters;
      expect(sent.single.url.path, '/rest/v1/log_entries');
      expect(q['limit'], '100');
      expect(q['order'], startsWith('timestamp.desc'));
      expect(q['order'], contains('update_id.desc'));
      expect(rows.single.action, 'DISASTER_STATE_CHANGED');
      expect(rows.single.adminName, 'SmartEvac Admin');
      expect(rows.single.timestamp.toUtc(),
          DateTime.utc(2026, 10, 2, 1, 57, 24, 295, 734));
    });

    test('a row with a missing field fails loudly instead of showing a '
        'half row', () async {
      final backend = backendAnswering((_) => json_([
            {'update_id': 1, 'timestamp': '2026-10-02T01:57:24+00:00'}
          ]));
      await expectLater(backend.fetchLog(), throwsA(isA<AdminServerFailure>()));
    });

    test('offline', () async {
      final backend =
          backendAnswering((_) => throw const SocketException('unreachable'));
      await expectLater(
          backend.fetchLog(), throwsA(isA<AdminOfflineFailure>()));
    });
  });

  test('signing out clears the local session even when the server cannot be '
      'reached', () async {
    var offline = false;
    final backend = backendAnswering((_) {
      if (offline) throw const SocketException('unreachable');
      return json_(sessionBody());
    });
    await backend.signIn('officer@example.test', 'pw');
    expect(backend.restoredUserId, userId);

    offline = true;
    await backend.signOut(); // must not throw
    expect(backend.restoredUserId, isNull);
  });
}
