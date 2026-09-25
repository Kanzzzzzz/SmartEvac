import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/database_provider.dart';
import '../widgets/confirm_dialog.dart';
import 'admin/admin_log_tab.dart';
import 'admin/admin_overview_tab.dart';
import 'admin/admin_roads_tab.dart';
import 'admin_login_screen.dart';

/// MDRRMO admin: centers and occupancy, road status (read-only; roads are
/// blocked from the web dashboard) and the audit log, in three tabs.
/// Everything here changes real data, so every action that residents would
/// feel asks first and can be undone.
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    // Loading notifies DatabaseProvider, which must not happen while the tree
    // is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final db = context.read<DatabaseProvider>();
      db.loadEvacuationCenters();
      db.loadRecentUpdates();
    });
  }

  Future<void> _signOut() async {
    final db = context.read<DatabaseProvider>();
    final navigator = Navigator.of(context);
    final ok = await showConfirmDialog(
      context,
      icon: Icons.logout_rounded,
      title: 'Sign out?',
      message: 'You will need to sign in again to change anything.',
      confirmLabel: 'Sign out',
    );
    if (!ok) return;
    HapticFeedback.mediumImpact();
    await db.logout();
    navigator.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const AdminLoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('MDRRMO admin'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout_rounded),
            onPressed: _signOut,
          ),
        ],
      ),
      body: IndexedStack(
        index: _index,
        children: const [
          AdminOverviewTab(),
          AdminRoadsTab(),
          AdminLogTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          HapticFeedback.selectionClick();
          setState(() => _index = i);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard_rounded),
            label: 'Overview',
          ),
          NavigationDestination(
            icon: Icon(Icons.route_outlined),
            selectedIcon: Icon(Icons.route_rounded),
            label: 'Roads',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history_rounded),
            label: 'Log',
          ),
        ],
      ),
    );
  }
}
