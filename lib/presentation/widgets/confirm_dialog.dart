import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Asks the user to confirm before an action that is hard to undo. Resolves to
/// `true` only when they choose the confirm button; dismissing, the back
/// button and Cancel all resolve to `false`.
///
/// With [destructive] the confirm button uses the error color and gives a
/// stronger haptic.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = false,
  IconData? icon,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return AlertDialog(
        icon: icon == null
            ? null
            : Icon(icon, color: destructive ? scheme.error : scheme.primary),
        title: Text(title),
        content: Text(message),
        actionsOverflowDirection: VerticalDirection.down,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(cancelLabel),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                    minimumSize: const Size(48, 48),
                  )
                : FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () {
              destructive
                  ? HapticFeedback.mediumImpact()
                  : HapticFeedback.selectionClick();
              Navigator.of(context).pop(true);
            },
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result ?? false;
}
