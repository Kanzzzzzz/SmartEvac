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
    required this.updatedAt,
  });

  final AlertLevel level;

  /// One line, readable at a glance.
  final String headline;

  /// The longer text behind "View details".
  final String detail;

  /// Who issued it, e.g. "Janiuay MDRRMO" or "PAGASA".
  final String source;

  final DateTime updatedAt;
}

/// Where the home screen's alert banner gets its content.
///
/// **This is placeholder data.** Nothing here reaches the network: it returns
/// a fixed "Normal" status so the UI is complete and reviewable.
///
/// ## Connecting a real source later
///
/// Replace the body of [current] with a real lookup and nothing else in the
/// app has to change — the home screen only ever calls this one function.
/// Two realistic options:
///
/// * **MDRRMO-published feed.** The Janiuay MDRRMO posts a small JSON file
///   somewhere it controls; fetch and parse it here. Best fit, because the
///   municipality decides what residents are told.
/// * **PAGASA.** Their public bulletins are aimed at people, not machines, so
///   expect to scrape or to relay them through a service you run. Check their
///   terms before automating anything.
///
/// Whatever you use, keep the last good value on disk and return it when the
/// network fails: residents open this app precisely when the network is bad.
abstract final class AlertSource {
  /// The advisory to show right now.
  ///
  /// Returns placeholder content until a real source is connected.
  static AlertStatus current() {
    return AlertStatus(
      level: AlertLevel.normal,
      headline: 'No active weather or hazard warning.',
      detail: 'This is placeholder text. SmartEvac is not yet connected to a '
          'live advisory feed, so this card does not reflect real conditions. '
          'Always follow the Janiuay MDRRMO and PAGASA for official '
          'warnings.\n\n'
          'To connect a real source, see AlertSource in '
          'lib/data/content/alert_status.dart.',
      source: 'Placeholder, not a live feed',
      updatedAt: DateTime.now(),
    );
  }

  /// Sample values for checking how each level looks. Not used in the app.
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
