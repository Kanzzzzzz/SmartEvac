import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'map_screen.dart';
import 'admin_login_screen.dart';

// ════════════════════════════════════════════════════════════
//  SMARTEVAC — home_screen.dart  [UI REVAMP]
//  All logic identical — only UI/UX elevated:
//   • Custom canvas-painted background (node graph + circuit traces)
//   • Frosted glass top bar with custom location pin painter
//   • Bespoke signal-bars + chip redesign
//   • Central button: canvas-painted crosshair icon + richer rings
//   • Sliding pill bottom nav indicator
//   • Segmented power bar
//   • Glassmorphism zoom FABs consistent with map_screen
// ════════════════════════════════════════════════════════════

// ─────────────────────────────────────────
//  DESIGN TOKENS
// ─────────────────────────────────────────
class EvacColors {
  static const deepNavy    = Color(0xFF080D1A);
  static const navyMid     = Color(0xFF0D1525);
  static const navySurface = Color(0xFF121E36);
  static const navyCard    = Color(0xFF162240);
  static const navyBorder  = Color(0xFF1E2E4A);

  static const cyan        = Color(0xFF00D4FF);
  static const cyanDim     = Color(0xFF0099BB);
  static const cyanDark    = Color(0xFF006680);
  static const cyanFaint   = Color(0x1100D4FF);
  static const cyanGlow    = Color(0x3300D4FF);

  static const amber       = Color(0xFFFFB020);
  static const amberDim    = Color(0xFFCC8A10);
  static const amberFaint  = Color(0x11FFB020);

  static const emerald     = Color(0xFF10B981);
  static const emeraldFaint= Color(0x1110B981);

  static const danger      = Color(0xFFFF4444);
  static const dangerFaint = Color(0x11FF4444);

  static const whiteHigh   = Color(0xF0FFFFFF);
  static const whiteMid    = Color(0x99FFFFFF);
  static const whiteLow    = Color(0x44FFFFFF);
  static const whiteFaint  = Color(0x18FFFFFF);

  static const borderFaint = Color(0x18FFFFFF);
  static const borderLow   = Color(0x28FFFFFF);
  static const borderMid   = Color(0x40FFFFFF);
}

// ─────────────────────────────────────────
//  NAV TAB MODEL  [UNCHANGED]
// ─────────────────────────────────────────
enum _NavTab { emergency, routeMap, admin }

