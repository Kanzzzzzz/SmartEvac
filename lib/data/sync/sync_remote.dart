import 'package:supabase_flutter/supabase_flutter.dart';

import 'remote_models.dart';

/// Reads from the server. Everything is read-only and works with the anon key;
/// nothing here writes. An interface so [SyncService] can be tested without a
/// network.
abstract class SyncRemote {
  Future<LedgerMeta> readLedger();
  Future<List<Map<String, dynamic>>> fetchSegmentStatus();
  Future<List<Map<String, dynamic>>> fetchCenters();

  /// The single `disaster_state` row, or null when the table is empty.
  Future<Map<String, dynamic>?> fetchDisasterState();
  Future<List<Map<String, dynamic>>> fetchActiveIncidents();
}

/// Rows per request. Supabase returns at most 1,000 rows per request by
/// default, so anything longer than this has to be read in pages.
const int kPageSize = 1000;

/// Reads every row by asking for consecutive ranges until a short page comes
/// back. [page] gets inclusive `from`/`to` row positions and must return its
/// rows in a stable order.
Future<List<Map<String, dynamic>>> fetchAllPages(
  Future<List<Map<String, dynamic>>> Function(int from, int to) page, {
  int pageSize = kPageSize,
}) async {
  final all = <Map<String, dynamic>>[];
  for (var from = 0;; from += pageSize) {
    final rows = await page(from, from + pageSize - 1);
    all.addAll(rows);
    if (rows.length < pageSize) return all;
  }
}

/// [SyncRemote] over a Supabase client created with the anon key.
class SupabaseSyncRemote implements SyncRemote {
  SupabaseSyncRemote(this._client);

  final SupabaseClient _client;

  @override
  Future<LedgerMeta> readLedger() async {
    final rows = await _client
        .from('ledger_meta')
        .select('current_version, graph_version')
        .limit(1);
    if (rows.isEmpty) throw StateError('ledger_meta has no row');
    return LedgerMeta.fromRow(rows.first);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchSegmentStatus() =>
      fetchAllPages((from, to) =>
          _client.from('segment_status').select().order('segment_id').range(from, to));

  @override
  Future<List<Map<String, dynamic>>> fetchCenters() =>
      fetchAllPages((from, to) => _client
          .from('map_evacuation_centers')
          .select()
          .order('center_id')
          .range(from, to));

  @override
  Future<Map<String, dynamic>?> fetchDisasterState() async {
    final rows = await _client.from('disaster_state').select().limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchActiveIncidents() =>
      fetchAllPages((from, to) => _client
          .from('incident_markers')
          .select()
          .eq('active', true)
          .order('marker_id')
          .range(from, to));
}
