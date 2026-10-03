import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/supabase_config.dart';
import 'data/admin/admin_backend.dart';
import 'data/help/help_backend.dart';
import 'data/help/help_outbox.dart';
import 'data/sync/live_sync.dart';
import 'data/sync/sync_remote.dart';
import 'data/sync/sync_service.dart';
import 'domain/services/launcher_service.dart';
import 'data/push/alert_notifier.dart';
import 'data/push/connectivity_monitor.dart';
import 'data/push/push_messaging.dart';
import 'domain/services/notification_permission.dart';
import 'presentation/screens/splash_screen.dart';
import 'presentation/state/content_provider.dart';
import 'presentation/state/geojson_provider.dart';
import 'presentation/state/database_provider.dart';
import 'presentation/state/help_request_provider.dart';
import 'presentation/state/preparedness_provider.dart';
import 'presentation/state/push_provider.dart';
import 'presentation/state/road_status_provider.dart';
import 'presentation/state/settings_provider.dart';
import 'presentation/state/sync_provider.dart';
import 'presentation/state/user_location_provider.dart';
import 'presentation/theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // The Supabase client first: it holds the officer's session, which the
  // SDK restores from the phone without a network. Residents never sign in.
  final config = await SupabaseConfig.load();
  final client = await _startSupabase(config);

  // Initialize providers before running app
  final dbProvider = DatabaseProvider(
    backend: client == null ? null : SupabaseAdminBackend(client),
  );
  await dbProvider.initialize();

  // Sync evacuation centers from landmarks (creates centers from gyms, schools, etc.)
  await dbProvider.syncEvacuationCentersFromLandmarks();

  final geoProvider = GeoJsonProvider();
  // GeoJsonProvider loads data automatically via _loadOnce when accessed

  // Saved preferences are read before the first frame so the app opens in the
  // theme and text size the user chose.
  final settings = await SettingsProvider.load();
  final preparedness = await PreparednessProvider.load();

  // Sync of shared data. It must never stop or crash an offline start:
  // initialising the client touches no network, and any failure only means
  // the app runs on its local data.
  final roadStatus = RoadStatusProvider();
  final sync = SyncProvider(
    db: dbProvider,
    roads: roadStatus,
    geo: geoProvider,
    service: client == null
        ? null
        : SyncService(remote: SupabaseSyncRemote(client)),
    feed: client == null ? null : SupabaseLedgerFeed(client),
  );
  await sync.loadCache(); // last good alert and fire markers, offline-safe
  sync.attachToLifecycle();
  // A center write pulls the server's state through the same sync.
  dbProvider.pullFromServer = sync.sync;
  // Alert notifications: started without waiting, and any failure (no
  // google-services.json in this build, no Play services) only turns push off.
  // A push, in the foreground or by tapping its notification, pulls the shared
  // data; the banner never reads the push itself.
  final push = PushProvider(
    messaging: FirebasePushMessaging(),
    notifier: LocalAlertNotifier(),
    connectivity: SystemConnectivity(),
    permission: const SystemNotificationPermission(),
    pull: sync.syncAnnounced,
    topic: config.pushTopic,
  );
  unawaited(push.start());
  // Confirms a restored officer session still has its admin profile; quiet
  // and best effort when offline.
  unawaited(dbProvider.refreshProfile());

  // Help requests: the outbox is read from SQLite before the first frame, what
  // is waiting is sent at launch, and the provider retries on resume and every
  // 15 seconds. With no server connection it only ever shows the call option.
  final help = HelpRequestProvider(
    store: SqliteHelpOutbox(),
    backend: client == null ? null : SupabaseHelpBackend(client),
  );
  await help.load();
  unawaited(help.start());

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: geoProvider),
        ChangeNotifierProvider.value(value: dbProvider),
        ChangeNotifierProvider.value(value: roadStatus),
        ChangeNotifierProvider.value(value: sync),
        ChangeNotifierProvider.value(value: push),
        ChangeNotifierProvider.value(value: help),
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider(create: (_) => UserLocationProvider()),
        ChangeNotifierProvider(create: (_) => ContentProvider()),
        ChangeNotifierProvider.value(value: preparedness),
        Provider<Launcher>(create: (_) => const UrlLauncher()),
      ],
      child: const SmartEvacApp(),
    ),
  );
}

/// The Supabase client for the configured project, or null when the app has
/// no (usable) configuration or the client could not start.
Future<SupabaseClient?> _startSupabase(SupabaseSettings config) async {
  final problem = config.problem;
  if (problem != null) {
    debugPrint('Sync and officer sign-in are off: $problem');
    return null;
  }
  debugPrint('Supabase config read from ${config.source}');
  try {
    await Supabase.initialize(
      url: config.url,
      publishableKey: config.anonKey, // the anon key; same role
    ).timeout(const Duration(seconds: 5));
    return Supabase.instance.client;
  } catch (e) {
    debugPrint('Sync is off: could not start the Supabase client: $e');
    return null;
  }
}

class SmartEvacApp extends StatelessWidget {
  const SmartEvacApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'SmartEvac',
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: settings.themeMode,
      builder: (context, child) {
        // The in-app text size multiplies the system font scale, and the in-app
        // "reduce motion" switch behaves like the system setting.
        final media = MediaQuery.of(context);
        final userFactor = settings.textSize.factor;
        // Dark icons on the status bar over a light theme and the reverse, on
        // every screen.
        final overlay = Theme.of(context).brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: overlay,
          child: MediaQuery(
            data: media.copyWith(
              textScaler: userFactor == 1.0
                  ? media.textScaler
                  : TextScaler.linear(
                      (media.textScaler.scale(16) / 16) * userFactor),
              disableAnimations:
                  media.disableAnimations || settings.reduceMotion,
            ),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      home: const SplashScreen(), // Starts here
    );
  }
}
