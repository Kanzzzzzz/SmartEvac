import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../data/content/content_models.dart';
import '../../../domain/services/launcher_service.dart';
import '../../state/content_provider.dart';
import '../../state/preparedness_provider.dart';
import '../../state/settings_provider.dart';
import '../../state/user_location_provider.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/hazard_icons.dart';
import '../../widgets/hotlines_card.dart';
import '../../widgets/page_scroll.dart';
import '../../widgets/progress_ring.dart';
import '../../widgets/readiness_card.dart';
import '../../widgets/section_header.dart';
import '../../widgets/state_views.dart';
import '../../widgets/toast.dart';
import 'family_plan_screen.dart';
import 'gobag_screen.dart';
import 'hazard_guide_screen.dart';
import 'warnings_screen.dart';

/// Prepare tab: everything a household can do before an emergency, and the
/// numbers to call during one. Works without a connection.
class PrepareScreen extends StatelessWidget {
  const PrepareScreen({super.key});

  void _open(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final content = context.watch<ContentProvider>();
    final guides = content.guides;

    if (guides == null) {
      return PageScroll(
        children: [
          const ScreenTitle(title: 'Prepare'),
          const SizedBox(height: Space.xl),
          if (content.isLoading)
            const Center(child: CircularProgressIndicator())
          else
            ErrorState(
              message: 'The guides could not be loaded.',
              onRetry: content.retry,
            ),
        ],
      );
    }

    return PageScroll(
      children: [
        const ScreenTitle(
          title: 'Prepare',
          subtitle: 'A few minutes now can save hours later.',
        ),
        const SizedBox(height: Space.lg),
        const ReadinessCard(),
        const SizedBox(height: Space.xl),
        const SectionHeader(title: 'Hazard guides'),
        const SizedBox(height: Space.md),
        _HazardGrid(
          hazards: guides.hazards,
          onOpen: (h) => _open(context, HazardGuideScreen(guide: h)),
        ),
        const SizedBox(height: Space.xl),
        const SectionHeader(title: 'Go-bag checklist'),
        const SizedBox(height: Space.md),
        _GoBagCard(
          total: guides.goBag.length,
          ids: guides.goBag.map((g) => g.id),
          onTap: () => _open(context, const GoBagScreen()),
        ),
        const SizedBox(height: Space.xl),
        const SectionHeader(title: 'Family plan'),
        const SizedBox(height: Space.md),
        _FamilyCard(onEdit: () => _open(context, const FamilyPlanScreen())),
        const SizedBox(height: Space.xl),
        const SectionHeader(title: 'Understand warnings'),
        const SizedBox(height: Space.md),
        AppCard(
          onTap: () => _open(context, const WarningsScreen()),
          child: Row(
            children: [
              Icon(Icons.crisis_alert_rounded,
                  color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Text(
                  'Wind signals and rainfall warnings, and what to do at '
                  'each level.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        const SectionHeader(title: 'Emergency hotlines'),
        const SizedBox(height: Space.md),
        const HotlinesCard(),
        const SizedBox(height: Space.lg),
        Text(
          'Text messages can get through when data is down.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _HazardGrid extends StatelessWidget {
  const _HazardGrid({required this.hazards, required this.onOpen});

  final List<HazardGuide> hazards;
  final ValueChanged<HazardGuide> onOpen;

  @override
  Widget build(BuildContext context) {
    final code = context.watch<SettingsProvider>().language.code;
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - Space.md) / 2;
        return Wrap(
          spacing: Space.md,
          runSpacing: Space.md,
          children: [
            for (final h in hazards)
              SizedBox(
                width: width,
                child: AppCard(
                  onTap: () => onOpen(h),
                  semanticLabel: '${h.title.of(code)} guide',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: Radii.mdAll,
                        ),
                        child: Icon(hazardIcon(h.iconKey),
                            color: theme.colorScheme.onPrimaryContainer),
                      ),
                      const SizedBox(height: Space.md),
                      Text(h.title.of(code),
                          style: theme.textTheme.titleSmall),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _GoBagCard extends StatelessWidget {
  const _GoBagCard({
    required this.total,
    required this.ids,
    required this.onTap,
  });

  final int total;
  final Iterable<String> ids;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final packed = context.watch<PreparednessProvider>().packedCount(ids);

    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          ProgressRing(
            value: total == 0 ? 0 : packed / total,
            size: 64,
            strokeWidth: 7,
            label: '$packed/$total',
            semanticLabel: 'Go-bag packed',
          ),
          const SizedBox(width: Space.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  packed == total && total > 0
                      ? 'Your bag is ready'
                      : '$packed of $total packed',
                  style: theme.textTheme.titleSmall,
                ),
                Text('Tap to check items off.',
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}

class _FamilyCard extends StatelessWidget {
  const _FamilyCard({required this.onEdit});

  final VoidCallback onEdit;

  Future<void> _tell(BuildContext context, {required bool needsHelp}) async {
    final plan = context.read<PreparednessProvider>().plan;
    final position = context.read<UserLocationProvider>().position;
    final language = context.read<SettingsProvider>().language.code;
    final launcher = context.read<Launcher>();

    final body = familyMessage(
      needsHelp: needsHelp,
      languageCode: language,
      position: position,
    );
    final opened = await launcher.open(smsUri(plan.phoneNumbers, body));
    if (!opened && context.mounted) {
      showAppSnack(
        context,
        'Could not open messages on this phone.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final plan = context.watch<PreparednessProvider>().plan;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: plan.isComplete
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Meet at ${plan.meetingPlace}',
                              style: theme.textTheme.titleSmall),
                          Text(
                            '${plan.phoneNumbers.length} '
                            '${plan.phoneNumbers.length == 1 ? 'person' : 'people'} '
                            'to reach',
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant),
                          ),
                        ],
                      )
                    : Text(
                        'Choose a meeting place and add someone to reach.',
                        style: theme.textTheme.bodyMedium,
                      ),
              ),
              TextButton(
                onPressed: onEdit,
                child: Text(plan.isComplete ? 'Edit' : 'Set up'),
              ),
            ],
          ),
          const Divider(height: Space.xl),
          Text('Tell my family by text message',
              style: theme.textTheme.labelLarge),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.md,
            runSpacing: Space.md,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => _tell(context, needsHelp: false),
                icon: const Icon(Icons.check_circle_outline_rounded),
                label: const Text('I am safe'),
                style: FilledButton.styleFrom(
                    minimumSize: const Size(kMinTouch, kMinTouch)),
              ),
              FilledButton.icon(
                onPressed: () => _tell(context, needsHelp: true),
                icon: const Icon(Icons.sos_rounded),
                label: const Text('I need help'),
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                  minimumSize: const Size(kMinTouch, kMinTouch),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          Text(
            'Includes your location when the phone knows it. Works without '
            'internet.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
