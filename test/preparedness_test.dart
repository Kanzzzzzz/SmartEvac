import 'package:evacuation_app/data/models/family_plan.dart';
import 'package:evacuation_app/domain/services/launcher_service.dart';
import 'package:evacuation_app/presentation/state/preparedness_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _bag = ['water', 'food', 'firstaid', 'medicine'];

const _readyPlan = FamilyPlan(
  meetingPlace: 'Janiuay Plaza',
  contacts: [EmergencyContact(name: 'Nanay', phone: '0917 123 4567')],
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('PreparednessProvider', () {
    test('starts empty', () async {
      final p = await PreparednessProvider.load();
      expect(p.readiness(_bag), 0);
      expect(p.nextStep(_bag), ReadinessStep.goBag);
      expect(p.plan.isComplete, isFalse);
    });

    test('packing items is saved and restored', () async {
      final p = await PreparednessProvider.load();
      p.setPacked('water', true);
      p.setPacked('food', true);

      final restored = await PreparednessProvider.load();
      expect(restored.isPacked('water'), isTrue);
      expect(restored.isPacked('firstaid'), isFalse);
      expect(restored.packedCount(_bag), 2);

      restored.setPacked('water', false);
      expect((await PreparednessProvider.load()).packedCount(_bag), 1);
    });

    test('items that left the checklist are not counted', () async {
      final p = await PreparednessProvider.load();
      p.setPacked('old-item', true);
      p.setPacked('water', true);
      expect(p.packedCount(_bag), 1);
    });

    test('readiness averages the go-bag and three yes/no steps', () async {
      final p = await PreparednessProvider.load();
      for (final id in _bag) {
        p.setPacked(id, true);
      }
      expect(p.readiness(_bag), closeTo(0.25, 1e-9));

      p.savePlan(_readyPlan);
      expect(p.readiness(_bag), closeTo(0.5, 1e-9));
      p.markGuideRead('flood');
      expect(p.readiness(_bag), closeTo(0.75, 1e-9));
      p.markCentersViewed();
      expect(p.readiness(_bag), 1.0);
      expect(p.nextStep(_bag), isNull);
    });

    test('a half-packed bag counts as half a step', () async {
      final p = await PreparednessProvider.load();
      p.setPacked('water', true);
      p.setPacked('food', true);
      expect(p.readiness(_bag), closeTo(0.5 / 4, 1e-9));
    });

    test('suggests the next step in order', () async {
      final p = await PreparednessProvider.load();
      for (final id in _bag) {
        p.setPacked(id, true);
      }
      expect(p.nextStep(_bag), ReadinessStep.familyPlan);
      p.savePlan(_readyPlan);
      expect(p.nextStep(_bag), ReadinessStep.hazardGuide);
      p.markGuideRead('typhoon');
      expect(p.nextStep(_bag), ReadinessStep.nearestCenter);
    });

    test('reset clears the go-bag only', () async {
      final p = await PreparednessProvider.load();
      p.setPacked('water', true);
      p.savePlan(_readyPlan);
      p.resetGoBag();
      expect(p.packedCount(_bag), 0);
      expect(p.plan.isComplete, isTrue);
      expect((await PreparednessProvider.load()).packedCount(_bag), 0);
    });

    test('notifies only when something changes', () async {
      final p = await PreparednessProvider.load();
      var calls = 0;
      p.addListener(() => calls++);
      p.setPacked('water', false); // already not packed
      p.markCentersViewed();
      p.markCentersViewed();
      expect(calls, 1);
    });
  });

  group('FamilyPlan', () {
    test('needs a meeting place and a phone number to be complete', () {
      expect(const FamilyPlan().isComplete, isFalse);
      expect(const FamilyPlan(meetingPlace: 'Plaza').isComplete, isFalse);
      expect(
        const FamilyPlan(
          meetingPlace: 'Plaza',
          contacts: [EmergencyContact(name: 'Nanay')],
        ).isComplete,
        isFalse,
      );
      expect(_readyPlan.isComplete, isTrue);
    });

    test('round-trips through storage', () {
      final plan = _readyPlan.copyWith(medicalNotes: 'Asthma');
      final restored = FamilyPlan.decode(plan.encode());
      expect(restored.meetingPlace, 'Janiuay Plaza');
      expect(restored.medicalNotes, 'Asthma');
      expect(restored.contacts.single.name, 'Nanay');
      expect(restored.phoneNumbers, ['0917 123 4567']);
    });

    test('damaged storage becomes an empty plan', () {
      expect(FamilyPlan.decode('not json').isComplete, isFalse);
      expect(FamilyPlan.decode(null).contacts, isEmpty);
    });
  });

  group('phone and SMS links', () {
    test('tel keeps only what a dialer needs', () {
      expect(telUri('911').toString(), 'tel:911');
      expect(telUri('+63 917-123 4567').toString(), 'tel:+639171234567');
    });

    test('sms puts the message in the body, encoded', () {
      final uri = smsUri(['0917 123 4567', '0918-000-1111'], 'I am safe. (SmartEvac)');
      expect(uri.scheme, 'sms');
      expect(uri.toString(),
          'sms:09171234567,09180001111?body=I%20am%20safe.%20(SmartEvac)');
    });

    test('sms with no contacts still opens a blank recipient', () {
      expect(smsUri(const [], 'Hi').toString(), 'sms:?body=Hi');
    });

    test('the family message carries a one-tap map link when located', () {
      final withPlace = familyMessage(
        needsHelp: true,
        languageCode: 'en',
        position: const LatLng(10.94686, 122.50321),
      );
      expect(withPlace, contains('I need help.'));
      expect(withPlace, contains('https://maps.google.com/?q=10.94686,122.50321'));

      final without = familyMessage(needsHelp: false, languageCode: 'fil');
      expect(without, 'Ligtas ako. (SmartEvac)');
      expect(familyMessage(needsHelp: false, languageCode: 'hil'),
          startsWith('Luwas ako.'));
    });

    test('an unknown language falls back to English', () {
      expect(familyMessage(needsHelp: true, languageCode: 'xx'),
          startsWith('I need help.'));
    });
  });
}
