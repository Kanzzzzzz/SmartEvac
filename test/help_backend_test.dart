import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:evacuation_app/data/help/help_backend.dart';
import 'package:evacuation_app/data/help/help_request.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The real [SupabaseHelpBackend] over the real Supabase client with only the
/// HTTP layer scripted: the exact parameters of the three functions, how the
/// answers are read, and which failures are final.
void main() {
  late List<http.Request> sent;

  SupabaseHelpBackend backendAnswering(
      FutureOr<http.Response> Function(http.Request request) answer) {
    sent = [];
    final client = SupabaseClient(
      'http://localhost:54321',
      'anon-key',
      httpClient: MockClient((request) async {
        sent.add(request);
        final response = await answer(request);
        return http.Response(response.body, response.statusCode,
            headers: response.headers, request: request);
      }),
    );
    addTearDown(client.dispose);
    return SupabaseHelpBackend(client);
  }

  http.Response json_(Object body, [int status = 200]) => http.Response(
      jsonEncode(body), status,
      headers: {'content-type': 'application/json'});

  http.Response raised(String message, {String code = 'P0001'}) => json_(
      {'code': code, 'details': null, 'hint': null, 'message': message}, 400);

  const requestId = '11111111-1111-4111-8111-111111111111';
  const deviceId = '22222222-2222-4222-8222-222222222222';

  final request = HelpRequestRecord(
    requestId: requestId,
    deviceId: deviceId,
    tag: HelpTag.injured,
    note: 'TEST note',
    contact: '0917 000 0000',
    latitude: 10.9501,
    longitude: 122.5029,
    accuracyM: 14.5,
    fixTime: DateTime.utc(2026, 10, 2, 7, 30),
    createdAt: DateTime.utc(2026, 10, 2, 7, 31),
  );

  group('submit_help_request', () {
    test('sends every column the function takes, and reads the answer',
        () async {
      final backend = backendAnswering((_) => json_([
            {
              'request_id': requestId,
              'status': 'new',
              'received_at': '2026-10-02T07:31:05.123+00:00',
              'merged': false,
            }
          ]));
      final result = await backend.submit(request);

      expect(sent.single.url.path, '/rest/v1/rpc/submit_help_request');
      expect(jsonDecode(sent.single.body), {
        'p_request_id': requestId,
        'p_device_id': deviceId,
        'p_latitude': 10.9501,
        'p_longitude': 122.5029,
        'p_tag': 'injured',
        'p_accuracy_m': 14.5,
        'p_fix_time': '2026-10-02T07:30:00.000Z',
        'p_note': 'TEST note',
        'p_contact': '0917 000 0000',
        'p_manual_location': false,
      });
      expect(sent.single.headers['apikey'], 'anon-key',
          reason: 'a resident uses the anon key');
      expect(result.requestId, requestId);
      expect(result.status, 'new');
      expect(result.merged, isFalse);
      expect(result.receivedAt.toUtc(), DateTime.utc(2026, 10, 2, 7, 31, 5, 123));
    });

    test('a manual position goes with no accuracy or fix time', () async {
      final backend = backendAnswering((_) => json_([
            {
              'request_id': requestId,
              'status': 'new',
              'received_at': '2026-10-02T07:31:05+00:00',
              'merged': false,
            }
          ]));
      await backend.submit(request.copyWith(
          manualLocation: true, accuracyM: null, fixTime: null));
      final body = jsonDecode(sent.single.body) as Map<String, dynamic>;
      expect(body['p_manual_location'], isTrue);
      expect(body['p_accuracy_m'], isNull);
      expect(body['p_fix_time'], isNull);
    });

    test('a merge answers with the id of the request that was open', () async {
      const other = '33333333-3333-4333-8333-333333333333';
      final backend = backendAnswering((_) => json_([
            {
              'request_id': other,
              'status': 'acknowledged',
              'received_at': '2026-10-02T07:00:00+00:00',
              'merged': true,
            }
          ]));
      final result = await backend.submit(request);
      expect(result.requestId, other);
      expect(result.merged, isTrue);
      expect(result.status, 'acknowledged');
    });

    test('a validation error from the function is final, with its sentence',
        () async {
      final backend =
          backendAnswering((_) => raised('Location is outside the Janiuay area'));
      await expectLater(
        backend.submit(request),
        throwsA(isA<HelpValidationFailure>().having(
            (f) => f.message, 'message', 'Location is outside the Janiuay area')),
      );
    });

    test('every refusal the function can raise for bad input is final', () {
      for (final message in [
        'request_id and device_id are required',
        'Invalid location: 1, 2',
        'Invalid accuracy: -1',
        'Invalid tag: x',
        'Note must be 280 characters or fewer',
        'Contact must be 30 characters or fewer',
        'request_id belongs to another device',
      ]) {
        expect(classifyHelpError(PostgrestException(message: message, code: 'P0001')),
            isA<HelpValidationFailure>(),
            reason: message);
      }
      expect(
          classifyHelpError(const PostgrestException(
              message: 'check constraint', code: '23514')),
          isA<HelpValidationFailure>());
    });

    test('the rate limit is raised the same way but is not final', () async {
      final backend = backendAnswering((_) => raised(
          'Too many requests from this device. Try again in a few minutes.'));
      await expectLater(
          backend.submit(request), throwsA(isA<HelpTransientFailure>()));
    });

    test('a server error, a missing function and a bad session are not final',
        () async {
      for (final response in [
        json_({'message': 'upstream down'}, 503),
        json_({'code': 'PGRST202', 'message': 'Could not find the function'}, 404),
        json_({'code': 'PGRST301', 'message': 'JWT expired'}, 401),
      ]) {
        final backend = backendAnswering((_) => response);
        await expectLater(
            backend.submit(request), throwsA(isA<HelpTransientFailure>()));
      }
    });

    test('no network is "offline"', () async {
      final backend = backendAnswering(
          (_) => throw const SocketException('Failed host lookup'));
      await expectLater(
          backend.submit(request), throwsA(isA<HelpOfflineFailure>()));
    });

    test('an answer that is not what was expected is a retryable failure',
        () async {
      final backend = backendAnswering((_) => json_(<Object>[]));
      await expectLater(
          backend.submit(request), throwsA(isA<HelpTransientFailure>()));
    });
  });

  group('get_help_request_status', () {
    test('asks by request id and reads the status', () async {
      final backend = backendAnswering((_) => json_([
            {'status': 'responding', 'received_at': '2026-10-02T07:31:05+00:00'}
          ]));
      final result = await backend.status(requestId);
      expect(sent.single.url.path, '/rest/v1/rpc/get_help_request_status');
      expect(jsonDecode(sent.single.body), {'p_request_id': requestId});
      expect(result!.status, 'responding');
    });

    test('an unknown id is null', () async {
      final backend = backendAnswering((_) => json_(<Object>[]));
      expect(await backend.status(requestId), isNull);
    });
  });

  group('cancel_help_request', () {
    test('cancels by request id and reads the answer', () async {
      final backend = backendAnswering((_) => json_([
            {'request_id': requestId, 'status': 'cancelled', 'changed': true}
          ]));
      final result = await backend.cancel(requestId);
      expect(sent.single.url.path, '/rest/v1/rpc/cancel_help_request');
      expect(jsonDecode(sent.single.body), {'p_request_id': requestId});
      expect(result!.status, 'cancelled');
      expect(result.changed, isTrue);
    });

    test('a closed request comes back unchanged; an unknown id is null',
        () async {
      var body = <Object>[
        {'request_id': requestId, 'status': 'resolved', 'changed': false}
      ];
      final backend = backendAnswering((_) => json_(body));
      final closed = await backend.cancel(requestId);
      expect(closed!.changed, isFalse);
      expect(closed.status, 'resolved');

      body = <Object>[];
      expect(await backend.cancel(requestId), isNull);
    });

    test('offline is offline', () async {
      final backend =
          backendAnswering((_) => throw const SocketException('unreachable'));
      await expectLater(
          backend.cancel(requestId), throwsA(isA<HelpOfflineFailure>()));
    });
  });
}
