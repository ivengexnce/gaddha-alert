import 'dart:async';
import 'dart:math' as math;
import 'package:latlong2/latlong.dart';
import '../models/navigation.dart';
import '../models/pothole.dart';
import 'warning_engine.dart';

class NavProgress {
  final int stepIndex;
  final RouteStep currentStep;
  final double distanceToStepM;
  final double remainingDistanceM;
  final double remainingDurationS;
  final bool arrived;
  final bool offRoute;
  final PotholeItem? upcomingHazard;
  final double? distanceToHazardM;
  final String? hazardMessage;

  const NavProgress({
    required this.stepIndex,
    required this.currentStep,
    required this.distanceToStepM,
    required this.remainingDistanceM,
    required this.remainingDurationS,
    required this.arrived,
    required this.offRoute,
    this.upcomingHazard,
    this.distanceToHazardM,
    this.hazardMessage,
  });
}

/// Real-time turn-by-turn progress & pothole-along-route lookahead engine.
/// Never instructs a rider or driver to swerve.
class NavigationEngine {
  static const double arrivalRadiusM = 25.0;
  static const double offRouteThresholdM = 55.0;

  static String formatDistance(double meters) {
    if (meters >= 1000) {
      return '${(meters / 1000).toStringAsFixed(1)} km';
    }
    return '${meters.round()} m';
  }

