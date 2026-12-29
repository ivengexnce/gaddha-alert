# Gaddha Alert — Flutter App Prototype (`apps/mobile/`)

Android-first Flutter prototype for pothole zone warnings, offline report queueing, and clearly labelled Ride Simulation.

> In the final product, the external handlebar/dash device performs detection. Phone sensors and simulation are for prototyping only.

## Run Instructions (requires Flutter 3.22+ and Android SDK)
```bash
cd apps/mobile
flutter pub get
flutter gen-l10n
flutter analyze
flutter test
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000 --dart-define=DEVICE_TOKEN=<your_dev_token> --dart-define=DEVICE_ID=<your_device_uuid>
```

## Current Notes
- Tabs: `Ride`, `Map & Nav`, `Reports`, `Settings`.
- Safety: buttons `>= 56 dp`, moving lock at `>= 10 km/h`, alert text `"Pothole zone ahead. Slow down."` (never *"swerve"*), concentric corner radii (`AppTheme.concentricRadius`).
- Android fixes applied: `_navKey.currentContext` in `_deleteDataFlow`, `TTS_SERVICE` in `AndroidManifest.xml`, `HazardMonitorService` `SharedPreferences` zone cache + `START_NOT_STICKY`, Gradle `-Xmx3G -XX:MaxMetaspaceSize=1G`, `kotlin.incremental=false`, real-only default `_potholes` (samples only inside Simulate mode).
- Verified with Flutter `3.50.4`: `flutter test` (`14 passed`), `flutter analyze --no-fatal-infos lib/main.dart` (`0` errors). Rebuild APK after latest edits (`flutter build apk --debug`).
- See [../../RUN.md](../../RUN.md) for emulator and physical-phone LAN run commands.
