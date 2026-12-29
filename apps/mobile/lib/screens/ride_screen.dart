import 'package:flutter/material.dart';
import '../services/warning_engine.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';

/// Ride screen: single large alert, distance, speed, GPS & camera status.
/// All interactive targets are >= 56 px for safe gloved/mounted access.
class RideScreen extends StatelessWidget {
  final bool isRiding;
  final bool isSimulating;
  final bool isMuted;
  final bool isOffline;
  final int queuedCount;
  final double speedKmph;
  final double gpsAccuracyM;
  final bool gpsPermissionGranted;
  final bool cameraPermissionGranted;
  final bool gyroActive;
  final double? gyroRadS;
  final WarningDecision warning;
  final VoidCallback onToggleRide;
  final VoidCallback onToggleSim;
  final VoidCallback onToggleMute;
  final VoidCallback onManualFlag;
  final VoidCallback onRequestPermissions;
  final VoidCallback? onOpenNavigation;
  final VoidCallback? onOpenCameraScanner;
  final bool backgroundAlertsEnabled;
  final ValueChanged<bool>? onToggleBackgroundAlerts;
  final VoidCallback? onOpenSignIn;

  const RideScreen({
    super.key,
    required this.isRiding,
    required this.isSimulating,
    required this.isMuted,
    required this.isOffline,
    required this.queuedCount,
    required this.speedKmph,
    required this.gpsAccuracyM,
    required this.gpsPermissionGranted,
    required this.cameraPermissionGranted,
    this.gyroActive = false,
    this.gyroRadS,
    required this.warning,
    required this.onToggleRide,
    required this.onToggleSim,
    required this.onToggleMute,
    required this.onManualFlag,
    required this.onRequestPermissions,
    this.onOpenNavigation,
    this.onOpenCameraScanner,
    this.backgroundAlertsEnabled = false,
    this.onToggleBackgroundAlerts,
    this.onOpenSignIn,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hasAlert = warning.severity != AlertSeverity.none;
    final isDanger = warning.severity == AlertSeverity.danger;

    final alertColor = isDanger
        ? (dark ? AppColors.dangerDark : AppColors.dangerLight)
        : hasAlert
            ? (dark ? AppColors.warningDark : AppColors.warningLight)
            : (dark ? AppColors.primaryDark : AppColors.primaryLight);
    final alertBg = isDanger
        ? (dark ? AppColors.dangerBgDark : AppColors.dangerBgLight)
        : hasAlert
            ? (dark ? AppColors.warningBgDark : AppColors.warningBgLight)
            : (dark ? AppColors.primaryContainerDark : AppColors.primaryContainerLight);

            return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (isSimulating)
                  StatusBadge.sample(context)
                else
                  StatusBadge(
                    label: 'PROTOTYPE — Phone Sensors',
                    icon: Icons.smartphone,
                    color: dark ? AppColors.primaryDark : AppColors.primaryLight,
                    background: dark
                        ? AppColors.primaryContainerDark
                        : AppColors.primaryContainerLight,
                  ),
                if (isOffline)
                  GestureDetector(
                    onTap: onOpenSignIn,
                    child: StatusBadge.offline(context, queuedCount),
                  ),
              ],
            ),
            const SizedBox(height: 10),

