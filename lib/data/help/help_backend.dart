import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../admin/admin_backend.dart' show isOfflineError;
import 'help_request.dart';

/// What `submit_help_request` answered.
class HelpSubmitResult {
  const HelpSubmitResult({
    required this.requestId,
    required this.status,
    required this.receivedAt,
    required this.merged,
  });

  /// The id the server holds the request under. It differs from the id the
  /// phone sent when the server merged the submission into a request the
  /// device already had open: the phone adopts this one.
  final String requestId;
  final String status;
  final DateTime receivedAt;
  final bool merged;
}

/// What `get_help_request_status` answered.
class HelpStatusResult {
  const HelpStatusResult({required this.status, required this.receivedAt});

  final String status;
  final DateTime receivedAt;
}

/// What `cancel_help_request` answered.
class HelpCancelResult {
  const HelpCancelResult({
    required this.requestId,
    required this.status,
    required this.changed,
  });

  final String requestId;
  final String status;

  /// False when the request was already closed and came back unchanged.
  final bool changed;
}

/// Why a call failed. The retry loop depends on the split: only a
/// [HelpValidationFailure] is final.
sealed class HelpFailure implements Exception {
  const HelpFailure(this.message);
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// No network, or none that answered in time.
class HelpOfflineFailure extends HelpFailure {
  const HelpOfflineFailure() : super('offline');
}

/// The server could not take it right now (an error, a rate limit, a missing
/// session). Trying again later can work.
class HelpTransientFailure extends HelpFailure {
  const HelpTransientFailure(super.message);
}

/// The server looked at the request and refused it. Sending it again cannot
/// help: the resident has to change it. [message] is the server's reason.
class HelpValidationFailure extends HelpFailure {
  const HelpValidationFailure(super.message);
}

/// How long one call may take before it counts as being offline.
const Duration kHelpCallTimeout = Duration(seconds: 12);

/// The three calls a resident's phone makes about a help request, all with the
/// anon key. An interface so the provider can be tested without a network.
/// Every method throws a [HelpFailure] and nothing else.
abstract class HelpBackend {
  Future<HelpSubmitResult> submit(HelpRequestRecord request);

  /// The server's status, or null when it has no request with this id.
  Future<HelpStatusResult?> status(String requestId);

  /// Withdraws an open request. Null when the server has no request with this
  /// id; a closed one comes back unchanged.
  Future<HelpCancelResult?> cancel(String requestId);
}

/// [HelpBackend] over a [SupabaseClient].
class SupabaseHelpBackend implements HelpBackend {
  SupabaseHelpBackend(this._client);

  final SupabaseClient _client;

  @override
  Future<HelpSubmitResult> submit(HelpRequestRecord request) async {
    final rows = await _rpc('submit_help_request', {
      'p_request_id': request.requestId,
      'p_device_id': request.deviceId,
      'p_latitude': request.latitude,
      'p_longitude': request.longitude,
      'p_tag': request.tag.wire,
      'p_accuracy_m': request.accuracyM,
      'p_fix_time': request.fixTime?.toUtc().toIso8601String(),
      'p_note': request.note,
      'p_contact': request.contact,
      'p_manual_location': request.manualLocation,
    });
    final row = _firstRow(rows, 'submit_help_request');
    try {
      return HelpSubmitResult(
        requestId: row['request_id'] as String,
        status: row['status'] as String,
        receivedAt: DateTime.parse(row['received_at'] as String).toLocal(),
        merged: row['merged'] as bool? ?? false,
      );
    } on Object catch (e) {
      throw HelpTransientFailure('Unexpected answer from the server: $e');
    }
  }

  @override
  Future<HelpStatusResult?> status(String requestId) async {
    final rows = await _rpc('get_help_request_status', {'p_request_id': requestId});
    if (rows.isEmpty) return null;
    final row = _firstRow(rows, 'get_help_request_status');
    try {
      return HelpStatusResult(
        status: row['status'] as String,
        receivedAt: DateTime.parse(row['received_at'] as String).toLocal(),
      );
    } on Object catch (e) {
      throw HelpTransientFailure('Unexpected answer from the server: $e');
    }
  }

  @override
  Future<HelpCancelResult?> cancel(String requestId) async {
    final rows = await _rpc('cancel_help_request', {'p_request_id': requestId});
    if (rows.isEmpty) return null;
    final row = _firstRow(rows, 'cancel_help_request');
    try {
      return HelpCancelResult(
        requestId: row['request_id'] as String,
        status: row['status'] as String,
        changed: row['changed'] as bool? ?? false,
      );
    } on Object catch (e) {
      throw HelpTransientFailure('Unexpected answer from the server: $e');
    }
  }

  Future<List<dynamic>> _rpc(String function, Map<String, dynamic> params) async {
    try {
      return await _client
          .rpc<List<dynamic>>(function, params: params)
          .timeout(kHelpCallTimeout);
    } on Object catch (e) {
      throw classifyHelpError(e);
    }
  }

  Map<String, dynamic> _firstRow(List<dynamic> rows, String function) {
    if (rows.isEmpty || rows.first is! Map) {
      throw HelpTransientFailure('$function returned no row');
    }
    return (rows.first as Map).cast<String, dynamic>();
  }
}

/// The server's own rate-limit sentence (`submit_help_request`). It is raised
/// like a validation error but clears by itself, so it is retried.
const String _rateLimitMarker = 'Too many requests';

/// Sorts an error from a call into the three kinds [HelpBackend] throws.
///
/// The functions `raise exception` for bad input, which PostgREST answers with
/// SQLSTATE `P0001` and the sentence as the message; a check constraint is
/// `23514`. Those are final. Everything else (no network, a 5xx, an expired
/// session, a function the server does not have yet) is worth retrying.
HelpFailure classifyHelpError(Object error) {
  if (error is HelpFailure) return error;
  if (isOfflineError(error)) return const HelpOfflineFailure();
  if (error is PostgrestException) {
    final code = error.code ?? '';
    final message = error.message;
    final validation = code == 'P0001' || code.startsWith('22') || code == '23514';
    if (validation && !message.contains(_rateLimitMarker)) {
      return HelpValidationFailure(message);
    }
    return HelpTransientFailure(message);
  }
  return HelpTransientFailure(error.toString());
}
