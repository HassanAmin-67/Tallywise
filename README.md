# Tallywise

Offline personal expense tracker for Android, built with Flutter.

- `lib/core` – money, dates, theme (all colours live in `theme.dart`)
- `lib/data` – SQLite database and every balance calculation
- `lib/features` – screens

After changing tables in `lib/data/database.dart`, raise `schemaVersion`, add a
migration, and run `dart run build_runner build`.

    flutter test
    .\build_apk.ps1             # build the app
    .\build_apk.ps1 -Install    # build and install on the phone

**Back up `android/release.jks` and `android/key.properties` privately.** Updates
must be signed with this key; without it the app has to be uninstalled first,
which erases its data.
