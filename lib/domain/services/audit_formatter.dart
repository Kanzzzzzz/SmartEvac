import '../../data/models/admin_update.dart';

/// What an audit row is about, used to filter the log.
enum AuditCategory { center, road, alarm, other }

/// An audit row in words a person can read.
class AuditEntry {
  const AuditEntry(this.text, this.category);

  final String text;
  final AuditCategory category;
}

/// Turns the codes stored in the audit trail (for example
/// `UPDATE_STATUS: Full` or `ROAD_BLOCKED: Locsin Street [way/123]`) into
/// sentences. [centerName] looks up a center by its id; when the center no
/// longer exists the sentence says "a center".
///
/// An action this function does not know is shown as stored, so nothing is ever
/// hidden from the audit trail.
AuditEntry describeAudit(
  AdminUpdate update, {
  String? Function(int centerId)? centerName,
}) {
  final action = update.updateAction;
  String center() => centerName?.call(update.targetId) ?? 'a center';
  String people(int n) => n == 1 ? '1 person' : '$n people';

  if (action.startsWith('UPDATE_STATUS: ')) {
    final status = action.substring('UPDATE_STATUS: '.length);
    return AuditEntry('Set ${center()} to $status', AuditCategory.center);
  }

  final auto = RegExp(r'^AUTO_STATUS: (\w+) \((.*): (\d+)/(\d+)\)$')
      .firstMatch(action);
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
      'Added ${people(int.parse(add[1]!))} to ${center()} (now ${add[2]})',
      AuditCategory.center,
    );
  }

  final remove =
      RegExp(r'^REMOVE_PEOPLE: -(\d+) \(total: (\d+)\)$').firstMatch(action);
  if (remove != null) {
    return AuditEntry(
      'Removed ${people(int.parse(remove[1]!))} from ${center()} '
      '(now ${remove[2]})',
      AuditCategory.center,
    );
  }

  if (action.startsWith('CREATE_EVACUATION_CENTER: ')) {
    final name = action.substring('CREATE_EVACUATION_CENTER: '.length);
    return AuditEntry('Added the center $name', AuditCategory.center);
  }
  if (action == 'DELETE_EVACUATION_CENTER') {
    return AuditEntry('Deleted ${center()}', AuditCategory.center);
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

  return AuditEntry(action, AuditCategory.other);
}