// ═══════════════════════════════════════════════════════════
//  HOME SCREEN
// ═══════════════════════════════════════════════════════════
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin {

  _NavTab _activeTab = _NavTab.emergency;

  // ── Animation controllers  [UNCHANGED] ──
  late final AnimationController _pulseCtrl;
  late final AnimationController _entryCtrl;
  late final AnimationController _pressCtrl;

  // NEW: shimmer on active button
  late final AnimationController _shimmerCtrl;

  late final Animation<double> _topBarFade;
  late final Animation<Offset> _topBarSlide;
  late final Animation<double> _chipsFade;
  late final Animation<Offset> _chipsSlide;   // NEW
  late final Animation<double> _buttonFade;
  late final Animation<double> _buttonScale;
  late final Animation<double> _bottomFade;
  late final Animation<Offset> _bottomSlide;

  // ── Data  [UNCHANGED] ──
  final int    _gpsStrength    = 3;
  final String _gpsLabel       = 'STRONG (3m)';
  final String _dataVersion    = 'v2.1 OFFLINE';
  final String _locationLabel  = 'Janiuay: Poblacion';
  final double _systemPower    = 0.64;

  bool _buttonPressed = false;

  @override
  void initState() {
    super.initState();

    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ));

    _pulseCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 2400))
      ..repeat(reverse: true);

    _shimmerCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 3200))
      ..repeat();

    _pressCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 120));

    _entryCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1100));

    // Staggered entry  [same intervals, tightened curves]
    _topBarFade = CurvedAnimation(parent: _entryCtrl,
        curve: const Interval(0.0, 0.40, curve: Curves.easeOut));
    _topBarSlide = Tween<Offset>(
        begin: const Offset(0, -0.4), end: Offset.zero).animate(
        CurvedAnimation(parent: _entryCtrl,
            curve: const Interval(0.0, 0.45, curve: Curves.easeOutCubic)));

    _chipsFade = CurvedAnimation(parent: _entryCtrl,
        curve: const Interval(0.18, 0.52, curve: Curves.easeOut));
    _chipsSlide = Tween<Offset>(
        begin: const Offset(0, 0.2), end: Offset.zero).animate(
        CurvedAnimation(parent: _entryCtrl,
            curve: const Interval(0.18, 0.52, curve: Curves.easeOutCubic)));

    _buttonFade = CurvedAnimation(parent: _entryCtrl,
        curve: const Interval(0.30, 0.70, curve: Curves.easeOut));
    _buttonScale = Tween<double>(begin: 0.72, end: 1.0).animate(
        CurvedAnimation(parent: _entryCtrl,
            curve: const Interval(0.30, 0.78, curve: Curves.easeOutBack)));

    _bottomFade = CurvedAnimation(parent: _entryCtrl,
        curve: const Interval(0.55, 0.90, curve: Curves.easeOut));
    _bottomSlide = Tween<Offset>(
        begin: const Offset(0, 0.35), end: Offset.zero).animate(
        CurvedAnimation(parent: _entryCtrl,
            curve: const Interval(0.55, 0.90, curve: Curves.easeOutCubic)));

    WidgetsBinding.instance.addPostFrameCallback((_) => _entryCtrl.forward());
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _shimmerCtrl.dispose();
    _entryCtrl.dispose();
    _pressCtrl.dispose();
    super.dispose();
  }

  // ── All navigation logic  [COMPLETELY UNCHANGED] ──
  void _onFindRoutePressed() {
    setState(() => _buttonPressed = true);
    _pressCtrl.forward().then((_) {
      Future.delayed(const Duration(milliseconds: 120), () {
        if (mounted) setState(() => _buttonPressed = false);
        // Open map and auto-route to nearest evacuation center
        _openRouteMapWithAutoRoute();
      });
    });
    HapticFeedback.heavyImpact();
  }

  Future<void> _openRouteMapWithAutoRoute() async {
    setState(() => _activeTab = _NavTab.routeMap);
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const MapScreen(
          centerOnLocation: true,
          autoRouteToNearest: true,
        ),
      ),
    );
  }

  Future<void> _openRouteMap() async {
    setState(() => _activeTab = _NavTab.routeMap);
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const MapScreen()),
    );
  }

  Future<void> _openMyLocation() async {
    setState(() => _activeTab = _NavTab.routeMap);
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const MapScreen(
          centerOnLocation: true,
          autoRouteToNearest: true,
        ),
      ),
    );
  }

  // ════════════════════════════════════════
  //  BUILD
  // ════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final size        = MediaQuery.of(context).size;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: EvacColors.deepNavy,
      body: Stack(
        children: [

          // ── Layer 0: Rich background painter ──
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _pulseCtrl,
              builder: (_, __) => CustomPaint(
                painter: _RichBackgroundPainter(pulse: _pulseCtrl.value),
              ),
            ),
          ),

          // ── Layer 1: Main content ──────────────
          SafeArea(
            child: Column(
              children: [
                // Top bar
                FadeTransition(opacity: _topBarFade,
                  child: SlideTransition(position: _topBarSlide,
                    child: _buildTopBar())),

                const SizedBox(height: 14),

                // Status chips
                FadeTransition(opacity: _chipsFade,
                  child: SlideTransition(position: _chipsSlide,
                    child: _buildStatusChips())),

                const SizedBox(height: 6),

                // Central button area
                Expanded(
                  child: Center(
                    child: FadeTransition(opacity: _buttonFade,
                      child: ScaleTransition(scale: _buttonScale,
                        child: _buildCentralButton(size))),
                  ),
                ),

                // Protocol section
                FadeTransition(opacity: _bottomFade,
                  child: SlideTransition(position: _bottomSlide,
                    child: _buildProtocolSection())),

                const SizedBox(height: 10),

                // System power
                FadeTransition(opacity: _bottomFade,
                  child: SlideTransition(position: _bottomSlide,
                    child: _buildSystemPower())),

                const SizedBox(height: 10),
              ],
            ),
          ),

          // ── Layer 2: Zoom FABs ─────────────────
          Positioned(
            right: 16,
            bottom: 86 + bottomInset,
            child: FadeTransition(
              opacity: _buttonFade,
              child: _buildZoomControls(),
            ),
          ),

          // ── Layer 3: Bottom nav ────────────────
          Positioned(
            left: 0, right: 0, bottom: 0,
            child: FadeTransition(opacity: _bottomFade,
              child: _buildBottomNav()),
          ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════
  //  TOP BAR  [UI REVAMP]
  //  Frosted glass card · custom location pin · wordmark
  // ════════════════════════════════════════
  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: EvacColors.navyCard.withOpacity(0.88),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: EvacColors.borderLow, width: 1),
            ),
            child: Row(
              children: [
                // Custom painted location pin
                _LocationPinWidget(),

                const SizedBox(width: 12),

                // Location text
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'CURRENT LOCATION',
                        style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w700,
                            color: EvacColors.whiteLow,
                            letterSpacing: 1.6),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _locationLabel,
                              style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: EvacColors.whiteHigh,
                                  letterSpacing: -0.3,
                                  height: 1.1),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      // Offline badge
                      Row(children: [
                        Container(
                          width: 5, height: 5,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: EvacColors.emerald,
                          ),
                        ),
                        const SizedBox(width: 5),
                        const Text(
                          'Offline Mode Active',
                          style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: EvacColors.emerald,
                              letterSpacing: 0.2),
                        ),
                      ]),
                    ],
                  ),
                ),

                const SizedBox(width: 10),

                // Emergency call button
                _EmergencyCallButton(onTap: () => HapticFeedback.lightImpact()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ════════════════════════════════════════
  //  STATUS CHIPS  [UI REVAMP]
  // ════════════════════════════════════════
  Widget _buildStatusChips() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: _StatusChipV2(
              painter: _GpsChipPainter(strength: _gpsStrength),
              label: 'GPS SIGNAL',
              value: _gpsLabel,
              valueColor: EvacColors.cyan,
              borderColor: EvacColors.cyan.withOpacity(0.28),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _StatusChipV2(
              painter: _StorageChipPainter(),
              label: 'LOCAL DATA',
              value: _dataVersion,
              valueColor: EvacColors.emerald,
              borderColor: EvacColors.emerald.withOpacity(0.26),
            ),
          ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════
  //  CENTRAL ACTION BUTTON  [UI REVAMP]
  //  Canvas-painted crosshair icon inside
  // ════════════════════════════════════════
  Widget _buildCentralButton(Size size) {
    return AnimatedBuilder(
      animation: Listenable.merge([_pulseCtrl, _pressCtrl, _shimmerCtrl]),
      builder: (_, __) {
        final pulse   = _pulseCtrl.value;
        final pressed = _pressCtrl.value;
        final shimmer = _shimmerCtrl.value;
        final scale   = 1.0 - pressed * 0.04;
        final btnSize = size.width * 0.60;

        return Transform.scale(
          scale: scale,
          child: Stack(
            alignment: Alignment.center,
            children: [

              // ── Outermost faint ring ──────────
              Container(
                width: btnSize + 72 + pulse * 26,
                height: btnSize + 72 + pulse * 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: EvacColors.cyan.withOpacity(0.05 + pulse * 0.04),
                    width: 1,
                  ),
                ),
              ),

              // ── Mid ring ─────────────────────
              Container(
                width: btnSize + 46 + pulse * 16,
                height: btnSize + 46 + pulse * 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: EvacColors.cyan.withOpacity(0.10 + pulse * 0.08),
                    width: 1,
                  ),
                ),
              ),

              // ── Inner glow ring ───────────────
              Container(
                width: btnSize + 20 + pulse * 8,
                height: btnSize + 20 + pulse * 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: EvacColors.cyan.withOpacity(0.20 + pulse * 0.12),
                    width: 1.5,
                  ),
                ),
              ),

              // ── Tick marks on ring ────────────
              CustomPaint(
                size: Size(btnSize + 20 + pulse * 8,
                           btnSize + 20 + pulse * 8),
                painter: _RingTicksPainter(pulse: pulse),
              ),

              // ── Button body ───────────────────
              GestureDetector(
                onTapDown: (_) {
                  HapticFeedback.mediumImpact();
                  _pressCtrl.forward();
                },
                onTapUp: (_) {
                  _pressCtrl.reverse();
                  _onFindRoutePressed();
                },
                onTapCancel: () => _pressCtrl.reverse(),
                child: Container(
                  width: btnSize,
                  height: btnSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: SweepGradient(
                      colors: [
                        EvacColors.cyan.withOpacity(0.88 + pulse * 0.08),
                        EvacColors.cyanDim.withOpacity(0.82 + pulse * 0.08),
                        EvacColors.cyan.withOpacity(0.88 + pulse * 0.08),
                      ],
                      stops: const [0.0, 0.5, 1.0],
                      transform: GradientRotation(shimmer * 2 * math.pi),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: EvacColors.cyan.withOpacity(
                            0.28 + pulse * 0.14),
                        blurRadius: 44,
                        spreadRadius: 4,
                      ),
                      BoxShadow(
                        color: EvacColors.cyan.withOpacity(0.09),
                        blurRadius: 80,
                        spreadRadius: 10,
                      ),
                    ],
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Subtle radial overlay for depth
                      Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              Colors.white.withOpacity(0.08),
                              Colors.transparent,
                            ],
                            stops: const [0.0, 0.6],
                          ),
                        ),
                      ),

                      // Canvas-painted crosshair icon
                      SizedBox(
                        width: btnSize * 0.55,
                        height: btnSize * 0.55,
                        child: CustomPaint(
                          painter: _CrosshairPainter(pressed: pressed),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // ── Text labels OUTSIDE the button circle ──
              // "FIND SAFEST" above the bottom of the button area
              Positioned(
                bottom: 0,
                child: Column(
                  children: [
                    SizedBox(height: btnSize * 0.62),
                    const Text(
                      'FIND SAFEST',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: EvacColors.whiteHigh,
                          letterSpacing: 2.2),
                    ),
                    const Text(
                      'ROUTE NOW',
                      style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w900,
                          color: EvacColors.whiteHigh,
                          letterSpacing: 0.8,
                          height: 1.05),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ════════════════════════════════════════
  //  ZOOM CONTROLS  [UI REVAMP — glass style]
  // ════════════════════════════════════════
  Widget _buildZoomControls() {
    return Column(
      children: [
        _GlassZoomFAB(
          icon: Icons.add_rounded,
          onTap: () => HapticFeedback.selectionClick(),
        ),
        const SizedBox(height: 8),
        _GlassZoomFAB(
          icon: Icons.remove_rounded,
          onTap: () => HapticFeedback.selectionClick(),
        ),
        const SizedBox(height: 8),
        // Separator dot
        Container(
          width: 4, height: 4,
          decoration: const BoxDecoration(
            shape: BoxShape.circle, color: EvacColors.borderLow),
        ),
        const SizedBox(height: 8),
        _GlassZoomFAB(
          icon: Icons.my_location_rounded,
          accentColor: EvacColors.cyan,
          onTap: () {
            HapticFeedback.mediumImpact();
            _openMyLocation();
          },
        ),
      ],
    );
  }

  // ════════════════════════════════════════
  //  PROTOCOL SECTION  [UI REVAMP]
  // ════════════════════════════════════════
  Widget _buildProtocolSection() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          // Protocol badge — refined
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 7),
                decoration: BoxDecoration(
                  color: EvacColors.cyanFaint,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                      color: EvacColors.cyan.withOpacity(0.22), width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedBuilder(
                      animation: _pulseCtrl,
                      builder: (_, __) => Container(
                        width: 6, height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: EvacColors.cyan.withOpacity(
                              0.55 + _pulseCtrl.value * 0.45),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'A* Routing Protocol Active',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: EvacColors.cyan,
                          letterSpacing: 0.3),
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 10),

          const Text(
            'Calculates safest path avoiding flood\nzones & roadblocks in Janiuay.',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 13,
                color: EvacColors.whiteMid,
                height: 1.55,
                letterSpacing: 0.1),
          ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════
  //  SYSTEM POWER  [UI REVAMP]
  //  Segmented bar + more refined layout
  // ════════════════════════════════════════
  Widget _buildSystemPower() {
    final pct = (_systemPower * 100).round();
    final powerColor = _systemPower > 0.50
        ? EvacColors.emerald
        : _systemPower > 0.25
            ? EvacColors.amber
            : EvacColors.danger;

    final batteryIcon = _systemPower > 0.80
        ? Icons.battery_full_rounded
        : _systemPower > 0.50
            ? Icons.battery_5_bar_rounded
            : _systemPower > 0.25
                ? Icons.battery_3_bar_rounded
                : Icons.battery_1_bar_rounded;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: EvacColors.navyCard.withOpacity(0.90),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: powerColor.withOpacity(0.18),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                // Battery icon with glow
                Container(
                  width: 36, height: 36,
                  decoration: BoxDecoration(
                    color: powerColor.withOpacity(0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(batteryIcon, color: powerColor, size: 20),
                ),
                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'SYSTEM POWER',
                            style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w700,
                                color: EvacColors.whiteLow,
                                letterSpacing: 1.4),
                          ),
                          Row(children: [
                            Text(
                              '$pct%',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: powerColor,
                                  letterSpacing: -0.3),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '— Optimized',
                              style: TextStyle(
                                  fontSize: 10,
                                  color: powerColor.withOpacity(0.65),
                                  letterSpacing: 0.1),
                            ),
                          ]),
                        ],
                      ),
                      const SizedBox(height: 7),
                      // Segmented progress bar
                      _SegmentedPowerBar(
                          progress: _systemPower, color: powerColor),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ════════════════════════════════════════
  //  BOTTOM NAV  [UI REVAMP]
  //  Sliding pill indicator
  // ════════════════════════════════════════
  Widget _buildBottomNav() {
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: BoxDecoration(
            color: EvacColors.navyMid.withOpacity(0.95),
            border: Border(
              top: BorderSide(color: EvacColors.borderFaint, width: 1),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _NavItemV2(
                    icon: Icons.warning_amber_rounded,
                    label: 'Emergency',
                    isActive: _activeTab == _NavTab.emergency,
                    activeColor: EvacColors.amber,
                    onTap: () => setState(() => _activeTab = _NavTab.emergency),
                  ),
                  _NavItemV2(
                    icon: Icons.map_rounded,
                    label: 'Route Map',
                    isActive: _activeTab == _NavTab.routeMap,
                    activeColor: EvacColors.cyan,
                    onTap: _openRouteMap,
                  ),
                  _NavItemV2(
                    icon: Icons.admin_panel_settings_rounded,
                    label: 'Admin',
                    isActive: _activeTab == _NavTab.admin,
                    activeColor: EvacColors.emerald,
                    onTap: () {
                      setState(() => _activeTab = _NavTab.admin);
                      Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const AdminLoginScreen()),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  CUSTOM LOCATION PIN WIDGET  [NEW]
// ═══════════════════════════════════════════════════════════
class _LocationPinWidget extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 38, height: 38,
      child: CustomPaint(painter: _LocationPinPainter()),
    );
  }
}

class _LocationPinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2 - 2;

    // Glow
    canvas.drawCircle(Offset(cx, cy), 14,
        Paint()..color = EvacColors.cyan.withOpacity(0.12));

    // Circle body
    canvas.drawCircle(Offset(cx, cy), 11,
        Paint()..color = EvacColors.navySurface);
    canvas.drawCircle(Offset(cx, cy), 11,
        Paint()
          ..color = EvacColors.cyan.withOpacity(0.50)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);

    // Inner dot
    canvas.drawCircle(Offset(cx, cy), 4,
        Paint()..color = EvacColors.cyan);

    // Pin tail
    final tail = Path()
      ..moveTo(cx - 4, cy + 9)
      ..lineTo(cx, size.height - 2)
      ..lineTo(cx + 4, cy + 9)
      ..close();
    canvas.drawPath(tail, Paint()..color = EvacColors.cyan);

    // Accuracy ring
    canvas.drawCircle(Offset(cx, cy), 17,
        Paint()
          ..color = EvacColors.cyan.withOpacity(0.18)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0);
  }

  @override
  bool shouldRepaint(_LocationPinPainter old) => false;
}

// ═══════════════════════════════════════════════════════════
//  EMERGENCY CALL BUTTON  [REVAMPED]
// ═══════════════════════════════════════════════════════════
class _EmergencyCallButton extends StatefulWidget {
  final VoidCallback onTap;
  const _EmergencyCallButton({required this.onTap});

  @override
  State<_EmergencyCallButton> createState() => _EmergencyCallButtonState();
}

class _EmergencyCallButtonState extends State<_EmergencyCallButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double>   _s;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this,
        duration: const Duration(milliseconds: 100));
    _s = Tween<double>(begin: 1.0, end: 0.86)
        .animate(CurvedAnimation(parent: _c, curve: Curves.easeOut));
  }

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown:   (_) => _c.forward(),
      onTapUp:     (_) { _c.reverse(); widget.onTap(); },
      onTapCancel: ()  => _c.reverse(),
      child: ScaleTransition(
        scale: _s,
        child: Container(
          width: 42, height: 42,
          decoration: BoxDecoration(
            color: EvacColors.amber.withOpacity(0.13),
            shape: BoxShape.circle,
            border: Border.all(
                color: EvacColors.amber.withOpacity(0.38), width: 1.5),
          ),
          child: Stack(alignment: Alignment.center, children: [
            Icon(Icons.phone_in_talk_rounded,
                color: EvacColors.amber, size: 18),
            // Urgent dot
            Positioned(
              top: 8, right: 8,
              child: Container(
                width: 6, height: 6,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: EvacColors.danger,
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  STATUS CHIP V2  [REVAMPED]
// ═══════════════════════════════════════════════════════════
class _StatusChipV2 extends StatelessWidget {
  final CustomPainter painter;
  final String        label;
  final String        value;
  final Color         valueColor;
  final Color         borderColor;

  const _StatusChipV2({
    required this.painter,
    required this.label,
    required this.value,
    required this.valueColor,
    required this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(13),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: EvacColors.navyCard.withOpacity(0.88),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 24, height: 24,
                child: CustomPaint(painter: painter),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: const TextStyle(
                            fontSize: 8,
                            fontWeight: FontWeight.w700,
                            color: EvacColors.whiteLow,
                            letterSpacing: 1.1)),
                    const SizedBox(height: 3),
                    Text(value,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: valueColor,
                            letterSpacing: 0.1),
                        overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// GPS signal bars painter
class _GpsChipPainter extends CustomPainter {
  final int strength;
  const _GpsChipPainter({required this.strength});

  @override
  void paint(Canvas canvas, Size size) {
    const barCount = 4;
    final barW = (size.width - (barCount - 1) * 2.5) / barCount;
    for (int i = 0; i < barCount; i++) {
      final h   = 4.0 + i * ((size.height - 4) / (barCount - 1));
      final top = size.height - h;
      final x   = i * (barW + 2.5);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, top, barW, h),
          const Radius.circular(1.5),
        ),
        Paint()..color = i < strength
            ? EvacColors.cyan.withOpacity(0.85)
            : EvacColors.whiteLow,
      );
    }
  }

  @override
  bool shouldRepaint(_GpsChipPainter old) => old.strength != strength;
}

// Storage icon painter
class _StorageChipPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;

    // Cylinder body
    final bodyRect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: 16, height: 20),
        const Radius.circular(4));
    canvas.drawRRect(bodyRect,
        Paint()..color = EvacColors.emerald.withOpacity(0.20));
    canvas.drawRRect(bodyRect,
        Paint()
          ..color = EvacColors.emerald.withOpacity(0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2);

    // Stack lines (database stack)
    for (int i = 0; i < 3; i++) {
      final y = cy - 4 + i * 4.0;
      canvas.drawLine(
        Offset(cx - 6, y), Offset(cx + 6, y),
        Paint()
          ..color = EvacColors.emerald.withOpacity(0.45)
          ..strokeWidth = 0.8,
      );
    }
  }

  @override
  bool shouldRepaint(_StorageChipPainter old) => false;
}

// ═══════════════════════════════════════════════════════════
//  RING TICKS PAINTER  [NEW]
//  Draws subtle compass-like tick marks on the pulse ring
// ═══════════════════════════════════════════════════════════
class _RingTicksPainter extends CustomPainter {
  final double pulse;
  const _RingTicksPainter({required this.pulse});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r  = math.min(cx, cy) - 0.5;

    final tickPaint = Paint()
      ..color = EvacColors.cyan.withOpacity(0.25 + pulse * 0.12)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    // 8 major ticks + 8 minor ticks
    for (int i = 0; i < 16; i++) {
      final angle = (i / 16) * 2 * math.pi;
      final isMajor = i % 2 == 0;
      final tickLen = isMajor ? 7.0 : 4.0;
      final outer = Offset(cx + math.cos(angle) * r, cy + math.sin(angle) * r);
      final inner = Offset(
          cx + math.cos(angle) * (r - tickLen),
          cy + math.sin(angle) * (r - tickLen));
      canvas.drawLine(inner, outer,
          tickPaint..color = EvacColors.cyan.withOpacity(
              isMajor ? 0.35 + pulse * 0.15 : 0.18 + pulse * 0.08));
    }
  }

  @override
  bool shouldRepaint(_RingTicksPainter old) => old.pulse != pulse;
}

// ═══════════════════════════════════════════════════════════
//  CROSSHAIR PAINTER  [NEW]
//  Navigation crosshair drawn on canvas inside central button
// ═══════════════════════════════════════════════════════════
class _CrosshairPainter extends CustomPainter {
  final double pressed;
  const _CrosshairPainter({required this.pressed});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r  = math.min(cx, cy);

    final paint = Paint()
      ..color = EvacColors.deepNavy.withOpacity(0.85 - pressed * 0.15)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // Outer circle
    canvas.drawCircle(Offset(cx, cy), r * 0.85, paint..strokeWidth = 2.0);

    // Cross lines (with gap in center)
    final gap = r * 0.22;
    // Horizontal
    canvas.drawLine(Offset(cx - r * 0.85, cy), Offset(cx - gap, cy), paint..strokeWidth = 2.5);
    canvas.drawLine(Offset(cx + gap, cy), Offset(cx + r * 0.85, cy), paint..strokeWidth = 2.5);
    // Vertical
    canvas.drawLine(Offset(cx, cy - r * 0.85), Offset(cx, cy - gap), paint..strokeWidth = 2.5);
    canvas.drawLine(Offset(cx, cy + gap), Offset(cx, cy + r * 0.85), paint..strokeWidth = 2.5);

    // Arrow head (pointing top-right = navigation direction)
    final arrowPaint = Paint()
      ..color = EvacColors.deepNavy.withOpacity(0.90 - pressed * 0.15)
      ..style = PaintingStyle.fill;

    final arrow = Path()
      ..moveTo(cx + r * 0.22, cy - r * 0.22)            // tip
      ..lineTo(cx - r * 0.06, cy - r * 0.50)            // left wing
      ..lineTo(cx + r * 0.22, cy - r * 0.22)            // back to tip
      ..lineTo(cx + r * 0.50, cy + r * 0.06)            // right wing
      ..close();
    canvas.drawPath(arrow, arrowPaint);

    // Center dot
    canvas.drawCircle(Offset(cx, cy), 4,
        Paint()..color = EvacColors.deepNavy.withOpacity(0.9));
    canvas.drawCircle(Offset(cx, cy), 2,
        Paint()..color = Colors.white.withOpacity(0.40));
  }

  @override
  bool shouldRepaint(_CrosshairPainter old) => old.pressed != pressed;
}

