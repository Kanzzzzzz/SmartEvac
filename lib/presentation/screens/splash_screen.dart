import 'dart:math' as math;
import 'package:evacuation_app/data/sources/geojson_service.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'home_screen.dart';
import 'onboarding_screen.dart';

// ════════════════════════════════════════════════════════════
//  SMARTEVAC — splash_screen.dart
//  Standalone SplashScreen widget + painters + design tokens
// ════════════════════════════════════════════════════════════

// ─────────────────────────────────────────
//  DESIGN TOKENS
// ─────────────────────────────────────────
class EvacColors {
  static const deepNavy    = Color(0xFF080D1A);
  static const navyMid     = Color(0xFF0D1525);
  static const navySurface = Color(0xFF121E36);
  static const navyCard    = Color(0xFF162240);
  static const cyan        = Color(0xFF00D4FF);
  static const cyanDim     = Color(0xFF0099BB);
  static const cyanGlow    = Color(0x3300D4FF);
  static const cyanFaint   = Color(0x1100D4FF);
  static const amber       = Color(0xFFFFB020);
  static const amberGlow   = Color(0x33FFB020);
  static const white       = Color(0xFFFFFFFF);
  static const whiteHigh   = Color(0xF0FFFFFF);
  static const whiteMid    = Color(0x99FFFFFF);
  static const whiteLow    = Color(0x44FFFFFF);
  static const borderFaint = Color(0x18FFFFFF);
}

// ─────────────────────────────────────────
//  SPLASH SCREEN
// ─────────────────────────────────────────
class SplashScreen extends StatefulWidget {
  /// Called when the splash finishes loading (~3.5s).
  /// Typically used to push the next route:
  ///   onComplete: () => Navigator.pushReplacement(context, ...)
  final VoidCallback? onComplete;

  const SplashScreen({super.key, this.onComplete});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {

  static const _kOnboardingDoneKey = 'onboarding_done';
  bool _navigated = false;

  late final AnimationController _graphCtrl;
  late final AnimationController _entryCtrl;
  late final AnimationController _pulseCtrl;
  late final AnimationController _scanCtrl;
  late final AnimationController _progressCtrl;

  late final Animation<double> _logoScale;
  late final Animation<double> _logoFade;
  late final Animation<double> _wordmarkFade;
  late final Animation<Offset> _wordmarkSlide;
  late final Animation<double> _subtitleFade;
  late final Animation<Offset> _subtitleSlide;
  late final Animation<double> _badgeFade;
  late final Animation<double> _progressFade;
  late final Animation<double> _versionFade;

  @override
  void initState() {
    super.initState();

    _graphCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 2200))
      ..forward();

