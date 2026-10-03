/// What the resident says is wrong. [wire] is the server's value
/// (`help_requests.tag`).
enum HelpTag {
  trapped('Trapped'),
  injured('Injured'),
  stranded('Stranded'),
  other('Other');

  const HelpTag(this.label);

  final String label;

  String get wire => name;

  static HelpTag? fromWire(String? value) {
    for (final t in values) {
      if (t.name == value) return t;
    }
    return null;
  }
}

/// The server's `help_requests.status` values.
abstract final class HelpStatus {
  static const String newRequest = 'new';
  static const String acknowledged = 'acknowledged';
  static const String responding = 'responding';
  static const String resolved = 'resolved';
  static const String cancelled = 'cancelled';

  static const List<String> all = [
    newRequest,
    acknowledged,
    responding,
    resolved,
    cancelled,
  ];

  /// Still being worked: the server's own definition of "open".
  static bool isOpen(String status) =>
      status == newRequest || status == acknowledged || status == responding;
}

/// The longest note and contact the server accepts.
const int kHelpNoteMax = 280;
const int kHelpContactMax = 30;

/// The extent the server accepts positions in (`help_requests_extent_check`).
/// A position outside it is a bad fix, not a request the service can answer.
abstract final class HelpExtent {
  static const double minLat = 10.906;
  static const double maxLat = 11.101;
  static const double minLng = 122.358;
  static const double maxLng = 122.578;

  static bool contains(double lat, double lng) =>
      lat >= minLat && lat <= maxLat && lng >= minLng && lng <= maxLng;
}

/// Where the resident is, and how the phone knows.
class HelpLocation {
  const HelpLocation({
    required this.latitude,
    required this.longitude,
    this.accuracyM,
    this.fixTime,
    this.manual = false,
  });

  final double latitude;
  final double longitude;

  /// GPS accuracy radius in meters. Null for a position picked on the map.
  final double? accuracyM;

  /// When the phone took the fix. Null for a position picked on the map.
  final DateTime? fixTime;

  /// True when the resident marked the spot on the map (there was no GPS fix).
  final bool manual;
}

/// What the resident fills in. The location is real or manual, never invented.
class HelpDraft {
  const HelpDraft({
    required this.tag,
    required this.location,
    this.note,
    this.contact,
  });

  final HelpTag tag;
  final HelpLocation location;
  final String? note;
  final String? contact;
}

const Object _keep = Object();

/// One request in the outbox (`Help_Outbox`). It is written to SQLite before
/// anything is sent, so it survives a restart, and it stays there after it is
/// sent so the status screen can show it.
class HelpRequestRecord {
  const HelpRequestRecord({
    required this.requestId,
    required this.deviceId,
    required this.tag,
    required this.latitude,
    required this.longitude,
    required this.createdAt,
    this.note,
    this.contact,
    this.accuracyM,
    this.fixTime,
    this.manualLocation = false,
    this.serverStatus,
    this.receivedAt,
    this.checkedAt,
    this.attempts = 0,
    this.lastError,
    this.rejected = false,
    this.cancelRequested = false,
  });

  /// Generated on the phone, so a retry cannot create a second request. It is
  /// replaced by the server's id when the server merges this into a request
  /// the device already has open.
  final String requestId;
  final String deviceId;
  final HelpTag tag;
  final String? note;
  final String? contact;
  final double latitude;
  final double longitude;
  final double? accuracyM;
  final DateTime? fixTime;
  final bool manualLocation;
  final DateTime createdAt;

  /// The server's status, as the server last said it. Null until the server
  /// has confirmed the request: that is what "still on the phone" means.
  final String? serverStatus;

  /// When the server received it (its clock).
  final DateTime? receivedAt;

  /// When the phone last heard the status from the server.
  final DateTime? checkedAt;

  /// How many times a send was started. A send that was started may have
  /// reached the server even if the answer never came back.
  final int attempts;

  /// Why the last send failed, or the server's reason for refusing it.
  final String? lastError;

  /// The server refused it for good (a validation error). Never retried.
  final bool rejected;

  /// The resident said "I'm okay now" while the phone could not be sure the
  /// server had no copy: the next contact cancels it instead of sending it.
  final bool cancelRequested;

