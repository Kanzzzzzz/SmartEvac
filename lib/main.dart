import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'presentation/screens/splash_screen.dart';
import 'presentation/state/geojson_provider.dart';
import 'presentation/state/database_provider.dart';
import 'presentation/state/road_status_provider.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize providers before running app
  final dbProvider = DatabaseProvider();
  await dbProvider.initialize();

  // Sync evacuation centers from landmarks (creates centers from gyms, schools, etc.)
  await dbProvider.syncEvacuationCentersFromLandmarks();

  final geoProvider = GeoJsonProvider();
  // GeoJsonProvider loads data automatically via _loadOnce when accessed

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: geoProvider),
        ChangeNotifierProvider.value(value: dbProvider),
        ChangeNotifierProvider(create: (_) => RoadStatusProvider()),
      ],
      child: const SmartEvacApp(),
    ),
  );
}

class SmartEvacApp extends StatelessWidget {
  const SmartEvacApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'SmartEvac',
      theme: ThemeData(
        primarySwatch: Colors.blue,
        useMaterial3: true,
      ),
      home: const SplashScreen(), // Starts here
    );
  }
}