  static String formatEtaClock(double remainingSeconds, {DateTime? now}) {
    final eta = (now ?? DateTime.now()).add(Duration(seconds: remainingSeconds.round()));
    final hh = eta.hour.toString().padLeft(2, '0');
    final mm = eta.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  static NavRoute buildLocalFallbackRoute({
    required double startLat,
    required double startLon,
    required double endLat,
    required double endLon,
    required String destinationLabel,
    required List<PotholeItem> potholes,
    required bool isCarProfile,
  }) {
    final dist = WarningEngine.haversineMeters(startLat, startLon, endLat, endLon);
    final speedMs = isCarProfile ? 8.3 : 6.5;
    final line = [LatLng(startLat, startLon), LatLng(endLat, endLon)];
    final hazards = <RouteHazard>[];
    for (final p in potholes) {
      if (p.status == PotholeStatus.repaired) continue;
      final dStart = WarningEngine.haversineMeters(startLat, startLon, p.lat, p.lon);
      if (dStart <= dist + 35.0) {
        final bearingLine = WarningEngine.bearingDeg(startLat, startLon, endLat, endLon);
        final bearingP = WarningEngine.bearingDeg(startLat, startLon, p.lat, p.lon);
        final perp = dStart * math.sin(WarningEngine.angleDiffDeg(bearingLine, bearingP) * math.pi / 180.0).abs();
        if (perp <= 60.0) {
          hazards.add(RouteHazard(
            pothole: p,
            distanceFromStartM: dStart,
            distanceFromRouteM: perp,
          ));
        }
      }
    }
    hazards.sort((a, b) => a.distanceFromStartM.compareTo(b.distanceFromStartM));
    return NavRoute(
      source: 'local_preview',
      profile: isCarProfile ? 'driving' : 'cycling',
      distanceM: dist,
      durationS: dist / speedMs,
      polyline: line,
      steps: [
        RouteStep(
          instruction: 'Head toward $destinationLabel (offline preview)',
          roadName: destinationLabel,
          distanceM: dist,
          durationS: dist / speedMs,
          maneuverType: 'depart',
          lat: startLat,
          lon: startLon,
        ),
        RouteStep(
          instruction: 'Arrive at destination',
          roadName: '',
          distanceM: 0,
          durationS: 0,
          maneuverType: 'arrive',
          lat: endLat,
          lon: endLon,
        ),
      ],
      hazards: hazards,
      roadCondition: hazards.length >= 3
          ? 'caution'
          : (hazards.isNotEmpty ? 'moderate' : 'clear'),
      destinationLabel: destinationLabel,
    );
  }

  static NavProgress evaluate({
    required NavRoute route,
    required double lat,
    required double lon,
    required double speedKmph,
    required double headingDeg,
    required List<PotholeItem> potholes,
    int currentStepIndex = 0,
  }) {
    final dest = route.polyline.isNotEmpty ? route.polyline.last : LatLng(lat, lon);
    final distToDest = WarningEngine.haversineMeters(lat, lon, dest.latitude, dest.longitude);
    final arrived = distToDest <= arrivalRadiusM;

    var stepIdx = currentStepIndex.clamp(0, math.max(0, route.steps.length - 1)).toInt();
    if (route.steps.length > 1 && stepIdx < route.steps.length - 1) {
      final next = route.steps[stepIdx + 1];
      final dNext = WarningEngine.haversineMeters(lat, lon, next.lat, next.lon);
      if (dNext < 22.0) {
        stepIdx++;
      }
    }

    final step = route.steps.isNotEmpty
        ? route.steps[stepIdx]
        : RouteStep(
            instruction: 'Continue toward destination',
            roadName: '',
            distanceM: distToDest,
            durationS: 0,
            maneuverType: 'continue',
            lat: dest.latitude,
            lon: dest.longitude,
          );

    final nextManeuver = (stepIdx + 1 < route.steps.length) ? route.steps[stepIdx + 1] : step;
    final distToStep = WarningEngine.haversineMeters(lat, lon, nextManeuver.lat, nextManeuver.lon);

    // Closest polyline vertex check for off-route detection
    double minPolyDist = double.infinity;
    for (final pt in route.polyline) {
      final d = WarningEngine.haversineMeters(lat, lon, pt.latitude, pt.longitude);
      if (d < minPolyDist) minPolyDist = d;
    }

    final avgSpeedMs = route.durationS > 0 ? math.max(route.distanceM / route.durationS, 5.0) : 7.5;
    final remDuration = distToDest / avgSpeedMs;

    // Nearest non-repaired pothole ahead within lookahead window (180 m on nav so image shows early)
    final lookaheadM = math.max(120.0, WarningEngine.warningDistanceMeters(speedKmph) * 2.2);
    PotholeItem? nextHazard;
    double bestHazardDist = double.infinity;
    for (final p in potholes) {
      if (p.status == PotholeStatus.repaired) continue;
      final d = WarningEngine.haversineMeters(lat, lon, p.lat, p.lon);
      if (d > lookaheadM || d < 1.0) continue;
      final bearing = WarningEngine.bearingDeg(lat, lon, p.lat, p.lon);
      if (speedKmph > 5 && WarningEngine.angleDiffDeg(headingDeg, bearing) > 65.0) continue;
      if (d < bestHazardDist) {
        bestHazardDist = d;
        nextHazard = p;
      }
    }

    return NavProgress(
      stepIndex: stepIdx,
      currentStep: step,
      distanceToStepM: distToStep,
      remainingDistanceM: distToDest,
      remainingDurationS: remDuration,
      arrived: arrived,
      offRoute: minPolyDist > offRouteThresholdM && route.polyline.length > 2,
      upcomingHazard: nextHazard,
      distanceToHazardM: nextHazard != null ? bestHazardDist : null,
      hazardMessage: nextHazard != null ? 'Pothole zone ahead. Slow down.' : null,
    );
  }
}

/// Replays real OSRM route vertices to test turn-by-turn nav + pothole image alerts indoors.
class RouteSimulator {
  Timer? _timer;
  int _idx = 0;

  bool get isRunning => _timer != null;

  void start({
    required NavRoute route,
    required void Function(double lat, double lon, double headingDeg, double speedKmph) onTick,
    required void Function() onComplete,
  }) {
    stop();
    if (route.polyline.isEmpty) return;
    _idx = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 1400), (_) {
      if (_idx >= route.polyline.length) {
        stop();
        onComplete();
        return;
      }
      final cur = route.polyline[_idx];
      final next = _idx + 1 < route.polyline.length ? route.polyline[_idx + 1] : cur;
      final heading = _idx + 1 < route.polyline.length
          ? WarningEngine.bearingDeg(cur.latitude, cur.longitude, next.latitude, next.longitude)
          : 0.0;
      onTick(cur.latitude, cur.longitude, heading, route.profile == 'cycling' ? 24.0 : 32.0);
      _idx++;
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
