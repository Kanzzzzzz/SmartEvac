/// Languages the guides are written in. English is the fallback.
const List<String> kContentLanguages = ['en', 'fil', 'hil'];

/// A piece of text in each supported language. Asking for a language that has
/// no text falls back to English so nothing is ever blank.
class LocalizedText {
  const LocalizedText(this._byCode);

  final Map<String, String> _byCode;

  factory LocalizedText.fromJson(Object? json, {String where = 'text'}) {
    if (json is! Map) {
      throw FormatException('Expected a language map for $where');
    }
    final map = <String, String>{};
    json.forEach((key, value) {
      if (value is String && value.trim().isNotEmpty) {
        map[key as String] = value;
      }
    });
    if (map['en'] == null) {
      throw FormatException('Missing English text for $where');
    }
    return LocalizedText(map);
  }

  String of(String code) => _byCode[code] ?? _byCode['en'] ?? '';

  /// Whether text exists for [code] itself (not through the fallback).
  bool has(String code) => _byCode.containsKey(code);
}

/// The four groups of advice in a hazard guide.
enum HazardPhase { before, during, after, dont }

class HazardGuide {
  const HazardGuide({
    required this.id,
    required this.iconKey,
    required this.title,
    required this.summary,
    required this.steps,
  });

  final String id;

  /// Name of the icon to show, mapped to an [IconData] by the UI.
  final String iconKey;
  final LocalizedText title;
  final LocalizedText summary;
  final Map<HazardPhase, List<LocalizedText>> steps;

  factory HazardGuide.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String;
    return HazardGuide(
      id: id,
      iconKey: json['icon'] as String? ?? 'warning',
      title: LocalizedText.fromJson(json['title'], where: '$id title'),
      summary: LocalizedText.fromJson(json['summary'], where: '$id summary'),
      steps: {
        for (final phase in HazardPhase.values)
          phase: [
            for (final (i, item) in ((json[phase.name] as List?) ?? const []).indexed)
              LocalizedText.fromJson(item, where: '$id ${phase.name} #$i'),
          ],
      },
    );
  }
}

class GoBagItem {
  const GoBagItem({required this.id, required this.label});

  final String id;
  final LocalizedText label;

  factory GoBagItem.fromJson(Map<String, dynamic> json) => GoBagItem(
        id: json['id'] as String,
        label: LocalizedText.fromJson(json, where: 'go-bag ${json['id']}'),
      );
}

/// One level of PAGASA's Tropical Cyclone Wind Signal system.
class WindSignal {
  const WindSignal({
    required this.level,
    required this.winds,
    required this.lead,
    required this.threat,
    required this.action,
  });

  final int level;

  /// Wind speed range, for example "39 to 61 km/h".
  final String winds;

  /// How soon the winds are expected, for example "within 36 hours".
  final String lead;
  final LocalizedText threat;
  final LocalizedText action;

  factory WindSignal.fromJson(Map<String, dynamic> json) => WindSignal(
        level: json['level'] as int,
        winds: json['winds'] as String,
        lead: json['lead'] as String,
        threat: LocalizedText.fromJson(json['threat'], where: 'signal threat'),
        action: LocalizedText.fromJson(json['do'], where: 'signal action'),
      );
}

enum RainfallColor { yellow, orange, red }

/// One color of PAGASA's rainfall warning.
class RainfallWarning {
  const RainfallWarning({
    required this.color,
    required this.amount,
    required this.meaning,
    required this.action,
  });

  final RainfallColor color;
  final String amount;
  final LocalizedText meaning;
  final LocalizedText action;

  factory RainfallWarning.fromJson(Map<String, dynamic> json) =>
      RainfallWarning(
        color: RainfallColor.values.byName(json['color'] as String),
        amount: json['amount'] as String,
        meaning: LocalizedText.fromJson(json['meaning'], where: 'rain meaning'),
        action: LocalizedText.fromJson(json['do'], where: 'rain action'),
      );
}

/// Everything in `assets/content/guides.json`.
class GuidesContent {
  const GuidesContent({
    required this.reviewStatus,
    required this.phaseLabels,
    required this.hazards,
    required this.tips,
    required this.goBag,
    required this.windSignals,
    required this.rainfall,
  });

