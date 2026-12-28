import 'dart:async';
import '../models/pothole.dart';
import 'warning_engine.dart';

class SimTelemetry {
  final double lat;
  final double lon;
  final double speedKmph;
  final double headingDeg;
  final double gpsAccuracyM;
  final bool joltDetected;
  final bool cameraCandidate;

  const SimTelemetry({
    required this.lat,
    required this.lon,
    required this.speedKmph,
    required this.headingDeg,
    required this.gpsAccuracyM,
    required this.joltDetected,
    required this.cameraCandidate,
  });
}

/// Explicitly labelled SIMULATION route replay over verified real Mumbai OSM road coords.
/// Never claims to be real sensor detection.
class RideSimulator {
  Timer? _timer;
  int _tick = 0;

  static final List<PotholeItem> samplePotholes = [
    PotholeItem(
      id: 'sim-p1',
      lat: 19.076452,
      lon: 72.877729,
      status: PotholeStatus.confirmed,
      severity: 'high',
      roadClass: 'city_road',
      roadName: 'Lal Bahadur Shastri Marg',
      avgHeadingDeg: 35.1,
      distinctDeviceCount: 2,
      reportCount: 3,
      latestConfidence: 0.86,
      depthEstimateCm: 9.5,
      needsManualOwnerReview: false,
      roadOwnerName: 'BMC Municipal (Simulated)',
      isSample: true,
      updatedAt: DateTime.utc(2026, 12, 28, 8, 0),
    ),
    PotholeItem(
      id: 'sim-p2',
      lat: 19.075129,
      lon: 72.876822,
      status: PotholeStatus.confirmed,
      severity: 'critical',
      roadClass: 'national_highway',
      roadName: 'NH-48 Eastern Express Hwy',
      avgHeadingDeg: 34.5,
      distinctDeviceCount: 2,
      reportCount: 2,
      latestConfidence: 0.91,
      depthEstimateCm: 12.6,
      needsManualOwnerReview: false,
      roadOwnerName: 'NHAI Highway (Simulated)',
      isSample: true,
      updatedAt: DateTime.utc(2026, 12, 28, 8, 5),
    ),
    PotholeItem(
      id: 'sim-p3',
      lat: 19.078119,
      lon: 72.878972,
      status: PotholeStatus.pending,
      severity: 'medium',
      roadClass: 'state_highway',
      roadName: 'SH-42 Connector',
      avgHeadingDeg: 35.9,
      distinctDeviceCount: 1,
      reportCount: 1,
      latestConfidence: 0.78,
      depthEstimateCm: 6.2,
      needsManualOwnerReview: false,
      roadOwnerName: 'State PWD (Simulated)',
      isSample: true,
      updatedAt: DateTime.utc(2026, 12, 28, 8, 10),
    ),
  ];

  // Snapped LBS Marg road points moving SW -> NE
  static const _waypoints = <(double, double, double)>[
    (19.074319, 72.876166, 26.0),
    (19.074750, 72.876510, 30.0),
    (19.075129, 72.876822, 24.0),
    (19.075780, 72.877270, 32.0),
    (19.076452, 72.877729, 22.0),
    (19.077172, 72.878093, 30.0),
    (19.078119, 72.878972, 20.0),
    (19.078400, 72.879180, 8.0),
    (19.078450, 72.879220, 0.0),
  ];

  bool get isRunning => _timer != null;

  void start(void Function(SimTelemetry) onTick) {
    stop();
    _tick = 0;
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      final idx = _tick % _waypoints.length;
      final nextIdx = (idx + 1) % _waypoints.length;
      final cur = _waypoints[idx];
      final nxt = _waypoints[nextIdx];
      final heading = cur.$3 > 0
          ? WarningEngine.bearingDeg(cur.$1, cur.$2, nxt.$1, nxt.$2)
          : 0.0;

      onTick(SimTelemetry(
        lat: cur.$1,
        lon: cur.$2,
        speedKmph: cur.$3,
        headingDeg: heading,
        gpsAccuracyM: 6.0,
        joltDetected: idx == 4,
        cameraCandidate: idx == 2 || idx == 6,
      ));
      _tick++;
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