  /// The server has confirmed this request.
  bool get isOnServer => serverStatus != null;

  /// Waiting to be sent: the retry loop works on these.
  bool get isPending => !isOnServer && !rejected;

  /// The server says it is finished (resolved or cancelled).
  bool get isClosed {
    final s = serverStatus;
    return s != null && !HelpStatus.isOpen(s);
  }

  /// Not over: still on the phone, or open on the server.
  bool get isActive => !rejected && !isClosed;

  HelpRequestRecord copyWith({
    String? requestId,
    HelpTag? tag,
    Object? note = _keep,
    Object? contact = _keep,
    double? latitude,
    double? longitude,
    Object? accuracyM = _keep,
    Object? fixTime = _keep,
    bool? manualLocation,
    Object? serverStatus = _keep,
    Object? receivedAt = _keep,
    Object? checkedAt = _keep,
    int? attempts,
    Object? lastError = _keep,
    bool? rejected,
    bool? cancelRequested,
  }) =>
      HelpRequestRecord(
        requestId: requestId ?? this.requestId,
        deviceId: deviceId,
        tag: tag ?? this.tag,
        note: identical(note, _keep) ? this.note : note as String?,
        contact: identical(contact, _keep) ? this.contact : contact as String?,
        latitude: latitude ?? this.latitude,
        longitude: longitude ?? this.longitude,
        accuracyM:
            identical(accuracyM, _keep) ? this.accuracyM : accuracyM as double?,
        fixTime:
            identical(fixTime, _keep) ? this.fixTime : fixTime as DateTime?,
        manualLocation: manualLocation ?? this.manualLocation,
        createdAt: createdAt,
        serverStatus: identical(serverStatus, _keep)
            ? this.serverStatus
            : serverStatus as String?,
        receivedAt: identical(receivedAt, _keep)
            ? this.receivedAt
            : receivedAt as DateTime?,
        checkedAt: identical(checkedAt, _keep)
            ? this.checkedAt
            : checkedAt as DateTime?,
        attempts: attempts ?? this.attempts,
        lastError:
            identical(lastError, _keep) ? this.lastError : lastError as String?,
        rejected: rejected ?? this.rejected,
        cancelRequested: cancelRequested ?? this.cancelRequested,
      );

  Map<String, Object?> toMap() => {
        'request_id': requestId,
        'device_id': deviceId,
        'tag': tag.wire,
        'note': note,
        'contact': contact,
        'latitude': latitude,
        'longitude': longitude,
        'accuracy_m': accuracyM,
        'fix_time': fixTime?.toUtc().toIso8601String(),
        'manual_location': manualLocation ? 1 : 0,
        'created_at': createdAt.toUtc().toIso8601String(),
        'server_status': serverStatus,
        'received_at': receivedAt?.toUtc().toIso8601String(),
        'checked_at': checkedAt?.toUtc().toIso8601String(),
        'attempts': attempts,
        'last_error': lastError,
        'rejected': rejected ? 1 : 0,
        'cancel_requested': cancelRequested ? 1 : 0,
      };

  factory HelpRequestRecord.fromMap(Map<String, Object?> map) {
    DateTime? time(Object? v) =>
        v == null ? null : DateTime.parse(v as String).toLocal();
    return HelpRequestRecord(
      requestId: map['request_id'] as String,
      deviceId: map['device_id'] as String,
      tag: HelpTag.fromWire(map['tag'] as String?) ?? HelpTag.other,
      note: map['note'] as String?,
      contact: map['contact'] as String?,
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      accuracyM: (map['accuracy_m'] as num?)?.toDouble(),
      fixTime: time(map['fix_time']),
      manualLocation: (map['manual_location'] as int? ?? 0) != 0,
      createdAt: time(map['created_at'])!,
      serverStatus: map['server_status'] as String?,
      receivedAt: time(map['received_at']),
      checkedAt: time(map['checked_at']),
      attempts: map['attempts'] as int? ?? 0,
      lastError: map['last_error'] as String?,
      rejected: (map['rejected'] as int? ?? 0) != 0,
      cancelRequested: (map['cancel_requested'] as int? ?? 0) != 0,
    );
  }
}
