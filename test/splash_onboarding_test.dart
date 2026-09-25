import 'dart:async';

import 'package:evacuation_app/domain/services/location_service.dart';
import 'package:evacuation_app/presentation/screens/onboarding_screen.dart';
import 'package:evacuation_app/presentation/screens/splash_screen.dart';
import 'package:evacuation_app/presentation/state/content_provider.dart';
import 'package:evacuation_app/presentation/state/shell_controller.dart';
import 'package:evacuation_app/presentation/state/user_location_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

/// An asset bundle that never answers, to test the slow-start path.
class _HangingBundle extends AssetBundle {
  @override
  Future<ByteData> load(String key) => Completer<ByteData>().future;

  @override
  Future<T> loadStructuredData<T>(
          String key, Future<T> Function(String value) parser) =>
      Completer<T>().future;
}

Future<TestBed> pumpApp(
  WidgetTester tester,
  Widget home, {
  UserLocationProvider? location,
  double textScale = 1.0,
  ContentProvider? content,
  Size size = const Size(360, 800),
}) async {
  final geo = await loadGeo(tester);
  return pumpScreen(
    tester,
    screen: home,
    bare: true,
    db: dbWith(const []),
    geo: geo,
    location: location ?? UserLocationProvider(source: FakeLocationSource()),
    shell: ShellController(),
    content: content,
    textScale: textScale,
    size: size,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Splash', () {
    testWidgets('shows the logo and says what it is doing', (tester) async {
      await pumpApp(tester, const SplashScreen());
      expect(find.bySemanticsLabel('SmartEvac'), findsOneWidget);
      expect(find.text('Evacuation routes for Poblacion, Janiuay'), findsOneWidget);
      // No invented progress stages from the old splash.
      expect(find.textContaining('floor plans'), findsNothing);
      expect(find.textContaining('BUILD'), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 2));
    });

    testWidgets('first launch continues to the welcome', (tester) async {
      await pumpApp(tester, const SplashScreen());
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Find shelter fast'), findsOneWidget);
    });

    testWidgets('a returning resident goes straight to the app',
        (tester) async {
      SharedPreferences.setMockInitialValues({kOnboardingDoneKey: true});
      await pumpApp(tester, const SplashScreen());
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Find nearest evacuation center'), findsOneWidget);
      expect(find.text('Find shelter fast'), findsNothing);
    });

    testWidgets('moves on quickly: about a second, not four', (tester) async {
      SharedPreferences.setMockInitialValues({kOnboardingDoneKey: true});
      await pumpApp(tester, const SplashScreen());
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();
      expect(find.text('Find nearest evacuation center'), findsOneWidget);
    });

    testWidgets('offers a retry when loading takes too long', (tester) async {
      final content = ContentProvider(bundle: _HangingBundle());
      await pumpApp(
        tester,
        const SplashScreen(giveUpAfter: Duration(seconds: 3)),
        content: content,
      );
      expect(find.text('Loading safety guides…'), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      expect(find.text('This is taking longer than expected.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });
  });

  group('Onboarding', () {
    testWidgets('walks through the ideas with Next', (tester) async {
      await pumpApp(tester, const OnboardingScreen());
      expect(find.text('Find shelter fast'), findsOneWidget);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Works with weak signal'), findsOneWidget);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Avoids what is closed'), findsOneWidget);
    });

    testWidgets('can also be swiped', (tester) async {
      await pumpApp(tester, const OnboardingScreen());
      await tester.drag(find.byType(PageView), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(find.text('Works with weak signal'), findsOneWidget);
    });

    testWidgets('says which page you are on', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, const OnboardingScreen());
      expect(find.bySemanticsLabel('Page 1 of 4'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Page 2 of 4'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('Skip finishes and remembers it', (tester) async {
      await pumpApp(tester, const OnboardingScreen());
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      expect(find.text('Find nearest evacuation center'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(kOnboardingDoneKey), isTrue);
    });

    testWidgets('the last page asks about location, and Skip is gone',
        (tester) async {
      await pumpApp(tester, const OnboardingScreen());
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Your location stays on this phone'), findsOneWidget);
      expect(find.text('Skip'), findsNothing);
      expect(find.text('Get started'), findsOneWidget);
      expect(find.text('Allow location'), findsOneWidget);
    });

    testWidgets('Allow location asks, then confirms', (tester) async {
      final source = FakeLocationSource(
        status: LocationStatus.permissionDenied,
      );
      await pumpApp(tester, const OnboardingScreen(),
          location: UserLocationProvider(source: source));
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      expect(source.requests, 0, reason: 'nothing is asked before the button');

      await tester.tap(find.text('Allow location'));
      await tester.pumpAndSettle();
      expect(source.requests, 1);
      expect(find.text('Location is on'), findsOneWidget);
    });

    testWidgets('a refusal is handled without blocking the way forward',
        (tester) async {
      final source = FakeLocationSource(
        status: LocationStatus.permissionDenied,
        grantOnRequest: false,
      );
      await pumpApp(tester, const OnboardingScreen(),
          location: UserLocationProvider(source: source));
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Allow location'));
      await tester.pumpAndSettle();
      expect(find.text('Location is on'), findsNothing);

      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      expect(find.text('Find nearest evacuation center'), findsOneWidget);
    });

    testWidgets('location switched off is explained, not retried blindly',
        (tester) async {
      final source = FakeLocationSource(status: LocationStatus.serviceOff);
      await pumpApp(tester, const OnboardingScreen(),
          location: UserLocationProvider(source: source));
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Allow location'));
      await tester.pumpAndSettle();

      expect(find.textContaining('turned off on your phone'), findsOneWidget);
      expect(find.text('Allow location'), findsNothing);
      // The way forward is still open.
      expect(find.text('Get started'), findsOneWidget);
    });

    testWidgets('every page lays out at 200% text on a small phone',
        (tester) async {
      await pumpApp(
        tester,
        const OnboardingScreen(),
        textScale: 2.0,
        size: const Size(360, 640),
      );
      for (var i = 0; i < 4; i++) {
        expect(tester.takeException(), isNull, reason: 'page ${i + 1}');
        // The button to go on stays reachable.
        expect(find.byType(FilledButton), findsOneWidget);
        if (i < 3) {
          await tester.tap(find.text('Next'));
          await tester.pumpAndSettle();
        }
      }
    });
  });
}
