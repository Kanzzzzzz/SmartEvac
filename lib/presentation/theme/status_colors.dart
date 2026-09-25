import 'package:flutter/material.dart';

/// Meaning carried by a status color. Every tone is paired with an icon and a
/// text label wherever it is shown, so color is never the only signal.
enum StatusTone {
  open,
  full,
  closed,
  blocked,
  flooded,
  damaged,
  info,
  warning,
  critical,
}

extension StatusToneIcon on StatusTone {
  IconData get icon => switch (this) {
        StatusTone.open => Icons.check_circle_rounded,
        StatusTone.full => Icons.people_alt_rounded,
        StatusTone.closed => Icons.do_not_disturb_on_rounded,
        StatusTone.blocked => Icons.block_rounded,
        StatusTone.flooded => Icons.water_rounded,
        StatusTone.damaged => Icons.construction_rounded,
        StatusTone.info => Icons.info_rounded,
        StatusTone.warning => Icons.warning_amber_rounded,
        StatusTone.critical => Icons.error_rounded,
      };
}

/// Foreground and background for one tone. [foreground] reaches at least 4.5:1
/// against [background] in both themes (checked in
/// `test/status_colors_test.dart`).
@immutable
class ToneColors {
  const ToneColors({required this.foreground, required this.background});

  final Color foreground;
  final Color background;

  static ToneColors lerp(ToneColors a, ToneColors b, double t) => ToneColors(
        foreground: Color.lerp(a.foreground, b.foreground, t)!,
        background: Color.lerp(a.background, b.background, t)!,
      );
}

/// Semantic colors that the Material [ColorScheme] does not have: center and
/// road states plus alert levels. Read with `StatusColors.of(context)`.
@immutable
class StatusColors extends ThemeExtension<StatusColors> {
  const StatusColors({
    required this.open,
    required this.full,
    required this.closed,
    required this.blocked,
    required this.flooded,
    required this.damaged,
  });

  final ToneColors open;
  final ToneColors full;
  final ToneColors closed;
  final ToneColors blocked;
  final ToneColors flooded;
  final ToneColors damaged;

  /// Colors for [tone]. Alert levels reuse the closest state palette:
  /// info is blue, warning is amber, critical is red.
  ToneColors tone(StatusTone tone) => switch (tone) {
        StatusTone.open => open,
        StatusTone.full => full,
        StatusTone.closed => closed,
        StatusTone.blocked => blocked,
        StatusTone.flooded => flooded,
        StatusTone.damaged => damaged,
        StatusTone.info => flooded,
        StatusTone.warning => full,
        StatusTone.critical => blocked,
      };

  static StatusColors of(BuildContext context) =>
      Theme.of(context).extension<StatusColors>() ?? light;

  static const StatusColors light = StatusColors(
    open: ToneColors(
        foreground: Color(0xFF0B6B3A), background: Color(0xFFD8F3E3)),
    full: ToneColors(
        foreground: Color(0xFF8A4B00), background: Color(0xFFFFE9C7)),
    closed: ToneColors(
        foreground: Color(0xFF454F59), background: Color(0xFFE4E8EC)),
    blocked: ToneColors(
        foreground: Color(0xFFA51D1D), background: Color(0xFFFFDAD6)),
    flooded: ToneColors(
        foreground: Color(0xFF0B4F9C), background: Color(0xFFD6E6FF)),
    damaged: ToneColors(
        foreground: Color(0xFF5B3FA8), background: Color(0xFFE8DEFF)),
  );

  static const StatusColors dark = StatusColors(
    open: ToneColors(
        foreground: Color(0xFF7BE0A6), background: Color(0xFF0F3D26)),
    full: ToneColors(
        foreground: Color(0xFFFFC46B), background: Color(0xFF4A2E00)),
    closed: ToneColors(
        foreground: Color(0xFFC3CBD3), background: Color(0xFF2E353C)),
    blocked: ToneColors(
        foreground: Color(0xFFFFB4AB), background: Color(0xFF6B1414)),
    flooded: ToneColors(
        foreground: Color(0xFFA8CCFF), background: Color(0xFF0B3466)),
    damaged: ToneColors(
        foreground: Color(0xFFCFBFFF), background: Color(0xFF3E2A7A)),
  );

  @override
  StatusColors copyWith({
    ToneColors? open,
    ToneColors? full,
    ToneColors? closed,
    ToneColors? blocked,
    ToneColors? flooded,
    ToneColors? damaged,
  }) =>
      StatusColors(
        open: open ?? this.open,
        full: full ?? this.full,
        closed: closed ?? this.closed,
        blocked: blocked ?? this.blocked,
        flooded: flooded ?? this.flooded,
        damaged: damaged ?? this.damaged,
      );

  @override
  StatusColors lerp(ThemeExtension<StatusColors>? other, double t) {
    if (other is! StatusColors) return this;
    return StatusColors(
      open: ToneColors.lerp(open, other.open, t),
      full: ToneColors.lerp(full, other.full, t),
      closed: ToneColors.lerp(closed, other.closed, t),
      blocked: ToneColors.lerp(blocked, other.blocked, t),
      flooded: ToneColors.lerp(flooded, other.flooded, t),
      damaged: ToneColors.lerp(damaged, other.damaged, t),
    );
  }
}
