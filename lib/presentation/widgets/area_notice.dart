import 'package:flutter/material.dart';

import '../../config/area_config.dart';
import '../theme/status_colors.dart';
import '../theme/tokens.dart';
import 'app_card.dart';

/// Says plainly that the app is limited to the town proper and how many
/// evacuation centers that leaves out.
///
/// This exists so the narrowed MVP scope is never a silent omission: a
/// resident who knows about the Madong or Damires gyms can see that the app
/// is not covering them yet, rather than assuming they closed.
class AreaNotice extends StatelessWidget {
  const AreaNotice({super.key, required this.hiddenCount});

  /// Centers outside the covered area that are not being listed.
  final int hiddenCount;

  @override
  Widget build(BuildContext context) {
    if (hiddenCount <= 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final tone = StatusColors.of(context).tone(StatusTone.info);
    final area = AreaConfig.current;
    final plural = hiddenCount == 1 ? 'center' : 'centers';

    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: AppCard(
        color: tone.background,
        borderColor: Colors.transparent,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_rounded, size: 20, color: tone.foreground),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                'This version covers ${area.name} only. '
                '$hiddenCount more $plural in other barangays are not shown '
                'yet.',
                style:
                    theme.textTheme.bodySmall?.copyWith(color: tone.foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
