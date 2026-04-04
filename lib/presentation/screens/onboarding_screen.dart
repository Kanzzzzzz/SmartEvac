import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_screen.dart';

// ════════════════════════════════════════════════════════════
//  SMARTEVAC — onboarding_screen.dart
//  3-slide onboarding for Janiuay MDRRMO SmartEvac
//
//  Slide 1 — Works Without Signal   (offline-first value prop)
//  Slide 2 — Routes Around Danger   (dynamic rerouting / A*)
//  Slide 3 — Linked to MDRRMO       (admin + community trust)
// ════════════════════════════════════════════════════════════

// ─────────────────────────────────────────
//  RE-EXPORT DESIGN TOKENS
//  (same EvacColors from splash_screen.dart)
// ─────────────────────────────────────────
class EvacColors {
  static const deepNavy    = Color(0xFF080D1A);
  static const navyMid     = Color(0xFF0D1525);
  static const navySurface = Color(0xFF121E36);
  static const navyCard    = Color(0xFF162240);
  static const cyan        = Color(0xFF00D4FF);
  static const cyanDim     = Color(0xFF0099BB);
  static const cyanFaint   = Color(0x1100D4FF);
  static const amber       = Color(0xFFFFB020);
  static const amberFaint  = Color(0x11FFB020);
  static const emerald     = Color(0xFF10B981);
  static const emeraldFaint= Color(0x1110B981);
  static const danger      = Color(0xFFFF4444);
  static const dangerFaint = Color(0x11FF4444);
  static const whiteHigh   = Color(0xF0FFFFFF);
  static const whiteMid    = Color(0x99FFFFFF);
  static const whiteLow    = Color(0x44FFFFFF);
  static const borderFaint = Color(0x18FFFFFF);
  static const borderLow   = Color(0x28FFFFFF);
}

// ─────────────────────────────────────────
//  ONBOARDING DATA MODEL
// ─────────────────────────────────────────
class _OnboardSlide {
  final String tag;          // e.g. "01 / OFFLINE FIRST"
  final String headline;     // large display text
  final String subhead;      // single bold line below headline
  final String body;         // descriptive paragraph
  final Color  accent;       // per-slide tint
  final CustomPainter Function() painterBuilder;

  const _OnboardSlide({
    required this.tag,
    required this.headline,
    required this.subhead,
    required this.body,
    required this.accent,
    required this.painterBuilder,
  });
}

// ─────────────────────────────────────────
//  ONBOARDING SCREEN
// ─────────────────────────────────────────
class OnboardingScreen extends StatefulWidget {
  /// Called when user taps "Enter SmartEvac" on the last slide.
  /// Passes the BuildContext for navigation.
  final void Function(BuildContext)? onComplete;

