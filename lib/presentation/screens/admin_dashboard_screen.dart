import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../state/database_provider.dart';
import '../state/road_status_provider.dart' as road_provider;
import '../../data/models/evacuation_center.dart';
import 'admin_login_screen.dart';

// ════════════════════════════════════════════════════════════
//  SMARTEVAC — admin_dashboard_screen.dart
//  MDRRMO Command Dashboard with 3 tabs:
//    [0] OVERVIEW   — Live stats, evac center status, activity log
//    [1] ROAD CTRL  — Block / unblock road segments dynamically
//    [2] ALERTS     — Trigger calamity alarms (earthquake/flood/typhoon)
// ════════════════════════════════════════════════════════════

// ─────────────────────────────────────────
//  DESIGN TOKENS
// ─────────────────────────────────────────
class EvacColors {
  static const deepNavy    = Color(0xFF080D1A);
  static const navyMid     = Color(0xFF0D1525);
  static const navySurface = Color(0xFF121E36);
  static const navyCard    = Color(0xFF162240);
  static const navyCardAlt = Color(0xFF1A2845);
  static const navyBorder  = Color(0xFF1E2E4A);

  static const cyan        = Color(0xFF00D4FF);
  static const cyanDim     = Color(0xFF0099BB);
  static const cyanFaint   = Color(0x1500D4FF);
  static const cyanGlow    = Color(0x3300D4FF);

  static const amber       = Color(0xFFFFB020);
  static const amberDim    = Color(0xFFCC8A10);
  static const amberFaint  = Color(0x15FFB020);

  static const emerald     = Color(0xFF10B981);
  static const emeraldDim  = Color(0xFF0D9268);
  static const emeraldFaint= Color(0x1510B981);

  static const danger      = Color(0xFFFF4444);
  static const dangerDim   = Color(0xFFCC2222);
  static const dangerFaint = Color(0x15FF4444);

  static const violet      = Color(0xFF7C6FE0);
  static const violetFaint = Color(0x157C6FE0);

  static const whiteHigh   = Color(0xF2FFFFFF);
  static const whiteMid    = Color(0x99FFFFFF);
  static const whiteLow    = Color(0x44FFFFFF);
  static const whiteFaint  = Color(0x18FFFFFF);
  static const borderFaint = Color(0x18FFFFFF);
  static const borderLow   = Color(0x28FFFFFF);
  static const borderMid   = Color(0x40FFFFFF);
}

// ─────────────────────────────────────────
//  DATA MODELS
// ─────────────────────────────────────────
enum RoadStatus { open, blocked, flooded, damaged }

class RoadSegment {
  final String   id;
  final String   name;
  final String   from;
  final String   to;
  RoadStatus     status;
  final bool     isMajor;

  RoadSegment({
    required this.id,
    required this.name,
    required this.from,
    required this.to,
    required this.status,
    this.isMajor = false,
  });
}

class EvacCenter {
  final String   id;
  final String   name;
  final String   barangay;
  int            occupancy;
  final int      capacity;
  bool           isOpen;
  final bool     hasMedical;

  EvacCenter({
    required this.id,
    required this.name,
    required this.barangay,
    required this.occupancy,
    required this.capacity,
    required this.isOpen,
    required this.hasMedical,
  });

  double get occupancyPct => (occupancy / capacity).clamp(0.0, 1.0);
}

enum AlarmType { none, earthquake, flashFlood, typhoon }
enum AlarmLevel { none, advisory, warning, critical }

class ActivityLog {
  final DateTime time;
  final String   message;
  final Color    color;

  ActivityLog({
    required this.time,
    required this.message,
    required this.color,
  });
}

