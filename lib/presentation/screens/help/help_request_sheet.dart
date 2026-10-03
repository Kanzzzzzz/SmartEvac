import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart' show TileProvider;
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../../data/help/help_request.dart';
import '../../../domain/services/location_service.dart';
import '../../format.dart';
import '../../state/help_request_provider.dart';
import '../../state/user_location_provider.dart';
import '../../theme/status_colors.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_card.dart';
import 'pick_location_screen.dart';

/// Opens the help request form. Resolves to true when a request was saved
/// (and a first send tried), so the caller can show its status.
Future<bool> showHelpRequestSheet(BuildContext context,
    {TileProvider? tileProvider}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => HelpRequestSheet(tileProvider: tileProvider),
  );
  return sent ?? false;
}

/// The words of the notice shown before the first request is sent.
abstract final class HelpPrivacyText {
  static const String title = 'Before you send';
  static const String what = 'Your position and how accurate it is, what you '
      'chose, and the note and contact you add. A random ID made on this '
      'phone. No name and no account.';
  static const String who = 'Janiuay MDRRMO officers, on their dashboard. It '
      'is not public.';
  static const String why = 'So responders can find you and know what to '
      'bring.';
}

/// Shows the privacy notice. True when the resident chose to go on.
Future<bool> showHelpPrivacyNotice(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      Widget item(String heading, String text) => Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(heading, style: theme.textTheme.titleSmall),
                Text(text, style: theme.textTheme.bodyMedium),
              ],
            ),
          );
      return AlertDialog(
        icon: const Icon(Icons.privacy_tip_outlined),
        title: const Text(HelpPrivacyText.title),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              item('What is sent', HelpPrivacyText.what),
              item('Who sees it', HelpPrivacyText.who),
              item('Why', HelpPrivacyText.why),
            ],
          ),
        ),
        actionsOverflowDirection: VerticalDirection.down,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Send request'),
          ),
        ],
      );
    },
  );
  return ok ?? false;
}

/// A fix older than this, or rougher than [_roughMeters], gets a warning.
const Duration _staleAfter = Duration(minutes: 2);
const double _roughMeters = 100;

class HelpRequestSheet extends StatefulWidget {
  const HelpRequestSheet({super.key, this.tileProvider});

  final TileProvider? tileProvider;

  @override
  State<HelpRequestSheet> createState() => _HelpRequestSheetState();
}

class _HelpRequestSheetState extends State<HelpRequestSheet> {
  final _note = TextEditingController();
  final _contact = TextEditingController();

  HelpTag? _tag;
  HelpLocation? _location;
  bool _searching = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  @override
  void dispose() {
    _note.dispose();
    _contact.dispose();
    super.dispose();
  }

  /// Reads the GPS. Never fills in a position the phone did not report.
  Future<void> _locate({bool requestPermission = true}) async {
    if (!mounted) return;
    setState(() => _searching = true);
    final fix = await context
        .read<UserLocationProvider>()
        .readGpsFix(requestPermission: requestPermission);
    if (!mounted) return;
    setState(() {
      _searching = false;
      if (fix != null) {
        _location = HelpLocation(
          latitude: fix.position.latitude,
          longitude: fix.position.longitude,
          accuracyM: fix.accuracyM,
          fixTime: fix.time,
        );
      } else if (_location?.manual != true) {
        _location = null;
      }
    });
  }

