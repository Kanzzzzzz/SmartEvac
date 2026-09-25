import 'package:evacuation_app/data/models/admin_update.dart';
import 'package:evacuation_app/data/models/landmark.dart';
import 'package:evacuation_app/data/models/road_way.dart';
import 'package:evacuation_app/domain/services/audit_formatter.dart';
import 'package:evacuation_app/domain/services/road_catalog.dart';
import 'package:evacuation_app/presentation/format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

AdminUpdate update(String action, {int target = 0}) => AdminUpdate(
      adminId: 1,
      targetId: target,
      updateAction: action,
      timestamp: DateTime(2026, 9, 20, 15, 42),
    );

String? names(int id) => {1: 'Janiuay Plaza Dome', 2: 'Madong Covered Gym'}[id];

void main() {
  group('describeAudit', () {
    AuditEntry d(String action, {int target = 0}) =>
        describeAudit(update(action, target: target), centerName: names);

    test('center status changes name the center', () {
      final e = d('UPDATE_STATUS: Full', target: 1);
      expect(e.text, 'Set Janiuay Plaza Dome to Full');
      expect(e.category, AuditCategory.center);
    });

    test('a center that no longer exists is "a center"', () {
      expect(d('UPDATE_STATUS: Closed', target: 99).text,
          'Set a center to Closed');
    });

    test('automatic status changes carry the numbers', () {
      final e = d('AUTO_STATUS: Full (Madong Covered Gym: 300/300)');
      expect(e.text,
          'Madong Covered Gym became Full automatically (300 of 300 places taken)');
      expect(e.category, AuditCategory.center);
    });

    test('adding and removing people', () {
      expect(d('ADD_PEOPLE: +1 (total: 41)', target: 2).text,
          'Added 1 person to Madong Covered Gym (now 41)');
      expect(d('ADD_PEOPLE: +25 (total: 66)', target: 2).text,
          'Added 25 people to Madong Covered Gym (now 66)');
      expect(d('REMOVE_PEOPLE: -3 (total: 12)', target: 1).text,
          'Removed 3 people from Janiuay Plaza Dome (now 12)');
    });

    test('road changes drop the internal way id', () {
      final blocked = d('ROAD_BLOCKED: Locsin Street [way/1234]');
      expect(blocked.text, 'Blocked Locsin Street');
      expect(blocked.category, AuditCategory.road);
      expect(d('ROAD_OPEN: Locsin Street [way/1234]').text,
          'Reopened Locsin Street');
      expect(d('ROAD_FLOODED: Old Iloilo-Capiz Road [way/9]').text,
          'Marked Old Iloilo-Capiz Road as flooded');
      expect(d('ROAD_DAMAGED: Rizal St [way/2]').text,
          'Marked Rizal St as damaged');
    });

    test('alarms', () {
      final e = d('ALARM_TRIGGER: Flash Flood (CRITICAL)');
      expect(e.text, 'Triggered a critical flash flood alarm');
      expect(e.category, AuditCategory.alarm);
      expect(d('ALARM_CANCEL: Typhoon').text, 'Cleared the typhoon alarm');
    });

    test('center creation and deletion', () {
      expect(d('CREATE_EVACUATION_CENTER: New Gym').text,
          'Added the center New Gym');
      expect(d('DELETE_EVACUATION_CENTER', target: 2).text,
          'Deleted Madong Covered Gym');
    });

    test('an unknown action is shown exactly as stored', () {
      final e = d('SOMETHING_NEW: 42');
      expect(e.text, 'SOMETHING_NEW: 42');
      expect(e.category, AuditCategory.other);
    });
  });

  group('buildRoadCatalog', () {
    RoadWay way(String id, String name,
            {double meters = 500, String highway = 'tertiary'}) =>
        RoadWay(
          id: id,
          name: name,
          highway: highway,
          edges: const [],
          lengthMeters: meters,
          midpoint: const LatLng(10.949, 122.502),
        );

    final landmarks = [
      Landmark(name: 'Far Place', type: 'school', position: const LatLng(10.99, 122.55)),
      Landmark(name: 'Janiuay Plaza', type: 'plaza', position: const LatLng(10.9491, 122.5021)),
    ];

    test('describes length, class and the nearest landmark', () {
      final roads = buildRoadCatalog([way('a', 'Locsin Street', meters: 420)], landmarks);
      expect(roads.single.subtitle, '0.42 km · tertiary · near Janiuay Plaza');
      expect(roads.single.isMajor, isFalse);
    });

    test('long roads are shown in kilometers with one decimal', () {
      final roads = buildRoadCatalog(
          [way('a', 'Highway', meters: 2345, highway: 'primary')], landmarks);
      expect(roads.single.subtitle, startsWith('2.3 km · primary'));
      expect(roads.single.isMajor, isTrue);
    });

    test('same-named roads are told apart by segment', () {
      final roads = buildRoadCatalog([
        way('a', 'Rizal St'),
        way('b', 'Rizal St'),
        way('c', 'Mabini St'),
      ], landmarks);
      expect(roads[0].subtitle, startsWith('segment 1 of 2 · '));
      expect(roads[1].subtitle, startsWith('segment 2 of 2 · '));
      expect(roads[2].subtitle, isNot(contains('segment')));
    });

    test('works with no landmarks', () {
      final roads = buildRoadCatalog([way('a', 'X')], const []);
      expect(roads.single.subtitle, isNot(contains('near')));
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
