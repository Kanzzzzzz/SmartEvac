import 'dart:math' as math;

import 'package:evacuation_app/presentation/theme/app_theme.dart';
import 'package:evacuation_app/presentation/theme/status_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// WCAG 2.x contrast ratio between two opaque colors.
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  const minText = 4.5;

  for (final brightness in Brightness.values) {
    final name = brightness.name;
    final theme =
        brightness == Brightness.light ? AppTheme.light() : AppTheme.dark();

    test('status tones meet 4.5:1 for text ($name)', () {
      final colors = theme.extension<StatusColors>()!;
      for (final tone in StatusTone.values) {
        final c = colors.tone(tone);
        expect(
          contrast(c.foreground, c.background),
          greaterThanOrEqualTo(minText),
          reason: '$tone in $name theme',
        );
      }
    });

    test('core color scheme pairs meet 4.5:1 ($name)', () {
      final s = theme.colorScheme;
      final pairs = <String, (Color, Color)>{
        'onSurface/surface': (s.onSurface, s.surface),
        'onSurface/surfaceContainerLow': (s.onSurface, s.surfaceContainerLow),
        'onSurfaceVariant/surface': (s.onSurfaceVariant, s.surface),
        'onSurfaceVariant/surfaceContainerLow': (
          s.onSurfaceVariant,
          s.surfaceContainerLow
        ),
        'onPrimary/primary': (s.onPrimary, s.primary),
        'onPrimaryContainer/primaryContainer': (
          s.onPrimaryContainer,
          s.primaryContainer
        ),
        'onError/error': (s.onError, s.error),
        'onInverseSurface/inverseSurface': (
          s.onInverseSurface,
          s.inverseSurface
        ),
      };
      pairs.forEach((label, pair) {
        expect(
          contrast(pair.$1, pair.$2),
          greaterThanOrEqualTo(minText),
          reason: '$label in $name theme',
        );
      });
    });

    test('borders and progress fill meet 3:1 against their surface ($name)',
        () {
      final s = theme.colorScheme;
      expect(contrast(s.outline, s.surface), greaterThanOrEqualTo(3.0),
          reason: 'outline/surface in $name theme');
      expect(contrast(s.primary, s.surface), greaterThanOrEqualTo(3.0),
          reason: 'primary/surface in $name theme');
    });

    test('type scale never goes below 12sp ($name)', () {
      final t = theme.textTheme;
      for (final style in [
        t.bodyLarge,
        t.bodyMedium,
        t.bodySmall,
        t.labelLarge,
        t.labelMedium,
        t.labelSmall,
        t.titleSmall,
      ]) {
        expect(style!.fontSize, greaterThanOrEqualTo(12));
      }
      expect(t.bodyMedium!.fontSize, 16);
    });
  }
}
