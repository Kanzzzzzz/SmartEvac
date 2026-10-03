import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/content/content_models.dart';
import '../../domain/services/launcher_service.dart';
import '../state/content_provider.dart';
import '../state/settings_provider.dart';
import '../theme/tokens.dart';
import 'app_card.dart';
import 'toast.dart';

/// Emergency numbers, the MDRRMO first, with one button each that opens the phone app with the
/// number filled in. The person still presses call, so nothing is dialed by
/// accident.
class HotlinesCard extends StatelessWidget {
  const HotlinesCard({super.key});

  @override
  Widget build(BuildContext context) {
    final content = context.watch<ContentProvider>().hotlines;
    if (content == null) return const SizedBox.shrink();
    final code = context.watch<SettingsProvider>().language.code;
    final hotlines = content.all;

    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Column(
        children: [
          for (final (i, h) in hotlines.indexed) ...[
            if (i > 0) const Divider(indent: Space.lg, endIndent: Space.lg),
            _HotlineRow(hotline: h, languageCode: code),
          ],
        ],
      ),
    );
  }
}

class _HotlineRow extends StatelessWidget {
  const _HotlineRow({required this.hotline, required this.languageCode});

  final Hotline hotline;
  final String languageCode;

  Future<void> _call(BuildContext context) async {
    final launcher = context.read<Launcher>();
    final opened = await launcher.open(telUri(hotline.number));
    if (!opened && context.mounted) {
      showAppSnack(
        context,
        'Could not open the phone app. Please dial ${hotline.number} yourself.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = hotline.name.of(languageCode);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: theme.textTheme.titleSmall),
        Text(
          hotline.detail.of(languageCode),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
    final button = Semantics(
      button: true,
      label: 'Call $name, ${hotline.number}',
      excludeSemantics: true,
      onTap: () => _call(context),
      child: FilledButton.tonalIcon(
        onPressed: () => _call(context),
        icon: const Icon(Icons.call_rounded),
        label: Text(hotline.number),
        style: FilledButton.styleFrom(
          minimumSize: const Size(kMinTouch, kMinTouch),
        ),
      ),
    );
    // A written-out mobile number is wider than a 3-digit code: with large
    // text the button goes under the name instead of overflowing the row.
    final large = MediaQuery.textScalerOf(context).scale(16) > 20;

    return Padding(
      padding:
          const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text,
                const SizedBox(height: Space.sm),
                button,
              ],
            )
          : Row(
              children: [
                Expanded(child: text),
                const SizedBox(width: Space.md),
                button,
              ],
            ),
    );
  }
}
