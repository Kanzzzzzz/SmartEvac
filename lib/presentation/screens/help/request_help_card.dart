import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' show TileProvider;
import 'package:provider/provider.dart';

import '../../../data/help/help_status.dart';
import '../../state/help_request_provider.dart';
import '../../theme/status_colors.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/help_call_row.dart';
import '../../widgets/hold_to_confirm.dart';
import '../../widgets/sync_off_notice.dart';
import 'help_request_sheet.dart';
import 'help_status_screen.dart';
import 'help_status_style.dart';

/// "Request help" on Home: a button that must be held, the MDRRMO number under
/// it, and what a request is not. Home shows it only while an earthquake or
/// typhoon alert is active ([AlertStatus.allowsHelpRequest]) and puts it first
/// for an earthquake.
///
/// With no server connection in this build nothing can be sent, so the button
/// gives way to the plain statement and the call stays.
///
/// When no such alert is active ([alertActive] false) the button and the call
/// are gone, but a request still open stays visible, so a resident never
/// loses sight of the status of help they asked for.
class RequestHelpCard extends StatelessWidget {
  const RequestHelpCard({super.key, this.alertActive = true, this.tileProvider});

  /// Whether an earthquake or typhoon alert is active.
  final bool alertActive;

  /// For tests, so no tile is fetched when the form's map opens.
  final TileProvider? tileProvider;

  Future<void> _openForm(BuildContext context) async {
    final sent = await showHelpRequestSheet(context, tileProvider: tileProvider);
    if (sent && context.mounted) _openStatus(context);
  }

  void _openStatus(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => HelpStatusScreen(tileProvider: tileProvider)));
  }

  @override
  Widget build(BuildContext context) {
    final help = context.watch<HelpRequestProvider>();
    final number = mdrrmoHotline(context)?.number;
    final current = help.current;

    if (!alertActive) {
      // Only a request that is not over; a finished one is history.
      if (!help.hasActive) return const SizedBox.shrink();
      return _ActiveRequestTile(
        view: helpStatusView(help.active.first, callNumber: number),
        onTap: () => _openStatus(context),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (help.isOff)
          const SyncOffNotice(
            message: 'Sync is off in this build, so a help request cannot be '
                'sent from this phone. You can still call.',
          )
        else ...[
          if (current != null) ...[
            _ActiveRequestTile(
              view: helpStatusView(current, callNumber: number),
              onTap: () => _openStatus(context),
            ),
            const SizedBox(height: Space.md),
          ],
          HoldToConfirmButton(
            icon: Icons.sos_rounded,
            label: 'Request help',
            hint: 'Press and hold for 2 seconds',
            onCompleted: () => _openForm(context),
            onOpenForm: () => _openForm(context),
          ),
        ],
        const SizedBox(height: Space.md),
        const HelpCallRow(),
      ],
    );
  }
}

/// A request already made: what the server last said, one tap from the full
/// status.
class _ActiveRequestTile extends StatelessWidget {
  const _ActiveRequestTile({required this.view, required this.onTap});

  final HelpStatusView view;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, toneName) = helpStatusStyle(view.kind);
    final tone = StatusColors.of(context).tone(toneName);

    return AppCard(
      onTap: onTap,
      color: tone.background,
      borderColor: tone.foreground,
      semanticLabel: 'Your help request. ${view.spoken}. Opens its status.',
      child: Row(
        children: [
          Icon(icon, color: tone.foreground),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Your help request',
                    style: theme.textTheme.titleSmall
                        ?.copyWith(color: tone.foreground)),
                Text(view.headline,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: tone.foreground)),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: tone.foreground),
        ],
      ),
    );
  }
}
