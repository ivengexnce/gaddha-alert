import 'package:flutter_test/flutter_test.dart';
import 'package:gaddha_alert_app/models/pothole.dart';
import 'package:gaddha_alert_app/services/navigation_service.dart';

void main() {
  test('NavigationEngine detects pothole along route with exact safe copy', () {
    final pothole = PotholeItem(
      id: 'p-nav-1',
      lat: 19.076452,
      lon: 72.877729,
      status: PotholeStatus.confirmed,
      severity: 'high',
      roadClass: 'city_road',
      roadName: 'Lal Bahadur Shastri Marg',
      distinctDeviceCount: 2,
      reportCount: 3,
      latestConfidence: 0.9,
      needsManualOwnerReview: false,
      isSample: true,
      updatedAt: DateTime.utc(2026, 12, 28),
    );

    final route = NavigationEngine.buildLocalFallbackRoute(
      startLat: 19.075800,
      startLon: 72.877250,
      endLat: 19.077200,
      endLon: 72.878250,
      destinationLabel: 'LBS Marg',
      potholes: [pothole],
      isCarProfile: true,
    );

    expect(route.hazards, isNotEmpty);

    final progress = NavigationEngine.evaluate(
      route: route,
      lat: 19.076000,
      lon: 72.877400,
      speedKmph: 32,
      headingDeg: 35,
      potholes: [pothole],
    );

    expect(progress.upcomingHazard?.id, 'p-nav-1');
    expect(progress.hazardMessage, 'Pothole zone ahead. Slow down.');
    expect(progress.hazardMessage!.toLowerCase(), isNot(contains('swerve')));
  });

  test('formatDistance formats metres and kilometres cleanly', () {
    expect(NavigationEngine.formatDistance(420), '420 m');
    expect(NavigationEngine.formatDistance(1500), '1.5 km');
  });

  test('RoadClassInfo maps canonical department colours', () {
    expect(RoadClassInfo.fromKey('national_highway').shortLabel, 'NH');
    expect(RoadClassInfo.fromKey('village_road').shortLabel, 'VIL');
    expect(RoadClassInfo.fromKey('unknown_key').shortLabel, '?');
  });
}
