import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'domain/services/launcher_service.dart';
import 'presentation/screens/splash_screen.dart';
import 'presentation/state/content_provider.dart';
import 'presentation/state/geojson_provider.dart';
import 'presentation/state/database_provider.dart';
import 'presentation/state/preparedness_provider.dart';
import 'presentation/state/road_status_provider.dart';
import 'presentation/state/settings_provider.dart';
import 'presentation/state/user_location_provider.dart';
import 'presentation/theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize providers before running app
  final dbProvider = DatabaseProvider();
  await dbProvider.initialize();

  // Sync evacuation centers from landmarks (creates centers from gyms, schools, etc.)
  await dbProvider.syncEvacuationCentersFromLandmarks();

  final geoProvider = GeoJsonProvider();
  // GeoJsonProvider loads data automatically via _loadOnce when accessed

  // Saved preferences are read before the first frame so the app opens in the
  // theme and text size the user chose.
  final settings = await SettingsProvider.load();
  final preparedness = await PreparednessProvider.load();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: geoProvider),
        ChangeNotifierProvider.value(value: dbProvider),
        ChangeNotifierProvider(create: (_) => RoadStatusProvider()),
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