  const OnboardingScreen({super.key, this.onComplete});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with TickerProviderStateMixin {

  static const _kOnboardingDoneKey = 'onboarding_done';
  int _current = 0;

  // Per-page entry controller — reset on each page change
  late AnimationController _entryCtrl;
  late Animation<double>   _tagFade;
  late Animation<Offset>   _tagSlide;
  late Animation<double>   _illustrationFade;
  late Animation<double>   _illustrationScale;
  late Animation<double>   _headlineFade;
  late Animation<Offset>   _headlineSlide;
  late Animation<double>   _bodyFade;
  late Animation<Offset>   _bodySlide;
  late Animation<double>   _btnFade;

  // Ambient pulse (continuous)
  late AnimationController _pulseCtrl;
  // Illustration draw-on (restarted on page change)
  late AnimationController _drawCtrl;

  late final List<_OnboardSlide> _slides;

  @override
  void initState() {
    super.initState();

    _slides = [
      _OnboardSlide(
        tag: '01  ·  OFFLINE FIRST',
        headline: 'Works Without\nSignal.',
        subhead: 'No internet. No problem.',
        body:
            'During disasters, cell towers fail first. SmartEvac stores '
            'the entire Janiuay road network locally — so your route '
            'to safety never depends on a WiFi bar.',
        accent: EvacColors.cyan,
        painterBuilder: () => _OfflineIllustrationPainter(),
      ),
      _OnboardSlide(
        tag: '02  ·  DYNAMIC ROUTING',
        headline: 'Routes Around\nDanger.',
        subhead: 'Flood ahead? We recalculate.',
        body:
            'MDRRMO officers can block flooded roads or landslide zones '
            'in real-time. SmartEvac\'s A* algorithm instantly finds '
            'the next safest path to the nearest evacuation center.',
        accent: EvacColors.amber,
        painterBuilder: () => _RerouteIllustrationPainter(),
      ),
      _OnboardSlide(
        tag: '03  ·  MDRRMO CONNECTED',
        headline: 'Backed by\nJaniuay MDRRMO.',
        subhead: 'Official. Verified. Trusted.',
        body:
            'Every evacuation center, road block, and hazard zone is '
            'managed directly by the Municipal Disaster Risk Reduction '
            'and Management Office of Janiuay, Iloilo.',
        accent: EvacColors.emerald,
        painterBuilder: () => _MdrrmoIllustrationPainter(),
      ),
    ];

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..repeat(reverse: true);

    _drawCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    _entryCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );

    _buildAnimations();

    // Start first page
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _drawCtrl.forward();
      _entryCtrl.forward();
    });
  }

  void _buildAnimations() {
    _tagFade = CurvedAnimation(parent: _entryCtrl,
        curve: const Interval(0.0, 0.4, curve: Curves.easeOut));
    _tagSlide = Tween<Offset>(
        begin: const Offset(-0.15, 0), end: Offset.zero)
        .animate(CurvedAnimation(parent: _entryCtrl,
            curve: const Interval(0.0, 0.45, curve: Curves.easeOutCubic)));

    _illustrationFade = CurvedAnimation(parent: _entryCtrl,
        curve: const Interval(0.05, 0.45, curve: Curves.easeOut));
    _illustrationScale = Tween<double>(begin: 0.88, end: 1.0)
        .animate(CurvedAnimation(parent: _entryCtrl,
            curve: const Interval(0.05, 0.50, curve: Curves.easeOutCubic)));

    _headlineFade = CurvedAnimation(parent: _entryCtrl,
        curve: const Interval(0.25, 0.60, curve: Curves.easeOut));
    _headlineSlide = Tween<Offset>(
        begin: const Offset(0, 0.25), end: Offset.zero)
        .animate(CurvedAnimation(parent: _entryCtrl,
            curve: const Interval(0.25, 0.65, curve: Curves.easeOutCubic)));

    _bodyFade = CurvedAnimation(parent: _entryCtrl,
        curve: const Interval(0.45, 0.80, curve: Curves.easeOut));
    _bodySlide = Tween<Offset>(
        begin: const Offset(0, 0.2), end: Offset.zero)
        .animate(CurvedAnimation(parent: _entryCtrl,
            curve: const Interval(0.45, 0.80, curve: Curves.easeOutCubic)));

    _btnFade = CurvedAnimation(parent: _entryCtrl,
        curve: const Interval(0.65, 1.0, curve: Curves.easeOut));
  }

  Future<void> _goToPage(int index) async {
    if (index < 0 || index >= _slides.length) return;

    // Fade out current then switch
    await _entryCtrl.reverse();
    await _drawCtrl.reverse();

    setState(() => _current = index);

    _drawCtrl.forward();
    _entryCtrl.forward();
  }

  void _next() {
    if (_current < _slides.length - 1) {
      _goToPage(_current + 1);
    } else {
      _completeOnboarding();
    }
  }

  void _skip() {
    // If Splash injects navigation, defer to it; otherwise complete + go Home.
    if (widget.onComplete != null) {
      widget.onComplete!.call(context);
      return;
    }
    _completeOnboarding();
  }

  void _completeOnboarding() {
    // If callback provided, pass our context for navigation
    if (widget.onComplete != null) {
      widget.onComplete!.call(context);
      return;
    }
    _completeAndNavigateToHome();
  }

  Future<void> _completeAndNavigateToHome() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kOnboardingDoneKey, true);

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
    );
  }

  @override
  void dispose() {
    _entryCtrl.dispose();
    _pulseCtrl.dispose();
    _drawCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slide  = _slides[_current];
    final size   = MediaQuery.of(context).size;
    final isLast = _current == _slides.length - 1;

    return Scaffold(
      backgroundColor: EvacColors.deepNavy,
      body: Stack(
        children: [

          // ── Background: accent glow shifts per slide ──
          AnimatedContainer(
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeInOut,
            child: CustomPaint(
              size: size,
              painter: _BackgroundPainter(
                  accentColor: slide.accent, pulse: 0.5),
            ),
          ),

          // ── Animated background pulse ──
          AnimatedBuilder(
            animation: _pulseCtrl,
            builder: (_, __) => CustomPaint(
              size: size,
              painter: _BackgroundPainter(
                  accentColor: slide.accent,
                  pulse: _pulseCtrl.value),
            ),
          ),

          // ── Main layout ──
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [

                // Top bar: logo + skip
                _buildTopBar(isLast),

                // Illustration zone
                Expanded(
                  flex: 5,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: _buildIllustration(slide, size),
                  ),
                ),

                // Content zone
                Expanded(
                  flex: 5,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 8),
                        _buildTag(slide),
                        const SizedBox(height: 14),
                        _buildHeadline(slide),
                        const SizedBox(height: 6),
                        _buildSubhead(slide),
                        const SizedBox(height: 14),
                        _buildBody(slide),
                        const Spacer(),
                        _buildBottomBar(slide, isLast),
                        const SizedBox(height: 28),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Top bar ──────────────────────────────────
  Widget _buildTopBar(bool isLast) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 14, 28, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Wordmark
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: const [
              Text('Smart',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w300,
                      color: EvacColors.whiteHigh,
                      letterSpacing: -0.3)),
              Text('Evac',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: EvacColors.cyan,
                      letterSpacing: -0.3)),
            ],
          ),
          // Skip button
          if (!isLast)
            GestureDetector(
              onTap: _skip,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: EvacColors.borderFaint,
                  borderRadius: BorderRadius.circular(20),
                  border:
                      Border.all(color: EvacColors.borderLow, width: 1),
                ),
                child: const Text('Skip',
                    style: TextStyle(
                        fontSize: 12,
                        color: EvacColors.whiteMid,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.3)),
              ),
            ),
        ],
      ),
    );
  }

  // ── Illustration ─────────────────────────────
  Widget _buildIllustration(_OnboardSlide slide, Size size) {
    return FadeTransition(
      opacity: _illustrationFade,
      child: ScaleTransition(
        scale: _illustrationScale,
        child: AnimatedBuilder(
          animation: Listenable.merge([_drawCtrl, _pulseCtrl]),
          builder: (_, __) => Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: EvacColors.navySurface,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                  color: slide.accent.withOpacity(0.18), width: 1),
              boxShadow: [
                BoxShadow(
                  color: slide.accent.withOpacity(
                      0.08 + _pulseCtrl.value * 0.05),
                  blurRadius: 32,
                  spreadRadius: 0,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: CustomPaint(
                painter: (slide.painterBuilder() as _BaseIllustrationPainter)
                  .._drawProgress = _drawCtrl.value
                  .._pulse        = _pulseCtrl.value,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Tag line ─────────────────────────────────
  Widget _buildTag(_OnboardSlide slide) {
    return FadeTransition(
      opacity: _tagFade,
      child: SlideTransition(
        position: _tagSlide,
        child: Row(children: [
          Container(
            width: 3, height: 12,
            decoration: BoxDecoration(
              color: slide.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(slide.tag,
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: slide.accent,
                  letterSpacing: 1.8)),
        ]),
      ),
    );
  }

  // ── Headline ─────────────────────────────────
  Widget _buildHeadline(_OnboardSlide slide) {
    return FadeTransition(
      opacity: _headlineFade,
      child: SlideTransition(
        position: _headlineSlide,
        child: Text(slide.headline,
            style: const TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                color: EvacColors.whiteHigh,
                letterSpacing: -0.8,
                height: 1.12)),
      ),
    );
  }

  // ── Subhead ──────────────────────────────────
  Widget _buildSubhead(_OnboardSlide slide) {
    return FadeTransition(
      opacity: _headlineFade,
      child: SlideTransition(
        position: _headlineSlide,
        child: Text(slide.subhead,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: slide.accent.withOpacity(0.85),
                letterSpacing: 0.1)),
      ),
    );
  }

  // ── Body text ────────────────────────────────
  Widget _buildBody(_OnboardSlide slide) {
    return FadeTransition(
      opacity: _bodyFade,
      child: SlideTransition(
        position: _bodySlide,
        child: Text(slide.body,
            style: const TextStyle(
                fontSize: 13.5,
                color: EvacColors.whiteMid,
                height: 1.6,
                letterSpacing: 0.1,
                fontWeight: FontWeight.w400)),
      ),
    );
  }

  // ── Bottom bar: dots + CTA ────────────────────
  Widget _buildBottomBar(_OnboardSlide slide, bool isLast) {
    return FadeTransition(
      opacity: _btnFade,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Page dots
          Row(
            children: List.generate(_slides.length, (i) {
              final active = i == _current;
              return GestureDetector(
                onTap: () => _goToPage(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeInOutCubic,
                  margin: const EdgeInsets.only(right: 6),
                  width: active ? 24 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: active ? slide.accent : EvacColors.whiteLow,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              );
            }),
          ),

          // CTA button
          _CTAButton(
            label: isLast ? 'Enter SmartEvac' : 'Next',
            accent: slide.accent,
            onTap: _next,
            showArrow: !isLast,
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────
//  CTA BUTTON with press animation
// ─────────────────────────────────────────
class _CTAButton extends StatefulWidget {
  final String label;
  final Color  accent;
  final VoidCallback onTap;
  final bool showArrow;

  const _CTAButton({
    required this.label,
    required this.accent,
    required this.onTap,
    this.showArrow = true,
  });

  @override
  State<_CTAButton> createState() => _CTAButtonState();
}

class _CTAButtonState extends State<_CTAButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double>   _scale;

  @override
  void initState() {
    super.initState();
    _ctrl  = AnimationController(vsync: this,
        duration: const Duration(milliseconds: 100));
    _scale = Tween<double>(begin: 1.0, end: 0.94)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown:   (_) => _ctrl.forward(),
      onTapUp:     (_) { _ctrl.reverse(); widget.onTap(); },
      onTapCancel: ()  => _ctrl.reverse(),
      child: ScaleTransition(
        scale: _scale,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOut,
          padding: EdgeInsets.symmetric(
              horizontal: widget.showArrow ? 22 : 28, vertical: 14),
          decoration: BoxDecoration(
            color: widget.accent,
            borderRadius: BorderRadius.circular(50),
            boxShadow: [
              BoxShadow(
                color: widget.accent.withOpacity(0.35),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(widget.label,
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: EvacColors.deepNavy,
                    letterSpacing: 0.3)),
            if (widget.showArrow) ...[
              const SizedBox(width: 6),
              Icon(Icons.arrow_forward_rounded,
                  color: EvacColors.deepNavy, size: 16),
            ],
          ]),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  BASE PAINTER — shared draw progress + pulse injection
// ═══════════════════════════════════════════════════════════
abstract class _BaseIllustrationPainter extends CustomPainter {
  double _drawProgress = 0.0;
  double _pulse        = 0.0;

  // Convenience: resolved pixel coords from normalised 0..1
  Offset px(double nx, double ny, Size size) =>
      Offset(nx * size.width, ny * size.height);

  @override
  bool shouldRepaint(covariant _BaseIllustrationPainter old) =>
      old._drawProgress != _drawProgress || old._pulse != _pulse;
}

// ═══════════════════════════════════════════════════════════
//  SLIDE 1 PAINTER — Offline Map Illustration
//  Shows: phone outline · map tiles loading offline ·
//         WiFi crossed out · local road network glowing
// ═══════════════════════════════════════════════════════════
class _OfflineIllustrationPainter extends _BaseIllustrationPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final dp = _drawProgress;
    final p  = _pulse;
    final cx = size.width  / 2;
    final cy = size.height / 2;

    // ── Background tile grid ──────────────────
    final gridPaint = Paint()
      ..color = EvacColors.whiteLow.withOpacity(dp * 0.4)
      ..strokeWidth = 0.5
      ..style = PaintingStyle.stroke;

    const tileSize = 44.0;
    for (double x = 0; x < size.width; x += tileSize) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += tileSize) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // ── Road network lines ────────────────────
    final roadPaint = Paint()
      ..color = EvacColors.cyan.withOpacity(dp * 0.6)
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final roads = [
      [Offset(0.1, 0.5),  Offset(0.9, 0.5)],   // main horizontal
      [Offset(0.5, 0.1),  Offset(0.5, 0.9)],   // main vertical
      [Offset(0.1, 0.25), Offset(0.9, 0.25)],  // upper horizontal
      [Offset(0.1, 0.75), Offset(0.9, 0.75)],  // lower horizontal
      [Offset(0.25, 0.1), Offset(0.25, 0.9)],  // left vertical
      [Offset(0.75, 0.1), Offset(0.75, 0.9)],  // right vertical
    ];

    for (final road in roads) {
      canvas.drawLine(
        px(road[0].dx, road[0].dy, size),
        px(road[1].dx, road[1].dy, size),
        roadPaint,
      );
    }

    // ── Intersection dots ─────────────────────
    final intersections = [
      Offset(0.25, 0.25), Offset(0.5, 0.25), Offset(0.75, 0.25),
      Offset(0.25, 0.5),  Offset(0.5, 0.5),  Offset(0.75, 0.5),
      Offset(0.25, 0.75), Offset(0.5, 0.75), Offset(0.75, 0.75),
    ];

    for (final n in intersections) {
      final isCenter = n == const Offset(0.5, 0.5);
      final nodePx   = px(n.dx, n.dy, size);
      // Glow
      canvas.drawCircle(nodePx, isCenter ? 18 : 10,
          Paint()..color = EvacColors.cyan.withOpacity(dp * 0.07));
      // Dot
      canvas.drawCircle(nodePx, isCenter ? 5 : 3,
          Paint()..color = EvacColors.cyan.withOpacity(dp * 0.9));
    }

    // ── "No WiFi" badge (top-right) ───────────
    if (dp > 0.5) {
      final badgeOpacity = ((dp - 0.5) * 2.0).clamp(0.0, 1.0);
      final bx = size.width  * 0.78;
      final by = size.height * 0.14;

      // Badge pill
      final rrect = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(bx, by), width: 72, height: 28),
          const Radius.circular(14));
      canvas.drawRRect(rrect,
          Paint()..color = EvacColors.navyCard.withOpacity(badgeOpacity));
      canvas.drawRRect(rrect,
          Paint()
            ..color = EvacColors.danger.withOpacity(badgeOpacity * 0.5)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1);

      // Strikethrough WiFi text
      final tp = TextPainter(
        text: TextSpan(
          text: 'NO SIGNAL',
          style: TextStyle(
              fontSize: 8,
              fontWeight: FontWeight.w700,
              color: EvacColors.danger.withOpacity(badgeOpacity),
              letterSpacing: 1.2),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(bx - tp.width / 2, by - tp.height / 2));
    }

    // ── "Offline" glowing label (bottom center) ──
    if (dp > 0.7) {
      final labelOpacity = ((dp - 0.7) * 3.3).clamp(0.0, 1.0);
      final lx = cx;
      final ly = size.height * 0.88;

      // Glow pill
      final rrect = RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(lx, ly), width: 130, height: 30),
          const Radius.circular(15));
      canvas.drawRRect(rrect,
          Paint()..color = EvacColors.cyan.withOpacity(labelOpacity * 0.08));
      canvas.drawRRect(rrect,
          Paint()
            ..color = EvacColors.cyan.withOpacity(labelOpacity * 0.25)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1);

      // Pulse dot
      canvas.drawCircle(
          Offset(lx - 46, ly),
          3 + p * 2,
          Paint()..color = EvacColors.cyan.withOpacity(labelOpacity * 0.9));

      final tp = TextPainter(
        text: TextSpan(
          text: 'OFFLINE MAP ACTIVE',
          style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: EvacColors.cyan.withOpacity(labelOpacity),
              letterSpacing: 1.3),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas,
          Offset(lx - tp.width / 2 + 6, ly - tp.height / 2));
    }
  }
}

// ═══════════════════════════════════════════════════════════
//  SLIDE 2 PAINTER — Dynamic Rerouting Illustration
//  Shows: road network · blocked segment (red X) ·
//         original grey path · new cyan rerouted path
// ═══════════════════════════════════════════════════════════
class _RerouteIllustrationPainter extends _BaseIllustrationPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final dp = _drawProgress;
    final p  = _pulse;

    // ── Faint background grid ──────────────────
    final bgPaint = Paint()
      ..color = EvacColors.whiteLow.withOpacity(dp * 0.25)
      ..strokeWidth = 0.5
      ..style = PaintingStyle.stroke;
    for (double x = 0; x < size.width; x += 40) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), bgPaint);
    }
    for (double y = 0; y < size.height; y += 40) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), bgPaint);
    }

    // Node positions (normalized)
    final nodes = <String, Offset>{
      'A':  Offset(0.12, 0.78),  // start (bottom-left)
      'B':  Offset(0.12, 0.40),
      'C':  Offset(0.35, 0.40),
      'D':  Offset(0.55, 0.40),  // blocked segment D→E
      'E':  Offset(0.75, 0.40),
      'F':  Offset(0.88, 0.78),  // end / evac center
      'G':  Offset(0.35, 0.18),  // detour via G
      'H':  Offset(0.75, 0.18),
    };

    // Resolve to pixels
    Offset n(String key) => px(nodes[key]!.dx, nodes[key]!.dy, size);

    // ── All edges (grey background roads) ────
    final allEdges = [
      ['A', 'B'], ['B', 'C'], ['C', 'D'], ['D', 'E'], ['E', 'F'],
      ['C', 'G'], ['G', 'H'], ['H', 'E'],
      ['B', 'G'], ['D', 'H'],
    ];

    final roadPaint = Paint()
      ..color = EvacColors.whiteLow.withOpacity(dp * 0.35)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (final e in allEdges) {
      canvas.drawLine(n(e[0]), n(e[1]), roadPaint);
    }

    // ── Old (blocked) path A→B→C→D→E→F ──────
    if (dp > 0.2) {
      final oldOpacity = ((dp - 0.2) * 1.25).clamp(0.0, 1.0);
      final oldPaint = Paint()
        ..color = EvacColors.whiteMid.withOpacity(oldOpacity * 0.3)
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      canvas.drawPath(
          Path()
            ..moveTo(n('A').dx, n('A').dy)
            ..lineTo(n('B').dx, n('B').dy)
            ..lineTo(n('C').dx, n('C').dy)
            ..lineTo(n('D').dx, n('D').dy)
            ..lineTo(n('E').dx, n('E').dy)
            ..lineTo(n('F').dx, n('F').dy),
          oldPaint);
    }

    // ── Blocked segment D→E (red) ─────────────
    if (dp > 0.35) {
      final blockOpacity = ((dp - 0.35) * 1.5).clamp(0.0, 1.0);
      final blockPaint = Paint()
        ..color = EvacColors.danger.withOpacity(blockOpacity)
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;

      canvas.drawLine(n('D'), n('E'), blockPaint);

      // X symbol at midpoint
      final mid = Offset(
          (n('D').dx + n('E').dx) / 2, (n('D').dy + n('E').dy) / 2);
      const xs = 9.0;
      final xPaint = Paint()
        ..color = EvacColors.danger.withOpacity(blockOpacity)
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
          Offset(mid.dx - xs, mid.dy - xs),
          Offset(mid.dx + xs, mid.dy + xs), xPaint);
      canvas.drawLine(
          Offset(mid.dx + xs, mid.dy - xs),
          Offset(mid.dx - xs, mid.dy + xs), xPaint);

      // "FLOODED" label above X
      final tp = TextPainter(
        text: TextSpan(
          text: '⚠ FLOODED',
          style: TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w800,
              color: EvacColors.danger.withOpacity(blockOpacity),
              letterSpacing: 1.0),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(mid.dx - tp.width / 2, mid.dy - 26));
    }

    // ── New rerouted path A→B→C→G→H→E→F (cyan) ──
    if (dp > 0.55) {
      final routeProgress = ((dp - 0.55) * 2.2).clamp(0.0, 1.0);

      final routePaint = Paint()
        ..color = EvacColors.amber.withOpacity(0.9)
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      final routeSegments = [
        [n('A'), n('B')],
        [n('B'), n('C')],
        [n('C'), n('G')],
        [n('G'), n('H')],
        [n('H'), n('E')],
        [n('E'), n('F')],
      ];

      final totalSeg = routeSegments.length;
      final vis = routeProgress * totalSeg;

      for (int i = 0; i < vis.floor() && i < totalSeg; i++) {
        canvas.drawLine(routeSegments[i][0], routeSegments[i][1], routePaint);
      }
      if (vis < totalSeg) {
        final frac = vis - vis.floor();
        final i    = vis.floor();
        if (i < totalSeg) {
          canvas.drawLine(
            routeSegments[i][0],
            Offset.lerp(routeSegments[i][0], routeSegments[i][1], frac)!,
            routePaint,
          );
        }
      }
    }

    // ── Node dots ─────────────────────────────
    if (dp > 0.15) {
      final nodeProg = ((dp - 0.15) * 1.4).clamp(0.0, 1.0);
      final nodeList = nodes.entries.toList();

      for (int i = 0; i < nodeList.length; i++) {
        final t = (nodeProg * nodeList.length - i).clamp(0.0, 1.0);
        if (t <= 0) continue;
        final key   = nodeList[i].key;
        final pos   = n(key);
        final isEnd = key == 'F';
        final isStart = key == 'A';
        final isBlocked = key == 'D' || key == 'E';

        // Glow
        if (isEnd || isStart) {
          canvas.drawCircle(pos, 14,
              Paint()..color = (isEnd ? EvacColors.emerald : EvacColors.amber)
                  .withOpacity(t * 0.15 + p * 0.06));
        }

        // Dot
        canvas.drawCircle(
          pos,
          isEnd || isStart ? 5.5 : 3.5,
          Paint()
            ..color = isEnd
                ? EvacColors.emerald.withOpacity(t)
                : isStart
                    ? EvacColors.amber.withOpacity(t)
                    : isBlocked && dp > 0.35
                        ? EvacColors.danger.withOpacity(t)
                        : EvacColors.whiteMid.withOpacity(t * 0.8),
        );
      }
    }

    // ── Evac center label ──────────────────────
    if (dp > 0.8) {
      final labelOpacity = ((dp - 0.8) * 5.0).clamp(0.0, 1.0);
      final fPos = n('F');
      final tp = TextPainter(
        text: TextSpan(
          text: '🏫 EVAC CENTER',
          style: TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w700,
              color: EvacColors.emerald.withOpacity(labelOpacity),
              letterSpacing: 0.8),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(fPos.dx - tp.width / 2, fPos.dy + 10));
    }
  }
}