            // Single large primary alert card (smooth state transition micro-interaction)
            AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              decoration: BoxDecoration(
                color: alertBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: alertColor, width: hasAlert ? 3 : 1.5),
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Column(
                  key: ValueKey('${warning.severity.name}-$isRiding-$isSimulating'),
                  children: [
                  Icon(
                    isDanger
                        ? Icons.dangerous_rounded
                        : hasAlert
                            ? Icons.warning_amber_rounded
                            : Icons.verified_user_outlined,
                    size: 40,
                    color: alertColor,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isDanger
                        ? 'DANGER'
                        : hasAlert
                            ? 'CAUTION'
                            : (isRiding || isSimulating ? 'MONITORING' : 'READY'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: alertColor,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    hasAlert
                        ? 'Pothole zone ahead. Slow down.'
                        : (isRiding || isSimulating
                            ? 'Scanning road ahead'
                            : 'Ready to start ride'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                  if (warning.distanceMeters != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      '${warning.distanceMeters!.toStringAsFixed(0)} m ahead',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: alertColor,
                      ),
                    ),
                  ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Telemetry grid (2x2 for sunlight legibility): speed, GPS, camera, gyro
            Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    icon: Icons.speed_rounded,
                    label: 'Speed',
                    value: '${speedKmph.toStringAsFixed(0)} km/h',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _MetricTile(
                    icon: gpsPermissionGranted ? Icons.gps_fixed : Icons.gps_off,
                    label: 'GPS',
                    value: gpsPermissionGranted
                        ? '±${gpsAccuracyM.toStringAsFixed(0)} m'
                        : 'Denied',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    icon: cameraPermissionGranted
                        ? Icons.videocam_outlined
                        : Icons.videocam_off_outlined,
                    label: 'Camera',
                    value: isSimulating
                        ? 'Sim'
                        : (cameraPermissionGranted ? 'Ready' : 'Off'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _MetricTile(
                    icon: Icons.screen_rotation_alt_rounded,
                    label: 'Gyro',
                    value: isSimulating
                        ? 'Sim'
                        : (gyroActive && gyroRadS != null
                            ? '${gyroRadS!.toStringAsFixed(1)} rad/s'
                            : (gyroActive ? 'Ready' : 'Off')),
                  ),
                ),
              ],
            ),
            if (!gpsPermissionGranted || !cameraPermissionGranted) ...[
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Camera permission off',
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                            Text('GPS zone warnings still work.',
                                style: TextStyle(fontSize: 11.5)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: onRequestPermissions,
                        child: const Text('Grant'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (onToggleBackgroundAlerts != null) ...[
              const SizedBox(height: 8),
              Card(
                child: SwitchListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  title: const Text(
                    'Alerts over Google Maps',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Voice warning in background via GPS',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: backgroundAlertsEnabled,
                  onChanged: onToggleBackgroundAlerts,
                ),
              ),
            ],
            const SizedBox(height: 14),

            // >= 56 px touch-safe controls
            ElevatedButton.icon(
              onPressed: onToggleRide,
              style: ElevatedButton.styleFrom(
                backgroundColor: isRiding
                    ? (dark ? AppColors.dangerDark : AppColors.dangerLight)
                    : (dark ? AppColors.primaryDark : AppColors.primaryLight),
                foregroundColor: isRiding
                    ? (dark ? Colors.black : Colors.white)
                    : (dark ? const Color(0xFF062020) : Colors.white),
                minimumSize: const Size.fromHeight(58),
              ),
              icon: Icon(isRiding ? Icons.stop_rounded : Icons.play_arrow_rounded, size: 28),
              label: Text(isRiding ? 'Stop Ride' : 'Start Ride',
                  style: const TextStyle(fontSize: 18)),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onToggleSim,
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                    icon: Icon(isSimulating ? Icons.stop_outlined : Icons.route_rounded),
                    label: Text(isSimulating ? 'Stop Sim' : 'Simulate'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onToggleMute,
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                    icon: Icon(isMuted ? Icons.volume_off : Icons.volume_up),
                    label: Text(isMuted ? 'Unmute' : 'Mute'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: onManualFlag,
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
              icon: const Icon(Icons.add_alert_outlined),
              label: const Text('Flag Pothole (Queue Report)'),
            ),
            if (onOpenCameraScanner != null) ...[
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: onOpenCameraScanner,
                style: ElevatedButton.styleFrom(
                  backgroundColor: dark ? AppColors.primaryDark : AppColors.primaryLight,
                  foregroundColor: dark ? const Color(0xFF062020) : Colors.white,
                  minimumSize: const Size.fromHeight(58),
                ),
                icon: const Icon(Icons.camera_alt_rounded),
                label: const Text('Open Live Camera Scanner'),
              ),
            ],
            if (onOpenNavigation != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: onOpenNavigation,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                icon: const Icon(Icons.directions_rounded),
                label: const Text('Open Navigation & Live Scanner'),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Helps reduce accident risk. Rain, fog, night, and water-filled detection are targets to test.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, height: 1.3),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _MetricTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        child: Column(
          children: [
            Icon(icon, size: 24, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 2),
            Text(
              value,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }
}
