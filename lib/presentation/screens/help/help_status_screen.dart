import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' show TileProvider;
import 'package:provider/provider.dart';

import '../../../data/help/help_request.dart';
import '../../../data/help/help_status.dart';
import '../../format.dart';
import '../../state/help_request_provider.dart';
import '../../theme/status_colors.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/help_call_row.dart';
import '../../widgets/page_scroll.dart';
import '../../widgets/state_views.dart';
import '../../widgets/toast.dart';
import 'help_request_sheet.dart';
import 'help_status_style.dart';

/// Where the resident sees what became of the request: what the server last
/// said, in words that never claim more than it did. Asks the server every
/// [HelpRequestProvider.pollEvery] while it is open.
class HelpStatusScreen extends StatefulWidget {
  const HelpStatusScreen({super.key, this.tileProvider});

  /// For tests, so no tile is fetched when the form's map opens.
  final TileProvider? tileProvider;

  @override
  State<HelpStatusScreen> createState() => _HelpStatusScreenState();
}

class _HelpStatusScreenState extends State<HelpStatusScreen>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final help = context.read<HelpRequestProvider>();
    _poll(help);
    _startTimer(help);
  }

  void _startTimer(HelpRequestProvider help) {
    _timer?.cancel();
    _timer = Timer.periodic(help.pollEvery, (_) => _poll(help));
  }

  void _poll(HelpRequestProvider help) => unawaited(help.refreshStatus());

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final help = context.read<HelpRequestProvider>();
    if (state == AppLifecycleState.resumed) {
      _poll(help);
      _startTimer(help);
    } else if (state == AppLifecycleState.paused) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _imOkay() async {
    final help = context.read<HelpRequestProvider>();
    final sure = await showConfirmDialog(
      context,
      icon: Icons.volunteer_activism_rounded,
      title: 'Cancel your help request?',
      message: 'Only do this if you no longer need help. MDRRMO will be told '
          'you are okay.',
      confirmLabel: "I'm okay now",
      cancelLabel: 'Keep request',
    );
    if (!sure || !mounted) return;

    setState(() => _cancelling = true);
    final outcome = await help.cancelActive();
    if (!mounted) return;
    setState(() => _cancelling = false);
    showAppSnack(
      context,
      outcome.message,
      isError: outcome.kind == HelpCancelKind.failed ||
          outcome.kind == HelpCancelKind.offline,
      duration: const Duration(seconds: 8),
    );
    // A request that never left the phone is gone: nothing left to show.
    if (help.current == null && mounted) Navigator.of(context).pop();
  }

  Future<void> _remove(HelpRequestRecord request) async {
    await context.read<HelpRequestProvider>().dismiss(request.requestId);
    if (mounted && context.read<HelpRequestProvider>().current == null) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final help = context.watch<HelpRequestProvider>();
    final request = help.current;
    final number = mdrrmoHotline(context)?.number;

    return Scaffold(
      appBar: AppBar(title: const Text('Your help request')),
      body: request == null
          ? const Center(
              child: EmptyState(
                icon: Icons.volunteer_activism_outlined,
                title: 'No help request',
                message: 'When you ask for help, you will see here what '
                    'became of it.',
              ),
            )
          : PageScroll(
              padding: const EdgeInsets.fromLTRB(
                  Space.gutter, Space.lg, Space.gutter, Space.xxl),
              children: [
                _StatusHero(
                  request: request,
                  view: helpStatusView(request, callNumber: number),
                  online: help.online,
                ),
                const SizedBox(height: Space.lg),
                const HelpCallRow(),
                const SizedBox(height: Space.xl),
                _Details(request: request),
                for (final other in help.requests
                    .where((r) => r.requestId != request.requestId && r.isActive))
                  Padding(
                    padding: const EdgeInsets.only(top: Space.md),
                    child: _EarlierRequest(
                        request: other,
                        view: helpStatusView(other, callNumber: number)),
                  ),
                const SizedBox(height: Space.xl),
                ..._actions(context, help, request),
              ],
            ),
    );
  }

  List<Widget> _actions(
      BuildContext context, HelpRequestProvider help, HelpRequestRecord request) {
    const height = Size(kMinTouch, kPrimaryButtonHeight);
    if (help.hasActive) {
      return [
        OutlinedButton.icon(
          onPressed: _cancelling ? null : _imOkay,
          icon: _cancelling
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.5))
              : const Icon(Icons.volunteer_activism_rounded),
          label: Text(_cancelling ? 'Cancelling…' : "I'm okay now"),
          style: OutlinedButton.styleFrom(minimumSize: height),
        ),
        const SizedBox(height: Space.sm),
        Text(
          'Tap this only if you no longer need help.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ];
    }
    return [
      if (request.rejected && !help.isOff)
        Padding(
          padding: const EdgeInsets.only(bottom: Space.sm),
          child: FilledButton.icon(
            onPressed: () async {
              await help.dismiss(request.requestId);
              if (!context.mounted) return;
              final sent = await showHelpRequestSheet(context,
                  tileProvider: widget.tileProvider);
              if (!sent && context.mounted) Navigator.of(context).maybePop();
            },
            icon: const Icon(Icons.edit_rounded),
            label: const Text('Change it and try again'),
            style: FilledButton.styleFrom(minimumSize: height),
          ),
        ),
      OutlinedButton(
        onPressed: () => _remove(request),
        style: OutlinedButton.styleFrom(minimumSize: height),
        child: const Text('Remove from this phone'),
      ),
    ];
  }
}