// ═══════════════════════════════════════════════════════════
//  SLIDE 3 PAINTER — MDRRMO Shield Illustration
//  Shows: central shield icon · radiating connections ·
//         community nodes · Janiuay text badge
// ═══════════════════════════════════════════════════════════
class _MdrrmoIllustrationPainter extends _BaseIllustrationPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final dp = _drawProgress;
    final p  = _pulse;
    final cx = size.width  / 2;
    final cy = size.height / 2;

    // ── Background radial lines ───────────────
    if (dp > 0.1) {
      final lineProg = ((dp - 0.1) * 1.2).clamp(0.0, 1.0);
      final linePaint = Paint()
        ..color = EvacColors.emerald.withOpacity(lineProg * 0.15)
        ..strokeWidth = 0.8
        ..style = PaintingStyle.stroke;

      for (int i = 0; i < 12; i++) {
        final angle = (i / 12) * 2 * math.pi;
        canvas.drawLine(
          Offset(cx, cy),
          Offset(cx + math.cos(angle) * size.width * 0.5,
                 cy + math.sin(angle) * size.height * 0.5),
          linePaint,
        );
      }
    }

    // ── Concentric rings ──────────────────────
    for (int ring = 0; ring < 3; ring++) {
      final ringDelay = ring * 0.15;
      if (dp < ringDelay) continue;
      final ringProg = ((dp - ringDelay) * 1.5).clamp(0.0, 1.0);
      final radius = 44.0 + ring * 40.0;
      canvas.drawCircle(
        Offset(cx, cy),
        radius,
        Paint()
          ..color = EvacColors.emerald
              .withOpacity(ringProg * (0.18 - ring * 0.04) + p * 0.02)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
    }

    // ── Community nodes on outer ring ────────
    if (dp > 0.4) {
      final nodeProg = ((dp - 0.4) * 1.7).clamp(0.0, 1.0);
      final labels = [
        'Brgy. San Julian', 'Brgy. Damo-ong', 'Brgy. Jibolo',
        'Brgy. Dabong', 'Brgy. Canawili', 'Brgy. Atimonan'
      ];

      for (int i = 0; i < labels.length; i++) {
        final t = (nodeProg * labels.length - i).clamp(0.0, 1.0);
        if (t <= 0) continue;
        final angle  = (i / labels.length) * 2 * math.pi - math.pi / 2;
        final r      = 108.0;
        final nx     = cx + math.cos(angle) * r;
        final ny     = cy + math.sin(angle) * r;

        // Connection line
        canvas.drawLine(
          Offset(cx, cy), Offset(nx, ny),
          Paint()
            ..color = EvacColors.emerald.withOpacity(t * 0.3)
            ..strokeWidth = 0.8,
        );

        // Glow
        canvas.drawCircle(Offset(nx, ny), 12,
            Paint()..color = EvacColors.emerald.withOpacity(t * 0.12));

        // Node
        canvas.drawCircle(Offset(nx, ny), 4,
            Paint()..color = EvacColors.emerald.withOpacity(t * 0.85));

        // Label
        final tp = TextPainter(
          text: TextSpan(
            text: labels[i],
            style: TextStyle(
                fontSize: 7.5,
                fontWeight: FontWeight.w600,
                color: EvacColors.whiteMid.withOpacity(t * 0.8),
                letterSpacing: 0.3),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        final labelOffset = Offset(
          nx + math.cos(angle) * 16 - tp.width / 2,
          ny + math.sin(angle) * 16 - tp.height / 2,
        );
        tp.paint(canvas, labelOffset);
      }
    }

    // ── Central shield ────────────────────────
    if (dp > 0.25) {
      final shieldProg = ((dp - 0.25) * 1.5).clamp(0.0, 1.0);

      // Outer glow
      canvas.drawCircle(
        Offset(cx, cy),
        36 + p * 6,
        Paint()
          ..color = EvacColors.emerald
              .withOpacity(shieldProg * 0.15 + p * 0.08),
      );

      // Shield background
      canvas.drawCircle(
        Offset(cx, cy), 32,
        Paint()..color = EvacColors.navyCard.withOpacity(shieldProg),
      );
      canvas.drawCircle(
        Offset(cx, cy), 32,
        Paint()
          ..color = EvacColors.emerald.withOpacity(shieldProg * 0.6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );

      // Checkmark
      if (shieldProg > 0.6) {
        final checkProg = ((shieldProg - 0.6) * 2.5).clamp(0.0, 1.0);
        final checkPaint = Paint()
          ..color = EvacColors.emerald.withOpacity(checkProg)
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke;

        final checkPath = Path()
          ..moveTo(cx - 10, cy)
          ..lineTo(cx - 3,  cy + 8)
          ..lineTo(cx + 12, cy - 10);

        // Animate checkmark draw
        final metrics = checkPath.computeMetrics();
        for (final metric in metrics) {
          final extracted = metric.extractPath(0, metric.length * checkProg);
          canvas.drawPath(extracted, checkPaint);
        }
      }
    }

    // ── "MDRRMO" label strip ──────────────────
    if (dp > 0.75) {
      final labelOpacity = ((dp - 0.75) * 4.0).clamp(0.0, 1.0);

      final rrect = RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(cx, size.height * 0.88),
              width: 180, height: 30),
          const Radius.circular(15));
      canvas.drawRRect(rrect,
          Paint()..color = EvacColors.emerald.withOpacity(labelOpacity * 0.08));
      canvas.drawRRect(rrect,
          Paint()
            ..color = EvacColors.emerald.withOpacity(labelOpacity * 0.25)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1);

      final tp = TextPainter(
        text: TextSpan(
          text: 'JANIUAY MDRRMO VERIFIED',
          style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: EvacColors.emerald.withOpacity(labelOpacity),
              letterSpacing: 1.2),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas,
          Offset(cx - tp.width / 2, size.height * 0.88 - tp.height / 2));
    }
  }
}