// ═══════════════════════════════════════════════════════════
//  SEGMENTED POWER BAR  [NEW]
// ═══════════════════════════════════════════════════════════
class _SegmentedPowerBar extends StatelessWidget {
  final double progress;
  final Color  color;
  const _SegmentedPowerBar({required this.progress, required this.color});

  @override
  Widget build(BuildContext context) {
    const segments = 12;
    final filled = (progress * segments).round();

    return Row(
      children: List.generate(segments, (i) {
        final isActive = i < filled;
        return Expanded(
          child: Container(
            height: 5,
            margin: EdgeInsets.only(right: i < segments - 1 ? 2 : 0),
            decoration: BoxDecoration(
              color: isActive
                  ? color.withOpacity(0.85)
                  : EvacColors.whiteFaint,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        );
      }),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  GLASS ZOOM FAB  [REVAMPED — consistent with map_screen]
// ═══════════════════════════════════════════════════════════
class _GlassZoomFAB extends StatefulWidget {
  final IconData icon;
  final Color?   accentColor;
  final VoidCallback onTap;
  const _GlassZoomFAB({
    required this.icon,
    required this.onTap,
    this.accentColor,
  });

  @override
  State<_GlassZoomFAB> createState() => _GlassZoomFABState();
}

class _GlassZoomFABState extends State<_GlassZoomFAB>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double>   _s;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this,
        duration: const Duration(milliseconds: 90));
    _s = Tween<double>(begin: 1.0, end: 0.86)
        .animate(CurvedAnimation(parent: _c, curve: Curves.easeOut));
  }

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accentColor;
    return GestureDetector(
      onTapDown:   (_) => _c.forward(),
      onTapUp:     (_) { _c.reverse(); widget.onTap(); },
      onTapCancel: ()  => _c.reverse(),
      child: ScaleTransition(
        scale: _s,
        child: ClipOval(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Container(
              width: 46, height: 46,
              decoration: BoxDecoration(
                color: accent != null
                    ? accent.withOpacity(0.14)
                    : EvacColors.navyCard.withOpacity(0.88),
                shape: BoxShape.circle,
                border: Border.all(
                  color: accent != null
                      ? accent.withOpacity(0.38)
                      : EvacColors.borderMid,
                  width: 1,
                ),
              ),
              child: Icon(widget.icon,
                  color: accent ?? EvacColors.whiteHigh, size: 20),
            ),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  NAV ITEM V2  [REVAMPED — pill indicator style]
// ═══════════════════════════════════════════════════════════
class _NavItemV2 extends StatelessWidget {
  final IconData icon;
  final String   label;
  final bool     isActive;
  final Color    activeColor;
  final VoidCallback onTap;

  const _NavItemV2({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeInOutCubic,
              padding: EdgeInsets.symmetric(
                horizontal: isActive ? 16 : 10,
                vertical: 7,
              ),
              decoration: BoxDecoration(
                color: isActive
                    ? activeColor.withOpacity(0.16)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                border: isActive
                    ? Border.all(
                        color: activeColor.withOpacity(0.28), width: 1)
                    : null,
              ),
              child: Icon(
                icon,
                color: isActive ? activeColor : EvacColors.whiteLow,
                size: 22,
              ),
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 280),
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w400,
                  color: isActive ? activeColor : EvacColors.whiteLow,
                  letterSpacing: isActive ? 0.3 : 0.1),
              child: Text(label),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  RICH BACKGROUND PAINTER  [REVAMPED]
//  Node graph + circuit traces + glows
// ═══════════════════════════════════════════════════════════
class _RichBackgroundPainter extends CustomPainter {
  final double pulse;
  const _RichBackgroundPainter({required this.pulse});

  // Normalized node positions
  static const _nodes = [
    Offset(0.08, 0.10), Offset(0.30, 0.07), Offset(0.60, 0.05),
    Offset(0.88, 0.12), Offset(0.95, 0.28),
    Offset(0.05, 0.30), Offset(0.22, 0.28), Offset(0.50, 0.25),
    Offset(0.75, 0.22), Offset(0.92, 0.45),
    Offset(0.10, 0.55), Offset(0.35, 0.52), Offset(0.62, 0.50),
    Offset(0.82, 0.58), Offset(0.97, 0.65),
    Offset(0.06, 0.75), Offset(0.28, 0.78), Offset(0.52, 0.72),
    Offset(0.74, 0.80), Offset(0.92, 0.82),
    Offset(0.15, 0.92), Offset(0.42, 0.94), Offset(0.68, 0.90),
    Offset(0.88, 0.95),
  ];

  static const _edges = [
    [0,1],[1,2],[2,3],[3,4],[0,5],[1,6],[2,7],[3,8],[4,9],
    [5,6],[6,7],[7,8],[8,9],[5,10],[6,11],[7,12],[8,13],[9,14],
    [10,11],[11,12],[12,13],[13,14],[10,15],[11,16],[12,17],
    [13,18],[14,19],[15,16],[16,17],[17,18],[18,19],[15,20],
    [16,21],[17,22],[18,23],[20,21],[21,22],[22,23],
    [1,7],[7,13],[6,12],[2,8],[8,14],
  ];

  // Highlighted route path (visual motif)
  static const _route = [20, 15, 10, 5, 6, 7, 12, 13, 14];

  @override
  void paint(Canvas canvas, Size size) {
    final px = _nodes
        .map((n) => Offset(n.dx * size.width, n.dy * size.height))
        .toList();

    // ── Dot grid ─────────────────────────
    final dotPaint = Paint()..color = Colors.white.withOpacity(0.016);
    for (double x = 0; x < size.width; x += 28) {
      for (double y = 0; y < size.height; y += 28) {
        canvas.drawCircle(Offset(x, y), 1, dotPaint);
      }
    }

    // ── Background edges ──────────────────
    final edgePaint = Paint()
      ..color = Colors.white.withOpacity(0.028)
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;

    for (final e in _edges) {
      canvas.drawLine(px[e[0]], px[e[1]], edgePaint);
    }

    // ── Route highlight ───────────────────
    final routePaint = Paint()
      ..color = EvacColors.cyan.withOpacity(0.07 + pulse * 0.04)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < _route.length - 1; i++) {
      canvas.drawLine(px[_route[i]], px[_route[i + 1]], routePaint);
    }

    // ── Circuit corner traces (decorative) ─
    _drawCircuitTrace(canvas, size, pulse);

    // ── Nodes ─────────────────────────────
    for (int i = 0; i < px.length; i++) {
      final isRoute = _route.contains(i);
      final isExit  = i == _route.last;
      canvas.drawCircle(px[i],
        isExit ? 4.0 : isRoute ? 2.8 : 1.5,
        Paint()..color = isExit
            ? EvacColors.amber.withOpacity(0.55)
            : isRoute
                ? EvacColors.cyan.withOpacity(0.35 + pulse * 0.15)
                : Colors.white.withOpacity(0.08),
      );
    }

    // ── Center bloom (behind button) ───────
    final center = Offset(size.width * 0.50, size.height * 0.47);
    canvas.drawCircle(center, 200,
        Paint()
          ..shader = ui.Gradient.radial(center, 200, [
            EvacColors.cyan.withOpacity(0.06 + pulse * 0.04),
            Colors.transparent,
          ]));

    // ── Bottom-left amber accent ───────────
    final bl = Offset(size.width * 0.12, size.height * 0.92);
    canvas.drawCircle(bl, 130,
        Paint()
          ..shader = ui.Gradient.radial(bl, 130, [
            EvacColors.amber.withOpacity(0.04 + pulse * 0.025),
            Colors.transparent,
          ]));
  }

  void _drawCircuitTrace(Canvas canvas, Size size, double pulse) {
    final tracePaint = Paint()
      ..color = EvacColors.cyan.withOpacity(0.06 + pulse * 0.03)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Bottom-right corner trace
    final brx = size.width * 0.78;
    final bry = size.height * 0.88;
    final path = Path()
      ..moveTo(brx, bry)
      ..lineTo(brx + 30, bry)
      ..lineTo(brx + 30, bry - 20)
      ..lineTo(brx + 50, bry - 20);
    canvas.drawPath(path, tracePaint);

    // Small node dots on trace
    canvas.drawCircle(Offset(brx, bry), 2.5,
        Paint()..color = EvacColors.cyan.withOpacity(0.25 + pulse * 0.12));
    canvas.drawCircle(Offset(brx + 50, bry - 20), 2.5,
        Paint()..color = EvacColors.amber.withOpacity(0.40 + pulse * 0.15));

    // Top-left corner trace
    final tlx = size.width * 0.06;
    final tly = size.height * 0.16;
    final path2 = Path()
      ..moveTo(tlx, tly)
      ..lineTo(tlx + 40, tly)
      ..lineTo(tlx + 40, tly + 15)
      ..lineTo(tlx + 60, tly + 15);
    canvas.drawPath(path2, tracePaint);
    canvas.drawCircle(Offset(tlx + 60, tly + 15), 2,
        Paint()..color = EvacColors.cyan.withOpacity(0.20 + pulse * 0.10));
  }

  @override
  bool shouldRepaint(_RichBackgroundPainter old) => old.pulse != pulse;
}