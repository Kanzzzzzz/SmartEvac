import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../data/content/content_models.dart';
import '../../state/content_provider.dart';
import '../../state/preparedness_provider.dart';
import '../../state/settings_provider.dart';
import '../../theme/status_colors.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/hazard_icons.dart';
import '../../widgets/page_scroll.dart';

/// One hazard: what to do before, during and after, and what not to do.
class HazardGuideScreen extends StatefulWidget {
  const HazardGuideScreen({super.key, required this.guide});

  final HazardGuide guide;

  @override
  State<HazardGuideScreen> createState() => _HazardGuideScreenState();
}

class _HazardGuideScreenState extends State<HazardGuideScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<PreparednessProvider>().markGuideRead(widget.guide.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final guide = widget.guide;
    final guides = context.watch<ContentProvider>().guides;
    final language = context.watch<SettingsProvider>().language;
    final code = language.code;
    final blocked = StatusColors.of(context).tone(StatusTone.blocked);

    return Scaffold(
      appBar: AppBar(title: Text(guide.title.of(code))),
      body: PageScroll(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, Space.sm, Space.gutter, Space.xxl),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: Radii.lgAll,
                ),
                child: Icon(hazardIcon(guide.iconKey),
                    size: 32, color: scheme.onPrimaryContainer),
              ),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Text(guide.summary.of(code),
                    style: theme.textTheme.bodyLarge),
              ),
            ],
          ),
          if (language != AppLanguage.en && !(guides?.isApproved ?? false)) ...[
            const SizedBox(height: Space.lg),
            AppCard(
              color: scheme.surfaceContainerHighest,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.translate_rounded,
                      color: scheme.onSurfaceVariant),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Text(
                      'This translation has not been reviewed yet. If you are '
                      'unsure, follow the English text and the MDRRMO.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
          for (final phase in [
            HazardPhase.before,
            HazardPhase.during,
            HazardPhase.after,
          ]) ...[
            const SizedBox(height: Space.xl),
            _PhaseHeader(
              icon: phaseIcon(phase),
              label: guides?.phaseLabels[phase]?.of(code) ?? phase.name,
            ),
            const SizedBox(height: Space.md),
            AppCard(
              child: Column(
                children: [
                  for (final (i, step) in guide.steps[phase]!.indexed) ...[
                    if (i > 0) const SizedBox(height: Space.md),
                    _StepRow(
                      icon: Icons.check_circle_outline_rounded,
                      color: scheme.primary,
                      text: step.of(code),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: Space.xl),
          _PhaseHeader(
            icon: phaseIcon(HazardPhase.dont),
            label: guides?.phaseLabels[HazardPhase.dont]?.of(code) ?? 'Do not',
          ),
          const SizedBox(height: Space.md),
          AppCard(
            color: blocked.background,
            borderColor: Colors.transparent,
            child: Column(
              children: [
                for (final (i, step) in guide.steps[HazardPhase.dont]!.indexed) ...[
                  if (i > 0) const SizedBox(height: Space.md),
                  _StepRow(
                    icon: Icons.close_rounded,
                    color: blocked.foreground,
                    text: step.of(code),
                    textColor: blocked.foreground,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: Space.xl),
          Text(
            'Based on public guidance from NDRRMC, PAGASA, PHIVOLCS and BFP. '
            'Always follow instructions from the Janiuay MDRRMO.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _PhaseHeader extends StatelessWidget {
  const _PhaseHeader({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, color: theme.colorScheme.primary),
        const SizedBox(width: Space.sm),
        Semantics(
          header: true,
          child: Text(label, style: theme.textTheme.titleMedium),
        ),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.icon,
    required this.color,
    required this.text,
    this.textColor,
  });

  final IconData icon;
  final Color color;
  final String text;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 22, color: color),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(color: textColor),
          ),
        ),
      ],
    );
  }
}
