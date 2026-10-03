import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/domain/services/center_ranking.dart';
import 'package:evacuation_app/presentation/format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

EvacuationCenter c(
  int node,
  String name, {
  int occupancy = 0,
  int capacity = 100,
  String status = CenterStatus.open,
  bool isShelter = true,
}) =>
    EvacuationCenter(
      nodeId: node,
      centerName: name,
      maxCapacity: capacity,
      currentOccupancy: occupancy,
      currentStatus: status,
      isShelter: isShelter,
    );

void main() {
  // Points along a line of longitude, roughly 1.1 km apart per 0.01 degree of
  // latitude.
  const user = LatLng(10.98, 122.5);
  final positions = <int, LatLng>{
    1: const LatLng(10.99, 122.5), // ~1.1 km
    2: const LatLng(10.985, 122.5), // ~0.55 km
    3: const LatLng(11.00, 122.5), // ~2.2 km
  };
  LatLng? positionOf(EvacuationCenter e) => positions[e.nodeId];

  group('rankCenters', () {
    test('never lists a non-shelter, even the nearest one, in either mode', () {
      final centers = [
        c(2, 'nearest but not a shelter', isShelter: false),
        c(1, 'shelter'),
      ];
      for (final onlyAvailable in [false, true]) {
        final ranked = rankCenters(
          centers,
          from: user,
          positionOf: positionOf,
          onlyAvailable: onlyAvailable,
        );
        expect(ranked.map((r) => r.center.centerName), ['shelter']);
      }
    });

    test('orders available centers nearest first', () {
      final ranked = rankCenters(
        [c(1, 'B'), c(3, 'C'), c(2, 'A')],
        from: user,
        positionOf: positionOf,
      );
      expect(ranked.map((r) => r.center.centerName), ['A', 'B', 'C']);
      expect(ranked.first.distanceMeters, closeTo(556, 15));
    });

    test('puts Full, Closed and at-capacity centers after available ones', () {
      final ranked = rankCenters(
        [
          c(2, 'nearest but full', status: CenterStatus.full),
          c(1, 'open, farther'),
          c(3, 'closed', status: CenterStatus.closed),
          c(4, 'at capacity', occupancy: 100),
        ],
        from: user,
        positionOf: positionOf,
      );
      expect(ranked.first.center.centerName, 'open, farther');
      expect(ranked.skip(1).every((r) => !r.center.isAvailable), isTrue);
      // The unavailable ones are still nearest first among themselves.
      expect(ranked[1].center.centerName, 'nearest but full');
    });

    test('onlyAvailable drops the rest', () {
      final ranked = rankCenters(
        [c(1, 'open'), c(2, 'full', status: CenterStatus.full)],
        from: user,
        positionOf: positionOf,
        onlyAvailable: true,
      );
      expect(ranked.map((r) => r.center.centerName), ['open']);
    });

    test('without a user position, sorts by name and reports no distance', () {
      final ranked = rankCenters(
        [c(1, 'zeta'), c(2, 'Alpha'), c(3, 'mid')],
        from: null,
        positionOf: positionOf,
      );
      expect(ranked.map((r) => r.center.centerName), ['Alpha', 'mid', 'zeta']);
      expect(ranked.every((r) => r.distanceMeters == null), isTrue);
    });

    test('a center with an unknown position follows those with distances', () {
      final ranked = rankCenters(
        [c(99, 'unknown place'), c(3, 'far')],
        from: user,
        positionOf: positionOf,
      );
      expect(ranked.map((r) => r.center.centerName), ['far', 'unknown place']);
    });
  });

  group('formatting', () {
    test('distance', () {
      expect(formatDistance(4), '10 m');
      expect(formatDistance(842), '840 m');
      expect(formatDistance(999), '1000 m');
      expect(formatDistance(1000), '1.0 km');
      expect(formatDistance(1234), '1.2 km');
    });

    test('minutes', () {
      expect(formatMinutes(7), '7 min');
      expect(formatMinutes(60), '1 h');
      expect(formatMinutes(65), '1 h 5 min');
    });

    test('eta rounds up and is never zero for a real distance', () {
      expect(etaMinutes(0, 83), 0);
      expect(etaMinutes(5, 83), 1);
      expect(etaMinutes(830, 83), 10);
      expect(etaMinutes(831, 83), 11);
      // Slower pace takes longer for the same route.
      expect(etaMinutes(830, 60), greaterThan(etaMinutes(830, 83)));
    });
  });
}
