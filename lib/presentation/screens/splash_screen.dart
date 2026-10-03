import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/area_config.dart';
import '../state/content_provider.dart';
import '../state/geojson_provider.dart';
import '../state/road_status_provider.dart';
import '../state/sync_provider.dart';
import '../theme/tokens.dart';
import 'onboarding_screen.dart';
import 'shell/app_shell.dart';

/// SharedPreferences key that remembers the welcome tour has been seen.
const String kOnboardingDoneKey = 'onboarding_done';

/// The first screen. It shows the logo while the road network and guides load,
/// and moves on as soon as they are ready: a short minimum so it does not
/// flash, and no fake progress or fixed wait.
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    this.minimumShow = const Duration(milliseconds: 900),
    this.giveUpAfter = const Duration(seconds: 30),
  });

  /// The shortest time the splash stays on screen.
  final Duration minimumShow;

  /// How long to wait for the data before offering a retry.
  final Duration giveUpAfter;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  bool _timedOut = false;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    if (!mounted) return;
    setState(() => _timedOut = false);

    final geo = context.read<GeoJsonProvider>();
    final content = context.read<ContentProvider>();
    final minimum = Motion.reduced(context)
        ? const Duration(milliseconds: 300)
        : widget.minimumShow;

    try {
      await Future.wait([
        Future<void>.delayed(minimum),
        _until(geo, () => !geo.isLoading),
        _until(content, () => !content.isLoading),
      ]).timeout(widget.giveUpAfter);
    } on TimeoutException {
      if (mounted) setState(() => _timedOut = true);
      return;
    }
    if (!mounted || _navigated) return;

    // The road graph is loaded now, so persisted road blocks can be reapplied
    // to it before anything reads RoadStatusProvider.
    await context.read<RoadStatusProvider>().loadPersistedStatuses(
          geo.geoService.namedWays,
          edgeIndex: geo.geoService.edgeIndex,
        );
    if (!mounted || _navigated) return;
    _navigated = true;

    // Fetch fresh data from the server without making the resident wait: the
    // app opens on the last good copy and updates itself when this finishes.
    unawaited(context.read<SyncProvider>().sync());

    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final seenTour = prefs.getBool(kOnboardingDoneKey) ?? false;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => seenTour ? const AppShell() : const OnboardingScreen(),
      ),
    );
  }

  /// Completes once [done] is true, checking now and after every change.
  Future<void> _until(Listenable source, bool Function() done) {
    if (done()) return Future.value();
    final completer = Completer<void>();
    void listener() {
      if (done() && !completer.isCompleted) completer.complete();
    }

    source.addListener(listener);
    return completer.future.whenComplete(() => source.removeListener(listener));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final geo = context.watch<GeoJsonProvider>();
    final content = context.watch<ContentProvider>();

    final status = geo.isLoading
        ? 'Loading the road network…'
        : content.isLoading
            ? 'Loading safety guides…'
            : 'Ready';

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(Space.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  label: 'SmartEvac',
                  image: true,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(36),
                    child: Image.asset(
                      'assets/data/smartevaclogo.png',
                      width: 160,
                      height: 160,
                      // Decode at the size it is shown, not the 1254 px file.
                      cacheWidth: 480,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) => Container(
                        width: 160,
                        height: 160,
                        color: scheme.primary,
                        child: Icon(Icons.shield_rounded,
                            size: 80, color: scheme.onPrimary),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Space.xl),
                Text(
                  'Evacuation routes for ${AreaConfig.current.name}',
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: Space.xxl),
                if (_timedOut) ...[
                  Text(
                    'This is taking longer than expected.',
                    style: theme.textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Space.lg),
                  FilledButton(
                    onPressed: _start,
                    child: const Text('Try again'),
                  ),
                ] else ...[
                  SizedBox(
                    width: 200,
                    child: LinearProgressIndicator(
                      // A still bar when animations are off.
                      value: Motion.reduced(context) ? 0.5 : null,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: Space.md),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      status,
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
