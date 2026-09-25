import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../data/content/content_models.dart';
import '../../state/content_provider.dart';
import '../../state/settings_provider.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/page_scroll.dart';
import '../../widgets/section_header.dart';

/// Explains PAGASA's wind signals and rainfall warnings in plain words, with
/// what to do at each level.
class WarningsScreen extends StatelessWidget {
  const WarningsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final guides = context.watch<ContentProvider>().guides;
    final code = context.watch<SettingsProvider>().language.code;

    return Scaffold(
      appBar: AppBar(title: const Text('Understand warnings')),
      body: PageScroll(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, Space.sm, Space.gutter, Space.xxl),
        children: [
          const SectionHeader(
            title: 'Wind signals',
            subtitle: 'PAGASA Tropical Cyclone Wind Signals',
          ),
          const SizedBox(height: Space.md),
          for (final s in guides?.windSignals ?? const <WindSignal>[]) ...[
            _SignalCard(signal: s, code: code),
            const SizedBox(height: Space.md),
          ],
          const SizedBox(height: Space.lg),
          const SectionHeader(
            title: 'Rainfall warnings',
            subtitle: 'PAGASA rainfall warning colors',
          ),
          const SizedBox(height: Space.md),
          for (final r in guides?.rainfall ?? const <RainfallWarning>[]) ...[
            _RainfallCard(warning: r, code: code),
            const SizedBox(height: Space.md),
          ],
          const SizedBox(height: Space.md),
          Text(
            'These are summaries. For today\'s warnings, check PAGASA and '
            'follow the Janiuay MDRRMO.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _SignalCard extends StatelessWidget {
  const _SignalCard({required this.signal, required this.code});

  final WindSignal signal;
  final String code;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppCard(
      semanticLabel: 'Wind signal number ${signal.level}. '
          'Winds ${signal.winds}, ${signal.lead}. '
          '${signal.threat.of(code)} ${signal.action.of(code)}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Text(
              '${signal.level}',
              style: theme.textTheme.titleLarge
                  ?.copyWith(color: scheme.onPrimaryContainer),
            ),
          ),
          const SizedBox(width: Space.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Signal No. ${signal.level}',
                    style: theme.textTheme.titleSmall),
                Text('Winds ${signal.winds}, ${signal.lead}',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant)),
                const SizedBox(height: Space.sm),
                Text(signal.threat.of(code), style: theme.textTheme.bodyMedium),
                const SizedBox(height: Space.xs),
                Text(signal.action.of(code),
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RainfallCard extends StatelessWidget {
  const _RainfallCard({required this.warning, required this.code});

  final RainfallWarning warning;
  final String code;

  // The colors are PAGASA's own names, so they are shown as swatches next to
  // the color's name in words.
  static const _swatch = {
    RainfallColor.yellow: Color(0xFFF2C200),
    RainfallColor.orange: Color(0xFFF08A00),
    RainfallColor.red: Color(0xFFD32F2F),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = warning.color.name;
    final title = '${name[0].toUpperCase()}${name.substring(1)} warning';

    return AppCard(
      semanticLabel: '$title. ${warning.amount}. '
          '${warning.meaning.of(code)} ${warning.action.of(code)}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: _swatch[warning.color],
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.water_drop_rounded, color: Colors.black87),
          ),
          const SizedBox(width: Space.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                Text(warning.amount,
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: Space.sm),
                Text(warning.meaning.of(code),
                    style: theme.textTheme.bodyMedium),
                const SizedBox(height: Space.xs),
                Text(warning.action.of(code),
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