// ════════════════════════════════════════════════════════════
//  ADMIN DASHBOARD SCREEN
// ════════════════════════════════════════════════════════════
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen>
    with TickerProviderStateMixin {

  // ── Tab controller ────────────────────
  late final TabController _tabCtrl;

  // ── Animation controllers ─────────────
  late final AnimationController _entryCtrl;
  late final AnimationController _pulseCtrl;
  late final AnimationController _alarmCtrl;
  late final AnimationController _statsCountCtrl;

  // ── Alarm state ───────────────────────
  AlarmType  _activeAlarm = AlarmType.none;
  AlarmLevel _alarmLevel  = AlarmLevel.none;
  bool       _alarmConfirmPending = false;
  AlarmType? _pendingAlarmType;
  AlarmLevel? _pendingAlarmLevel;

  // ── Live stats ────────────────────────
  int    _activeUsers    = 247;
  int    _routesComputed = 89;
  int    _blockedRoads   = 2;
  int    _openCenters    = 4;
  double _systemUptime   = 99.7;
  Timer? _liveTimer;

  // ── Road segments ─────────────────────
  late final List<RoadSegment> _roads;

  // ── Evac centers ─────────────────────
  // Now loaded from database via Provider
  bool _hasSyncedCenters = false;
  String _centerSearchQuery = '';
  DateTime? _lastUpdated;
  final Map<int, TextEditingController> _centerControllers = {};
  
  TextEditingController _getControllerForCenter(int centerId) {
    if (!_centerControllers.containsKey(centerId)) {
      _centerControllers[centerId] = TextEditingController();
    }
    return _centerControllers[centerId]!;
  }
  
  void _handleCustomAdd(EvacuationCenter c) {
    final controller = _getControllerForCenter(c.centerId!);
    final count = int.tryParse(controller.text) ?? 0;
    if (count <= 0) return;
    
    final maxAdd = c.maxCapacity - c.currentOccupancy;
    final actualAdd = count > maxAdd ? maxAdd : count;
    
    if (actualAdd <= 0) return;
    
    context.read<DatabaseProvider>().addPeopleToCenter(c.centerId!, actualAdd);
    _addLog(
      '$actualAdd people added to ${c.centerName}',
      EvacColors.emerald,
    );
    controller.clear();
    HapticFeedback.lightImpact();
  }
  
  void _handleCustomRemove(EvacuationCenter c) {
    final controller = _getControllerForCenter(c.centerId!);
    final count = int.tryParse(controller.text) ?? 0;
    if (count <= 0) return;
    
    final maxRemove = c.currentOccupancy;
    final actualRemove = count > maxRemove ? maxRemove : count;
    
    if (actualRemove <= 0) return;
    
    context.read<DatabaseProvider>().removePeopleFromCenter(c.centerId!, actualRemove);
    _addLog(
      '$actualRemove people removed from ${c.centerName}',
      EvacColors.amber,
    );
    controller.clear();
    HapticFeedback.lightImpact();
  }
  
  List<EvacuationCenter> _getCenters() {
    final centers = context.watch<DatabaseProvider>().evacuationCenters;
    if (_centerSearchQuery.isEmpty) return centers;
    return centers.where((c) => 
      c.centerName.toLowerCase().contains(_centerSearchQuery.toLowerCase())
    ).toList();
  }

  // ── Activity log ─────────────────────
  final List<ActivityLog> _logs = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Only sync once to prevent database locks and spam
    if (!_hasSyncedCenters) {
      _hasSyncedCenters = true;
      _loadDataFromDatabase();
    }
  }

  Future<void> _loadDataFromDatabase() async {
    final dbProvider = context.read<DatabaseProvider>();
    // Sync evacuation centers from landmarks (only if empty)
    await dbProvider.syncEvacuationCentersFromLandmarks();
    await dbProvider.loadEvacuationCenters();
    await dbProvider.loadRecentUpdates();
    setState(() {
      _lastUpdated = DateTime.now();
    });
  }

  Future<void> _onRefresh() async {
    HapticFeedback.lightImpact();
    await _loadDataFromDatabase();
    return;
  }

  @override
  void initState() {
    super.initState();

    _tabCtrl = TabController(length: 3, vsync: this);

    _entryCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900))
      ..forward();

    _pulseCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 2000))
      ..repeat(reverse: true);

    _alarmCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 600))
      ..repeat(reverse: true);

    _statsCountCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1200))
      ..forward();

    _initRoads();
    _initLogs();
    _startLiveUpdates();
  }

  void _initRoads() {
    _roads = [
      RoadSegment(id: 'R1', name: 'Rizal Avenue',
          from: 'Poblacion', to: 'Brgy. Agusipan',
          status: RoadStatus.open, isMajor: true),
      RoadSegment(id: 'R2', name: 'Don Lucilo St.',
          from: 'Town Hall', to: 'Cultural Center',
          status: RoadStatus.open, isMajor: true),
      RoadSegment(id: 'R3', name: 'Quezon St.',
          from: 'Public Market', to: 'Brgy. Cubay',
          status: RoadStatus.flooded),
      RoadSegment(id: 'R4', name: 'Mabini St.',
          from: 'Plaza', to: 'Brgy. Pal-agon',
          status: RoadStatus.blocked),
      RoadSegment(id: 'R5', name: 'National Highway',
          from: 'Janiuay', to: 'Iloilo City',
          status: RoadStatus.open, isMajor: true),
      RoadSegment(id: 'R6', name: 'Barangay Road 7',
          from: 'Poblacion', to: 'Brgy. Buenavista',
          status: RoadStatus.open),
      RoadSegment(id: 'R7', name: 'Cag-an Road',
          from: 'Brgy. Cag-an', to: 'Poblacion',
          status: RoadStatus.damaged),
      RoadSegment(id: 'R8', name: 'Agusipan Loop',
          from: 'Brgy. Agusipan', to: 'National Highway',
          status: RoadStatus.open),
    ];
  }

  void _initLogs() {
    final now = DateTime.now();
    _logs.addAll([
      ActivityLog(
          time: now.subtract(const Duration(minutes: 2)),
          message: 'Road R4 (Mabini St.) marked as BLOCKED',
          color: EvacColors.danger),
      ActivityLog(
          time: now.subtract(const Duration(minutes: 8)),
          message: 'Road R3 (Quezon St.) marked as FLOODED',
          color: EvacColors.amber),
      ActivityLog(
          time: now.subtract(const Duration(minutes: 15)),
          message: 'Evac Center C3 capacity updated to 310',
          color: EvacColors.cyan),
      ActivityLog(
          time: now.subtract(const Duration(minutes: 23)),
          message: 'System sync completed — 247 active users',
          color: EvacColors.emerald),
      ActivityLog(
          time: now.subtract(const Duration(hours: 1)),
          message: 'Admin session started — Officer Cruz',
          color: EvacColors.whiteMid),
    ]);
  }

  void _startLiveUpdates() {
    _liveTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      setState(() {
        _activeUsers    += (math.Random().nextInt(5) - 2).clamp(-5, 5);
        _routesComputed += math.Random().nextInt(3);
        _activeUsers     = _activeUsers.clamp(200, 300);
      });
    });
  }

  // ── Logout ───────────────────────────
  void _logout() {
    HapticFeedback.mediumImpact();
    context.read<DatabaseProvider>().logout();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => const AdminLoginScreen(),
      ),
    );
  }

  // ── Road blocking ─────────────────────
  void _setRoadStatus(RoadSegment road, RoadStatus newStatus) {
    setState(() {
      road.status = newStatus;
      _blockedRoads = _roads
          .where((r) => r.status != RoadStatus.open)
          .length;
      _addLog(
        'Road ${road.id} (${road.name}) → ${newStatus.name.toUpperCase()}',
        _statusColor(newStatus),
      );
    });
    
    // Update shared road status provider for user map
    final roadStatusProvider = context.read<road_provider.RoadStatusProvider>();
    roadStatusProvider.setRoadStatus(road.id, newStatus as road_provider.RoadStatus);
    
    final dbProvider = context.read<DatabaseProvider>();
    dbProvider.logRoadStatusChange(road.id, newStatus.name.toUpperCase());
    
    HapticFeedback.mediumImpact();
  }

  // ── Alarm trigger ─────────────────────
  void _requestAlarm(AlarmType type, AlarmLevel level) {
    setState(() {
      _alarmConfirmPending = true;
      _pendingAlarmType    = type;
      _pendingAlarmLevel   = level;
    });
  }

  void _confirmAlarm() {
    final type  = _pendingAlarmType!;
    final level = _pendingAlarmLevel!;
    setState(() {
      _activeAlarm         = type;
      _alarmLevel          = level;
      _alarmConfirmPending = false;
      _pendingAlarmType    = null;
      _pendingAlarmLevel   = null;
    });
    _addLog(
      '⚠ ALARM TRIGGERED: ${_alarmName(type)} — ${level.name.toUpperCase()}',
      _alarmColor(type),
    );
    
    final dbProvider = context.read<DatabaseProvider>();
    dbProvider.logAlarmTrigger(_alarmName(type), level.name.toUpperCase());
    
    HapticFeedback.heavyImpact();
  }

  void _cancelAlarm() {
    setState(() {
      _activeAlarm         = AlarmType.none;
      _alarmLevel          = AlarmLevel.none;
      _alarmConfirmPending = false;
      _pendingAlarmType    = null;
      _pendingAlarmLevel   = null;
    });
    _addLog('Alarm cancelled by operator', EvacColors.whiteMid);
    HapticFeedback.lightImpact();
  }

  void _dismissConfirm() {
    setState(() {
      _alarmConfirmPending = false;
      _pendingAlarmType    = null;
      _pendingAlarmLevel   = null;
    });
  }

  void _addLog(String message, Color color) {
    setState(() {
      _logs.insert(0, ActivityLog(
        time: DateTime.now(),
        message: message,
        color: color,
      ));
      if (_logs.length > 20) _logs.removeLast();
    });
  }

  // ── Helpers ───────────────────────────
  Color _statusColor(RoadStatus s) => switch (s) {
    RoadStatus.open    => EvacColors.emerald,
    RoadStatus.blocked => EvacColors.danger,
    RoadStatus.flooded => EvacColors.amber,
    RoadStatus.damaged => EvacColors.violet,
  };

  String _statusLabel(RoadStatus s) => switch (s) {
    RoadStatus.open    => 'OPEN',
    RoadStatus.blocked => 'BLOCKED',
    RoadStatus.flooded => 'FLOODED',
    RoadStatus.damaged => 'DAMAGED',
  };

  String _alarmName(AlarmType t) => switch (t) {
    AlarmType.none       => 'None',
    AlarmType.earthquake => 'Earthquake',
    AlarmType.flashFlood => 'Flash Flood',
    AlarmType.typhoon    => 'Typhoon',
  };

  Color _alarmColor(AlarmType t) => switch (t) {
    AlarmType.none       => EvacColors.whiteMid,
    AlarmType.earthquake => EvacColors.violet,
    AlarmType.flashFlood => EvacColors.cyan,
    AlarmType.typhoon    => EvacColors.amber,
  };

  IconData _alarmIcon(AlarmType t) => switch (t) {
    AlarmType.none       => Icons.notifications_off_rounded,
    AlarmType.earthquake => Icons.crisis_alert_rounded,
    AlarmType.flashFlood => Icons.water_rounded,
    AlarmType.typhoon    => Icons.air_rounded,
  };

  @override
  void dispose() {
    _tabCtrl.dispose();
    _entryCtrl.dispose();
    _pulseCtrl.dispose();
    _alarmCtrl.dispose();
    _statsCountCtrl.dispose();
    _liveTimer?.cancel();
    // Dispose all center controllers
    for (final controller in _centerControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: EvacColors.deepNavy,
      body: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _DotGridPainter(),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                _buildTopBar(),
                if (_activeAlarm != AlarmType.none) _buildAlarmBanner(),
                _buildTabBar(),
                Expanded(
                  child: TabBarView(
                    controller: _tabCtrl,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      _buildOverviewTab(),
                      _buildRoadControlTab(),
                      _buildAlertTab(),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (_alarmConfirmPending)
            _buildConfirmOverlay(),
        ],
      ),
    );
  }

  // ════════════════════════════════════════
  //  TOP BAR - FIXED OVERFLOW
  // ════════════════════════════════════════
  Widget _buildTopBar() {
    return AnimatedBuilder(
      animation: _alarmCtrl,
      builder: (_, __) {
        final hasAlarm = _activeAlarm != AlarmType.none;
        return Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: hasAlarm
                ? _alarmColor(_activeAlarm)
                    .withOpacity(0.10 + _alarmCtrl.value * 0.06)
                : EvacColors.navyCard,
            border: Border(
              bottom: BorderSide(
                color: hasAlarm
                    ? _alarmColor(_activeAlarm).withOpacity(0.35)
                    : EvacColors.borderFaint,
                width: 1,
              ),
            ),
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: () => Navigator.of(context).maybePop(),
                child: Container(
                  width: 34, height: 34,
                  decoration: BoxDecoration(
                    color: EvacColors.whiteFaint,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.arrow_back_ios_new_rounded,
                      color: EvacColors.whiteHigh, size: 14),
                ),
              ),
              const SizedBox(width: 10),

              Container(
                width: 34, height: 34,
                decoration: BoxDecoration(
                  color: EvacColors.cyanFaint,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: EvacColors.cyan.withOpacity(0.30), width: 1),
                ),
                child: const Icon(Icons.admin_panel_settings_rounded,
                    color: EvacColors.cyan, size: 18),
              ),
              const SizedBox(width: 10),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('MDRRMO COMMAND',
                        style: TextStyle(
                            fontSize: 8,
                            fontWeight: FontWeight.w700,
                            color: EvacColors.whiteLow,
                            letterSpacing: 1.4)),
                    const SizedBox(height: 1),
                    Row(children: [
                      const Text('Admin Dashboard',
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: EvacColors.whiteHigh,
                              letterSpacing: -0.2)),
                      const SizedBox(width: 6),
                      AnimatedBuilder(
                        animation: _pulseCtrl,
                        builder: (_, __) => Row(children: [
                          Container(
                            width: 5, height: 5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: EvacColors.emerald.withOpacity(
                                  0.6 + _pulseCtrl.value * 0.4),
                            ),
                          ),
                          const SizedBox(width: 3),
                          const Text('LIVE',
                              style: TextStyle(
                                  fontSize: 8,
                                  fontWeight: FontWeight.w700,
                                  color: EvacColors.emerald,
                                  letterSpacing: 1.0)),
                        ]),
                      ),
                    ]),
                  ],
                ),
              ),

              // Uptime chip + logout - COMPACT
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: EvacColors.emeraldFaint,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                          color: EvacColors.emerald.withOpacity(0.28), width: 1),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${_systemUptime.toStringAsFixed(1)}%',
                            style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: EvacColors.emerald,
                                letterSpacing: -0.3)),
                        const Text('UPTIME',
                            style: TextStyle(
                                fontSize: 7,
                                fontWeight: FontWeight.w700,
                                color: EvacColors.emerald,
                                letterSpacing: 0.8)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: _logout,
                    child: Container(
                      width: 32, height: 32,
                      decoration: BoxDecoration(
                        color: EvacColors.dangerFaint,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: EvacColors.danger.withOpacity(0.30), width: 1),
                      ),
                      child: const Icon(Icons.logout_rounded,
                          color: EvacColors.danger, size: 16),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAlarmBanner() {
    return AnimatedBuilder(
      animation: _alarmCtrl,
      builder: (_, __) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        color: _alarmColor(_activeAlarm)
            .withOpacity(0.15 + _alarmCtrl.value * 0.08),
        child: Row(children: [
          Icon(_alarmIcon(_activeAlarm),
              color: _alarmColor(_activeAlarm), size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '⚠  ACTIVE ALARM: ${_alarmName(_activeAlarm).toUpperCase()} — '
              '${_alarmLevel.name.toUpperCase()}',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: _alarmColor(_activeAlarm),
                  letterSpacing: 0.8),
            ),
          ),
          GestureDetector(
            onTap: _cancelAlarm,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _alarmColor(_activeAlarm).withOpacity(0.20),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                    color: _alarmColor(_activeAlarm).withOpacity(0.40),
                    width: 1),
              ),
              child: const Text('CANCEL',
                  style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: EvacColors.whiteHigh,
                      letterSpacing: 1.2)),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _buildTabBar() {
    return Container(
      decoration: BoxDecoration(
        color: EvacColors.navyMid,
        border: const Border(
          bottom: BorderSide(color: EvacColors.borderFaint, width: 1),
        ),
      ),
      child: TabBar(
        controller: _tabCtrl,
        indicatorColor: EvacColors.cyan,
        indicatorWeight: 2,
        indicatorSize: TabBarIndicatorSize.tab,
        labelColor: EvacColors.cyan,
        unselectedLabelColor: EvacColors.whiteLow,
        labelStyle: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0),
        unselectedLabelStyle: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.8),
        dividerColor: Colors.transparent,
        tabs: const [
          Tab(text: 'OVERVIEW'),
          Tab(text: 'ROAD CTRL'),
          Tab(text: 'ALERTS'),
        ],
      ),
    );
  }

  Widget _buildOverviewTab() {
    return RefreshIndicator(
      onRefresh: _onRefresh,
      color: EvacColors.cyan,
      backgroundColor: EvacColors.navyCard,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _buildStatCards(),
          const SizedBox(height: 14),
          _buildEvacCenterHeader(),
          const SizedBox(height: 10),
          _buildSearchBar(),
          const SizedBox(height: 10),
          ..._getCenters().map((c) => _buildCenterCard(c)),
          if (_getCenters().isEmpty && _centerSearchQuery.isNotEmpty)
            _buildEmptySearchResult(),
          const SizedBox(height: 14),
          _buildLastUpdatedChip(),
          const SizedBox(height: 14),
          _sectionHeader('ACTIVITY LOG', Icons.history_rounded,
              EvacColors.whiteMid),
          const SizedBox(height: 10),
          _buildActivityLog(),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildEvacCenterHeader() {
    final allCenters = context.read<DatabaseProvider>().evacuationCenters;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: EvacColors.cyanFaint,
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Icon(Icons.location_city_rounded, 
              color: EvacColors.cyan, size: 18),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('EVACUATION CENTERS',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: EvacColors.cyan,
                      letterSpacing: 1.2)),
              Text('${allCenters.length} total centers',
                  style: const TextStyle(
                      fontSize: 10,
                      color: EvacColors.whiteLow)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSearchBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: EvacColors.navyCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: EvacColors.borderFaint, width: 1),
      ),
      child: Row(
        children: [
          const Icon(Icons.search_rounded, 
              color: EvacColors.whiteLow, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              style: const TextStyle(
                  fontSize: 12,
                  color: EvacColors.whiteHigh),
              decoration: const InputDecoration(
                hintText: 'Search centers...',
                hintStyle: TextStyle(
                    fontSize: 12,
                    color: EvacColors.whiteLow),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              onChanged: (value) {
                setState(() {
                  _centerSearchQuery = value;
                });
              },
            ),
          ),
          if (_centerSearchQuery.isNotEmpty)
            GestureDetector(
              onTap: () {
                setState(() {
                  _centerSearchQuery = '';
                });
              },
              child: const Icon(Icons.close_rounded,
                  color: EvacColors.whiteLow, size: 16),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptySearchResult() {
    return Container(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Icon(Icons.search_off_rounded,
              color: EvacColors.whiteLow.withOpacity(0.5), size: 40),
          const SizedBox(height: 10),
          Text('No centers found for "$_centerSearchQuery"',
              style: const TextStyle(
                  fontSize: 12,
                  color: EvacColors.whiteLow)),
        ],
      ),
    );
  }

  Widget _buildLastUpdatedChip() {
    if (_lastUpdated == null) return const SizedBox.shrink();
    
    final diff = DateTime.now().difference(_lastUpdated!);
    String timeText;
    if (diff.inSeconds < 60) {
      timeText = 'Just now';
    } else if (diff.inMinutes < 60) {
      timeText = '${diff.inMinutes}m ago';
    } else {
      timeText = '${diff.inHours}h ago';
    }
    
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: EvacColors.navyMid,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: EvacColors.borderFaint, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.refresh_rounded,
                color: EvacColors.whiteLow.withOpacity(0.6), size: 12),
            const SizedBox(width: 6),
            Text('Updated $timeText',
                style: TextStyle(
                    fontSize: 10,
                    color: EvacColors.whiteLow.withOpacity(0.6))),
          ],
        ),
      ),
    );
  }

  // ── Stat cards 2×2 - DYNAMIC REAL DATA
  Widget _buildStatCards() {
    final dbProvider = context.watch<DatabaseProvider>();
    final centers = dbProvider.evacuationCenters;
    
    // Calculate real dynamic stats
    final totalEvacuees = centers.fold(0, (sum, c) => sum + c.currentOccupancy);
    final totalCapacity = centers.fold(0, (sum, c) => sum + c.maxCapacity);
    final availableCapacity = totalCapacity - totalEvacuees;
    final openCenters = centers.where((c) => c.currentStatus == 'Open').length;
    final blockedRoads = _roads.where((r) => r.status != RoadStatus.open).length;
    
    final stats = [
      _StatData('Total Evacuees',    '$totalEvacuees',
          EvacColors.cyan,    Icons.people_rounded),
      _StatData('Available Slots', '$availableCapacity',
          availableCapacity < 50 ? EvacColors.danger : EvacColors.emerald, 
          Icons.meeting_room_rounded),
      _StatData('Blocked Roads',   '$blockedRoads',
          blockedRoads > 0 ? EvacColors.danger : EvacColors.emerald,
          Icons.block_rounded),
      _StatData('Open Centers',    '$openCenters',
          EvacColors.amber,   Icons.business_rounded),
    ];

    return GridView.count(
      crossAxisCount: 2,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 1.7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: stats.map((s) => _StatCard(data: s, pulse: _pulseCtrl)).toList(),
    );
  }

  Widget _buildCenterCard(EvacuationCenter c) {
    final isOpen = c.currentStatus == 'Open';
    final capacity = c.maxCapacity;
    // Use real occupancy from database
    final occupancy = c.currentOccupancy;
    final pct = capacity > 0 ? occupancy / capacity : 0.0;
    final barColor = pct > 0.85
        ? EvacColors.danger
        : pct > 0.60
            ? EvacColors.amber
            : EvacColors.emerald;
    final isFull = occupancy >= capacity;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: EvacColors.navyCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isOpen
              ? EvacColors.emerald.withOpacity(0.20)
              : EvacColors.borderFaint,
          width: 1,
        ),
      ),
      child: Column(children: [
        Row(children: [
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(
              color: isOpen ? EvacColors.emeraldFaint : EvacColors.dangerFaint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.shield_rounded,
                color: isOpen ? EvacColors.emerald : EvacColors.danger,
                size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.centerName,
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: EvacColors.whiteHigh,
                      letterSpacing: -0.1)),
              const Text('Evacuation Center',
                  style: TextStyle(
                      fontSize: 10,
                      color: EvacColors.whiteMid)),
            ]),
          ),
          // Occupancy percentage badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: isFull 
                  ? EvacColors.danger.withOpacity(0.15)
                  : pct > 0.75
                      ? EvacColors.amber.withOpacity(0.15)
                      : EvacColors.emerald.withOpacity(0.15),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isFull
                    ? EvacColors.danger.withOpacity(0.35)
                    : pct > 0.75
                        ? EvacColors.amber.withOpacity(0.35)
                        : EvacColors.emerald.withOpacity(0.35),
                width: 1,
              ),
            ),
            child: Text(
              '${(pct * 100).toInt()}%',
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: isFull
                      ? EvacColors.danger
                      : pct > 0.75
                          ? EvacColors.amber
                          : EvacColors.emerald,
                  letterSpacing: 0.5),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () async {
              final newStatus = isOpen ? 'Closed' : 'Open';
              final dbProvider = context.read<DatabaseProvider>();
              await dbProvider.updateCenterStatus(c.centerId!, newStatus);
              _addLog(
                '${c.centerName} marked as ${newStatus.toUpperCase()}',
                isOpen ? EvacColors.danger : EvacColors.emerald,
              );
              HapticFeedback.selectionClick();
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: isOpen
                    ? EvacColors.emeraldFaint
                    : EvacColors.dangerFaint,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isOpen
                      ? EvacColors.emerald.withOpacity(0.35)
                      : EvacColors.danger.withOpacity(0.35),
                  width: 1,
                ),
              ),
              child: Text(
                isOpen ? 'OPEN' : 'CLOSED',
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: isOpen ? EvacColors.emerald : EvacColors.danger,
                    letterSpacing: 0.8),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 12),

        // Occupancy bar
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('OCCUPANCY',
                    style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        color: EvacColors.whiteLow,
                        letterSpacing: 1.0)),
                Text('$occupancy / $capacity',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: isFull ? EvacColors.danger : barColor)),
              ]),
              const SizedBox(height: 5),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: Container(
                  height: 5,
                  color: EvacColors.whiteFaint,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: pct.clamp(0.0, 1.0),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [barColor.withOpacity(0.6), barColor],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 10),

        // People management controls with custom input
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: EvacColors.navyMid,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: EvacColors.borderFaint, width: 1),
          ),
          child: Column(
            children: [
              // Quick buttons row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildPeopleBtn(
                    icon: Icons.remove_rounded,
                    color: EvacColors.danger,
                    onTap: occupancy > 0
                        ? () async {
                            final dbProvider = context.read<DatabaseProvider>();
                            await dbProvider.removePeopleFromCenter(c.centerId!, 1);
                            _addLog(
                              '1 person removed from ${c.centerName}',
                              EvacColors.amber,
                            );
                            HapticFeedback.lightImpact();
                          }
                        : null,
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    decoration: BoxDecoration(
                      color: EvacColors.navyCard,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '$occupancy',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: isFull ? EvacColors.danger : EvacColors.whiteHigh,
                      ),
                    ),
                  ),
                  _buildPeopleBtn(
                    icon: Icons.add_rounded,
                    color: EvacColors.emerald,
                    onTap: !isFull
                        ? () async {
                            final dbProvider = context.read<DatabaseProvider>();
                            await dbProvider.addPeopleToCenter(c.centerId!, 1);
                            _addLog(
                              '1 person added to ${c.centerName}',
                              EvacColors.emerald,
                            );
                            HapticFeedback.lightImpact();
                          }
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Custom amount input
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: EvacColors.navyCard,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: EvacColors.borderFaint),
                      ),
                      child: Center(
                        child: TextField(
                          controller: _getControllerForCenter(c.centerId!),
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: EvacColors.whiteHigh,
                          ),
                          decoration: const InputDecoration(
                            hintText: 'Amount',
                            hintStyle: TextStyle(
                              fontSize: 12,
                              color: EvacColors.whiteLow,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Remove custom amount
                  GestureDetector(
                    onTap: () => _handleCustomRemove(c),
                    child: Container(
                      width: 40,
                      height: 36,
                      decoration: BoxDecoration(
                        color: EvacColors.danger.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: EvacColors.danger.withOpacity(0.4),
                          width: 1,
                        ),
                      ),
                      child: const Icon(
                        Icons.remove_circle_outline,
                        color: EvacColors.danger,
                        size: 18,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  // Add custom amount
                  GestureDetector(
                    onTap: () => _handleCustomAdd(c),
                    child: Container(
                      width: 40,
                      height: 36,
                      decoration: BoxDecoration(
                        color: EvacColors.emerald.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: EvacColors.emerald.withOpacity(0.4),
                          width: 1,
                        ),
                      ),
                      child: const Icon(
                        Icons.add_circle_outline,
                        color: EvacColors.emerald,
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ]),
    );
  }

  // Helper widget for people management buttons
  Widget _buildPeopleBtn({
    required IconData icon,
    required Color color,
    required VoidCallback? onTap,
  }) {
    final isDisabled = onTap == null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: isDisabled
              ? EvacColors.whiteFaint.withOpacity(0.3)
              : color.withOpacity(0.15),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isDisabled
                ? EvacColors.whiteLow.withOpacity(0.2)
                : color.withOpacity(0.4),
            width: 1,
          ),
        ),
        child: Icon(
          icon,
          color: isDisabled ? EvacColors.whiteLow.withOpacity(0.4) : color,
          size: 18,
        ),
      ),
    );
  }

  Widget _buildActivityLog() {
    return Container(
      decoration: BoxDecoration(
        color: EvacColors.navyCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: EvacColors.borderFaint, width: 1),
      ),
      child: Column(
        children: _logs.take(6).toList().asMap().entries.map((entry) {
          final i   = entry.key;
          final log = entry.value;
          final isLast = i == math.min(_logs.length, 6) - 1;
          return _LogRow(log: log, isLast: isLast);
        }).toList(),
      ),
    );
  }

  Widget _buildRoadControlTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildRoadSummary(),
        const SizedBox(height: 14),

        _sectionHeader('ROAD SEGMENTS', Icons.route_rounded, EvacColors.cyan),
        const SizedBox(height: 10),

        ..._roads.map((r) => _buildRoadCard(r)),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildRoadSummary() {
    final counts = {
      RoadStatus.open:    _roads.where((r) => r.status == RoadStatus.open).length,
      RoadStatus.blocked: _roads.where((r) => r.status == RoadStatus.blocked).length,
      RoadStatus.flooded: _roads.where((r) => r.status == RoadStatus.flooded).length,
      RoadStatus.damaged: _roads.where((r) => r.status == RoadStatus.damaged).length,
    };

    return Row(children: [
      _RoadSummaryChip(
          label: 'OPEN',    value: counts[RoadStatus.open]!,
          color: EvacColors.emerald),
      const SizedBox(width: 8),
      _RoadSummaryChip(
          label: 'BLOCKED', value: counts[RoadStatus.blocked]!,
          color: EvacColors.danger),
      const SizedBox(width: 8),
      _RoadSummaryChip(
          label: 'FLOODED', value: counts[RoadStatus.flooded]!,
          color: EvacColors.amber),
      const SizedBox(width: 8),
      _RoadSummaryChip(
          label: 'DAMAGED', value: counts[RoadStatus.damaged]!,
          color: EvacColors.violet),
    ]);
  }

  Widget _buildRoadCard(RoadSegment road) {
    final color = _statusColor(road.status);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: EvacColors.navyCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: road.status == RoadStatus.open
              ? EvacColors.borderFaint
              : color.withOpacity(0.30),
          width: 1,
        ),
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Row(children: [
            Container(
              width: 38, height: 38,
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Stack(alignment: Alignment.center, children: [
                Icon(road.isMajor
                    ? Icons.local_shipping
                    : Icons.route_rounded,
                    color: color, size: 18),
                if (road.status != RoadStatus.open)
                  Positioned(
                    top: 4, right: 4,
                    child: Container(
                      width: 8, height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color,
                        border: Border.all(
                            color: EvacColors.navyCard, width: 1.5),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(road.name,
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: EvacColors.whiteHigh,
                          letterSpacing: -0.1)),
                  if (road.isMajor) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: EvacColors.cyanFaint,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text('MAJOR',
                          style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w700,
                              color: EvacColors.cyan,
                              letterSpacing: 0.8)),
                    ),
                  ],
                ]),
                const SizedBox(height: 2),
                Text('${road.from}  →  ${road.to}',
                    style: const TextStyle(
                        fontSize: 10,
                        color: EvacColors.whiteMid)),
              ]),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: color.withOpacity(0.13),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: color.withOpacity(0.35), width: 1),
              ),
              child: Text(_statusLabel(road.status),
                  style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: color,
                      letterSpacing: 0.8)),
            ),
          ]),
        ),

        Container(height: 1, color: EvacColors.borderFaint),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(children: [
            _RoadActionBtn(
              label: 'OPEN',
              icon: Icons.check_circle_rounded,
              color: EvacColors.emerald,
              isActive: road.status == RoadStatus.open,
              onTap: () => _setRoadStatus(road, RoadStatus.open),
            ),
            const SizedBox(width: 6),
            _RoadActionBtn(
              label: 'BLOCK',
              icon: Icons.block_rounded,
              color: EvacColors.danger,
              isActive: road.status == RoadStatus.blocked,
              onTap: () => _setRoadStatus(road, RoadStatus.blocked),
            ),
            const SizedBox(width: 6),
            _RoadActionBtn(
              label: 'FLOODED',
              icon: Icons.water_rounded,
              color: EvacColors.amber,
              isActive: road.status == RoadStatus.flooded,
              onTap: () => _setRoadStatus(road, RoadStatus.flooded),
            ),
            const SizedBox(width: 6),
            _RoadActionBtn(
              label: 'DAMAGED',
              icon: Icons.warning_rounded,
              color: EvacColors.violet,
              isActive: road.status == RoadStatus.damaged,
              onTap: () => _setRoadStatus(road, RoadStatus.damaged),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _buildAlertTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildActiveAlarmCard(),
        const SizedBox(height: 14),

        _sectionHeader('TRIGGER ALARM', Icons.campaign_rounded, EvacColors.danger),
        const SizedBox(height: 10),

        _buildAlarmTriggerCard(
          type: AlarmType.earthquake,
          icon: Icons.crisis_alert_rounded,
          title: 'Earthquake',
          description:
              'Activates seismic emergency protocol. Broadcasts '
              'evacuation signal to all registered devices.',
          color: EvacColors.violet,
          levels: [AlarmLevel.advisory, AlarmLevel.warning, AlarmLevel.critical],
        ),

        const SizedBox(height: 10),

        _buildAlarmTriggerCard(
          type: AlarmType.flashFlood,
          icon: Icons.water_rounded,
          title: 'Flash Flood',
          description:
              'Marks flood-prone roads as impassable. Reroutes all '
              'active navigation away from low-lying areas.',
          color: EvacColors.cyan,
          levels: [AlarmLevel.advisory, AlarmLevel.warning, AlarmLevel.critical],
        ),

        const SizedBox(height: 10),

        _buildAlarmTriggerCard(
          type: AlarmType.typhoon,
          icon: Icons.air_rounded,
          title: 'Typhoon',
          description:
              'Activates full evacuation of Janiuay. All evacuation '
              'centers put on standby mode automatically.',
          color: EvacColors.amber,
          levels: [AlarmLevel.advisory, AlarmLevel.warning, AlarmLevel.critical],
        ),

        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildActiveAlarmCard() {
    final hasAlarm = _activeAlarm != AlarmType.none;
    return AnimatedBuilder(
      animation: _alarmCtrl,
      builder: (_, __) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: hasAlarm
              ? _alarmColor(_activeAlarm).withOpacity(
                  0.10 + _alarmCtrl.value * 0.05)
              : EvacColors.navyCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: hasAlarm
                ? _alarmColor(_activeAlarm).withOpacity(0.40)
                : EvacColors.borderFaint,
            width: hasAlarm ? 1.5 : 1,
          ),
        ),
        child: Row(children: [
          Container(
            width: 48, height: 48,
            decoration: BoxDecoration(
              color: hasAlarm
                  ? _alarmColor(_activeAlarm).withOpacity(0.18)
                  : EvacColors.whiteFaint,
              shape: BoxShape.circle,
            ),
            child: Icon(
              hasAlarm
                  ? _alarmIcon(_activeAlarm)
                  : Icons.notifications_off_rounded,
              color: hasAlarm
                  ? _alarmColor(_activeAlarm)
                  : EvacColors.whiteLow,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                hasAlarm ? 'ALARM ACTIVE' : 'NO ACTIVE ALARM',
                style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: hasAlarm
                        ? _alarmColor(_activeAlarm)
                        : EvacColors.whiteLow,
                    letterSpacing: 1.4),
              ),
              const SizedBox(height: 3),
              Text(
                hasAlarm
                    ? '${_alarmName(_activeAlarm)} — '
                        '${_alarmLevel.name.toUpperCase()} level'
                    : 'All clear. System monitoring active.',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: hasAlarm
                        ? EvacColors.whiteHigh
                        : EvacColors.whiteMid,
                    letterSpacing: -0.1),
              ),
            ]),
          ),
          if (hasAlarm)
            GestureDetector(
              onTap: _cancelAlarm,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: EvacColors.dangerFaint,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: EvacColors.danger.withOpacity(0.35), width: 1),
                ),
                child: const Text('CANCEL',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: EvacColors.danger,
                        letterSpacing: 0.8)),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _buildAlarmTriggerCard({
    required AlarmType  type,
    required IconData   icon,
    required String     title,
    required String     description,
    required Color      color,
    required List<AlarmLevel> levels,
  }) {
    final isActive = _activeAlarm == type;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(
        color: isActive ? color.withOpacity(0.08) : EvacColors.navyCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isActive ? color.withOpacity(0.35) : EvacColors.borderFaint,
          width: isActive ? 1.5 : 1,
        ),
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          child: Row(children: [
            Container(
              width: 44, height: 44,
              decoration: BoxDecoration(
                color: color.withOpacity(0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: EvacColors.whiteHigh,
                        letterSpacing: -0.2)),
                const SizedBox(height: 3),
                Text(description,
                    style: const TextStyle(
                        fontSize: 11,
                        color: EvacColors.whiteMid,
                        height: 1.4)),
              ]),
            ),
          ]),
        ),

        Container(height: 1, color: EvacColors.borderFaint),

        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            const Text('LEVEL:',
                style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: EvacColors.whiteLow,
                    letterSpacing: 1.2)),
            const SizedBox(width: 10),
            ...levels.map((level) {
              final isThisActive =
                  isActive && _alarmLevel == level;
              final levelColor = switch (level) {
                AlarmLevel.advisory => EvacColors.emerald,
                AlarmLevel.warning  => EvacColors.amber,
                AlarmLevel.critical => EvacColors.danger,
                AlarmLevel.none     => EvacColors.whiteMid,
              };

              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: GestureDetector(
                  onTap: () => _requestAlarm(type, level),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: isThisActive
                          ? levelColor.withOpacity(0.22)
                          : levelColor.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isThisActive
                            ? levelColor.withOpacity(0.55)
                            : levelColor.withOpacity(0.22),
                        width: isThisActive ? 1.5 : 1,
                      ),
                    ),
                    child: Text(
                      level.name.toUpperCase(),
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: levelColor,
                          letterSpacing: 0.8),
                    ),
                  ),
                ),
              );
            }),
          ]),
        ),
      ]),
    );
  }

  Widget _buildConfirmOverlay() {
    final type  = _pendingAlarmType!;
    final level = _pendingAlarmLevel!;
    final color = _alarmColor(type);
    final levelColor = switch (level) {
      AlarmLevel.advisory => EvacColors.emerald,
      AlarmLevel.warning  => EvacColors.amber,
      AlarmLevel.critical => EvacColors.danger,
      AlarmLevel.none     => EvacColors.whiteMid,
    };

    return Positioned.fill(
      child: GestureDetector(
        onTap: _dismissConfirm,
        child: Container(
          color: Colors.black.withOpacity(0.65),
          child: Center(
            child: GestureDetector(
              onTap: () {},
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 28),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: EvacColors.navySurface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: color.withOpacity(0.40), width: 1.5),
                  boxShadow: [
                    BoxShadow(
                      color: color.withOpacity(0.20),
                      blurRadius: 40,
                      spreadRadius: 0,
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 64, height: 64,
                      decoration: BoxDecoration(
                        color: color.withOpacity(0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(_alarmIcon(type), color: color, size: 30),
                    ),
                    const SizedBox(height: 18),

                    const Text('CONFIRM ALARM',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: EvacColors.whiteLow,
                            letterSpacing: 2.0)),
                    const SizedBox(height: 6),

                    Text(_alarmName(type),
                        style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            color: EvacColors.whiteHigh,
                            letterSpacing: -0.5)),
                    const SizedBox(height: 8),

                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: levelColor.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: levelColor.withOpacity(0.35), width: 1),
                      ),
                      child: Text(
                        '${level.name.toUpperCase()} LEVEL',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: levelColor,
                            letterSpacing: 1.0),
                      ),
                    ),
                    const SizedBox(height: 16),

                    Text(
                      'This will broadcast a ${_alarmName(type)} '
                      '${level.name} alert to ALL registered '
                      'SmartEvac users in Janiuay.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 12.5,
                          color: EvacColors.whiteMid,
                          height: 1.5),
                    ),
                    const SizedBox(height: 24),

                    Row(children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: _dismissConfirm,
                          child: Container(
                            height: 48,
                            decoration: BoxDecoration(
                              color: EvacColors.whiteFaint,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: EvacColors.borderLow, width: 1),
                            ),
                            child: const Center(
                              child: Text('CANCEL',
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: EvacColors.whiteMid,
                                      letterSpacing: 0.8)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: GestureDetector(
                          onTap: _confirmAlarm,
                          child: Container(
                            height: 48,
                            decoration: BoxDecoration(
                              color: color.withOpacity(0.90),
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: color.withOpacity(0.35),
                                  blurRadius: 16,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(_alarmIcon(type),
                                      color: EvacColors.deepNavy, size: 18),
                                  const SizedBox(width: 8),
                                  const Text('TRIGGER ALARM',
                                      style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: EvacColors.deepNavy,
                                          letterSpacing: 0.5)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(String label, IconData icon, Color color) {
    return Row(children: [
      Icon(icon, color: color, size: 14),
      const SizedBox(width: 7),
      Text(label,
          style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: color,
              letterSpacing: 1.4)),
    ]);
  }
}

// ═══════════════════════════════════════════════════════════
//  STAT DATA + CARD - FIXED OVERFLOW
// ═══════════════════════════════════════════════════════════
class _StatData {
  final String   label;
  final String   value;
  final Color    color;
  final IconData icon;
  const _StatData(this.label, this.value, this.color, this.icon);
}

class _StatCard extends StatelessWidget {
  final _StatData data;
  final AnimationController pulse;
  const _StatCard({required this.data, required this.pulse});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: pulse,
      builder: (_, __) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: EvacColors.navyCard,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: data.color.withOpacity(0.22), width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 26, height: 26,
                  decoration: BoxDecoration(
                    color: data.color.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(data.icon, color: data.color, size: 14),
                ),
                Container(
                  width: 5, height: 5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: data.color.withOpacity(
                        0.5 + pulse.value * 0.5),
                  ),
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(data.value,
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: data.color,
                          letterSpacing: -0.5)),
                ),
                Text(data.label,
                    style: const TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w600,
                        color: EvacColors.whiteMid,
                        letterSpacing: 0.3)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  ROAD ACTION BUTTON
// ═══════════════════════════════════════════════════════════
class _RoadActionBtn extends StatefulWidget {
  final String   label;
  final IconData icon;
  final Color    color;
  final bool     isActive;
  final VoidCallback onTap;
  const _RoadActionBtn({
    required this.label,
    required this.icon,
    required this.color,
    required this.isActive,
    required this.onTap,
  });

  @override
  State<_RoadActionBtn> createState() => _RoadActionBtnState();
}

class _RoadActionBtnState extends State<_RoadActionBtn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double>   _s;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this,
        duration: const Duration(milliseconds: 90));
    _s = Tween<double>(begin: 1.0, end: 0.90)
        .animate(CurvedAnimation(parent: _c, curve: Curves.easeOut));
  }

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTapDown:   (_) => _c.forward(),
        onTapUp:     (_) { _c.reverse(); widget.onTap(); },
        onTapCancel: ()  => _c.reverse(),
        child: ScaleTransition(
          scale: _s,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: widget.isActive
                  ? widget.color.withOpacity(0.20)
                  : widget.color.withOpacity(0.06),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: widget.isActive
                    ? widget.color.withOpacity(0.50)
                    : widget.color.withOpacity(0.18),
                width: widget.isActive ? 1.5 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon,
                    color: widget.color.withOpacity(
                        widget.isActive ? 1.0 : 0.65),
                    size: 16),
                const SizedBox(height: 3),
                Text(widget.label,
                    style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        color: widget.color.withOpacity(
                            widget.isActive ? 1.0 : 0.65),
                        letterSpacing: 0.5)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  ROAD SUMMARY CHIP
