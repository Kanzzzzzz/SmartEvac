import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';

/// The single press interaction used across the app: an ink ripple, a small
/// scale-down while pressed and a light haptic tick. It is a real [InkWell], so
/// it is reachable by keyboard, switch access and screen readers.
///
/// The ripple paints on a transparent [Material] behind [child], so [child]
/// should not have an opaque background of its own (use `AppCard` for that).
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.semanticLabel,
    this.semanticHint,
    this.borderRadius = Radii.lgAll,
    this.haptic = true,
    this.minSize = const Size(kMinTouch, kMinTouch),
    this.scaleDown = 0.97,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  /// Replaces the descendants' spoken text when set.
  final String? semanticLabel;
  final String? semanticHint;
  final BorderRadius borderRadius;
  final bool haptic;

  /// Guarantees a touch target of at least this size.
  final Size minSize;
  final double scaleDown;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _pressed = false;

  void _handleTap() {
    if (widget.haptic) HapticFeedback.selectionClick();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final reduced = Motion.reduced(context);

    // The label goes on the child, inside the InkWell, so the InkWell keeps its
    // own node: that node is what makes the control keyboard-focusable.
    final label = widget.semanticLabel;
    final inner = label == null
        ? widget.child
        : Semantics(
            label: label,
            hint: widget.semanticHint,
            excludeSemantics: true,
            child: widget.child,
          );

    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: widget.minSize.width,
        minHeight: widget.minSize.height,
      ),
      child: AnimatedScale(
        scale: _pressed && !reduced ? widget.scaleDown : 1,
        duration: Motion.fast,
        curve: Motion.enter,
        child: Material(
          type: MaterialType.transparency,
          child: Semantics(
            button: true,
            enabled: enabled,
            child: InkWell(
              borderRadius: widget.borderRadius,
              onTap: enabled ? _handleTap : null,
              onLongPress: widget.onLongPress,
              onHighlightChanged: (v) => setState(() => _pressed = v),
              child: inner,
            ),
          ),
        ),
      ),
    );
  }
}
