import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_hi.dart';
import 'app_localizations_mr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    ...GlobalMaterialLocalizations.delegates,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('hi'),
    Locale('mr')
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Gaddha Alert'**
  String get appTitle;

  /// No description provided for @safetyTagline.
  ///
  /// In en, this message translates to:
  /// **'Helps reduce accident risk on cars and electric scooters.'**
  String get safetyTagline;

  /// No description provided for @prototypeBanner.
  ///
  /// In en, this message translates to:
  /// **'Prototype Mode — Phone Sensors'**
  String get prototypeBanner;

  /// No description provided for @simulationBanner.
  ///
  /// In en, this message translates to:
  /// **'SIMULATION — Sample Data'**
  String get simulationBanner;

  /// No description provided for @sampleDataBadge.
  ///
  /// In en, this message translates to:
  /// **'SAMPLE DATA'**
  String get sampleDataBadge;

  /// No description provided for @tabRide.
  ///
  /// In en, this message translates to:
  /// **'Ride'**
  String get tabRide;

  /// No description provided for @tabMap.
  ///
  /// In en, this message translates to:
  /// **'Map'**
  String get tabMap;

  /// No description provided for @tabReports.
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get tabReports;

  /// No description provided for @tabSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get tabSettings;

  /// No description provided for @alertPotholeAhead.
  ///
  /// In en, this message translates to:
  /// **'Pothole zone ahead. Slow down.'**
  String get alertPotholeAhead;

  /// No description provided for @alertMonitoring.
  ///
  /// In en, this message translates to:
  /// **'Scanning road ahead'**
  String get alertMonitoring;

  /// No description provided for @alertIdle.
  ///
  /// In en, this message translates to:
  /// **'Ready to start ride'**
  String get alertIdle;

  /// No description provided for @startRide.
  ///
  /// In en, this message translates to:
  /// **'Start Ride'**
  String get startRide;

  /// No description provided for @stopRide.
  ///
  /// In en, this message translates to:
  /// **'Stop Ride'**
  String get stopRide;

  /// No description provided for @startSim.
  ///
  /// In en, this message translates to:
  /// **'Simulate Ride'**
  String get startSim;

  /// No description provided for @stopSim.
  ///
  /// In en, this message translates to:
  /// **'Stop Sim'**
  String get stopSim;

  /// No description provided for @flagPothole.
  ///
  /// In en, this message translates to:
  /// **'Flag Pothole'**
  String get flagPothole;

  /// No description provided for @muteAudio.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get muteAudio;

  /// No description provided for @unmuteAudio.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get unmuteAudio;

  /// No description provided for @speedLabel.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get speedLabel;

  /// No description provided for @distanceLabel.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get distanceLabel;

  /// No description provided for @gpsLabel.
  ///
  /// In en, this message translates to:
  /// **'GPS'**
  String get gpsLabel;

  /// No description provided for @cameraLabel.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get cameraLabel;

  /// No description provided for @offlineBanner.
  ///
  /// In en, this message translates to:
  /// **'Offline — reports saved locally to sync later.'**
  String get offlineBanner;

  /// No description provided for @lockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Paused for your safety'**
  String get lockedTitle;

  /// No description provided for @lockedMessage.
  ///
  /// In en, this message translates to:
  /// **'Detailed screens are locked while moving at 10 km/h or faster. Slow to a stop to inspect maps, reports, or settings.'**
  String get lockedMessage;

  /// No description provided for @backToRide.
  ///
  /// In en, this message translates to:
  /// **'Back to Ride'**
  String get backToRide;

  /// No description provided for @emptyReports.
  ///
  /// In en, this message translates to:
  /// **'No reports yet. Start a ride or run the simulation.'**
  String get emptyReports;

  /// No description provided for @emptyPotholes.
  ///
  /// In en, this message translates to:
  /// **'No mapped potholes in this area yet.'**
  String get emptyPotholes;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @permissionDeniedTitle.
  ///
  /// In en, this message translates to:
  /// **'Sensor permission required'**
  String get permissionDeniedTitle;

  /// No description provided for @permissionDeniedGps.
  ///
  /// In en, this message translates to:
  /// **'Location access is needed for pothole zone warnings and mapping.'**
  String get permissionDeniedGps;

  /// No description provided for @permissionDeniedCamera.
  ///
  /// In en, this message translates to:
  /// **'Camera access is needed for visual detection. GPS zone warnings still work without it.'**
  String get permissionDeniedCamera;

  /// No description provided for @openSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get openSettings;

  /// No description provided for @deleteMyData.
  ///
  /// In en, this message translates to:
  /// **'Delete My Data'**
  String get deleteMyData;

  /// No description provided for @deleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete personal data?'**
  String get deleteConfirmTitle;

  /// No description provided for @deleteConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This requests deletion of your account links and device tokens. Anonymised road hazard coordinates may remain for road safety mapping.'**
  String get deleteConfirmBody;

  /// No description provided for @privacyNote.
  ///
  /// In en, this message translates to:
  /// **'Faces and number plates are blurred before upload. Rain, fog, night, and water-filled detection are targets to test.'**
  String get privacyNote;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'hi', 'mr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'hi':
      return AppLocalizationsHi();
    case 'mr':
      return AppLocalizationsMr();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