/// The state in words and in color, with the icon: the one thing the resident
/// came here to read.
class _StatusHero extends StatelessWidget {
  const _StatusHero({
    required this.request,
    required this.view,
    required this.online,
  });

  final HelpRequestRecord request;
  final HelpStatusView view;
  final bool? online;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, toneName) = helpStatusStyle(view.kind);
    final tone = StatusColors.of(context).tone(toneName);

    final String? freshness;
    if (request.rejected) {
      freshness = null;
    } else if (request.isOnServer) {
      final checked = request.checkedAt;
      freshness = online == false
          ? "Can't reach the server right now. This is the last status we "
              'have${checked == null ? '' : ', checked ${formatWhen(checked)}'}.'
          : (checked == null ? null : 'Checked ${formatWhen(checked)}.');
    } else {
      freshness = online == false
          ? 'No connection right now. It is tried again every 15 seconds '
              'while SmartEvac is open.'
          : 'It is tried again every 15 seconds while SmartEvac is open.';
    }

    return Semantics(
      container: true,
      liveRegion: true,
      label: view.spoken,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration:
            BoxDecoration(color: tone.background, borderRadius: Radii.lgAll),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 32, color: tone.foreground),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Text(
                      view.headline,
                      style: theme.textTheme.titleLarge
                          ?.copyWith(color: tone.foreground),
                    ),
                  ),
                ],
              ),
              if (view.advice != null) ...[
                const SizedBox(height: Space.sm),
                Text(
                  view.advice!,
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(color: tone.foreground),
                ),
              ],
              if (freshness != null) ...[
                const SizedBox(height: Space.md),
                Text(
                  freshness,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: tone.foreground),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.request});

  final HelpRequestRecord request;

  String get _where {
    final coords = '${request.latitude.toStringAsFixed(5)}, '
        '${request.longitude.toStringAsFixed(5)}';
    if (request.manualLocation) return '$coords\nMarked on the map by you';
    final accuracy = request.accuracyM;
    final time = request.fixTime;
    final parts = [
      'GPS',
      if (accuracy != null) 'accurate to ${formatAccuracy(accuracy)}',
      if (time != null) 'fix ${formatWhen(time)}',
    ];
    return '$coords\n${parts.join(', ')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.xs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 96,
                child: Text(label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant)),
              ),
              Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
            ],
          ),
        );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('What you sent', style: theme.textTheme.titleSmall),
          const SizedBox(height: Space.sm),
          row('Problem', request.tag.label),
          row('Where', _where),
          if (request.note != null) row('Note', request.note!),
          if (request.contact != null) row('Contact', request.contact!),
          row('Started', formatWhen(request.createdAt)),
          if (request.receivedAt != null)
            row('Received', formatWhen(request.receivedAt!)),
        ],
      ),
    );
  }
}

/// A second request that is still open, shown small under the main one.
class _EarlierRequest extends StatelessWidget {
  const _EarlierRequest({required this.request, required this.view});

  final HelpRequestRecord request;
  final HelpStatusView view;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, toneName) = helpStatusStyle(view.kind);
    final tone = StatusColors.of(context).tone(toneName);
    return AppCard(
      child: Row(
        children: [
          Icon(icon, color: tone.foreground),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Earlier request (${request.tag.label})',
                    style: theme.textTheme.titleSmall),
                Text(view.headline, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
