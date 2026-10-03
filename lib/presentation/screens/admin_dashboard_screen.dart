import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/database_provider.dart';
import '../widgets/confirm_dialog.dart';
import 'admin/admin_log_tab.dart';
import 'admin/admin_overview_tab.dart';
import 'admin/admin_roads_tab.dart';
import 'admin_login_screen.dart';

/// MDRRMO officer: centers and occupancy, road status (read-only; roads are
/// blocked from the web dashboard) and the audit log, in three tabs.
/// Everything here changes real data on the server, so every action that
/// residents would feel asks first and can be undone, and nothing is saved
/// while the phone is offline.
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  int _index = 0;

  /// Set once this screen has started to go back to the sign-in form, so
  /// signing out by hand and being signed out by the server cannot both push it.
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    // Loading notifies DatabaseProvider, which must not happen while the tree
    // is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final db = context.read<DatabaseProvider>();
      db.refreshProfile(); // signs out a user whose admin profile is gone
      db.refreshFromServer();
    });
  }

  void _toSignIn() {
    _leaving = true;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const AdminLoginScreen()),
    );
  }

  Future<void> _signOut() async {
    final db = context.read<DatabaseProvider>();
    final ok = await showConfirmDialog(
      context,
      icon: Icons.logout_rounded,
      title: 'Sign out?',
      message: 'You will need to sign in again to change anything.',
      confirmLabel: 'Sign out',
    );
    if (!ok || !mounted) return;
    HapticFeedback.mediumImpact();
    _leaving = true;
    await db.logout();
    if (mounted) _toSignIn();
  }

  @override
  Widget build(BuildContext context) {
    final db = context.watch<DatabaseProvider>();
    final profile = db.profile;
    final theme = Theme.of(context);

    // Signed out from elsewhere (the server says this account is no longer an
    // officer): leave rather than keep showing officer data.
    if (!db.isLoggedIn && !_leaving) {
      _leaving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _toSignIn();
      });
    }

    // Two lines (title, then name and role) must fit at any text size.
    final scale = MediaQuery.textScalerOf(context).scale(1);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: math.max(kToolbarHeight, 56 * scale),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('MDRRMO admin'),
            if (profile != null)
              Text(
                '${profile.name} · ${profile.roleLabel}',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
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
