import '../../data/admin/admin_backend.dart';

/// What an audit row is about, used to filter the log.
enum AuditCategory { center, road, alarm, other }

/// An audit row in words a person can read.
class AuditEntry {
  const AuditEntry(this.text, this.category);

  final String text;
  final AuditCategory category;
}

/// Turns a `log_entries` row into a sentence. [centerName] looks a center up by
/// its **server** id (the row's `target_id`); when the center is not known the
/// sentence says "a center".
///
/// The server writes a fixed set of action codes (`CENTER_STATUS_CHANGED`,
/// `SEGMENT_STATUS_CHANGED`, ...) with the before and after in `old_value` /
/// `new_value`. A code in the older `UPDATE_STATUS: Full` style is read by the
/// original patterns below. A code neither knows is made readable, with its
/// values, rather than hidden: nothing is ever dropped from the audit trail.
AuditEntry describeLogEntry(
  LogEntry entry, {
  String? Function(int serverCenterId)? centerName,
}) {
  String center() {
    final id = entry.targetType == 'center' ? int.tryParse(entry.targetId) : null;
    return (id == null ? null : centerName?.call(id)) ?? 'a center';
  }

  final from = entry.oldValue;
  final to = entry.newValue;

  switch (entry.action) {
    case 'CENTER_STATUS_CHANGED' when to != null:
      return AuditEntry('Set ${center()} to ${_capitalize(to)}', AuditCategory.center);
    case 'CENTER_AUTO_STATUS' when to != null:
      return AuditEntry(
          '${center()} became ${_capitalize(to)} automatically', AuditCategory.center);
    case 'CENTER_OCCUPANCY_CHANGED':
      final before = int.tryParse(from ?? '');
      final after = int.tryParse(to ?? '');
      if (before != null && after != null) {
        final n = (after - before).abs();
        return AuditEntry(
          after > before
              ? 'Added ${_people(n)} to ${center()} (now $after)'
              : after < before
                  ? 'Removed ${_people(n)} from ${center()} (now $after)'
                  : '${center()} stays at $after',
          AuditCategory.center,
        );
      }
    case 'CENTER_SHELTER_CHANGED' when to == 'shelter' || to == 'not_shelter':
      return AuditEntry(
        to == 'shelter'
            ? '${center()} is now a designated shelter'
            : '${center()} is no longer a designated shelter',
        AuditCategory.center,
      );
    case 'CENTER_SUITABILITY_CHANGED':
      return AuditEntry(
        'Changed which hazards ${center()} serves (retired setting'
        '${_change(from, to)})',
        AuditCategory.center,
      );
    case 'SEGMENT_STATUS_CHANGED' || 'ROAD_STATUS_CHANGED':
      final what = entry.action == 'SEGMENT_STATUS_CHANGED' ? 'a road segment' : 'a road';
      final text = switch (to) {
        'open' => 'Reopened $what',
        'blocked' => 'Blocked $what',
        'flooded' => 'Marked $what as flooded',
        'damaged' => 'Marked $what as damaged',
        _ => null,
      };
      if (text != null) return AuditEntry(text, AuditCategory.road);
    case 'DISASTER_STATE_CHANGED':
      return AuditEntry(
        'Active disaster changed from ${_disaster(from)} to ${_disaster(to)}',
        AuditCategory.alarm,
      );
    case 'DISASTER_MESSAGE_CHANGED':
      return AuditEntry(
          'Changed the alert message for the ${_disaster(to ?? from)} disaster',
          AuditCategory.alarm);
    case 'INCIDENT_MARKER_PLACED':
      final where = to == null ? '' : ' ${to.replaceFirst(RegExp(r'^fire (?=at )'), '')}';
      return AuditEntry('Placed a fire marker$where', AuditCategory.alarm);
    case 'INCIDENT_MARKER_CLEARED':
      return AuditEntry('Cleared a fire marker', AuditCategory.alarm);
  }

  return _describeStoredCode(entry.action, center) ??
      AuditEntry(
        '${_humanize(entry.action)}${_change(from, to, wrap: true)}',
        AuditCategory.other,
      );
}

String _people(int n) => n == 1 ? '1 person' : '$n people';

String _capitalize(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// "SOME_NEW_CODE" -> "Some new code".
String _humanize(String code) => _capitalize(code.replaceAll('_', ' ').toLowerCase());

/// ": old -> new", or "" when the row has neither.
String _change(String? from, String? to, {bool wrap = false}) {
  if (from == null && to == null) return '';
  final text = '${from ?? 'none'} → ${to ?? 'none'}';
  return wrap ? ' ($text)' : ': $text';
}

/// "typhoon/warning" -> "typhoon (warning)"; anything else as it is.
String _disaster(String? value) {
  if (value == null || value.isEmpty) return 'none';
  final m = RegExp(r'^(\w+)/(\w+)$').firstMatch(value);
  return m == null ? value : '${m[1]} (${m[2]})';
}

/// The codes the phone used to write itself (`UPDATE_STATUS: Full`,
/// `ROAD_BLOCKED: Locsin Street [way/123]`, ...), which carry their details in
/// the code string. Null when [action] is none of them.
AuditEntry? _describeStoredCode(String action, String Function() center) {
  if (action.startsWith('UPDATE_STATUS: ')) {
    final status = action.substring('UPDATE_STATUS: '.length);
    return AuditEntry('Set ${center()} to $status', AuditCategory.center);
  }

  final auto = RegExp(r'^AUTO_STATUS: (\w+) \((.*): (\d+)/(\d+)\)$').firstMatch(action);
  if (auto != null) {
    return AuditEntry(
      '${auto[2]} became ${auto[1]} automatically '
      '(${auto[3]} of ${auto[4]} places taken)',
      AuditCategory.center,
    );
  }

  final add = RegExp(r'^ADD_PEOPLE: \+(\d+) \(total: (\d+)\)$').firstMatch(action);
  if (add != null) {
    return AuditEntry(
      'Added ${_people(int.parse(add[1]!))} to ${center()} (now ${add[2]})',
      AuditCategory.center,
    );
  }

  final remove = RegExp(r'^REMOVE_PEOPLE: -(\d+) \(total: (\d+)\)$').firstMatch(action);
  if (remove != null) {
    return AuditEntry(
      'Removed ${_people(int.parse(remove[1]!))} from ${center()} '
      '(now ${remove[2]})',
      AuditCategory.center,
    );
  }

  final road = RegExp(r'^ROAD_(\w+): (.*?)(?: \[[^\]]*\])?$').firstMatch(action);
  if (road != null) {
    final name = road[2]!;
    final text = switch (road[1]) {
      'OPEN' => 'Reopened $name',
      'BLOCKED' => 'Blocked $name',
      'FLOODED' => 'Marked $name as flooded',
      'DAMAGED' => 'Marked $name as damaged',
      final other => '$name: ${other!.toLowerCase()}',
    };
    return AuditEntry(text, AuditCategory.road);
  }

  final alarm = RegExp(r'^ALARM_TRIGGER: (.*) \((\w+)\)$').firstMatch(action);
  if (alarm != null) {
    return AuditEntry(
      'Triggered a ${alarm[2]!.toLowerCase()} ${alarm[1]!.toLowerCase()} alarm',
      AuditCategory.alarm,
    );
  }
  if (action.startsWith('ALARM_CANCEL: ')) {
    final type = action.substring('ALARM_CANCEL: '.length).toLowerCase();
    return AuditEntry('Cleared the $type alarm', AuditCategory.alarm);
  }

  return null;
}
