// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Gaddha Alert';

  @override
  String get safetyTagline =>
      'Helps reduce accident risk on cars and electric scooters.';

  @override
  String get prototypeBanner => 'Prototype Mode — Phone Sensors';

  @override
  String get simulationBanner => 'SIMULATION — Sample Data';

  @override
  String get sampleDataBadge => 'SAMPLE DATA';

  @override
  String get tabRide => 'Ride';

  @override
  String get tabMap => 'Map';

  @override
  String get tabReports => 'Reports';

  @override
  String get tabSettings => 'Settings';

  @override
  String get alertPotholeAhead => 'Pothole zone ahead. Slow down.';

  @override
  String get alertMonitoring => 'Scanning road ahead';

  @override
  String get alertIdle => 'Ready to start ride';

  @override
  String get startRide => 'Start Ride';

  @override
  String get stopRide => 'Stop Ride';

  @override
  String get startSim => 'Simulate Ride';

  @override
  String get stopSim => 'Stop Sim';

  @override
  String get flagPothole => 'Flag Pothole';

  @override
  String get muteAudio => 'Mute';

  @override
  String get unmuteAudio => 'Unmute';

  @override
  String get speedLabel => 'Speed';

  @override
  String get distanceLabel => 'Distance';

  @override
  String get gpsLabel => 'GPS';

  @override
  String get cameraLabel => 'Camera';

  @override
  String get offlineBanner => 'Offline — reports saved locally to sync later.';

  @override
  String get lockedTitle => 'Paused for your safety';

  @override
  String get lockedMessage =>
      'Detailed screens are locked while moving at 10 km/h or faster. Slow to a stop to inspect maps, reports, or settings.';

  @override
  String get backToRide => 'Back to Ride';

  @override
  String get emptyReports =>
      'No reports yet. Start a ride or run the simulation.';

  @override
  String get emptyPotholes => 'No mapped potholes in this area yet.';

  @override
  String get retry => 'Retry';

  @override
  String get permissionDeniedTitle => 'Sensor permission required';

  @override
  String get permissionDeniedGps =>
      'Location access is needed for pothole zone warnings and mapping.';

  @override
  String get permissionDeniedCamera =>
      'Camera access is needed for visual detection. GPS zone warnings still work without it.';

  @override
  String get openSettings => 'Open Settings';

  @override
  String get deleteMyData => 'Delete My Data';

  @override
  String get deleteConfirmTitle => 'Delete personal data?';

  @override
  String get deleteConfirmBody =>
      'This requests deletion of your account links and device tokens. Anonymised road hazard coordinates may remain for road safety mapping.';

  @override
  String get privacyNote =>
      'Faces and number plates are blurred before upload. Rain, fog, night, and water-filled detection are targets to test.';
}
