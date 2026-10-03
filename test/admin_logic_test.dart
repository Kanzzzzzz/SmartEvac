import 'package:evacuation_app/data/admin/admin_backend.dart';
import 'package:evacuation_app/domain/services/audit_formatter.dart';
import 'package:evacuation_app/presentation/format.dart';
import 'package:flutter_test/flutter_test.dart';

LogEntry entry(
  String action, {
  String? from,
  String? to,
  String type = 'center',
  String target = '0',
}) =>
    LogEntry(
      updateId: 1,
      timestamp: DateTime(2026, 9, 20, 15, 42),
      adminName: 'Test Officer',
      targetType: type,
      targetId: target,
      action: action,
      oldValue: from,
      newValue: to,
    );

/// Server center ids, not local ones.
String? names(int serverId) =>
    {101: 'Janiuay Plaza Dome', 102: 'Madong Covered Gym'}[serverId];

void main() {
  group('describeLogEntry: the codes the server writes', () {
    AuditEntry d(String action,
            {String? from, String? to, String type = 'center', String target = '0'}) =>
        describeLogEntry(entry(action, from: from, to: to, type: type, target: target),
            centerName: names);

    test('a status change names the center and the new status', () {
      final e = d('CENTER_STATUS_CHANGED', from: 'open', to: 'full', target: '101');
      expect(e.text, 'Set Janiuay Plaza Dome to Full');
      expect(e.category, AuditCategory.center);
    });

    test('a center that is not known is "a center"', () {
      expect(d('CENTER_STATUS_CHANGED', from: 'full', to: 'closed', target: '999').text,
          'Set a center to Closed');
    });

    test('an automatic status change says it was automatic', () {
      final e = d('CENTER_AUTO_STATUS', from: 'open', to: 'full', target: '102');
      expect(e.text, 'Madong Covered Gym became Full automatically');
      expect(e.category, AuditCategory.center);
    });

    test('occupancy changes read as people added or removed', () {
      expect(d('CENTER_OCCUPANCY_CHANGED', from: '40', to: '41', target: '102').text,
          'Added 1 person to Madong Covered Gym (now 41)');
      expect(d('CENTER_OCCUPANCY_CHANGED', from: '41', to: '66', target: '102').text,
          'Added 25 people to Madong Covered Gym (now 66)');
      expect(d('CENTER_OCCUPANCY_CHANGED', from: '15', to: '12', target: '101').text,
          'Removed 3 people from Janiuay Plaza Dome (now 12)');
    });

    test('the shelter flag', () {
      expect(d('CENTER_SHELTER_CHANGED', from: 'shelter', to: 'not_shelter', target: '101').text,
          'Janiuay Plaza Dome is no longer a designated shelter');
      expect(d('CENTER_SHELTER_CHANGED', from: 'not_shelter', to: 'shelter', target: '101').text,
          'Janiuay Plaza Dome is now a designated shelter');
    });

    test('road segments', () {
      final blocked = d('SEGMENT_STATUS_CHANGED',
          from: 'open', to: 'blocked', type: 'road', target: 'a|b');
      expect(blocked.text, 'Blocked a road segment');
      expect(blocked.category, AuditCategory.road);
      expect(
          d('SEGMENT_STATUS_CHANGED', from: 'blocked', to: 'open', type: 'road').text,
          'Reopened a road segment');
      expect(
          d('SEGMENT_STATUS_CHANGED', from: 'open', to: 'flooded', type: 'road').text,
          'Marked a road segment as flooded');
      expect(
          d('SEGMENT_STATUS_CHANGED', from: 'open', to: 'damaged', type: 'road').text,
          'Marked a road segment as damaged');
    });

    test('disaster and fire markers are alarms', () {
      final e = d('DISASTER_STATE_CHANGED',
          from: 'typhoon/warning', to: 'fire/warning', type: 'disaster');
      expect(e.text,
          'Active disaster changed from typhoon (warning) to fire (warning)');
      expect(e.category, AuditCategory.alarm);
      expect(d('INCIDENT_MARKER_PLACED', to: 'fire at 10.948053, 122.504758', type: 'incident').text,
          'Placed a fire marker at 10.948053, 122.504758');
      expect(d('INCIDENT_MARKER_CLEARED', from: 'active', to: 'cleared', type: 'incident').category,
          AuditCategory.alarm);
    });

    test('retired codes stay readable', () {
      expect(d('ROAD_STATUS_CHANGED', from: 'open', to: 'blocked', type: 'road').text,
          'Blocked a road');
      expect(
          d('CENTER_SUITABILITY_CHANGED', from: 'earthquake', to: 'typhoon', target: '101').text,
          contains('Janiuay Plaza Dome'));
    });
  });

  group('describeLogEntry: reuse and fallback', () {
    AuditEntry d(String action, {String type = 'center', String target = '0'}) =>
        describeLogEntry(entry(action, type: type, target: target), centerName: names);

    test('codes in the older stored style still read through the original '
        'patterns', () {
      expect(d('UPDATE_STATUS: Full', target: '101').text,
          'Set Janiuay Plaza Dome to Full');
      expect(d('ADD_PEOPLE: +25 (total: 66)', target: '102').text,
          'Added 25 people to Madong Covered Gym (now 66)');
      expect(d('REMOVE_PEOPLE: -3 (total: 12)', target: '101').text,
          'Removed 3 people from Janiuay Plaza Dome (now 12)');
      expect(d('AUTO_STATUS: Full (Madong Covered Gym: 300/300)').text,
          'Madong Covered Gym became Full automatically (300 of 300 places taken)');
      final blocked = d('ROAD_BLOCKED: Locsin Street [way/1234]', type: 'road');
      expect(blocked.text, 'Blocked Locsin Street');
      expect(blocked.category, AuditCategory.road);
      expect(d('ALARM_TRIGGER: Flash Flood (CRITICAL)').text,
          'Triggered a critical flash flood alarm');
      expect(d('ALARM_CANCEL: Typhoon').category, AuditCategory.alarm);
    });

    test('an unknown code is made readable and keeps its values', () {
      final e = describeLogEntry(
          entry('SIREN_TEST_RUN', from: 'idle', to: 'sounded', type: 'account'));
      expect(e.text, 'Siren test run (idle → sounded)');
      expect(e.category, AuditCategory.other);
    });

    test('an unknown code with no values is just the readable code', () {
      expect(d('SOMETHING_NEW').text, 'Something new');
    });

    test('a known code with values it cannot read falls back, never throws', () {
      // Occupancy values that are not numbers, a status change with no new value.
      expect(
          describeLogEntry(entry('CENTER_OCCUPANCY_CHANGED', from: 'a', to: 'b')).text,
          'Center occupancy changed (a → b)');
      expect(describeLogEntry(entry('CENTER_STATUS_CHANGED')).text,
          'Center status changed');
    });
  });

  group('formatWhen', () {
    final now = DateTime(2026, 9, 21, 16, 0);
    test('recent', () {
      expect(formatWhen(now.subtract(const Duration(seconds: 20)), now: now),
          'Just now');
      expect(formatWhen(now.subtract(const Duration(minutes: 7)), now: now),
          '7 min ago');
    });
    test('earlier today, yesterday and older', () {
      expect(formatWhen(DateTime(2026, 9, 21, 9, 5), now: now), 'Today 9:05 AM');
      expect(formatWhen(DateTime(2026, 9, 20, 15, 42), now: now),
          'Yesterday 3:42 PM');
      expect(formatWhen(DateTime(2026, 9, 12, 0, 30), now: now),
          'Sep 12, 12:30 AM');
      expect(formatWhen(DateTime(2026, 9, 12, 12, 0), now: now),
          'Sep 12, 12:00 PM');
    });
  });
}
