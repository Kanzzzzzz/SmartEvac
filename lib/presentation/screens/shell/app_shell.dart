import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../domain/services/notification_permission.dart';
import '../../state/push_provider.dart';
import '../../state/shell_controller.dart';
import '../../widgets/confirm_dialog.dart';
import '../centers/centers_screen.dart';
import '../home_screen.dart';
import '../map_screen.dart';
import '../prepare/prepare_screen.dart';
import '../settings/settings_screen.dart';

/// The main navigation: a bottom bar with five tabs. Tabs keep their state
/// while you switch between them, and they are only built the first time they
/// are opened (the map is heavy).
class AppShell extends StatelessWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ShellController(),
      child: const _ShellView(),
    );
  }
}

class _ShellView extends StatefulWidget {
  const _ShellView();

  @override
  State<_ShellView> createState() => _ShellViewState();
}

class _ShellViewState extends State<_ShellView> {
  final Set<AppTab> _visited = {AppTab.home};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _askForNotifications());
  }

  /// When the app opens (right after onboarding the first time) with alert
  /// notifications wanted but not allowed by the phone, explains what they are
  /// for and offers to turn them on. Not asked when push is off in this build or
  /// the resident switched alert notifications off in Settings. "Not now" is not
  /// remembered; Settings keeps a "Notifications are off" row either way.
  Future<void> _askForNotifications() async {
    if (!mounted) return;
    final push = context.read<PushProvider>();
    await push.ready;
    if (!mounted || !push.isAvailable || !push.enabled) return;
    await push.refresh();
    if (!mounted || push.access == NotificationAccess.granted) return;
    final access = push.access;

    final turnOn = await showConfirmDialog(
      context,
      icon: Icons.notifications_active_rounded,
      title: 'Turn on notifications?',
      message: 'Get alerts from MDRRMO about typhoons, earthquakes and fires.',
      confirmLabel: 'Turn on',
      cancelLabel: 'Not now',
    );
    if (!turnOn) return;

    if (access == NotificationAccess.denied) {
      await push.requestPermission(); // the system's own question
    } else {
      // The system will not ask again: only the phone's settings can do it.
      await push.openSystemSettings();
    }
  }

  static const _destinations = <(AppTab, IconData, IconData, String)>[
    (AppTab.home, Icons.home_outlined, Icons.home_rounded, 'Home'),
    (AppTab.map, Icons.map_outlined, Icons.map_rounded, 'Map'),
    (
      AppTab.centers,
      Icons.night_shelter_outlined,
      Icons.night_shelter_rounded,
      'Centers'
    ),
    (
      AppTab.prepare,
      Icons.checklist_rounded,
      Icons.checklist_rounded,
      'Prepare'
    ),
    (AppTab.more, Icons.more_horiz_rounded, Icons.more_horiz_rounded, 'More'),
  ];

  Widget _screenFor(AppTab tab) => switch (tab) {
        AppTab.home => const HomeScreen(),
        // The map picks up requests made through [ShellController.showMap],
        // including one made before it was first opened.
        AppTab.map => const MapScreen(),
        AppTab.centers => const CentersScreen(),
        AppTab.prepare => const PrepareScreen(),
        AppTab.more => const SettingsScreen(),
      };

  @override
  Widget build(BuildContext context) {
    final shell = context.watch<ShellController>();

    if (!_visited.contains(shell.tab)) _visited.add(shell.tab);

    final body = IndexedStack(
      index: shell.tab.index,
      children: [
        for (final tab in AppTab.values)
          if (_visited.contains(tab))
            TickerMode(
              enabled: tab == shell.tab,
              child: KeyedSubtree(
                key: ValueKey(tab),
                child: _screenFor(tab),
              ),
            )
          else
            const SizedBox.shrink(),
      ],
    );

    return PopScope(
      // Back from any other tab goes to Home first; from Home it leaves.
      canPop: shell.tab == AppTab.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) shell.select(AppTab.home);
      },
      child: Scaffold(
        body: body,
        bottomNavigationBar: NavigationBar(
          selectedIndex: shell.tab.index,
          onDestinationSelected: (i) {
            HapticFeedback.selectionClick();
            shell.select(AppTab.values[i]);
          },
          destinations: [
            for (final (_, icon, selectedIcon, label) in _destinations)
              NavigationDestination(
                icon: Icon(icon),
                selectedIcon: Icon(selectedIcon),
                label: label,
              ),
          ],
        ),
      ),
    );
  }
}
