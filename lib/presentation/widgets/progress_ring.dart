import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// A circular progress indicator with a label in the middle. The arc animates
/// when [value] changes; the spoken value is "N percent".
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.value,
    this.size = 72,
    this.strokeWidth = 8,
    this.label,
    this.semanticLabel,
    this.color,
  });

  /// 0.0 to 1.0.
  final double value;
  final double size;
  final double strokeWidth;

  /// Shown in the middle. Defaults to the percentage.
  final String? label;
  final String? semanticLabel;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final v = value.clamp(0.0, 1.0);
    final percent = (v * 100).round();

    return Semantics(
      label: semanticLabel ?? 'Progress',
      value: '$percent percent',
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: v),
          duration: Motion.of(context, Motion.slow),
          curve: Motion.enter,
          builder: (context, animated, _) => CustomPaint(
            painter: _RingPainter(
              value: animated,
              strokeWidth: strokeWidth,
              color: color ?? theme.colorScheme.primary,
              track: theme.colorScheme.surfaceContainerHighest,
            ),
            child: Center(
              child: Text(
                label ?? '$percent%',
                style: theme.textTheme.titleSmall,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.value,
    required this.strokeWidth,
    required this.color,
    required this.track,
  });

  final double value;
  final double strokeWidth;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(strokeWidth / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(arcRect, 0, math.pi * 2, false, base..color = track);
    if (value > 0) {
      canvas.drawArc(
        arcRect,
        -math.pi / 2,
        math.pi * 2 * value,
        false,
        base..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value ||
      old.color != color ||
      old.track != track ||
      old.strokeWidth != strokeWidth;
}
