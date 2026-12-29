import 'dart:async';
import 'dart:math' as math;
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

class GpsSample {
  final double lat;
  final double lon;
  final double accuracyM;
  final double speedKmph;
  final double headingDeg;

  const GpsSample({
    required this.lat,
    required this.lon,
    required this.accuracyM,
    required this.speedKmph,
    required this.headingDeg,
  });
}

/// Real phone GPS + IMU (accelerometer + gyroscope) jolt listener for prototype rides & scanning.
/// Gracefully reports errors when permissions or sensors are unavailable.
class SensorService {
  StreamSubscription<Position>? _gpsSub;
  StreamSubscription<UserAccelerometerEvent>? _imuSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  DateTime? _lastJoltAt;
  DateTime? _lastGyroUiAt;
  DateTime? _lastGyroPeakAt;
  double _recentGyroPeakRadS = 0.0;
  bool _gyroAvailable = true;

  // Thresholds tuned conservatively to reduce pocket/handling false alarms.
  static const double joltThresholdMs2 = 14.0;
  static const double gyroCorroborationRadS = 1.8;
  static const Duration joltCooldown = Duration(seconds: 4);
  static const Duration gyroWindow = Duration(milliseconds: 600);
  static const Duration gyroUiThrottle = Duration(milliseconds: 250);

  bool get isGpsActive => _gpsSub != null;
  bool get isImuActive => _imuSub != null;
  bool get isGyroActive => _gyroSub != null && _gyroAvailable;

  static double angularVelocityMagnitude(double x, double y, double z) =>
      math.sqrt(x * x + y * y + z * z);

  /// Combines linear jolt (m/s²) with optional corroborating gyroscope spike (rad/s).
  /// Never claims unmeasured accuracy; bounds confidence cleanly inside [0.55, 0.95].
  static double joltConfidence(double linearMagMs2, {double? gyroRadS}) {
    final base = linearMagMs2 / 25.0;
    final hasGyroSpike = gyroRadS != null && gyroRadS >= gyroCorroborationRadS;
    final score = hasGyroSpike ? base + 0.12 : base;
    return score.clamp(0.55, 0.95);
  }

  static GpsSample _toSample(Position pos) => GpsSample(
        lat: pos.latitude,
        lon: pos.longitude,
        accuracyM: pos.accuracy,
        speedKmph: math.max(0.0, pos.speed * 3.6),
        headingDeg: pos.heading.isNaN ? 0.0 : (pos.heading % 360 + 360) % 360,
      );

  /// Fetches an immediate real GPS fix (last-known first, then high-accuracy current fix),
  /// working even when the phone is stationary indoors/at rest.
  Future<void> fetchCurrentFix({
    required void Function(GpsSample) onFix,
    required void Function(String error) onError,
  }) async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        onError('Location services are turned off.');
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        onError('Location permission denied.');
        return;
      }
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) {
        onFix(_toSample(last));
      }
      final current = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 15),
        ),
      );
      onFix(_toSample(current));
    } catch (e) {
      onError(e.toString());
    }
  }

  Future<void> startGps({
    required void Function(GpsSample) onFix,
    required void Function(String error) onError,
  }) async {
    await stopGps();
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        onError('Location services are turned off.');
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        onError('Location permission denied.');
        return;
      }
      _gpsSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 2,
        ),
      ).listen(
        (pos) => onFix(_toSample(pos)),
        onError: (Object e) => onError(e.toString()),
      );
      // Also emit one immediate fix while stationary (stream waits for distanceFilter).
      await fetchCurrentFix(onFix: onFix, onError: (_) {});
    } catch (e) {
      onError(e.toString());
    }
  }

  void startImuJoltListener({
    required void Function(double magnitudeMs2, double? gyroRadS) onJolt,
    void Function(double gyroRadS)? onGyroSample,
    void Function()? onGyroUnavailable,
  }) {
    _imuSub?.cancel();
    _gyroSub?.cancel();
    _recentGyroPeakRadS = 0.0;
    _lastGyroPeakAt = null;
    _gyroAvailable = true;

    _gyroSub = gyroscopeEventStream().listen(
      (event) {
        final omega = angularVelocityMagnitude(event.x, event.y, event.z);
        final now = DateTime.now().toUtc();
        if (_lastGyroPeakAt == null ||
            now.difference(_lastGyroPeakAt!) > gyroWindow ||
            omega > _recentGyroPeakRadS) {
          _recentGyroPeakRadS = omega;
          _lastGyroPeakAt = now;
        }
        if (onGyroSample != null &&
            (_lastGyroUiAt == null || now.difference(_lastGyroUiAt!) >= gyroUiThrottle)) {
          _lastGyroUiAt = now;
          onGyroSample(omega);
        }
      },
      onError: (_) {
        // Device has no gyroscope; keep accelerometer jolt listener running.
        _gyroAvailable = false;
        _gyroSub?.cancel();
        _gyroSub = null;
        onGyroUnavailable?.call();
      },
    );

    _imuSub = userAccelerometerEventStream().listen(
      (event) {
        final mag = math.sqrt(
          event.x * event.x + event.y * event.y + event.z * event.z,
        );
        if (mag < joltThresholdMs2) return;
        final now = DateTime.now().toUtc();
        if (_lastJoltAt != null && now.difference(_lastJoltAt!) < joltCooldown) {
          return;
        }
        _lastJoltAt = now;
        final pairedGyro = (_lastGyroPeakAt != null &&
                now.difference(_lastGyroPeakAt!) <= gyroWindow)
            ? _recentGyroPeakRadS
            : null;
        onJolt(mag, pairedGyro);
      },
      onError: (_) {
        // Device has no linear accelerometer; silently stop IMU listener.
      },
    );
  }

  Future<void> stopGps() async {
    await _gpsSub?.cancel();
    _gpsSub = null;
  }

  Future<void> stopAll() async {
    await stopGps();
    await _imuSub?.cancel();
    _imuSub = null;
    await _gyroSub?.cancel();
    _gyroSub = null;
    _recentGyroPeakRadS = 0.0;
    _lastGyroPeakAt = null;
  }
}
