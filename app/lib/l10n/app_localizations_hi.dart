// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Hindi (`hi`).
class AppLocalizationsHi extends AppLocalizations {
  AppLocalizationsHi([String locale = 'hi']) : super(locale);

  @override
  String get appTitle => 'गड्ढा अलर्ट';

  @override
  String get safetyTagline =>
      'कार और इलेक्ट्रिक स्कूटर के लिए दुर्घटना जोखिम कम करने में मदद करता है।';

  @override
  String get prototypeBanner => 'प्रोटोटाइप मोड — फ़ोन सेंसर';

  @override
  String get simulationBanner => 'सिमुलेशन — नमूना डेटा';

  @override
  String get sampleDataBadge => 'नमूना डेटा';

  @override
  String get tabRide => 'राइड';

  @override
  String get tabMap => 'मानचित्र';

  @override
  String get tabReports => 'रिपोर्ट';

  @override
  String get tabSettings => 'सेटिंग्स';

  @override
  String get alertPotholeAhead => 'आगे गड्ढा क्षेत्र है। गति धीमी करें।';

  @override
  String get alertMonitoring => 'आगे सड़क की जांच जारी है';

  @override
  String get alertIdle => 'राइड शुरू करने के लिए तैयार';

  @override
  String get startRide => 'राइड शुरू करें';

  @override
  String get stopRide => 'राइड रोकें';

  @override
  String get startSim => 'सिमुलेशन चलाएँ';

  @override
  String get stopSim => 'सिमुलेशन रोकें';

  @override
  String get flagPothole => 'गड्ढा चिह्नित करें';

  @override
  String get muteAudio => 'म्यूट';

  @override
  String get unmuteAudio => 'अनम्यूट';

  @override
  String get speedLabel => 'गति';

  @override
  String get distanceLabel => 'दूरी';

  @override
  String get gpsLabel => 'GPS';

  @override
  String get cameraLabel => 'कैमरा';

  @override
  String get offlineBanner =>
      'ऑफ़लाइन — रिपोर्ट बाद में सिंक करने के लिए सहेजी गईं।';

  @override
  String get lockedTitle => 'सुरक्षा के लिए लॉक';

  @override
  String get lockedMessage =>
      '10 किमी/घंटा या अधिक गति पर विस्तृत स्क्रीन बंद रहती हैं।';

  @override
  String get backToRide => 'राइड पर लौटें';

  @override
  String get emptyReports =>
      'No reports yet. Start a ride or run the simulation.';

  @override
  String get emptyPotholes => 'No mapped potholes in this area yet.';

  @override
  String get retry => 'पुनः प्रयास करें';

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
  String get deleteMyData => 'मेरा डेटा हटाएँ';

  @override
  String get deleteConfirmTitle => 'Delete personal data?';

  @override
  String get deleteConfirmBody =>
      'This requests deletion of your account links and device tokens. Anonymised road hazard coordinates may remain for road safety mapping.';

  @override
  String get privacyNote =>
      'Faces and number plates are blurred before upload. Rain, fog, night, and water-filled detection are targets to test.';
}
