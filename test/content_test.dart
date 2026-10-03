import 'dart:convert';
import 'dart:io';

import 'package:evacuation_app/data/content/content_models.dart';
import 'package:evacuation_app/domain/services/launcher_service.dart';
import 'package:evacuation_app/presentation/state/content_provider.dart';
import 'package:flutter_test/flutter_test.dart';

/// Guards the safety content. A missing translation, an empty tip or a bad
/// phone number should fail here, not in a resident's hands.
void main() {
  late GuidesContent guides;
  late HotlinesContent hotlines;

  setUpAll(() {
    guides = GuidesContent.fromJson(json.decode(
      File(ContentProvider.guidesAsset).readAsStringSync(),
    ) as Map<String, dynamic>);
    hotlines = HotlinesContent.fromJson(json.decode(
      File(ContentProvider.hotlinesAsset).readAsStringSync(),
    ) as Map<String, dynamic>);
  });

  /// Every piece of guide text, with a name for failure messages.
  Iterable<(String, LocalizedText)> allText() sync* {
    for (final entry in guides.phaseLabels.entries) {
      yield ('phase label ${entry.key.name}', entry.value);
    }
    for (final h in guides.hazards) {
      yield ('${h.id} title', h.title);
      yield ('${h.id} summary', h.summary);
      for (final entry in h.steps.entries) {
        for (final (i, t) in entry.value.indexed) {
          yield ('${h.id} ${entry.key.name} #$i', t);
        }
      }
    }
    for (final (i, t) in guides.tips.indexed) {
      yield ('tip #$i', t);
    }
    for (final g in guides.goBag) {
      yield ('go-bag ${g.id}', g.label);
    }
    for (final s in guides.windSignals) {
      yield ('signal ${s.level} threat', s.threat);
      yield ('signal ${s.level} action', s.action);
    }
    for (final r in guides.rainfall) {
      yield ('rain ${r.color.name} meaning', r.meaning);
      yield ('rain ${r.color.name} action', r.action);
    }
    for (final h in hotlines.all) {
      yield ('hotline ${h.id} name', h.name);
      yield ('hotline ${h.id} detail', h.detail);
    }
  }

  test('every text exists in English, Filipino and Hiligaynon', () {
    final missing = <String>[];
    for (final (name, text) in allText()) {
      for (final code in kContentLanguages) {
        if (!text.has(code)) missing.add('$name [$code]');
      }
    }
    expect(missing, isEmpty, reason: 'Missing translations: $missing');
  });

  test('the five hazards each have advice for every phase', () {
    expect(guides.hazards.map((h) => h.id),
        ['typhoon', 'flood', 'earthquake', 'landslide', 'fire']);
    for (final h in guides.hazards) {
      for (final phase in HazardPhase.values) {
        expect(h.steps[phase], isNotEmpty, reason: '${h.id} ${phase.name}');
      }
    }
  });

  test('tips stay short enough to read at a glance', () {
    for (final (name, text) in allText()) {
      for (final code in kContentLanguages) {
        expect(text.of(code).length, lessThanOrEqualTo(220),
            reason: '$name [$code] is too long for a phone screen');
      }
    }
  });

  test('ids are unique and hazards have icons the app knows', () {
    final ids = guides.hazards.map((h) => h.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
    final bag = guides.goBag.map((g) => g.id).toList();
    expect(bag.toSet(), hasLength(bag.length));
    for (final h in guides.hazards) {
      expect(
        ['cyclone', 'flood', 'earthquake', 'landslide', 'fire'],
        contains(h.iconKey),
      );
    }
  });

  test('wind signals run 1 to 5 with rising winds', () {
    expect(guides.windSignals.map((s) => s.level), [1, 2, 3, 4, 5]);
    int firstNumber(String s) => int.parse(RegExp(r'\d+').firstMatch(s)![0]!);
    final speeds = guides.windSignals.map((s) => firstNumber(s.winds)).toList();
    expect([...speeds]..sort(), speeds);
  });

  test('rainfall warnings are yellow, orange and red in that order', () {
    expect(guides.rainfall.map((r) => r.color),
        [RainfallColor.yellow, RainfallColor.orange, RainfallColor.red]);
  });

  test('national hotlines include 911 and the Red Cross 143', () {
    final numbers = hotlines.national.map((h) => h.number);
    expect(numbers, containsAll(['911', '143']));
  });

  test('every hotline number is dialable', () {
    for (final h in hotlines.all) {
      expect(RegExp(r'^\+?[0-9() -]{3,}$').hasMatch(h.number), isTrue,
          reason: h.id);
      // What the phone is asked to dial: a 3-digit short code, or +63 and ten
      // digits (a mobile number written with its leading 0).
      final uri = telUri(h.number);
      expect(uri.scheme, 'tel', reason: h.id);
      expect(RegExp(r'^(\+63[0-9]{10}|[0-9]{3})$').hasMatch(uri.path), isTrue,
          reason: '${h.id}: ${uri.path}');
    }
  });

  test('the Janiuay numbers are shown as written and dial in +63 form', () {
    final byId = {for (final h in hotlines.local) h.id: h};
    const expected = {
      'mdrrmo': ('0930 920 0205', 'tel:+639309200205'),
      'pnp-janiuay': ('0998 598 6211', 'tel:+639985986211'),
      'bfp-janiuay': ('0970 550 9669', 'tel:+639705509669'),
      'rhu-janiuay': ('0985 547 0512', 'tel:+639855470512'),
    };
    expect(byId.keys, expected.keys);
    expected.forEach((id, pair) {
      expect(byId[id]!.number, pair.$1, reason: 'shown as written');
      expect(telUri(byId[id]!.number).toString(), pair.$2);
    });
  });

  test('the MDRRMO is listed first and the national numbers are kept', () {
    expect(hotlines.all.map((h) => h.id).toList(), [
      'mdrrmo', 'pnp-janiuay', 'bfp-janiuay', 'rhu-janiuay', '911', 'redcross',
    ]);
  });

  test('the Help button calls the MDRRMO', () {
    expect(hotlines.helpHotline?.id, 'mdrrmo');
    expect(telUri(hotlines.helpHotline!.number).toString(), 'tel:+639309200205');
  });

  test('a help hotline that is not listed is rejected', () {
    expect(
      () => HotlinesContent.fromJson(
          {'help': 'nobody', 'national': [], 'local': []}),
      throwsFormatException,
    );
  });

  test('a language without text falls back to English', () {
    const text = LocalizedText({'en': 'Hello'});
    expect(text.of('hil'), 'Hello');
    expect(text.has('hil'), isFalse);
  });

  test('a missing English text is rejected', () {
    expect(
      () => LocalizedText.fromJson({'fil': 'Kumusta'}, where: 'greeting'),
      throwsFormatException,
    );
  });

  test('a bad phone number is rejected', () {
    expect(
      () => Hotline.fromJson({
        'id': 'x',
        'name': {'en': 'x'},
        'detail': {'en': 'x'},
        'number': 'call me',
      }),
      throwsFormatException,
    );
  });

  testWidgets('the provider loads the bundled files', (tester) async {
    late ContentProvider provider;
    await tester.runAsync(() async {
      provider = ContentProvider();
      while (provider.isLoading) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(provider.error, isNull);
    expect(provider.guides!.hazards, hasLength(5));
    expect(provider.hotlines!.national, isNotEmpty);
  });
}
