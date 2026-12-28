import 'package:flutter_test/flutter_test.dart';
import 'package:gaddha_alert_app/models/pothole.dart';
import 'package:gaddha_alert_app/services/warning_engine.dart';

void main() {
  test('warns ahead with exact safety wording and never swerve', () {
    final engine = WarningEngine();
    final pothole = PotholeItem(
      id: 'p-1',
      lat: 19.07625,
      lon: 72.87770,
      status: PotholeStatus.confirmed,
      severity: 'high',
      distinctDeviceCount: 2,
      reportCount: 2,
      latestConfidence: 0.9,
      needsManualOwnerReview: false,
      isSample: true,
      updatedAt: DateTime.utc(2026, 12, 28),
    );

    final decision = engine.evaluate(
      lat: 19.07600,
      lon: 72.87770,
      speedKmph: 36,
      headingDeg: 0, // north, towards pothole
      potholes: [pothole],
      isCarProfile: false,
      now: DateTime.utc(2026, 12, 28, 10, 0, 0),
    );

    expect(decision.severity, isNot(AlertSeverity.none));
    expect(decision.message, 'Pothole zone ahead. Slow down.');
    expect(decision.message.toLowerCase(), isNot(contains('swerve')));
  });

  test('ignores pothole behind vehicle', () {
    final engine = WarningEngine();
    final pothole = PotholeItem(
      id: 'p-2',
      lat: 19.07625,
      lon: 72.87770,
      status: PotholeStatus.confirmed,
      severity: 'high',
      distinctDeviceCount: 2,
      reportCount: 2,
      latestConfidence: 0.9,
      needsManualOwnerReview: false,
      isSample: true,
      updatedAt: DateTime.utc(2026, 12, 28),
    );

    final decision = engine.evaluate(
      lat: 19.07600,
      lon: 72.87770,
      speedKmph: 36,
      headingDeg: 180, // south, away from pothole
      potholes: [pothole],
      isCarProfile: false,
    );

    expect(decision.severity, AlertSeverity.none);
  });

  test('braking distance grows with speed', () {
    final d30 = WarningEngine.warningDistanceMeters(30);
    final d60 = WarningEngine.warningDistanceMeters(60);
    expect(d60, greaterThan(d30));
  });
}