  Future<void> _markOnMap() async {
    final point = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) => PickLocationScreen(
          initial: _location == null
              ? null
              : LatLng(_location!.latitude, _location!.longitude),
          tileProvider: widget.tileProvider,
        ),
      ),
    );
    if (point == null || !mounted) return;
    setState(() {
      _location = HelpLocation(
        latitude: point.latitude,
        longitude: point.longitude,
        manual: true,
      );
    });
  }

  bool get _insideJaniuay {
    final l = _location;
    return l != null && HelpExtent.contains(l.latitude, l.longitude);
  }

  bool get _canSend =>
      !_sending && _tag != null && _location != null && _insideJaniuay;

  Future<void> _send() async {
    final tag = _tag;
    final location = _location;
    if (tag == null || location == null) return;
    final help = context.read<HelpRequestProvider>();

    if (!await help.privacyAcknowledged()) {
      if (!mounted) return;
      if (!await showHelpPrivacyNotice(context)) return;
      await help.acknowledgePrivacy();
    }
    if (!mounted) return;

    setState(() => _sending = true);
    HapticFeedback.mediumImpact();
    try {
      await help.submit(HelpDraft(
        tag: tag,
        location: location,
        note: _note.text,
        contact: _contact.text,
      ));
      if (mounted) Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  static IconData _tagIcon(HelpTag tag) => switch (tag) {
        HelpTag.trapped => Icons.lock_rounded,
        HelpTag.injured => Icons.healing_rounded,
        HelpTag.stranded => Icons.directions_walk_rounded,
        HelpTag.other => Icons.more_horiz_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final insets = MediaQuery.viewInsetsOf(context);

    String? missing;
    if (_tag == null) {
      missing = 'Choose what is happening.';
    } else if (_location == null) {
      missing = _searching
          ? 'Waiting for your position.'
          : 'Mark where you are on the map to send.';
    } else if (!_insideJaniuay) {
      missing = 'This position is outside Janiuay. Mark the right spot on the '
          'map.';
    }

    return Padding(
      padding: EdgeInsets.only(bottom: insets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, 0, Space.gutter, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text('Request help', style: theme.textTheme.headlineSmall),
            ),
            const SizedBox(height: Space.xs),
            Text(
              'Tell MDRRMO what is happening and where you are.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: Space.lg),
            Text('What is happening?', style: theme.textTheme.titleSmall),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final tag in HelpTag.values)
                  ChoiceChip(
                    avatar: Icon(_tagIcon(tag), size: 20),
                    label: Text(tag.label),
                    selected: _tag == tag,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _tag = tag),
                  ),
              ],
            ),
            const SizedBox(height: Space.lg),
            TextField(
              controller: _note,
              maxLength: kHelpNoteMax,
              maxLines: 3,
              minLines: 2,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: [LengthLimitingTextInputFormatter(kHelpNoteMax)],
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                helperText: 'Anything responders should know',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: _contact,
              maxLength: kHelpContactMax,
              inputFormatters: [
                LengthLimitingTextInputFormatter(kHelpContactMax)
              ],
              decoration: const InputDecoration(
                labelText: 'Contact (optional)',
                helperText: 'A number or name to reach you',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: Space.md),
            _LocationPanel(
              location: _location,
              searching: _searching,
              insideJaniuay: _location == null || _insideJaniuay,
              onRefresh: () => _locate(),
              onMarkOnMap: _markOnMap,
            ),
            const SizedBox(height: Space.lg),
            FilledButton.icon(
              onPressed: _canSend ? _send : null,
              icon: _sending
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: scheme.onPrimary,
                      ),
                    )
                  : const Icon(Icons.send_rounded),
              label: Text(_sending ? 'Sending…' : 'Send request'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(kMinTouch, kPrimaryButtonHeight),
              ),
            ),
            if (missing != null && !_sending) ...[
              const SizedBox(height: Space.sm),
              Text(
                missing,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Where the request will say the resident is, and how the phone knows.
class _LocationPanel extends StatelessWidget {
  const _LocationPanel({
    required this.location,
    required this.searching,
    required this.insideJaniuay,
    required this.onRefresh,
    required this.onMarkOnMap,
  });

  final HelpLocation? location;
  final bool searching;
  final bool insideJaniuay;
  final VoidCallback onRefresh;
  final VoidCallback onMarkOnMap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final warning = StatusColors.of(context).tone(StatusTone.warning);
    final gps = context.watch<UserLocationProvider>();
    final loc = location;

    final IconData icon;
    final String title;
    final List<String> lines = [];
    final actions = <Widget>[];

    if (searching && loc == null) {
      return AppCard(
        child: Row(
          children: [
            const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 3)),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text('Finding your position…',
                  style: theme.textTheme.bodyLarge),
            ),
          ],
        ),
      );
    }

    if (loc == null) {
      icon = Icons.location_off_rounded;
      title = 'No GPS position';
      final (reason, actionLabel, action) = switch (gps.status) {
        LocationStatus.permissionDenied => (
            'Location is not allowed for SmartEvac yet.',
            'Allow location',
            onRefresh, // asks for permission, then reads the position
          ),
        LocationStatus.permissionBlocked => (
            'Location is blocked for SmartEvac. You can allow it in Settings.',
            'Open settings',
            gps.openSettings,
          ),
        LocationStatus.serviceOff => (
            'Location is turned off on this phone.',
            'Turn on',
            gps.openLocationSettings,
          ),
        _ => (
            'The phone could not find a position (no signal, or still '
                'searching).',
            'Try again',
            onRefresh,
          ),
      };
      lines
        ..add(reason)
        ..add('Tap the map to say where you are. It is sent marked as a '
            'manual position.');
      actions
        ..add(FilledButton.tonalIcon(
          onPressed: onMarkOnMap,
          icon: const Icon(Icons.touch_app_rounded),
          label: const Text('Mark on the map'),
        ))
        ..add(TextButton(
          onPressed: () => action(),
          child: Text(actionLabel),
        ));
    } else if (loc.manual) {
      icon = Icons.person_pin_circle_rounded;
      title = 'Marked on the map';
      lines.add('You marked this spot yourself. It is sent as a manual '
          'position.');
      actions
        ..add(TextButton(onPressed: onMarkOnMap, child: const Text('Change')))
        ..add(TextButton(
            onPressed: searching ? null : onRefresh,
            child: const Text('Use GPS instead')));
    } else {
      icon = Icons.gps_fixed_rounded;
      title = 'GPS position';
      final accuracy = loc.accuracyM;
      final time = loc.fixTime;
      final age = time == null ? null : DateTime.now().difference(time);
      lines.add([
        accuracy == null
            ? 'Accuracy unknown'
            : 'Accurate to ${formatAccuracy(accuracy)}',
        age == null ? 'time of fix unknown' : 'fix ${formatFixAge(age)}',
      ].join(' · '));
      final rough = accuracy != null && accuracy > _roughMeters;
      final stale = age != null && age > _staleAfter;
      if (rough || stale) {
        lines.add('This position may be ${stale ? 'out of date' : 'rough'}. '
            'Refresh it, or mark the spot on the map.');
      }
      actions
        ..add(TextButton(
            onPressed: searching ? null : onRefresh,
            child: const Text('Refresh')))
        ..add(TextButton(
            onPressed: onMarkOnMap, child: const Text('Mark on map instead')));
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: scheme.primary),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(title, style: theme.textTheme.titleSmall),
              ),
            ],
          ),
          const SizedBox(height: Space.xs),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text(line, style: theme.textTheme.bodyMedium),
            ),
          if (!insideJaniuay)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: warning.background,
                  borderRadius: Radii.mdAll,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(Space.md),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber_rounded,
                          color: warning.foreground),
                      const SizedBox(width: Space.sm),
                      Expanded(
                        child: Text(
                          'This position is outside Janiuay, where help '
                          'requests can be answered.',
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(color: warning.foreground),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            children: actions,
          ),
        ],
      ),
    );
  }
}
