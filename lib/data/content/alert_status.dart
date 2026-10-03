/// How serious the current situation is. The order matters: higher is worse.
enum AlertLevel {
  /// Nothing unusual. Normal day.
  normal('Normal', 'No active warning'),

  /// Something is developing and residents should pay attention.
  advisory('Advisory', 'Stay informed'),

  /// A hazard is expected. Residents should get ready to leave.
  warning('Warning', 'Get ready to leave'),

  /// Leave now.
  evacuate('Evacuate now', 'Go to your evacuation center');

  const AlertLevel(this.label, this.shortAdvice);

  final String label;
  final String shortAdvice;

  bool get isActionable => index >= AlertLevel.warning.index;
}

/// The advisory shown on the home screen.
class AlertStatus {
  const AlertStatus({
    required this.level,
    required this.headline,
    required this.detail,
    required this.source,
    this.updatedAt,
    this.hazardType,
  });

  final AlertLevel level;

  /// The server's hazard (`typhoon`, `earthquake`, `fire`, `none`), or null
  /// when the alert does not come from the server.
  final String? hazardType;

  /// One line, readable at a glance.
  final String headline;

  /// The longer text behind "View details".
  final String detail;

  /// Who issued it, e.g. "Janiuay MDRRMO" or "PAGASA".
  final String source;

  /// When this phone last heard from the server, or null if it never has.
  /// Shown as "Updated ...", so an old advisory is never mistaken for fresh.
  final DateTime? updatedAt;

  /// True while the MDRRMO has an earthquake or typhoon alert active (any
  /// level above normal). Only then does Home offer "Request help" and the
  /// call button under it.
  bool get allowsHelpRequest =>
      level != AlertLevel.normal &&
      (hazardType == 'earthquake' || hazardType == 'typhoon');
}

/// Turns the server's active disaster into what the home banner shows.
///
/// * The level maps one to one ([AlertLevel] has the server's four names).
/// * The headline comes from hazard and level: "Typhoon warning",
///   "Earthquake advisory", "Fire evacuation"; or "No active alert" when the
///   hazard is none or the level is normal.
/// * The detail is the MDRRMO's message, or the level's default advice.
///
/// [syncedAt] is when the phone last got this from the server. Throws
/// [FormatException] for a level this app does not know.
AlertStatus alertFromDisaster({
  required String hazardType,
  required String level,
  String? message,
  DateTime? syncedAt,
}) {
  final alertLevel = AlertLevel.values.where((l) => l.name == level).firstOrNull;
  if (alertLevel == null) throw FormatException('Unknown alert level "$level"');

  final quiet = hazardType == 'none' || alertLevel == AlertLevel.normal;
  final effective = hazardType == 'none' ? AlertLevel.normal : alertLevel;
  final text = message?.trim();
  return AlertStatus(
    level: effective,
    headline: quiet
        ? 'No active alert'
        : '${_hazardLabel(hazardType)} ${_levelWord(alertLevel)}',
    detail: (text == null || text.isEmpty) ? effective.shortAdvice : text,
    source: 'Janiuay MDRRMO',
    updatedAt: syncedAt,
    hazardType: hazardType,
  );
}

String _hazardLabel(String hazard) =>
    hazard.isEmpty ? hazard : hazard[0].toUpperCase() + hazard.substring(1);

String _levelWord(AlertLevel level) => switch (level) {
      AlertLevel.normal => 'normal',
      AlertLevel.advisory => 'advisory',
      AlertLevel.warning => 'warning',
      AlertLevel.evacuate => 'evacuation',
    };

/// What the banner says before this phone has ever reached the server. It does
/// not claim that all is well, because it does not know.
AlertStatus alertNotYetSynced() => const AlertStatus(
      level: AlertLevel.normal,
      headline: 'No alert information yet',
      detail: 'This phone has not connected to SmartEvac yet, so it cannot '
          'show the current alert. Always follow the Janiuay MDRRMO and '
          'PAGASA for official warnings.',
      source: 'Not yet connected',
    );

/// Sample values for checking how each level looks. Not used in the app.
abstract final class AlertSource {
  static AlertStatus sample(AlertLevel level) => AlertStatus(
        level: level,
        headline: switch (level) {
          AlertLevel.normal => 'No active weather or hazard warning.',
          AlertLevel.advisory =>
            'Heavy rain expected this afternoon. Watch for updates.',
          AlertLevel.warning =>
            'Flooding is possible along the Suague River tonight.',
          AlertLevel.evacuate =>
            'Leave low-lying areas now and go to your evacuation center.',
        },
        detail: 'Placeholder detail text.',
        source: 'Placeholder, not a live feed',
        updatedAt: DateTime.now(),
      );
}
