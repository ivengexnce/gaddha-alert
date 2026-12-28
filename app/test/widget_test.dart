import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaddha_alert_app/screens/ride_screen.dart';
import 'package:gaddha_alert_app/services/warning_engine.dart';
import 'package:gaddha_alert_app/theme/app_theme.dart';

void main() {
  testWidgets('RideScreen shows exact alert wording, SAMPLE DATA badge, and >=56px CTA', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: RideScreen(
            isRiding: false,
            isSimulating: true,
            isMuted: false,
            isOffline: false,
            queuedCount: 0,
            speedKmph: 32,
            gpsAccuracyM: 6,
            gpsPermissionGranted: true,
            cameraPermissionGranted: false,
            warning: const WarningDecision(
              severity: AlertSeverity.caution,
              distanceMeters: 24,
              message: 'Pothole zone ahead. Slow down.',
            ),
            onToggleRide: () {},
            onToggleSim: () {},
            onToggleMute: () {},
            onManualFlag: () {},
            onRequestPermissions: () {},
          ),
        ),
      ),
    );

    expect(find.text('Pothole zone ahead. Slow down.'), findsOneWidget);
    expect(find.text('SAMPLE DATA'), findsOneWidget);
    expect(find.textContaining('swerve', findRichText: true), findsNothing);
    expect(tester.getSize(find.widgetWithText(ElevatedButton, 'Start Ride')).height, greaterThanOrEqualTo(56));
  });

  test('concentricRadius follows base, floor, and 2x recovery rules', () {
    // Base: 12 - 1 - 4 = 7
    expect(AppTheme.concentricRadius(outer: 12, border: 1, padding: 4), 7);
    // Floor at outer/2 = 6 when gap causes raw < 6
    expect(AppTheme.concentricRadius(outer: 12, border: 1, padding: 5), 6);
    // At gap >= 2 * outer (24), returns originalInner (12)
    expect(AppTheme.concentricRadius(outer: 12, border: 1, padding: 24, originalInner: 12), 12);
  });
}
