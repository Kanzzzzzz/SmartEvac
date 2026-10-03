import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';

/// How long the resident has to keep pressing. Long enough that a pocket or a
/// stray tap cannot start a request, short enough to do with a shaking hand.
const Duration kHoldToSend = Duration(seconds: 2);

/// A large button that does nothing until it has been pressed and held for
/// [holdDuration]. While held it fills from left to right, so progress is
/// visible; letting go early empties it and does nothing.
///
/// The hold time is a safety timing, not decoration, so it ignores the "reduce
/// motion" setting: only how the fill is drawn could change, and it is a plain
/// bar either way.
///
/// Screen readers cannot hold, so [onOpenForm] is offered as a named action
/// (TalkBack / VoiceOver actions menu). Whatever it opens still has to be sent
/// on purpose.
class HoldToConfirmButton extends StatefulWidget {
  const HoldToConfirmButton({
    super.key,
    required this.onCompleted,
    required this.label,
    required this.hint,
    required this.icon,
    this.holdingLabel = 'Keep holding…',
    this.holdDuration = kHoldToSend,
    this.onOpenForm,
    this.openFormLabel = 'Open the help request form',
  });

  /// Called once, when the hold reaches [holdDuration].
  final VoidCallback onCompleted;
  final String label;

  /// What the resident has to do, written under the label.
  final String hint;
  final IconData icon;
  final String holdingLabel;
  final Duration holdDuration;

  /// An alternative to holding, for people who cannot hold.
  final VoidCallback? onOpenForm;
  final String openFormLabel;

  @override
  State<HoldToConfirmButton> createState() => _HoldToConfirmButtonState();
}

class _HoldToConfirmButtonState extends State<HoldToConfirmButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress;
  bool _holding = false;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: widget.holdDuration)
      ..addStatusListener(_onStatus);
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    HapticFeedback.heavyImpact();
    _release();
    widget.onCompleted();
  }

  void _press() {
    if (_holding) return;
    setState(() => _holding = true);
    HapticFeedback.selectionClick();
    _progress.forward(from: 0);
  }

  void _release() {
    if (!_holding && _progress.value == 0) return;
    _progress.stop();
    _progress.value = 0;
    if (mounted) setState(() => _holding = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final content = Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: Space.xl, vertical: Space.lg),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Icon(widget.icon, size: 32, color: scheme.onError),
          ),
          const SizedBox(width: Space.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _holding ? widget.holdingLabel : widget.label,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(color: scheme.onError),
                ),
                const SizedBox(height: Space.xs),
                Text(
                  widget.hint,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: scheme.onError),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return Semantics(
      container: true,
      button: true,
      label: '${widget.label}. ${widget.hint}',
      excludeSemantics: true,
      customSemanticsActions: {
        if (widget.onOpenForm != null)
          CustomSemanticsAction(label: widget.openFormLabel):
              widget.onOpenForm!,
      },
      child: Material(
        color: scheme.error,
        shape: const RoundedRectangleBorder(borderRadius: Radii.xlAll),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          // Down starts the hold; up, or the touch being taken over (a
          // scroll, a drag away), ends it.
          onTapDown: (_) => _press(),
          onTapUp: (_) => _release(),
          onTapCancel: _release,
          onTap: () {},
          child: Stack(
            children: [
              // The fill: a lighter layer that grows with the hold.
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _progress,
                  builder: (context, _) => Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: _progress.value,
                      heightFactor: 1,
                      child: ColoredBox(
                        color: scheme.onError.withValues(alpha: 0.28),
                      ),
                    ),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 96),
                child: Align(alignment: Alignment.centerLeft, child: content),
              ),
              // A solid bar along the bottom edge, so the progress reads even
              // where the fill is hard to see.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: AnimatedBuilder(
                  animation: _progress,
                  builder: (context, _) => LinearProgressIndicator(
                    value: _progress.value,
                    minHeight: 6,
                    backgroundColor: Colors.transparent,
                    color: scheme.onError,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
