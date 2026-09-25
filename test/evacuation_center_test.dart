import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:flutter_test/flutter_test.dart';

EvacuationCenter _center({
  int capacity = 100,
  int occupancy = 0,
  String status = CenterStatus.open,
}) =>
    EvacuationCenter(
      centerId: 1,
      nodeId: 1,
      centerName: 'Test Gym',
      maxCapacity: capacity,
      currentOccupancy: occupancy,
      currentStatus: status,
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
