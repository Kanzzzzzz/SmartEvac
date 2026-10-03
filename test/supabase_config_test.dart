import 'dart:io';

import 'package:evacuation_app/config/supabase_config.dart';
import 'package:evacuation_app/data/sync/sync_service.dart';
import 'package:evacuation_app/presentation/screens/admin_login_screen.dart';
import 'package:evacuation_app/presentation/screens/home_screen.dart';
import 'package:evacuation_app/presentation/state/database_provider.dart';
import 'package:evacuation_app/presentation/state/road_status_provider.dart';
import 'package:evacuation_app/presentation/state/shell_controller.dart';
import 'package:evacuation_app/presentation/state/sync_provider.dart';
import 'package:evacuation_app/presentation/state/user_location_provider.dart';
import 'package:evacuation_app/presentation/theme/app_theme.dart';
import 'package:evacuation_app/presentation/widgets/sync_off_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/admin_fakes.dart';
import 'support/fakes.dart';
import 'support/sync_fakes.dart';

/// Where the app gets its Supabase project: `--dart-define` first, the bundled
/// `config/supabase.json` second, and "sync off" (never a crash) otherwise.
void main() {
  // JWTs whose payloads are {"role":"anon"} and {"role":"service_role"}.
  const anon = 'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.sig';
  const serviceRole = 'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.sig';
  const fileUrl = 'https://from-file.supabase.co';
  const defineUrl = 'https://from-define.supabase.co';

  String file({String url = fileUrl, String key = anon}) =>
      '{"SUPABASE_URL": "$url", "SUPABASE_ANON_KEY": "$key"}';

  group('precedence', () {
    test('--dart-define values win over the file', () {
      final s = SupabaseConfig.resolve(
          defineUrl: defineUrl, defineKey: anon, fileText: file());
      expect(s.isConfigured, isTrue);
      expect(s.url, defineUrl);
      expect(s.source, 'dart-define');
    });

    test('with no defines, the bundled file is used', () {
      final s = SupabaseConfig.resolve(
          defineUrl: '', defineKey: '', fileText: file());
      expect(s.isConfigured, isTrue);
      expect(s.url, fileUrl);
      expect(s.anonKey, anon);
      expect(s.source, 'config/supabase.json');
    });

    test('only one define set: the file is used, the pair is never mixed', () {
      final s = SupabaseConfig.resolve(
          defineUrl: defineUrl, defineKey: '', fileText: file());
      expect(s.url, fileUrl);
      final onlyKey = SupabaseConfig.resolve(
          defineUrl: '', defineKey: anon, fileText: file());
      expect(onlyKey.url, fileUrl);
    });

    test('load(): defines win and the file is not even read', () async {
      final bundle = _Bundle(file());
      final s = await SupabaseConfig.load(
          bundle: bundle, defineUrl: defineUrl, defineKey: anon);
      expect(s.url, defineUrl);
      expect(bundle.reads, 0);
    });

    test('load(): without defines the asset is read', () async {
      final bundle = _Bundle(file());
      final s = await SupabaseConfig.load(
          bundle: bundle, defineUrl: '', defineKey: '');
      expect(s.url, fileUrl);
      expect(bundle.reads, 1);
      expect(bundle.lastKey, 'config/supabase.json');
    });
  });

  group('a missing or unusable file turns sync off instead of crashing', () {
    test('load(): the asset is not in the build', () async {
      final s = await SupabaseConfig.load(
          bundle: _Bundle(null), defineUrl: '', defineKey: '');
      expect(s.isConfigured, isFalse);
      expect(s.url, isEmpty);
      expect(s.anonKey, isEmpty);
      expect(s.problem, contains('config/supabase.example.json'),
          reason: 'it says what to do');
    });

    test('load(): a missing file does not stop valid defines', () async {
      final s = await SupabaseConfig.load(
          bundle: _Bundle(null), defineUrl: defineUrl, defineKey: anon);
      expect(s.isConfigured, isTrue);
    });

    test('no file text and no defines', () {
      final s = SupabaseConfig.resolve(defineUrl: '', defineKey: '');
      expect(s.isConfigured, isFalse);
    });

    test('invalid JSON, a non-object and wrong types are off, not errors', () {
      for (final text in ['', '{not json', '[1, 2]', '{"SUPABASE_URL": 1}', '{}']) {
        final s = SupabaseConfig.resolve(
            defineUrl: '', defineKey: '', fileText: text);
        expect(s.isConfigured, isFalse, reason: 'for "$text"');
        expect(s.problem, isNotNull);
      }
    });

    test('the unedited example file is not a configuration', () {
      final example = File('config/supabase.example.json').readAsStringSync();
      final s = SupabaseConfig.resolve(
          defineUrl: '', defineKey: '', fileText: example);
      expect(s.isConfigured, isFalse);
      expect(s.problem, contains('placeholder'));
    });

    test('a malformed URL is off', () {
      final s = SupabaseConfig.resolve(
          defineUrl: '', defineKey: '', fileText: file(url: 'not a url'));
      expect(s.isConfigured, isFalse);
    });

    testWidgets('the config directory really is bundled as assets', (tester) async {
      final text = await rootBundle.loadString('config/supabase.example.json');
      expect(text, contains('SUPABASE_URL'));
    });

    test('pubspec bundles the config directory, so a clone without the real '
        'file still builds', () {
      final pubspec = File('pubspec.yaml').readAsLinesSync().map((l) => l.trim());
      expect(pubspec, contains('- config/'));
      expect(pubspec.any((l) => l.startsWith('- config/supabase.json')), isFalse,
          reason: 'a missing single-file asset fails the build');
      expect(File('config/supabase.example.json').existsSync(), isTrue,
          reason: 'the directory is never empty on a fresh clone');
    });
  });

  group('service_role is refused wherever it comes from', () {
    test('in the file', () {
      final s = SupabaseConfig.resolve(
          defineUrl: '', defineKey: '', fileText: file(key: serviceRole));
      expect(s.isConfigured, isFalse);
      expect(s.problem, contains('service_role'));
      expect(s.anonKey, isEmpty, reason: 'the key is not passed on');
    });

    test('as a --dart-define, and it does not fall back to the file', () {
      final s = SupabaseConfig.resolve(
          defineUrl: defineUrl, defineKey: serviceRole, fileText: file());
      expect(s.isConfigured, isFalse);
      expect(s.problem, contains('service_role'));
    });

    test('a secret-style key', () {
      final s = SupabaseConfig.resolve(
          defineUrl: '', defineKey: '', fileText: file(key: 'sb_secret_abc'));
      expect(s.isConfigured, isFalse);
      expect(s.problem, contains('service_role'));
    });

    test('through load() too', () async {
      final s = await SupabaseConfig.load(
          bundle: _Bundle(file(key: serviceRole)), defineUrl: '', defineKey: '');
      expect(s.isConfigured, isFalse);
    });
  });

  group('"Sync is off in this build" is visible', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<void> pumpHome(WidgetTester tester, {required bool configured}) async {
      final geo = await loadGeo(tester);
      final db = dbWith([center(1, 'Middle Gym')]);
      final sync = fakeSync(db: db, geo: geo);
      final withService = configured
          ? SyncProvider(
              db: db,
              roads: RoadStatusProvider(),
              geo: geo,
              service: SyncService(remote: FakeRemote()))
          : sync;
      await pumpScreen(
        tester,
        screen: const HomeScreen(),
        db: db,
        sync: withService,
        geo: geo,
        location: UserLocationProvider(source: FakeLocationSource()),
        shell: ShellController(),
        size: const Size(360, 2600),
      );
    }

    testWidgets('on Home when the build has no connection', (tester) async {
      await pumpHome(tester, configured: false);
      expect(find.text('Sync is off in this build'), findsOneWidget);
    });

    testWidgets('not on Home when sync is configured', (tester) async {
      await pumpHome(tester, configured: true);
      expect(find.byType(SyncOffNotice), findsNothing);
    });

    Future<void> pumpSignIn(WidgetTester tester, {required bool configured}) async {
      final bed = AdminBed(const [], signedIn: false);
      final db = configured
          ? bed.db
          : DatabaseProvider(evacRepo: FakeCenterRepo(const []));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: db,
          child: MaterialApp(theme: AppTheme.light(), home: const AdminLoginScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('on the sign-in screen when the build has no connection',
        (tester) async {
      await pumpSignIn(tester, configured: false);
      expect(find.text('Sync is off in this build'), findsOneWidget);
      // Signing in says so too, rather than failing silently.
      await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'a@b.c');
      await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'x');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(AdminMessages.signInUnavailable), findsOneWidget);
    });

    testWidgets('not on the sign-in screen when configured', (tester) async {
      await pumpSignIn(tester, configured: true);
      expect(find.byType(SyncOffNotice), findsNothing);
    });
  });
}

/// An asset bundle holding one file, or none (reading it then fails the way a
/// missing asset does).
class _Bundle extends CachingAssetBundle {
  _Bundle(this._text);
  final String? _text;
  int reads = 0;
  String? lastKey;

  @override
  Future<ByteData> load(String key) => throw UnimplementedError();

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    reads++;
    lastKey = key;
    final text = _text;
    if (text == null) throw FlutterError('Unable to load asset: "$key".');
    return text;
  }
}
