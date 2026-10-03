import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:flutter_test/flutter_test.dart';

EvacuationCenter _center({
  int capacity = 100,
  int occupancy = 0,
  String status = CenterStatus.open,
  bool isShelter = true,
}) =>
    EvacuationCenter(
      centerId: 1,
      nodeId: 1,
      centerName: 'Test Gym',
      maxCapacity: capacity,
      currentOccupancy: occupancy,
      currentStatus: status,
      isShelter: isShelter,
    );

void main() {
  group('EvacuationCenter availability (capacity-aware routing)', () {
    test('an open center with room is available', () {
      expect(_center(occupancy: 99).isAvailable, isTrue);
    });

    test('a Full center is not available', () {
      expect(_center(status: CenterStatus.full).isAvailable, isFalse);
    });

    test('a Closed center is not available', () {
      expect(_center(status: CenterStatus.closed).isAvailable, isFalse);
    });

    test('an Open center that is at capacity is not available', () {
      final c = _center(occupancy: 100);
      expect(c.isAtCapacity, isTrue);
      expect(c.isAvailable, isFalse);
    });

    test('a non-shelter is never available, however open and empty', () {
      final c = _center(isShelter: false);
      expect(c.currentStatus, CenterStatus.open);
      expect(c.isAtCapacity, isFalse);
      expect(c.isAvailable, isFalse);
    });

    test('shelters keeps only the designated shelters', () {
      final all = [_center(), _center(isShelter: false), _center()];
      expect(all.shelters, hasLength(2));
      expect(all.shelters.every((c) => c.isShelter), isTrue);
    });
  });

  group('EvacuationCenter mapping', () {
    test('fromMap applies defaults for missing optional columns', () {
      final c = EvacuationCenter.fromMap({
        'center_id': 3,
        'node_id': 9,
        'center_name': 'Plaza Dome',
        'max_capacity': 400,
      });
      expect(c.currentOccupancy, 0);
      expect(c.currentStatus, CenterStatus.open);
      expect(c.isShelter, isTrue, reason: 'is_shelter defaults to 1');
    });

    test('is_shelter 0 and 1 map to false and true, and round-trip', () {
      Map<String, dynamic> row(int flag) => {
            'center_id': 3,
            'node_id': 9,
            'center_name': 'Plaza',
            'max_capacity': 400,
            'is_shelter': flag,
          };
      expect(EvacuationCenter.fromMap(row(0)).isShelter, isFalse);
      expect(EvacuationCenter.fromMap(row(1)).isShelter, isTrue);
      expect(_center(isShelter: false).toMap()['is_shelter'], 0);
      expect(
          EvacuationCenter.fromMap(_center(isShelter: false).toMap()).isShelter,
          isFalse);
    });

    test('toMap and fromMap round-trip', () {
      final original = _center(occupancy: 40, status: CenterStatus.full);
      final copy = EvacuationCenter.fromMap(original.toMap());
      expect(copy.centerName, original.centerName);
      expect(copy.currentOccupancy, 40);
      expect(copy.currentStatus, CenterStatus.full);
    });
  });
}
