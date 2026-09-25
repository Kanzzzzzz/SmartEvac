import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/services/location_service.dart';
import '../state/user_location_provider.dart';
import '../theme/tokens.dart';
import 'shell/app_shell.dart';
import 'splash_screen.dart' show kOnboardingDoneKey;

class _Slide {
  const _Slide({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;
}

const List<_Slide> _slides = [
  _Slide(
    icon: Icons.shield_rounded,
    title: 'Find shelter fast',
    body: 'One tap finds the nearest open evacuation center in the town '
        'proper and shows you the way there.',
  ),
  _Slide(
    icon: Icons.wifi_off_rounded,
    title: 'Works with weak signal',
    body: 'Roads and routes are stored on your phone. Only the map pictures '
        'need internet.',
  ),
  _Slide(
    icon: Icons.alt_route_rounded,
    title: 'Avoids what is closed',
    body: 'Routes steer around roads marked closed, and skip centers that are '
        'full or closed.',
  ),
];

/// A short welcome: three ideas and a plain explanation of why the app asks for
/// location. Swipe or tap Next; Skip is always there until the last page.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _controller = PageController();
  int _page = 0;
  bool _askingLocation = false;

  int get _pageCount => _slides.length + 1; // the last page is location
  bool get _isLast => _page == _pageCount - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    HapticFeedback.selectionClick();
    if (_isLast) {
      _finish();
      return;
    }
    _controller.nextPage(
      duration: Motion.of(context, Motion.base),
      curve: Motion.enter,
    );
  }

  Future<void> _finish() async {
    final navigator = Navigator.of(context);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kOnboardingDoneKey, true);
    navigator.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const AppShell()),
    );
  }

  Future<void> _allowLocation() async {
    final location = context.read<UserLocationProvider>();
    setState(() => _askingLocation = true);
    await location.refresh(requestPermission: true, readPosition: false);
    if (!mounted) return;
    setState(() => _askingLocation = false);
    location.refresh(); // read the position in the background
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = context.watch<UserLocationProvider>().status;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                height: kMinTouch + Space.sm,
                child: _isLast
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(right: Space.sm),
                        child: TextButton(
                          onPressed: _finish,
                          child: const Text('Skip'),
                        ),
                      ),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _controller,
                onPageChanged: (i) => setState(() => _page = i),
                children: [
                  for (final slide in _slides)
                    _SlidePage(
                      icon: slide.icon,
                      title: slide.title,
                      body: slide.body,
                    ),
                  _SlidePage(
                    icon: Icons.my_location_rounded,
                    title: 'Your location stays on this phone',
                    body: 'SmartEvac uses it to find the closest center and to '
                        'show where you are. It is not sent anywhere.',
                    extra: _LocationChoice(
                      status: status,
                      busy: _askingLocation,
                      onAllow: _allowLocation,
                    ),
                  ),
                ],
              ),
            ),
            Semantics(
              label: 'Page ${_page + 1} of $_pageCount',
              excludeSemantics: true,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _pageCount; i++)
                    AnimatedContainer(
                      duration: Motion.of(context, Motion.base),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _page ? 28 : 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: i == _page
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Space.xl),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _next,
                  child: Text(_isLast ? 'Get started' : 'Next'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlidePage extends StatelessWidget {
  const _SlidePage({
    required this.icon,
    required this.title,
    required this.body,
    this.extra,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: Space.xl, vertical: Space.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(icon,
                            size: 60, color: scheme.onPrimaryContainer),
                      ),
                    ),
                    const SizedBox(height: Space.xl),
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: theme.textTheme.headlineSmall,
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: Space.md),
                    Text(
                      body,
                      style: theme.textTheme.bodyLarge,
                      textAlign: TextAlign.center,
                    ),
                    if (extra != null) ...[
                      const SizedBox(height: Space.xl),
                      extra!,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The location question, with the answer shown once it is given.
class _LocationChoice extends StatelessWidget {
  const _LocationChoice({
    required this.status,
    required this.busy,
    required this.onAllow,
  });

  final LocationStatus status;
  final bool busy;
  final VoidCallback onAllow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final allowed = status == LocationStatus.ready ||
        status == LocationStatus.unavailable;
    if (allowed) {
      return Semantics(
        liveRegion: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_rounded, color: scheme.primary),
            const SizedBox(width: Space.sm),
            Text('Location is on', style: theme.textTheme.titleSmall),
          ],
        ),
      );
    }
    if (status == LocationStatus.serviceOff) {
      return Text(
        'Location is turned off on your phone. You can turn it on later, or '
        'set your position on the map.',
        style: theme.textTheme.bodyMedium
            ?.copyWith(color: scheme.onSurfaceVariant),
        textAlign: TextAlign.center,
      );
    }
    if (status == LocationStatus.permissionBlocked) {
      return Text(
        'Location is blocked. You can allow it later in your phone\'s '
        'settings, or set your position on the map.',
        style: theme.textTheme.bodyMedium
            ?.copyWith(color: scheme.onSurfaceVariant),
        textAlign: TextAlign.center,
      );
    }
    return Column(
      children: [
        OutlinedButton.icon(
          onPressed: busy ? null : onAllow,
          icon: busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : const Icon(Icons.my_location_rounded),
          label: const Text('Allow location'),
        ),
        const SizedBox(height: Space.sm),
        Text(
          'You can skip this and set your position on the map instead.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
