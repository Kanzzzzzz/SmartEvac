import 'package:flutter/material.dart';

/// Spacing scale in dp. Use these instead of literals so layouts stay
/// consistent from screen to screen.
abstract final class Space {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  /// Horizontal gutter between the screen edge and content.
  static const double gutter = 16;
}

/// Corner radii in dp.
abstract final class Radii {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 28;

  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius xlAll = BorderRadius.all(Radius.circular(xl));
}

/// Smallest touch target (Material guidance and WCAG 2.5.8).
const double kMinTouch = 48;

/// Height of the main call to action on a screen.
const double kPrimaryButtonHeight = 56;

/// Animation durations and curves. Read durations through [Motion.of] so they
/// collapse to zero when the user asks the system to remove animations.
abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 120);
  static const Duration base = Duration(milliseconds: 220);
  static const Duration slow = Duration(milliseconds: 360);

  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;

  /// Whether animations are turned off (system setting or in-app override).
  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  /// [duration], or [Duration.zero] when animations are reduced.
  static Duration of(BuildContext context, Duration duration) =>
      reduced(context) ? Duration.zero : duration;
}
