import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/content/content_models.dart';
import '../../domain/services/launcher_service.dart';
import '../state/content_provider.dart';
import '../theme/tokens.dart';
import 'toast.dart';

/// The MDRRMO number the Help button calls, or null while the bundled
/// hotlines have not loaded (or name none).
Hotline? mdrrmoHotline(BuildContext context) =>
    context.watch<ContentProvider>().hotlines?.helpHotline;

/// What a help request is not: said wherever the request is offered.
const String kNotAnEmergencyService =
    'This does not replace calling emergency services.';

/// The MDRRMO's number, one tap to call, with the line that a help request is
/// not a replacement for calling. The call opens the phone's dialer with the
/// number filled in; the resident still presses call.
class HelpCallRow extends StatelessWidget {
  const HelpCallRow({super.key});

  Future<void> _call(BuildContext context, Hotline hotline) async {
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
    final hotline = mdrrmoHotline(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hotline != null) ...[
          Semantics(
            button: true,
            label: 'Call the MDRRMO, ${hotline.number}',
            excludeSemantics: true,
            onTap: () => _call(context, hotline),
            child: OutlinedButton.icon(
              onPressed: () => _call(context, hotline),
              icon: const Icon(Icons.call_rounded),
              label: Text('Call MDRRMO  ${hotline.number}'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(kMinTouch, kPrimaryButtonHeight),
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
        ],
        Text(
          kNotAnEmergencyService,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
