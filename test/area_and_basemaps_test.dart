import 'dart:convert';
import 'dart:io';

import 'package:evacuation_app/config/area_config.dart';
import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/domain/services/area_filter.dart';
import 'package:evacuation_app/presentation/screens/map/basemaps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

EvacuationCenter _c(int node, String name) => EvacuationCenter(
      centerId: node,
      nodeId: node,
      centerName: name,
      maxCapacity: 100,
    );

void main() {
  group('AreaConfig', () {
    final area = AreaConfig.current;

    test('the MVP covers Poblacion, at the OSM suburb node', () {
      expect(area.name, 'Poblacion, Janiuay');
      // OSM node 8292536127.
      expect(area.center.latitude, closeTo(10.95005, 0.0001));
      expect(area.center.longitude, closeTo(122.50285, 0.0001));
    });

    test('the box is about 2.5 km across', () {
      const distance = Distance();
      final width = distance.as(
        LengthUnit.Meter,
        LatLng(area.center.latitude, area.bounds.west),
        LatLng(area.center.latitude, area.bounds.east),
      );
      final height = distance.as(
        LengthUnit.Meter,
        LatLng(area.bounds.south, area.center.longitude),
        LatLng(area.bounds.north, area.center.longitude),
      );
      expect(width, closeTo(2500, 120));
      expect(height, closeTo(2500, 120));
    });

    test('contains the town-proper landmarks and excludes the outer ones', () {
      // Real coordinates from assets/data/landmarks.geojson.
      expect(area.contains(const LatLng(10.94906, 122.50241)), isTrue,
          reason: 'Janiuay Plaza Dome');
      expect(area.contains(const LatLng(10.94435, 122.50028)), isTrue,
          reason: 'Hernane Barranco Sports Complex');
      expect(area.contains(const LatLng(10.94176, 122.51336)), isTrue,
          reason: 'Janiuay National Comprehensive High School');

      expect(area.contains(const LatLng(10.98110, 122.48161)), isFalse,
          reason: 'Madong Covered Gym, about 4 km out');
      expect(area.contains(const LatLng(10.96197, 122.51820)), isFalse,
          reason: 'Damires Covered Gym');
      expect(area.contains(const LatLng(10.96781, 122.50200)), isFalse,
          reason: 'Jibolo Elementary School');
    });

    test('the camera box is larger than the area but still local', () {
      expect(area.cameraBounds.north, greaterThan(area.bounds.north));
      expect(area.cameraBounds.south, lessThan(area.bounds.south));
      // Not so large that it reaches the far barangays.
      expect(area.cameraBounds.contains(const LatLng(10.98110, 122.48161)),
          isFalse);
    });

    test('zoom limits suit a town proper', () {
      expect(area.defaultZoom, greaterThanOrEqualTo(15));
      expect(area.minZoom, lessThan(area.defaultZoom));
      expect(area.maxZoom, greaterThanOrEqualTo(area.defaultZoom));
    });

    test('expanding to the whole municipality is one line', () {
      // AreaConfig.janiuay is the prepared replacement for AreaConfig.current.
      const whole = AreaConfig.janiuay;
      expect(whole.contains(const LatLng(10.98110, 122.48161)), isTrue,
          reason: 'Madong is inside the municipality box');
      expect(whole.name, 'Janiuay, Iloilo');
    });
  });

  group('splitByArea', () {
    final positions = <int, LatLng>{
      1: const LatLng(10.94906, 122.50241), // Plaza Dome, inside
      2: const LatLng(10.98110, 122.48161), // Madong, outside
    };
    LatLng? positionOf(EvacuationCenter c) => positions[c.nodeId];

    test('splits centers by the covered area', () {
      final split =
          splitByArea([_c(1, 'Dome'), _c(2, 'Madong')], positionOf);
      expect(split.inside.single.centerName, 'Dome');
      expect(split.outside.single.centerName, 'Madong');
    });

    test('a center with no known position is kept, never dropped', () {
      final split = splitByArea([_c(99, 'Unknown spot')], positionOf);
      expect(split.inside.single.centerName, 'Unknown spot');
      expect(split.outside, isEmpty);
    });

    test('hidden centers are counted so the app can say so out loud', () {
      final split =
          splitByArea([_c(1, 'Dome'), _c(2, 'Madong')], positionOf);
      if (AreaConfig.current.showPlacesOutside) {
        expect(split.visible, hasLength(2));
        expect(split.hiddenCount, 0);
      } else {
        expect(split.visible, hasLength(1));
        expect(split.hiddenCount, 1);
      }
    });
  });

  group('the real bundled data against the covered area', () {
    test('reports how many landmarks the MVP scope leaves out', () {
      final data = jsonDecode(
          File('assets/data/landmarks.geojson').readAsStringSync());
      final area = AreaConfig.current;
      final inside = <String>[];
      final outside = <String>[];
      for (final f in data['features'] as List) {
        final c = f['geometry']['coordinates'];
        final p = LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble());
        (area.contains(p) ? inside : outside)
            .add(f['properties']['name'] as String);
      }
      // Documents the trade-off the panel asked for: the town proper keeps
      // the main shelters, the outer barangays wait for the next version.
      expect(inside, isNotEmpty);
      expect(inside, contains('Janiuay Plaza Dome'));
      expect(outside, contains('Madong Covered Gym'));
      // ignore: avoid_print
      print('Poblacion scope: ${inside.length} landmarks inside, '
          '${outside.length} outside -> $outside');
    });
  });

  group('Basemaps', () {
    test('offers a default, a satellite and an offline layer', () {
      expect(Basemaps.all.map((b) => b.id),
          containsAll(['standard', 'satellite', 'offline']));
    });

    test('no provider URL carries an API key or token', () {
      for (final b in Basemaps.all) {
        final url = b.urlTemplate;
        if (url == null) continue;
        expect(url.toLowerCase(), isNot(contains('apikey')), reason: b.id);
        expect(url.toLowerCase(), isNot(contains('access_token')), reason: b.id);
        expect(url.toLowerCase(), isNot(contains('?key=')), reason: b.id);
      }
    });

    test('CARTO is gone: it started requiring a key in August 2026', () {
      for (final b in Basemaps.all) {
        expect(b.urlTemplate ?? '', isNot(contains('cartocdn')));
      }
    });

    test('every layer states its attribution', () {
      for (final b in Basemaps.all) {
        expect(b.attribution, isNotEmpty, reason: b.id);
      }
      // The OSM-derived layers credit OSM; the satellite imagery is Esri's own
      // and credits Esri instead.
      expect(Basemaps.standard.attribution, contains('OpenStreetMap'));
      expect(Basemaps.offline.attribution, contains('OpenStreetMap'));
      expect(Basemaps.satellite.attribution, contains('Esri'));
    });

    test('a licence that is not plainly free explains the catch', () {
      for (final b in Basemaps.all) {
        if (b.licence == BasemapLicence.restricted) {
          expect(b.licenceNote, isNotNull, reason: b.id);
        }
      }
      expect(Basemaps.satellite.licence, BasemapLicence.restricted);
      expect(Basemaps.satellite.licenceNote, contains('ArcGIS'));
    });

    test('the offline layer requests no tiles at all', () {
      expect(Basemaps.offline.drawsTiles, isFalse);
      expect(Basemaps.offline.urlTemplate, isNull);
      expect(Basemaps.offline.licence, BasemapLicence.bundled);
    });

    test('an unknown saved id falls back to the default', () {
      expect(Basemaps.byId('something-removed').id, 'standard');
      expect(Basemaps.byId(null).id, 'standard');
      expect(Basemaps.byId('offline').id, 'offline');
    });

    test('zoom ranges cover the town-proper zooms the app uses', () {
      for (final b in Basemaps.all) {
        if (!b.drawsTiles) continue;
        expect(b.maxNativeZoom,
            greaterThanOrEqualTo(AreaConfig.current.maxZoom.toInt()),
            reason: b.id);
      }
    });
  });
}
