import 'package:flutter_test/flutter_test.dart';
import 'package:gaddha_alert_app/services/sensor_service.dart';

void main() {
  test('angularVelocityMagnitude computes 3D norm accurately', () {
    expect(SensorService.angularVelocityMagnitude(0, 3, 4), closeTo(5.0, 1e-9));
    expect(SensorService.angularVelocityMagnitude(0, 0, 0), 0.0);
  });

  test('joltConfidence boosts on corroborating gyro spike and clamps cleanly', () {
    final baseOnly = SensorService.joltConfidence(15.0);
    final withSmallGyro = SensorService.joltConfidence(15.0, gyroRadS: 0.5);
    final withSpikeGyro = SensorService.joltConfidence(15.0, gyroRadS: 2.4);

    expect(withSmallGyro, closeTo(baseOnly, 1e-9));
    expect(withSpikeGyro, greaterThan(baseOnly));
    expect(SensorService.joltConfidence(40.0, gyroRadS: 5.0), 0.95);
    expect(SensorService.joltConfidence(5.0), 0.55);
  });
}
