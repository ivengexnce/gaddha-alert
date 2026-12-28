// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Marathi (`mr`).
class AppLocalizationsMr extends AppLocalizations {
  AppLocalizationsMr([String locale = 'mr']) : super(locale);

  @override
  String get appTitle => 'खड्डा अलर्ट';

  @override
  String get safetyTagline =>
      'कार आणि इलेक्ट्रिक स्कूटरसाठी अपघाताचा धोका कमी करण्यास मदत करते.';

  @override
  String get prototypeBanner => 'प्रोटोटाइप मोड — फोन सेन्सर';

  @override
  String get simulationBanner => 'सिम्युलेशन — नमुना डेटा';

  @override
  String get sampleDataBadge => 'नमुना डेटा';

  @override
  String get tabRide => 'राइड';

  @override
  String get tabMap => 'नकाशा';

  @override
  String get tabReports => 'अहवाल';

  @override
  String get tabSettings => 'सेटिंग्ज';

  @override
  String get alertPotholeAhead => 'पुढे खड्डा क्षेत्र आहे. वेग कमी करा.';

  @override
  String get alertMonitoring => 'पुढील रस्त्याची तपासणी सुरू आहे';

  @override
  String get alertIdle => 'राइड सुरू करण्यासाठी सज्ज';

  @override
  String get startRide => 'राइड सुरू करा';

  @override
  String get stopRide => 'राइड थांबवा';

  @override
  String get startSim => 'सिम्युलेशन सुरू करा';

  @override
  String get stopSim => 'सिम्युलेशन थांबवा';

  @override
  String get flagPothole => 'खड्डा नोंदवा';

  @override
  String get muteAudio => 'म्यूट';

  @override
  String get unmuteAudio => 'अनम्यूट';

  @override
  String get speedLabel => 'वेग';

  @override
  String get distanceLabel => 'अंतर';

  @override
  String get gpsLabel => 'GPS';

  @override
  String get cameraLabel => 'कॅमेरा';

  @override
  String get offlineBanner => 'ऑफलाइन — अहवाल नंतर सिंक करण्यासाठी जतन केले.';

  @override
  String get lockedTitle => 'सुरक्षिततेसाठी लॉक';

  @override
  String get lockedMessage =>
      '१० किमी/तास किंवा अधिक वेगाने तपशील स्क्रीन लॉक राहतात.';

  @override
  String get backToRide => 'राइडवर परत जा';

  @override
  String get emptyReports =>
      'No reports yet. Start a ride or run the simulation.';

  @override
  String get emptyPotholes => 'No mapped potholes in this area yet.';

  @override
  String get retry => 'पुन्हा प्रयत्न करा';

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
  String get deleteMyData => 'माझा डेटा हटवा';

  @override
  String get deleteConfirmTitle => 'Delete personal data?';

  @override
  String get deleteConfirmBody =>
      'This requests deletion of your account links and device tokens. Anonymised road hazard coordinates may remain for road safety mapping.';

  @override
  String get privacyNote =>
      'Faces and number plates are blurred before upload. Rain, fog, night, and water-filled detection are targets to test.';
}
