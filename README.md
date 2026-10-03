# evacuation_app

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Syncing shared data and officer sign-in (Supabase)

The app reads road closures, evacuation-center status, the active alert and fire reports from Supabase, and MDRRMO officers sign in with their Supabase account. One-time setup, after cloning:

```
cp config/supabase.example.json config/supabase.json   # Windows: copy configsupabase.example.json configsupabase.json
```

Then edit `config/supabase.json` (gitignored): the project URL and the **anon** key, never the service_role key (the app refuses it). That is all: plain `flutter run` and `flutter build apk` bundle the file and need no flags.

- `--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...` (or `--dart-define-from-file`) still works and takes precedence when both are set, handy for CI.
- A clone without `config/supabase.json` still builds and runs. Sync and sign-in are then off, and Home and the sign-in screen say "Sync is off in this build".
- Edit the file, then rebuild: assets are bundled at build time.

See "Read-only sync" and "Officer sign-in" in `CLAUDE.md`.