  /// "draft" until the MDRRMO has reviewed the text and set it to "approved".
  final String reviewStatus;
  final Map<HazardPhase, LocalizedText> phaseLabels;
  final List<HazardGuide> hazards;
  final List<LocalizedText> tips;
  final List<GoBagItem> goBag;
  final List<WindSignal> windSignals;
  final List<RainfallWarning> rainfall;

  bool get isApproved => reviewStatus == 'approved';

  HazardGuide? hazardById(String id) {
    for (final h in hazards) {
      if (h.id == id) return h;
    }
    return null;
  }

  factory GuidesContent.fromJson(Map<String, dynamic> json) {
    final labels = json['phaseLabels'] as Map<String, dynamic>;
    return GuidesContent(
      reviewStatus: json['reviewStatus'] as String? ?? 'draft',
      phaseLabels: {
        for (final phase in HazardPhase.values)
          phase: LocalizedText.fromJson(labels[phase.name],
              where: 'phase label ${phase.name}'),
      },
      hazards: [
        for (final h in json['hazards'] as List)
          HazardGuide.fromJson(h as Map<String, dynamic>),
      ],
      tips: [
        for (final (i, t) in (json['tips'] as List).indexed)
          LocalizedText.fromJson(t, where: 'tip #$i'),
      ],
      goBag: [
        for (final g in json['goBag'] as List)
          GoBagItem.fromJson(g as Map<String, dynamic>),
      ],
      windSignals: [
        for (final s in json['windSignals'] as List)
          WindSignal.fromJson(s as Map<String, dynamic>),
      ],
      rainfall: [
        for (final r in json['rainfall'] as List)
          RainfallWarning.fromJson(r as Map<String, dynamic>),
      ],
    );
  }
}

/// A phone number a resident can call in an emergency.
class Hotline {
  const Hotline({
    required this.id,
    required this.name,
    required this.detail,
    required this.number,
  });

  final String id;
  final LocalizedText name;
  final LocalizedText detail;

  /// The number as it is shown and written in the JSON, for example
  /// `0930 920 0205`. What is dialed is [telUri]'s +63 form of it.
  final String number;

  factory Hotline.fromJson(Map<String, dynamic> json) {
    final number = (json['number'] as String).trim();
    if (!RegExp(r'^\+?[0-9() -]{3,}$').hasMatch(number)) {
      throw FormatException('Not a phone number: "$number"');
    }
    return Hotline(
      id: json['id'] as String,
      name: LocalizedText.fromJson(json['name'], where: 'hotline name'),
      detail: LocalizedText.fromJson(json['detail'], where: 'hotline detail'),
      number: number,
    );
  }
}

/// Everything in `assets/content/hotlines.json`.
class HotlinesContent {
  const HotlinesContent({
    required this.national,
    required this.local,
    this.helpId,
  });

  /// Numbers that work anywhere in the Philippines.
  final List<Hotline> national;

  /// Numbers for Janiuay, added by the MDRRMO.
  final List<Hotline> local;

  /// The id of the hotline behind the Help button.
  final String? helpId;

  /// Every number, the Janiuay ones first (the MDRRMO leads), then national.
  List<Hotline> get all => [...local, ...national];

  /// The number the Help button calls: the MDRRMO. Null when none is set.
  Hotline? get helpHotline =>
      all.where((h) => h.id == helpId).firstOrNull;

  factory HotlinesContent.fromJson(Map<String, dynamic> json) {
    final content = HotlinesContent(
        helpId: json['help'] as String?,
        national: [
          for (final h in (json['national'] as List? ?? const []))
            Hotline.fromJson(h as Map<String, dynamic>),
        ],
        local: [
          for (final h in (json['local'] as List? ?? const []))
            Hotline.fromJson(h as Map<String, dynamic>),
        ],
      );
    if (content.helpId != null && content.helpHotline == null) {
      throw FormatException('help hotline ${content.helpId} is not listed');
    }
    return content;
  }
}
