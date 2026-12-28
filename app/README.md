# Gaddha Alert — Flutter App Prototype (`app/`)

Android-first Flutter prototype for pothole zone warnings, offline report queueing, and clearly labelled Ride Simulation.

> In the final product, the external handlebar/dash device performs detection. Phone sensors and simulation are for prototyping only.

## Run Instructions (requires Flutter 3.22+ and Android SDK)
```bash
cd app
flutter pub get
flutter gen-l10n
flutter analyze
flutter test
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000 --dart-define=DEVICE_TOKEN=<your_dev_token> --dart-define=DEVICE_ID=<your_device_uuid>
```

## Current Notes
- Tabs: `Ride`, `Map`, `Reports`, `Settings`.
- Safety: buttons `>= 56 dp`, moving lock at `>= 10 km/h`, alert text `"Pothole zone ahead. Slow down."` (never *"swerve"*).
- `lib/l10n/app_{en,hi,mr}.arb` scaffolds English, Hindi, and Marathi strings. Full widget binding to generated `AppLocalizations` is next once `flutter gen-l10n` runs on a machine with Flutter SDK installed.
- `flutter analyze`, `flutter test`, and Android APK build are **NOT VERIFIED** in this environment because Flutter/Dart and Android SDK are not installed.
