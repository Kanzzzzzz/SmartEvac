import 'package:flutter/material.dart';

import '../theme/status_colors.dart';
import '../theme/tokens.dart';

/// "Sync is off in this build": the app has no usable Supabase configuration,
/// so nothing syncs and officers cannot sign in. Shown in every build type, so
/// a missing config can never pass for a working sync that just has no news.
class SyncOffNotice extends StatelessWidget {
  const SyncOffNotice({super.key, this.message = text});

  static const String text = 'Sync is off in this build';

  /// What is shown. Starts with [text]; a screen can add what it means there.
  final String message;

  @override
  Widget build(BuildContext context) {
    final tone = StatusColors.of(context).tone(StatusTone.warning);
    final style = Theme.of(context)
        .textTheme
        .bodyMedium
        ?.copyWith(color: tone.foreground);

    return Semantics(
      container: true,
      label: message,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(color: tone.background, borderRadius: Radii.mdAll),
        child: Padding(
          padding: const EdgeInsets.all(Space.md),
          child: Row(
            children: [
              Icon(Icons.cloud_off_rounded, size: 20, color: tone.foreground),
              const SizedBox(width: Space.md),
              Expanded(child: Text(message, style: style)),
            ],
          ),
        ),
      ),
    );
  }
}
