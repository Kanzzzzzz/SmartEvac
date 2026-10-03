import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/area_config.dart';
import '../../../domain/services/notification_permission.dart';
import '../../state/push_provider.dart';
import '../../state/settings_provider.dart';
import '../../theme/tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/option_list.dart';
import '../../widgets/page_scroll.dart';
import '../admin_login_screen.dart';

/// "More" tab: how the app looks and behaves, plus the entry to MDRRMO admin.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final theme = Theme.of(context);

    return PageScroll(
      children: [
        const ScreenTitle(
          title: 'Settings',
          subtitle: 'Make SmartEvac comfortable to read and use.',
        ),
        const SizedBox(height: Space.xl),
        const _AlertNotifications(),
        SettingsGroup(
          title: 'Appearance',
          description: 'Follows your phone unless you choose.',
          child: OptionList<ThemeMode>(
            selected: settings.themeMode,
            onChanged: settings.setThemeMode,
            options: const [
              Option(value: ThemeMode.system, title: 'Match my phone'),
              Option(value: ThemeMode.light, title: 'Light'),
              Option(value: ThemeMode.dark, title: 'Dark'),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        SettingsGroup(
          title: 'Text size',
          description: 'Adds to your phone\'s font size setting.',
          child: Column(
            children: [
              OptionList<TextSizePref>(
                selected: settings.textSize,
                onChanged: settings.setTextSize,
                options: [
                  for (final size in TextSizePref.values)
                    Option(value: size, title: size.label),
                ],
              ),
              const SizedBox(height: Space.md),
              AppCard(
                child: Text(
                  'Preview: Janiuay Plaza Dome is open. '
                  '120 of 300 places taken.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        SettingsGroup(
          title: 'Motion',
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile(
              minTileHeight: 56,
              title: const Text('Reduce motion'),
              subtitle: const Text('Turns off animations and transitions.'),
              value: settings.reduceMotion,
              onChanged: settings.setReduceMotion,
            ),
          ),
        ),
        const SizedBox(height: Space.xl),
        SettingsGroup(
          title: 'Walking pace',
          description: 'Used for the time estimate on the map. Estimates only; '
              'allow extra time in an emergency.',
          child: OptionList<TravelMode>(
            selected: settings.travelMode,
            onChanged: settings.setTravelMode,
            options: [
              for (final mode in TravelMode.values)
                Option(
                  value: mode,
                  title: mode.label,
                  subtitle: '${mode.description} · about '
                      '${(mode.metersPerMinute * 60 / 1000).toStringAsFixed(1)}'
                      ' km/h',
                ),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        SettingsGroup(
          title: 'Tips language',
          description: 'For safety tips and hazard guides. Buttons and menus '
              'stay in English for now.',
          child: OptionList<AppLanguage>(
            selected: settings.language,
            onChanged: settings.setLanguage,
            options: [
              for (final language in AppLanguage.values)
                Option(value: language, title: language.label),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        SettingsGroup(
          title: 'MDRRMO',
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              minTileHeight: 64,
              leading: const Icon(Icons.admin_panel_settings_rounded),
              title: const Text('Admin sign in'),
              subtitle: const Text('For MDRRMO staff only'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AdminLoginScreen(),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.xl),
        SettingsGroup(
          title: 'About SmartEvac',
          child: AppCard(
            child: Text(
              'SmartEvac helps residents of ${AreaConfig.current.name} find '
              'the nearest open evacuation center. Routes work without '
              'internet; map imagery needs a connection.\n\n'
              'This version covers the town proper only. Evacuation '
              'centers in the outer barangays are not shown yet.\n\n'
              'It is a thesis project of West Visayas State University '
              'Janiuay and does not replace official warnings. Always follow '
              'instructions from the Janiuay MDRRMO.',
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ),
      ],
    );
  }
}

/// The alert notification switch, and why it may not be working: the phone
/// blocks notifications, or this build has no push at all.
class _AlertNotifications extends StatelessWidget {
  const _AlertNotifications();

  @override
  Widget build(BuildContext context) {
    final push = context.watch<PushProvider>();
    // Nothing until start-up has settled, so "off in this build" never flashes.
    if (!push.isReady) return const SizedBox.shrink();

    final Widget child;
    if (!push.isAvailable) {
      child = const Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          minTileHeight: 64,
          leading: Icon(Icons.notifications_off_rounded),
          title: Text('Notifications are off in this build'),
          subtitle: Text('This copy of SmartEvac was made without alert '
              'notifications. Alerts still show on Home when you open the app.'),
        ),
      );
    } else {
      child = Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            SwitchListTile(
              minTileHeight: 56,
              title: const Text('Alert notifications'),
              subtitle: const Text('Get alerts from MDRRMO about typhoons, '
                  'earthquakes and fires.'),
              value: push.enabled,
              onChanged: push.setEnabled,
            ),
            if (push.access != NotificationAccess.granted) ...[
              const Divider(height: 1),
              const ListTile(
                minTileHeight: 64,
                leading: Icon(Icons.notifications_off_rounded),
                title: Text('Notifications are off'),
                subtitle: Text('Your phone is not letting SmartEvac show '
                    'notifications.'),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                      Space.md, 0, Space.md, Space.sm),
                  child: TextButton(
                    style:
                        TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: push.openSystemSettings,
                    child: const Text('Open settings'),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: Space.xl),
      child: SettingsGroup(title: 'Alerts', child: child),
    );
  }
}
