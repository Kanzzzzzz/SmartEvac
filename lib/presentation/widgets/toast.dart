import 'package:flutter/material.dart';

/// Shows a single, replaceable message at the bottom of the screen. Any message
/// already showing is dismissed first so feedback never queues up. Pass
/// [actionLabel] and [onAction] for an action such as Undo.
///
/// Set [isError] for failures; the message then uses the error colors.
void showAppSnack(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  bool isError = false,
  Duration duration = const Duration(seconds: 4),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final scheme = Theme.of(context).colorScheme;

  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            if (isError) ...[
              Icon(Icons.error_outline_rounded, color: scheme.onError),
              const SizedBox(width: 12),
            ],
            Expanded(child: Text(message)),
          ],
        ),
        backgroundColor: isError ? scheme.error : null,
        duration: duration,
        // Flutter defaults `persist` to true whenever an action is set, which
        // disables the timeout entirely and leaves the bar (and its Undo)
        // on screen until it's tapped. Force it false so Undo still times out.
        persist: false,
        action: (actionLabel != null && onAction != null)
            ? SnackBarAction(
                label: actionLabel,
                onPressed: onAction,
                textColor: isError ? scheme.onError : null,
              )
            : null,
      ),
    );
}
