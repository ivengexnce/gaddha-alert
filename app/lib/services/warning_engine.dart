import 'dart:math' as math;
import '../models/pothole.dart';

enum AlertSeverity { none, caution, danger }

class WarningDecision {
  final AlertSeverity severity;
  final PotholeItem? pothole;
  final double? distanceMeters;
  final String message;

  const WarningDecision({
    required this.severity,
    this.pothole,
    this.distanceMeters,
    required this.message,
  });

  static const none = WarningDecision(
    severity: AlertSeverity.none,
    message: 'Scanning road ahead',
  );
}

/// Evaluates speed + heading cone warnings for mapped potholes.
/// Alert wording is strictly: "Pothole zone ahead. Slow down." (never swerve).
class WarningEngine {
  static const double maxBearingDiffDeg = 35.0;
  static const double reactionTimeS = 1.5;
  static const double brakingDecelMs2 = 4.0;
  static const double targetSlowSpeedMs = 20.0 / 3.6;

  final Map<String, DateTime> _lastWarnedAt = {};

  static double haversineMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadiusM = 6371000.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLon = _degToRad(lon2 - lon1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degToRad(lat1)) *
            math.cos(_degToRad(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return earthRadiusM * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double bearingDeg(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final p1 = _degToRad(lat1);
    final p2 = _degToRad(lat2);
    final dl = _degToRad(lon2 - lon1);
    final y = math.sin(dl) * math.cos(p2);
    final x = math.cos(p1) * math.sin(p2) -
        math.sin(p1) * math.cos(p2) * math.cos(dl);
    return (_radToDeg(math.atan2(y, x)) + 360) % 360;
  }

  static double angleDiffDeg(double a, double b) {
    final diff = (a - b + 540) % 360 - 180;
    return diff.abs();
  }

  /// Braking estimate from README: 1.5 s reaction + 4 m/s² deceleration to 20 km/h.
  static double warningDistanceMeters(double speedKmph) {
    final v = math.max(speedKmph, 15.0) / 3.6;
    final reactionM = v * reactionTimeS;
    final brakeM = v > targetSlowSpeedMs
        ? (v * v - targetSlowSpeedMs * targetSlowSpeedMs) / (2 * brakingDecelMs2)
        : 0.0;
    return math.max(30.0, reactionM + brakeM + 15.0);
  }

  WarningDecision evaluate({
    required double lat,
    required double lon,
    required double speedKmph,
    required double headingDeg,
    required List<PotholeItem> potholes,
    required bool isCarProfile,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now().toUtc();
    final thresholdM = warningDistanceMeters(speedKmph);
    final cooldownS = isCarProfile ? 30 : 12;

    PotholeItem? nearest;
    double bestDist = double.infinity;

    for (final p in potholes) {
      if (p.status == PotholeStatus.repaired) continue;
      final dist = haversineMeters(lat, lon, p.lat, p.lon);
      if (dist > thresholdM || dist < 1.0) continue;

      final bear = bearingDeg(lat, lon, p.lat, p.lon);
      if (angleDiffDeg(headingDeg, bear) > maxBearingDiffDeg) continue;

      final last = _lastWarnedAt[p.id];
      if (last != null && current.difference(last).inSeconds < cooldownS) {
        continue;
      }

      if (dist < bestDist) {
        bestDist = dist;
        nearest = p;
      }
    }

    if (nearest == null) return WarningDecision.none;

    _lastWarnedAt[nearest.id] = current;
    final isDanger = bestDist <= 22.0 || nearest.severity == 'critical';
    return WarningDecision(
      severity: isDanger ? AlertSeverity.danger : AlertSeverity.caution,
      pothole: nearest,
      distanceMeters: bestDist,
      message: 'Pothole zone ahead. Slow down.',
    );
  }

  void resetCooldowns() => _lastWarnedAt.clear();

  static double _degToRad(double deg) => deg * math.pi / 180.0;
  static double _radToDeg(double rad) => rad * 180.0 / math.pi;
}