// ═══════════════════════════════════════════════════════════
class _RoadSummaryChip extends StatelessWidget {
  final String label;
  final int    value;
  final Color  color;
  const _RoadSummaryChip({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withOpacity(0.22), width: 1),
        ),
        child: Column(children: [
          Text('$value',
              style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: color,
                  letterSpacing: -0.5)),
          Text(label,
              style: TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.w700,
                  color: color.withOpacity(0.75),
                  letterSpacing: 0.8)),
        ]),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  LOG ROW
// ═══════════════════════════════════════════════════════════
class _LogRow extends StatelessWidget {
  final ActivityLog log;
  final bool        isLast;
  const _LogRow({required this.log, required this.isLast});

  String _timeAgo(DateTime t) {
    final diff = DateTime.now().difference(t);
    if (diff.inMinutes < 1)  return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours   < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : const Border(
                bottom: BorderSide(color: EvacColors.borderFaint, width: 1)),
      ),
      child: Row(children: [
        Container(
          width: 6, height: 6,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: log.color,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(log.message,
              style: const TextStyle(
                  fontSize: 11.5,
                  color: EvacColors.whiteMid,
                  height: 1.3)),
        ),
        const SizedBox(width: 8),
        Text(_timeAgo(log.time),
            style: const TextStyle(
                fontSize: 10,
                color: EvacColors.whiteLow,
                letterSpacing: 0.2)),
      ]),
    );
  }
}

// ═══════════════════════════════════════════════════════════
//  DOT GRID BACKGROUND PAINTER
// ═══════════════════════════════════════════════════════════
class _DotGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white.withOpacity(0.016);
    for (double x = 0; x < size.width; x += 28) {
      for (double y = 0; y < size.height; y += 28) {
        canvas.drawCircle(Offset(x, y), 1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DotGridPainter old) => false;
}