    _pulseCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 2400))
      ..repeat(reverse: true);

    _scanCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 3000))
      ..repeat();

    _progressCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 2800));

    _entryCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 2000));

    // ── Staggered entry animations ──────────────
    _logoScale = Tween<double>(begin: 0.6, end: 1.0).animate(
      CurvedAnimation(
          parent: _entryCtrl,
          curve: const Interval(0.0, 0.4, curve: Curves.elasticOut)));

    _logoFade = CurvedAnimation(
        parent: _entryCtrl,
        curve: const Interval(0.0, 0.35, curve: Curves.easeOut));

    _wordmarkFade = CurvedAnimation(
        parent: _entryCtrl,
        curve: const Interval(0.25, 0.55, curve: Curves.easeOut));

    _wordmarkSlide = Tween<Offset>(
            begin: const Offset(0, 0.4), end: Offset.zero)
        .animate(CurvedAnimation(
            parent: _entryCtrl,
            curve: const Interval(0.25, 0.60, curve: Curves.easeOutCubic)));

    _subtitleFade = CurvedAnimation(
        parent: _entryCtrl,
        curve: const Interval(0.45, 0.70, curve: Curves.easeOut));

    _subtitleSlide = Tween<Offset>(
            begin: const Offset(0, 0.3), end: Offset.zero)
        .animate(CurvedAnimation(
            parent: _entryCtrl,
            curve: const Interval(0.45, 0.70, curve: Curves.easeOutCubic)));

    _badgeFade = CurvedAnimation(
        parent: _entryCtrl,
        curve: const Interval(0.60, 0.80, curve: Curves.easeOut));

    _progressFade = CurvedAnimation(
        parent: _entryCtrl,
        curve: const Interval(0.70, 0.90, curve: Curves.easeOut));

    _versionFade = CurvedAnimation(
        parent: _entryCtrl,
        curve: const Interval(0.85, 1.0, curve: Curves.easeOut));

    _bootstrap();

    // Delay entry until graph has started drawing
    Future.delayed(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      _entryCtrl.forward();
      _progressCtrl.forward();
    });

  }

  Future<void> _bootstrap() async {
    final minSplash = Future<void>.delayed(const Duration(milliseconds: 3600));

    // Load required offline data.
    final geoService = GeoJsonService();
    await geoService.loadJaniuayData();

    // Ensure the splash animation has time to play.
    await minSplash;

    if (!mounted || _navigated) return;
    _navigated = true;

    if (widget.onComplete != null) {
      widget.onComplete!.call();
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final done = prefs.getBool(_kOnboardingDoneKey) ?? false;

    if (done) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
      return;
    }

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => OnboardingScreen(
          onComplete: (ctx) async {
            final p = await SharedPreferences.getInstance();
            await p.setBool(_kOnboardingDoneKey, true);
            Navigator.of(ctx).pushReplacement(
              MaterialPageRoute(builder: (_) => const HomeScreen()),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _graphCtrl.dispose();
    _entryCtrl.dispose();
    _pulseCtrl.dispose();
    _scanCtrl.dispose();
    _progressCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: EvacColors.deepNavy,
      body: Stack(
        children: [
          // ── Layer 0: Animated node graph ────────
          Positioned.fill(
            child: AnimatedBuilder(
              animation: Listenable.merge([_graphCtrl, _scanCtrl]),
              builder: (_, __) => CustomPaint(
                painter: _NodeGraphPainter(
                  progress: _graphCtrl.value,
                  scanProgress: _scanCtrl.value,
                ),
              ),
            ),
          ),

          // ── Layer 1: Vertical vignette ───────────
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    EvacColors.deepNavy.withValues(alpha: 0.35),
                    EvacColors.deepNavy.withValues(alpha: 0.0),
                    EvacColors.deepNavy.withValues(alpha: 0.0),
                    EvacColors.deepNavy.withValues(alpha: 0.65),
                    EvacColors.deepNavy,
                  ],
                  stops: const [0.0, 0.18, 0.55, 0.80, 1.0],
                ),
              ),
            ),
          ),

          // ── Layer 2: Cyan center bloom ───────────
          Positioned(
            left: size.width / 2 - 170,
            top: size.height * 0.26,
            child: AnimatedBuilder(
              animation: _pulseCtrl,
              builder: (_, __) => Container(
                width: 340,
                height: 340,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      EvacColors.cyan
                          .withValues(alpha: 0.09 + _pulseCtrl.value * 0.06),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ── Layer 3: Main UI ─────────────────────
          SafeArea(
            child: Column(
              children: [
                _buildTopBar(),
                const Spacer(flex: 2),
                _buildLogoLockup(),
                const Spacer(flex: 1),
                _buildWordmark(),
                const SizedBox(height: 10),
                _buildSubtitle(),
                const SizedBox(height: 26),
                _buildUniversityBadge(),
                const Spacer(flex: 3),
                _buildProgressSection(),
                const SizedBox(height: 28),
                _buildVersionBadge(),
                const SizedBox(height: 22),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────
  Widget _buildTopBar() {
    return FadeTransition(
      opacity: _versionFade,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Offline mode indicator
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: EvacColors.navyCard,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: EvacColors.borderFaint),
              ),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                        shape: BoxShape.circle, color: EvacColors.amber),
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'OFFLINE MODE',
                    style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.3,
                        color: EvacColors.amber),
                  ),
                ],
              ),
            ),
            const Icon(Icons.signal_wifi_off_rounded,
                color: EvacColors.whiteLow, size: 16),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────
  Widget _buildLogoLockup() {
    return AnimatedBuilder(
      animation: Listenable.merge([_pulseCtrl, _entryCtrl]),
      builder: (_, child) {
        final p = _pulseCtrl.value;
        return FadeTransition(
          opacity: _logoFade,
          child: ScaleTransition(
            scale: _logoScale,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Outermost breathing ring
                Container(
                  width: 130 + p * 18,
                  height: 130 + p * 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        color:
                            EvacColors.cyan.withValues(alpha: 0.06 + p * 0.05),
                        width: 1),
                  ),
                ),
                // Mid ring
                Container(
                  width: 110 + p * 10,
                  height: 110 + p * 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        color:
                            EvacColors.cyan.withValues(alpha: 0.13 + p * 0.07),
                        width: 1),
                  ),
                ),
                // Inner solid ring
                Container(
                  width: 92,
                  height: 92,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: EvacColors.cyan.withValues(alpha: 0.28),
                        width: 1),
                  ),
                ),
                // Logo circle
                Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(
                    color: EvacColors.navySurface,
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: EvacColors.cyan.withValues(alpha: 0.50),
                        width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: EvacColors.cyan
                            .withValues(alpha: 0.20 + p * 0.10),
                        blurRadius: 32,
                        spreadRadius: 2,
                      ),
                      BoxShadow(
                        color: EvacColors.deepNavy.withValues(alpha: 0.5),
                        blurRadius: 8,
                        spreadRadius: -2,
                      ),
                    ],
                  ),
                  child: CustomPaint(painter: _ShieldRoutePainter()),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ─────────────────────────────────────────
  Widget _buildWordmark() {
    return FadeTransition(
      opacity: _wordmarkFade,
      child: SlideTransition(
        position: _wordmarkSlide,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: const [
            Text(
              'Smart',
              style: TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w300,
                  color: EvacColors.whiteHigh,
                  letterSpacing: -0.6,
                  height: 1.0),
            ),
            Text(
              'Evac',
              style: TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w800,
                  color: EvacColors.cyan,
                  letterSpacing: -0.6,
                  height: 1.0),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────
  Widget _buildSubtitle() {
    return FadeTransition(
      opacity: _subtitleFade,
      child: SlideTransition(
        position: _subtitleSlide,
        child: const Text(
          'INTELLIGENT EVACUATION ROUTE MAPPING',
          style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: EvacColors.whiteMid,
              letterSpacing: 2.8),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────
  Widget _buildUniversityBadge() {
    return FadeTransition(
      opacity: _badgeFade,
      child: Container(
        padding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        decoration: BoxDecoration(
          color: EvacColors.cyanFaint,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
              color: EvacColors.cyan.withValues(alpha: 0.18), width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.account_balance_rounded,
                color: EvacColors.cyan.withValues(alpha: 0.65), size: 11),
            const SizedBox(width: 7),
            const Text(
              'WEST VISAYAS STATE UNIVERSITY',
              style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: EvacColors.cyan,
                  letterSpacing: 1.2),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────
  Widget _buildProgressSection() {
    return FadeTransition(
      opacity: _progressFade,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 52),
        child: Column(
          children: [
            // Progress track
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: Container(
                height: 2,
                color: EvacColors.whiteLow,
                child: AnimatedBuilder(
                  animation: _progressCtrl,
                  builder: (_, __) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: _progressCtrl.value,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [EvacColors.cyanDim, EvacColors.cyan],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 12),

            // Dynamic status label
            AnimatedBuilder(
              animation: _progressCtrl,
              builder: (_, __) {
                final pct = (_progressCtrl.value * 100).toInt();
                String msg = 'Initializing system…';
                if (pct > 20) msg = 'Loading floor plans…';
                if (pct > 50) msg = 'Building route graph…';
                if (pct > 78) msg = 'Verifying exit nodes…';
                if (pct > 92) msg = 'Ready.';
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      msg,
                      style: const TextStyle(
                          fontSize: 11,
                          color: EvacColors.whiteMid,
                          letterSpacing: 0.8),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '$pct%',
                      style: const TextStyle(
                          fontSize: 11,
                          color: EvacColors.cyan,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────
  Widget _buildVersionBadge() {
    return FadeTransition(
      opacity: _versionFade,
      child: const Text(
        'v1.0.0  ·  BUILD 2025',
        style: TextStyle(
            fontSize: 10,
            color: EvacColors.whiteLow,
            letterSpacing: 1.5),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  PAINTER: Animated node-graph background
// ═══════════════════════════════════════════════════════════
class _NodeGraphPainter extends CustomPainter {
  final double progress;
  final double scanProgress;

  _NodeGraphPainter({required this.progress, required this.scanProgress});

  static const _nodes = [
    Offset(0.08, 0.12), Offset(0.28, 0.08), Offset(0.55, 0.06),
    Offset(0.82, 0.10), Offset(0.95, 0.20),
    Offset(0.05, 0.32), Offset(0.22, 0.30), Offset(0.45, 0.28),
    Offset(0.68, 0.26), Offset(0.90, 0.38),
    Offset(0.12, 0.52), Offset(0.35, 0.50), Offset(0.60, 0.48),
    Offset(0.80, 0.55), Offset(0.96, 0.60),
    Offset(0.08, 0.70), Offset(0.28, 0.72), Offset(0.50, 0.68),
    Offset(0.72, 0.75), Offset(0.90, 0.78),
    Offset(0.18, 0.88), Offset(0.42, 0.90), Offset(0.65, 0.86),
    Offset(0.85, 0.92),
  ];

  static const _edges = [
    [0,1],[1,2],[2,3],[3,4],[0,5],[1,6],[2,7],[3,8],[4,9],
    [5,6],[6,7],[7,8],[8,9],[5,10],[6,11],[7,12],[8,13],[9,14],
    [10,11],[11,12],[12,13],[13,14],[10,15],[11,16],[12,17],
    [13,18],[14,19],[15,16],[16,17],[17,18],[18,19],[15,20],
    [16,21],[17,22],[18,23],[20,21],[21,22],[22,23],
    [1,7],[7,13],[13,18],[6,12],[2,8],
  ];

  static const _routeNodes = [20, 15, 10, 5, 6, 7, 12, 13, 14];

  @override
  void paint(Canvas canvas, Size size) {
    final edgeProg  = (progress * 1.4).clamp(0.0, 1.0);
    final nodeProg  = ((progress - 0.3) * 1.8).clamp(0.0, 1.0);
    final routeProg = ((progress - 0.7) * 3.0).clamp(0.0, 1.0);

    final px = _nodes
        .map((n) => Offset(n.dx * size.width, n.dy * size.height))
        .toList();

    // ── Edges ──────────────────────────────
    final edgePaint = Paint()
      ..color = EvacColors.whiteLow
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;

    final visibleCount = (edgeProg * _edges.length).floor();
    for (int i = 0; i < visibleCount && i < _edges.length; i++) {
      canvas.drawLine(px[_edges[i][0]], px[_edges[i][1]], edgePaint);
    }
    // Partial last edge
    if (visibleCount < _edges.length) {
      final frac = (edgeProg * _edges.length) - visibleCount;
      final a = px[_edges[visibleCount][0]];
      final b = px[_edges[visibleCount][1]];
      canvas.drawLine(a, Offset.lerp(a, b, frac)!, edgePaint);
    }

    // ── Active evacuation route (cyan) ──────
    if (routeProg > 0) {
      final routePaint = Paint()
        ..color = EvacColors.cyan.withValues(alpha: 0.55)
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke;
      final rLen = _routeNodes.length - 1;
      final rv = (routeProg * rLen).clamp(0.0, rLen.toDouble());
      for (int i = 0; i < rv.floor() && i < rLen; i++) {
        canvas.drawLine(
            px[_routeNodes[i]], px[_routeNodes[i + 1]], routePaint);
      }
      if (rv < rLen) {
        final i = rv.floor();
        final a = px[_routeNodes[i]];
        final b = px[_routeNodes[i + 1]];
        canvas.drawLine(a, Offset.lerp(a, b, rv - i)!, routePaint);
      }
    }

    // ── Nodes ───────────────────────────────
    if (nodeProg > 0) {
      for (int i = 0; i < _nodes.length; i++) {
        final t = (nodeProg * _nodes.length - i).clamp(0.0, 1.0);
        if (t <= 0) continue;
        final isRoute = _routeNodes.contains(i);
        final isExit  = (i == _routeNodes.last);
        // Glow halo
        if (isRoute || isExit) {
          canvas.drawCircle(
            px[i],
            isExit ? 12.0 : 8.0,
            Paint()
              ..color = (isExit ? EvacColors.amber : EvacColors.cyan)
                  .withValues(alpha: t * 0.09),
          );
        }
        // Dot
        canvas.drawCircle(
          px[i],
          isExit ? 5.0 : isRoute ? 3.2 : 1.8,
          Paint()
            ..color = isExit
                ? EvacColors.amber.withValues(alpha: t)
                : isRoute
                    ? EvacColors.cyan.withValues(alpha: t * 0.9)
                    : EvacColors.whiteLow.withValues(alpha: t * 0.55),
        );
      }
    }

    // ── Scan sweep line ──────────────────────
    final scanY = size.height * scanProgress;
    canvas.drawRect(
      Rect.fromLTWH(0, scanY - 22, size.width, 44),
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            EvacColors.cyan.withValues(alpha: 0.035),
            EvacColors.cyan.withValues(alpha: 0.06),
            EvacColors.cyan.withValues(alpha: 0.035),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, scanY - 22, size.width, 44)),
    );
  }

  @override
  bool shouldRepaint(_NodeGraphPainter old) =>
      old.progress != progress || old.scanProgress != scanProgress;
}

// ═══════════════════════════════════════════════════════════
//  PAINTER: Logo icon — route path + start node + exit diamond
// ═══════════════════════════════════════════════════════════
class _ShieldRoutePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r  = math.min(cx, cy);

    // Route path
    canvas.drawPath(
      Path()
        ..moveTo(cx - r * 0.48, cy + r * 0.30)
        ..lineTo(cx - r * 0.48, cy - r * 0.05)
        ..lineTo(cx - r * 0.10, cy - r * 0.05)
        ..lineTo(cx - r * 0.10, cy - r * 0.38)
        ..lineTo(cx + r * 0.30, cy - r * 0.38)
        ..lineTo(cx + r * 0.30, cy - r * 0.05),
      Paint()
        ..color = EvacColors.cyan
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );

    // Start node (white dot)
    canvas.drawCircle(
      Offset(cx - r * 0.48, cy + r * 0.30),
      3.5,
      Paint()..color = EvacColors.whiteMid,
    );

    // Exit diamond (amber)
    final ex = cx + r * 0.30;
    final ey = cy - r * 0.05;
    const ds = 5.0;
    canvas.drawPath(
      Path()
        ..moveTo(ex, ey - ds)
        ..lineTo(ex + ds, ey)
        ..lineTo(ex, ey + ds)
        ..lineTo(ex - ds, ey)
        ..close(),
      Paint()
        ..color = EvacColors.amber
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(_ShieldRoutePainter old) => false;
}