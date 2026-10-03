import '../models/evacuation_center.dart';
import '../models/road_edge.dart';

/// The road graph this build was made for. The server publishes the version of
/// the graph its segment ids refer to (`ledger_meta.graph_version`); when the
/// two differ, segment ids could point at the wrong roads, so a pull does
/// nothing at all.
const String kGraphVersion = 'poblacion-v1';

/// Everything here turns rows from the server (decoded JSON) into the app's own
/// types. It is pure: no network, no database, so it is unit-tested alone. A
/// row that does not look right throws [FormatException], which makes the whole
/// pull fail and leaves the existing local data untouched.

/// `ledger_meta`: the server's change counter and which graph it describes.
class LedgerMeta {
  const LedgerMeta({required this.currentVersion, required this.graphVersion});

  final int currentVersion;
  final String graphVersion;

  factory LedgerMeta.fromRow(Map<String, dynamic> row) => LedgerMeta(
        currentVersion: _int(row, 'current_version'),
        graphVersion: _string(row, 'graph_version'),
      );
}

/// The server writes center statuses in lower case; the app stores and shows
/// them as `Open` / `Full` / `Closed`. This is the only place that knows.
String mapCenterStatus(String serverStatus) => switch (serverStatus) {
      'open' => CenterStatus.open,
      'full' => CenterStatus.full,
      'closed' => CenterStatus.closed,
      _ => throw FormatException('Unknown center status "$serverStatus"'),
    };

/// A row of `map_evacuation_centers`.
class RemoteCenter {
  const RemoteCenter({
    required this.serverId,
    required this.name,
    required this.maxCapacity,
    required this.currentOccupancy,
    required this.status,
    required this.isShelter,
    required this.latitude,
    required this.longitude,
  });

  final int serverId;
  final String name;
  final int maxCapacity;
  final int currentOccupancy;

  /// Already in the app's casing (see [mapCenterStatus]).
  final String status;
  final bool isShelter;
  final double latitude;
  final double longitude;

  factory RemoteCenter.fromRow(Map<String, dynamic> row) => RemoteCenter(
        serverId: _int(row, 'center_id'),
        name: _string(row, 'center_name'),
        maxCapacity: _int(row, 'max_capacity'),
        currentOccupancy: _int(row, 'current_occupancy'),
        status: mapCenterStatus(_string(row, 'current_status')),
        isShelter: _bool(row, 'is_shelter'),
        latitude: _double(row, 'latitude'),
        longitude: _double(row, 'longitude'),
      );
}

/// The only statuses a closure can have (a segment that is open has no row).
const List<String> kClosureStatuses = ['blocked', 'flooded', 'damaged'];

/// A row of `segment_status`: one road segment that is not open.
class RemoteSegment {
  const RemoteSegment({
    required this.pairKey,
    required this.roadName,
    required this.status,
    required this.reason,
    required this.updatedAt,
  });

  /// The segment as [roadPairKey] writes it, however the server ordered its two
  /// node ids.
  final String pairKey;

  /// Null for an unnamed road.
  final String? roadName;
  final String status;
  final String? reason;
  final DateTime updatedAt;

  factory RemoteSegment.fromRow(Map<String, dynamic> row) {
    final id = _string(row, 'segment_id');
    final parts = id.split('|');
    if (parts.length != 2 || parts.any((p) => p.isEmpty)) {
      throw FormatException('Segment id "$id" is not "<node>|<node>"');
    }
    final status = _string(row, 'status');
    if (!kClosureStatuses.contains(status)) {
      throw FormatException('Unknown segment status "$status"');
    }
    return RemoteSegment(
      pairKey: roadPairKey(parts[0], parts[1]),
      roadName: _optionalString(row, 'road_name'),
      status: status,
      reason: _optionalString(row, 'reason'),
      updatedAt: _time(row, 'updated_at'),
    );
  }
}

/// The single row of `disaster_state`.
class RemoteDisaster {
  const RemoteDisaster({
    required this.hazardType,
    required this.level,
    required this.message,
    required this.activatedAt,
  });

  final String hazardType;
  final String level;
  final String? message;
  final DateTime? activatedAt;

  factory RemoteDisaster.fromRow(Map<String, dynamic> row) => RemoteDisaster(
        hazardType: _string(row, 'hazard_type'),
        level: _string(row, 'level'),
        message: _optionalString(row, 'message'),
        activatedAt: row['activated_at'] == null ? null : _time(row, 'activated_at'),
      );
}

/// A row of `incident_markers` (the sync only asks for active ones).
class RemoteIncident {
  const RemoteIncident({
    required this.markerId,
    required this.hazardType,
    required this.latitude,
    required this.longitude,
    required this.note,
    required this.createdAt,
  });

  final int markerId;
  final String hazardType;
  final double latitude;
  final double longitude;
  final String? note;
  final DateTime createdAt;

  factory RemoteIncident.fromRow(Map<String, dynamic> row) => RemoteIncident(
        markerId: _int(row, 'marker_id'),
        hazardType: _string(row, 'hazard_type'),
        latitude: _double(row, 'latitude'),
        longitude: _double(row, 'longitude'),
        note: _optionalString(row, 'note'),
        createdAt: _time(row, 'created_at'),
      );
}

// ---- field readers: a missing or mistyped column is a FormatException ----

int _int(Map<String, dynamic> row, String key) {
  final v = row[key];
  if (v is num && v == v.truncate()) return v.toInt();
  throw FormatException('Column "$key" is not an integer: $v');
}

double _double(Map<String, dynamic> row, String key) {
  final v = row[key];
  if (v is num) return v.toDouble();
  throw FormatException('Column "$key" is not a number: $v');
}

bool _bool(Map<String, dynamic> row, String key) {
  final v = row[key];
  if (v is bool) return v;
  throw FormatException('Column "$key" is not true/false: $v');
}

String _string(Map<String, dynamic> row, String key) {
  final v = row[key];
  if (v is String && v.isNotEmpty) return v;
  throw FormatException('Column "$key" is missing or empty: $v');
}

String? _optionalString(Map<String, dynamic> row, String key) {
  final v = row[key];
  if (v == null) return null;
  if (v is! String) throw FormatException('Column "$key" is not text: $v');
  final trimmed = v.trim();
  return trimmed.isEmpty ? null : trimmed;
}

DateTime _time(Map<String, dynamic> row, String key) {
  final v = row[key];
  final parsed = v is String ? DateTime.tryParse(v) : null;
  if (parsed == null) throw FormatException('Column "$key" is not a timestamp: $v');
  return parsed.toUtc();
}