// ─────────────────────────────────────────
//  BACKGROUND PAINTER (per-slide ambient)
// ─────────────────────────────────────────
class _BackgroundPainter extends CustomPainter {
  final Color  accentColor;
  final double pulse;

  const _BackgroundPainter({required this.accentColor, required this.pulse});

  @override
  void paint(Canvas canvas, Size size) {
    // Top bloom
    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 0.2),
      180,
      Paint()
        ..shader = RadialGradient(colors: [
          accentColor.withOpacity(0.09 + pulse * 0.04),
          Colors.transparent,
        ]).createShader(Rect.fromCircle(
            center: Offset(size.width * 0.5, size.height * 0.2),
            radius: 180)),
    );
    // Bottom-right accent
    canvas.drawCircle(
      Offset(size.width * 0.85, size.height * 0.85),
      140,
      Paint()
        ..shader = RadialGradient(colors: [
          accentColor.withOpacity(0.05 + pulse * 0.03),
          Colors.transparent,
        ]).createShader(Rect.fromCircle(
            center: Offset(size.width * 0.85, size.height * 0.85),
            radius: 140)),
    );
    // Dot grid
    final dot = Paint()..color = Colors.white.withOpacity(0.018);
    for (double x = 0; x < size.width; x += 30) {
      for (double y = 0; y < size.height; y += 30) {
        canvas.drawCircle(Offset(x, y), 1, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_BackgroundPainter old) =>
      old.accentColor != accentColor || old.pulse != pulse;
}