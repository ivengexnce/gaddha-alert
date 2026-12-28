import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'models/navigation.dart';
import 'models/pothole.dart';
import 'models/queued_report.dart';
import 'screens/map_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/ride_screen.dart';
import 'screens/settings_screen.dart';
import 'services/api_client.dart';
import 'services/background_monitor_service.dart';
import 'services/navigation_service.dart';
import 'services/offline_queue_service.dart';
import 'services/ride_simulator.dart';
import 'services/sensor_service.dart';
import 'services/warning_engine.dart';
import 'theme/app_theme.dart';
import 'widgets/camera_scanner_sheet.dart';
import 'widgets/common_widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const GaddhaAlertApp());
}

class GaddhaAlertApp extends StatefulWidget {
  const GaddhaAlertApp({super.key});

  @override
  State<GaddhaAlertApp> createState() => _GaddhaAlertAppState();
}

class _GaddhaAlertAppState extends State<GaddhaAlertApp> {
  static const _apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );
  static const _deviceToken = String.fromEnvironment('DEVICE_TOKEN');
  static const _deviceId = String.fromEnvironment(
    'DEVICE_ID',
    defaultValue: '00000000-0000-4000-8000-000000000001',
  );

  final _navKey = GlobalKey<NavigatorState>();
  final _queue = OfflineQueueService();
  final _warningEngine = WarningEngine();
  final _sensors = SensorService();
  final _sim = RideSimulator();
  final _routeSim = RouteSimulator();
  final _tts = FlutterTts();
  final _uuid = const Uuid();

  late ApiClient _api = ApiClient(
    baseUrl: _apiBaseUrl,
    bearerToken: _deviceToken.isEmpty ? null : _deviceToken,
  );
  String _activeDeviceId = _deviceId;
  String? _signedInEmail;
  bool _bgAlertsEnabled = false;

  int _tab = 0;
  ThemeMode _themeMode = ThemeMode.system;
  String _localeCode = 'en';
  bool _isCarProfile = false;
  bool _isRiding = false;
  bool _gyroActive = false;
  double? _gyroRadS;
  bool _isMuted = false;
  bool _isOffline = false;
  bool _isSyncing = false;
  bool _isLoadingMap = false;
  bool _gpsGranted = true;
  bool _cameraGranted = false;
  String? _mapError;

  double _lat = 19.076452;
  double _lon = 72.877729;
  double _speedKmph = 0.0;
  double _headingDeg = 35.1;
  double _gpsAccM = 6.5;

  NavRoute? _activeRoute;
  NavProgress? _navProgress;
  bool _isSimulatingNav = false;
  int _lastSpokenStep = -1;
  String? _lastSpokenHazardId;

  WarningDecision _warning = WarningDecision.none;
  List<PotholeItem> _potholes = [];
  List<PotholeItem> _realPotholes = [];
  List<QueuedReport> _reports = [];

  @override
  void initState() {
    super.initState();
    _restoreSessionAndBoot();
  }

  Future<void> _restoreSessionAndBoot() async {
    final prefs = await SharedPreferences.getInstance();
    final savedToken = prefs.getString('ga_device_token');
    final savedId = prefs.getString('ga_device_id');
    final savedEmail = prefs.getString('ga_user_email');
    if (savedToken != null && savedToken.isNotEmpty) {
      _api = ApiClient(baseUrl: _apiBaseUrl, bearerToken: savedToken);
      if (savedId != null && savedId.isNotEmpty) _activeDeviceId = savedId;
      _signedInEmail = savedEmail;
    }
    await _loadLocalReports();
    await _refreshPotholes();
    final locStatus = await Permission.locationWhenInUse.status;
    final camStatus = await Permission.camera.status;
    if (mounted) {
      setState(() {
        _gpsGranted = locStatus.isGranted;
        _cameraGranted = camStatus.isGranted;
      });
    }
    if (locStatus.isGranted) {
      await _locateUserNow();
    }
  }

  Future<void> _locateUserNow() async {
    await _sensors.fetchCurrentFix(
      onFix: (fix) {
        if (mounted) setState(() => _gpsGranted = true);
        _onLocationUpdate(
          fix.lat,
          fix.lon,
          fix.headingDeg,
          fix.speedKmph,
          fix.accuracyM,
        );
      },
      onError: (err) {
        if (mounted &&
            (err.contains('permission denied') ||
                err.contains('turned off'))) {
          setState(() => _gpsGranted = false);
        }
      },
    );
  }

  Future<String?> _signInInApp(String email, String password) async {
    if (email.trim().isEmpty || password.isEmpty) {
      return 'Enter both email and password.';
    }
    try {
      final tmp = ApiClient(baseUrl: _apiBaseUrl);
      final auth = await tmp.login(email, password);
      final dev = await tmp.registerPhoneDevice(
        userJwt: auth.token,
        label: 'Phone (${auth.email})',
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('ga_device_token', dev.deviceToken);
      await prefs.setString('ga_device_id', dev.deviceId);
      await prefs.setString('ga_user_email', auth.email);
      setState(() {
        _api = ApiClient(baseUrl: _apiBaseUrl, bearerToken: dev.deviceToken);
        _activeDeviceId = dev.deviceId;
        _signedInEmail = auth.email;
        _isOffline = false;
      });
      await _refreshPotholes();
      await _syncQueue();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<void> _signOutInApp() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('ga_device_token');
    await prefs.remove('ga_device_id');
    await prefs.remove('ga_user_email');
    setState(() {
      _api = ApiClient(
        baseUrl: _apiBaseUrl,
        bearerToken: _deviceToken.isEmpty ? null : _deviceToken,
      );
      _activeDeviceId = _deviceId;
      _signedInEmail = null;
      _isOffline = true;
    });
  }

  Future<void> _toggleBackgroundAlerts(bool enable) async {
    if (enable) {
      await Permission.notification.request();
      final loc = await Permission.locationWhenInUse.request();
      if (!loc.isGranted) {
        if (mounted) setState(() => _gpsGranted = false);
        return;
      }
      final started = await BackgroundMonitorService.start(_potholes);
      if (mounted) setState(() => _bgAlertsEnabled = started);
    } else {
      await BackgroundMonitorService.stop();
      if (mounted) setState(() => _bgAlertsEnabled = false);
    }
  }

  @override
  void dispose() {
    _sim.stop();
    _routeSim.stop();
    _sensors.stopAll();
    super.dispose();
  }

  Future<void> _loadLocalReports() async {
    final rows = await _queue.listAll();
    if (mounted) setState(() => _reports = rows);
  }

  Future<void> _refreshPotholes() async {
    setState(() {
      _isLoadingMap = true;
      _mapError = null;
    });
    try {
      final remote = await _api.fetchPotholes();
      if (mounted) {
        setState(() {
          _realPotholes = remote;
          if (!_sim.isRunning) {
            _potholes = remote;
          }
          _isOffline = false;
        });
        if (_bgAlertsEnabled && !_sim.isRunning) {
          await BackgroundMonitorService.updateZones(_realPotholes);
        }
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _isOffline = e.statusCode >= 500;
          _mapError = e.statusCode == 401
              ? 'Sign in required (401) — tap Sign In in Settings or pass DEVICE_TOKEN.'
              : 'API error (${e.statusCode}): ${e.message}';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isOffline = true;
          _mapError = 'Backend unreachable ($_apiBaseUrl) — check server & Wi-Fi.';
        });
      }
    } finally {
      if (mounted) setState(() => _isLoadingMap = false);
    }
  }

  Future<void> _onLocationUpdate(double lat, double lon, double heading, double speed, double acc) async {
    final decision = _warningEngine.evaluate(
      lat: lat,
      lon: lon,
      speedKmph: speed,
      headingDeg: heading,
      potholes: _potholes,
      isCarProfile: _isCarProfile,
    );

    NavProgress? progress;
    if (_activeRoute != null) {
      progress = NavigationEngine.evaluate(
        route: _activeRoute!,
        lat: lat,
        lon: lon,
        speedKmph: speed,
        headingDeg: heading,
        potholes: _potholes,
        currentStepIndex: _navProgress?.stepIndex ?? 0,
      );
      if (!_isMuted) {
        if (progress.upcomingHazard != null &&
            progress.upcomingHazard!.id != _lastSpokenHazardId) {
          _lastSpokenHazardId = progress.upcomingHazard!.id;
          await _tts.speak('Pothole zone ahead. Slow down.');
        } else if (progress.stepIndex != _lastSpokenStep) {
          _lastSpokenStep = progress.stepIndex;
          await _tts.speak(progress.currentStep.instruction);
        }
      }
    } else if (decision.severity != AlertSeverity.none && !_isMuted) {
      await _tts.speak(decision.message);
    }

    if (mounted) {
      setState(() {
        _lat = lat;
        _lon = lon;
        _headingDeg = heading;
        _speedKmph = speed;
        _gpsAccM = acc;
        _warning = decision;
        if (progress != null) _navProgress = progress;
      });
    }
  }

  Future<void> _startRealRide() async {
    _sim.stop();
    _warningEngine.resetCooldowns();
    setState(() {
      _isRiding = true;
      _gyroActive = true;
    });
    _sensors.startImuJoltListener(
      onJolt: (mag, gyro) => _enqueueReport(
        source: ReportSource.jolt,
        confidence: SensorService.joltConfidence(mag, gyroRadS: gyro),
        isSample: false,
      ),
      onGyroSample: (omega) {
        if (mounted) setState(() => _gyroRadS = omega);
      },
      onGyroUnavailable: () {
        if (mounted) setState(() => _gyroActive = false);
      },
    );
    await _sensors.startGps(
      onFix: (fix) => _onLocationUpdate(
        fix.lat,
        fix.lon,
        fix.headingDeg,
        fix.speedKmph,
        fix.accuracyM,
      ),
      onError: (err) {
        if (mounted &&
            (err.contains('permission denied') ||
                err.contains('turned off'))) {
          setState(() => _gpsGranted = false);
        }
      },
    );
  }

  Future<void> _stopRealRide() async {
    await _sensors.stopAll();
    if (mounted) {
      setState(() {
        _isRiding = false;
        _gyroActive = false;
        _gyroRadS = null;
        _speedKmph = 0;
        _warning = WarningDecision.none;
      });
    }
  }

  void _toggleSim() {
    if (_sim.isRunning) {
      _sim.stop();
      setState(() {
        _speedKmph = 0;
        _warning = WarningDecision.none;
        _potholes = _realPotholes;
      });
      return;
    }
    // Never let standalone Ride Simulation collide with route simulation or silently kill live nav GPS.
    if (_routeSim.isRunning) {
      _routeSim.stop();
    }
    if (_isRiding && !_isSimulatingNav && _activeRoute != null) {
      final ctx = _navKey.currentContext;
      if (ctx != null) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          const SnackBar(content: Text('Stop live navigation before starting Ride Simulation.')),
        );
      }
      return;
    }
    _sensors.stopAll();
    _warningEngine.resetCooldowns();
    setState(() {
      _isRiding = false;
      _isSimulatingNav = false;
      _activeRoute = null;
      _navProgress = null;
      _potholes = _realPotholes.isNotEmpty ? _realPotholes : RideSimulator.samplePotholes;
    });
    _sim.start((t) async {
      await _onLocationUpdate(t.lat, t.lon, t.headingDeg, t.speedKmph, t.gpsAccuracyM);
      if (t.joltDetected || t.cameraCandidate) {
        await _enqueueReport(
          source: t.joltDetected && t.cameraCandidate
              ? ReportSource.both
              : (t.joltDetected ? ReportSource.jolt : ReportSource.camera),
          confidence: t.cameraCandidate ? 0.81 : 0.64,
          isSample: true,
        );
      }
    });
  }

  Future<void> _startNavigation(NavRoute route, {required bool simulate}) async {
    _sim.stop();
    _routeSim.stop();
    _warningEngine.resetCooldowns();
    _lastSpokenStep = -1;
    _lastSpokenHazardId = null;

    setState(() {
      _tab = 1;
      _activeRoute = route;
      _isSimulatingNav = simulate;
      _isRiding = !simulate;
      _navProgress = NavigationEngine.evaluate(
        route: route,
        lat: _lat,
        lon: _lon,
        speedKmph: _speedKmph,
        headingDeg: _headingDeg,
        potholes: _potholes,
      );
    });

    // Keep IMU jolt + gyroscope scanner active simultaneously while navigating
    if (!simulate) {
      setState(() => _gyroActive = true);
    }
    _sensors.startImuJoltListener(
      onJolt: (mag, gyro) => _enqueueReport(
        source: ReportSource.jolt,
        confidence: SensorService.joltConfidence(mag, gyroRadS: gyro),
        isSample: simulate,
      ),
      onGyroSample: simulate
          ? null
          : (omega) {
              if (mounted) setState(() => _gyroRadS = omega);
            },
      onGyroUnavailable: () {
        if (mounted) setState(() => _gyroActive = false);
      },
    );

    if (simulate) {
      _routeSim.start(
        route: route,
        onTick: (lat, lon, heading, speed) =>
            _onLocationUpdate(lat, lon, heading, speed, 6.0),
        onComplete: _stopNavigation,
      );
    } else {
      await _sensors.startGps(
        onFix: (fix) => _onLocationUpdate(
          fix.lat,
          fix.lon,
          fix.headingDeg,
          fix.speedKmph,
          fix.accuracyM,
        ),
        onError: (_) {
          if (mounted) setState(() => _gpsGranted = false);
        },
      );
    }
  }

  Future<void> _stopNavigation() async {
    _routeSim.stop();
    await _sensors.stopAll();
    if (mounted) {
      setState(() {
        _activeRoute = null;
        _navProgress = null;
        _isSimulatingNav = false;
        _isRiding = false;
        _gyroActive = false;
        _gyroRadS = null;
        _speedKmph = 0;
      });
    }
  }

  Future<void> _enqueueReport({
    required ReportSource source,
    required double confidence,
    bool isSample = false,
  }) async {
    final report = QueuedReport(
      reportId: _uuid.v4(),
      deviceId: _activeDeviceId,
      capturedAt: DateTime.now().toUtc(),
      lat: _lat,
      lon: _lon,
      gpsAccuracyM: _gpsAccM,
      headingDeg: _headingDeg,
      speedKmph: _speedKmph,
      confidence: confidence,
      depthEstimateCm: null,
      source: source,
      roadNameHint: _navProgress?.currentStep.roadName,
      blurStatus: 'no_image',
      isSample: isSample,
    );
    await _queue.enqueue(report);
    await _loadLocalReports();
  }

  Future<void> _syncQueue() async {
    setState(() => _isSyncing = true);
    await _queue.syncPending(_api);
    await _loadLocalReports();
    if (mounted) setState(() => _isSyncing = false);
  }

  Future<void> _deleteDataFlow() async {
    final ctx = _navKey.currentContext;
    if (ctx == null) return;
    final ok = await showDialog<bool>(
      context: ctx,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Delete personal data?'),
        content: const Text(
          'This requests deletion of your account links and device tokens. '
          'Anonymised road hazard coordinates may remain for road safety mapping.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(dialogCtx, true),
              child: const Text('Request Deletion')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await _api.requestDataDeletion();
        if (!ctx.mounted) return;
        ScaffoldMessenger.of(ctx).showSnackBar(
          const SnackBar(content: Text('Deletion request submitted.')),
        );
      } catch (_) {
        if (!ctx.mounted) return;
        ScaffoldMessenger.of(ctx).showSnackBar(
          const SnackBar(
            content: Text('Offline: could not submit deletion request. Retry later.'),
          ),
        );
      }
    }
  }

  Future<void> _requestSensorPermissions() async {
    final loc = await Permission.locationWhenInUse.request();
    final cam = await Permission.camera.request();
    if (!mounted) return;
    setState(() {
      _gpsGranted = loc.isGranted;
      _cameraGranted = cam.isGranted;
    });
    if (loc.isGranted) {
      await _locateUserNow();
    }
    if (loc.isPermanentlyDenied || cam.isPermanentlyDenied) {
      await openAppSettings();
    }
  }

  Future<void> _openCameraScanner() async {
    final cam = await Permission.camera.request();
    if (!mounted) return;
    setState(() => _cameraGranted = cam.isGranted);
    if (!cam.isGranted) {
      if (cam.isPermanentlyDenied) await openAppSettings();
      return;
    }
    await _navKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => CameraScannerScreen(
          speedKmph: _speedKmph,
          gpsAccuracyM: _gpsAccM,
          gyroRadS: _gyroRadS,
          onSustainedCandidate: () {
            if (!_isMuted) {
              _tts.speak('Pothole zone ahead. Slow down.');
            }
          },
          onCaptureReport: (imagePath, confidence) async {
            final report = QueuedReport(
              reportId: _uuid.v4(),
              deviceId: _activeDeviceId,
              capturedAt: DateTime.now().toUtc(),
              lat: _lat,
              lon: _lon,
              gpsAccuracyM: _gpsAccM,
              headingDeg: _headingDeg,
              speedKmph: _speedKmph,
              confidence: confidence,
              depthEstimateCm: null,
              source: (_gyroRadS != null &&
                      _gyroRadS! >= SensorService.gyroCorroborationRadS)
                  ? ReportSource.both
                  : ReportSource.camera,
              isSample: false,
            );
            await _queue.enqueue(report);
            await _loadLocalReports();
            try {
              await _api.submitReport(report);
              final imgRes = await _api.uploadReportImage(
                reportId: report.reportId,
                filePath: imagePath,
                blurStatus: 'pending',
              );
              await _queue.syncPending(_api);
              await _loadLocalReports();
              await _refreshPotholes();
              final blur = imgRes['blur_status'] ?? 'pending';
              return 'Uploaded! Server blur: $blur';
            } catch (e) {
              return 'Queued locally (photo on device; backend unreachable).';
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final queuedCount =
        _reports.where((r) => r.syncState != SyncState.synced).length;
    // Allow Ride (0) and live Navigation Map (1) while moving; lock Reports (2) & Settings (3).
    final locked = _speedKmph >= 10.0 && (_tab == 2 || _tab == 3);

    return MaterialApp(
      navigatorKey: _navKey,
      title: 'Gaddha Alert',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: _themeMode,
      locale: Locale(_localeCode),
      supportedLocales: const [Locale('en'), Locale('hi'), Locale('mr')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: Stack(
          children: [
            IndexedStack(
              index: _tab,
              children: [
                RideScreen(
                  isRiding: _isRiding,
                  isSimulating: _sim.isRunning || _isSimulatingNav,
                  isMuted: _isMuted,
                  isOffline: _isOffline,
                  queuedCount: queuedCount,
                  speedKmph: _speedKmph,
                  gpsAccuracyM: _gpsAccM,
                  gpsPermissionGranted: _gpsGranted,
                  cameraPermissionGranted: _cameraGranted,
                  gyroActive: _gyroActive,
                  gyroRadS: _gyroRadS,
                  warning: _warning,
                  onToggleRide: () => _isRiding ? _stopRealRide() : _startRealRide(),
                  onToggleSim: _toggleSim,
                  onToggleMute: () => setState(() => _isMuted = !_isMuted),
                  onManualFlag: () => _enqueueReport(
                    source: ReportSource.manual,
                    confidence: 1.0,
                    isSample: _sim.isRunning || _isSimulatingNav,
                  ),
                  onRequestPermissions: _requestSensorPermissions,
                  onOpenNavigation: () => setState(() => _tab = 1),
                  onOpenCameraScanner: _openCameraScanner,
                  backgroundAlertsEnabled: _bgAlertsEnabled,
                  onToggleBackgroundAlerts: _toggleBackgroundAlerts,
                  onOpenSignIn: () => setState(() => _tab = 3),
                ),
                MapScreen(
                  potholes: _potholes,
                  currentLat: _lat,
                  currentLon: _lon,
                  currentHeadingDeg: _headingDeg,
                  speedKmph: _speedKmph,
                  gpsAccuracyM: _gpsAccM,
                  isCarProfile: _isCarProfile,
                  isMuted: _isMuted,
                  isOffline: _isOffline,
                  isLoading: _isLoadingMap,
                  scannerActive: _isRiding || _sim.isRunning || _isSimulatingNav,
                  cameraPermissionGranted: _cameraGranted,
                  isNavigating: _activeRoute != null,
                  isSimulatingNav: _isSimulatingNav,
                  activeRoute: _activeRoute,
                  navProgress: _navProgress,
                  api: _api,
                  error: _mapError,
                  onRefresh: _refreshPotholes,
                  onToggleMute: () => setState(() => _isMuted = !_isMuted),
                  onToggleScanner: () => _isRiding ? _stopRealRide() : _startRealRide(),
                  onFlagCurrent: () => _enqueueReport(
                    source: ReportSource.manual,
                    confidence: 1.0,
                    isSample: _isSimulatingNav,
                  ),
                  onStartNav: (r) => _startNavigation(r, simulate: false),
                  onStartSimNav: (r) => _startNavigation(r, simulate: true),
                  onStopNav: _stopNavigation,
                  onLocateMe: _locateUserNow,
                  onRequestPermissions: _requestSensorPermissions,
                ),
                ReportsScreen(
                  reports: _reports,
                  isSyncing: _isSyncing,
                  onSyncNow: _syncQueue,
                  onDeleteLocal: (id) async {
                    await _queue.deleteById(id);
                    await _loadLocalReports();
                  },
                ),
                SettingsScreen(
                  isCarProfile: _isCarProfile,
                  onProfileChanged: (v) => setState(() => _isCarProfile = v),
                  themeMode: _themeMode,
                  onThemeChanged: (m) => setState(() => _themeMode = m),
                  localeCode: _localeCode,
                  onLocaleChanged: (l) => setState(() => _localeCode = l),
                  apiBaseUrl: _apiBaseUrl,
                  signedInEmail: _signedInEmail,
                  backgroundAlertsEnabled: _bgAlertsEnabled,
                  onToggleBackgroundAlerts: _toggleBackgroundAlerts,
                  onSignIn: _signInInApp,
                  onSignOut: _signOutInApp,
                  onDeleteData: _deleteDataFlow,
                ),
              ],
            ),
            if (locked)
              MovingLockOverlay(
                speedKmph: _speedKmph,
                onBackToRide: () => setState(() => _tab = _activeRoute != null ? 1 : 0),
                onStopRide: () {
                  _stopNavigation();
                  _sim.stop();
                  setState(() => _tab = 0);
                },
              ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.radar), label: 'Ride'),
            NavigationDestination(icon: Icon(Icons.navigation), label: 'Map & Nav'),
            NavigationDestination(icon: Icon(Icons.description), label: 'Reports'),
            NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
          ],
        ),
      ),
    );
  }
}
