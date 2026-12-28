import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Colour + icon + text status pill (never relies on colour alone).
class StatusBadge extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final Color background;

  const StatusBadge({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.background,
  });

  factory StatusBadge.sample(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return StatusBadge(
      label: 'SAMPLE DATA',
      icon: Icons.science_outlined,
      color: dark ? AppColors.warningDark : AppColors.warningLight,
      background: dark ? AppColors.warningBgDark : AppColors.warningBgLight,
    );
  }

  factory StatusBadge.offline(BuildContext context, int queued) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return StatusBadge(
      label: 'OFFLINE ($queued queued)',
      icon: Icons.cloud_off,
      color: dark ? AppColors.warningDark : AppColors.warningLight,
      background: dark ? AppColors.warningBgDark : AppColors.warningBgLight,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-screen lock overlay when speed >= 10 km/h on detailed tabs.
class MovingLockOverlay extends StatelessWidget {
  final double speedKmph;
  final VoidCallback onBackToRide;
  final VoidCallback onStopRide;

  const MovingLockOverlay({
    super.key,
    required this.speedKmph,
    required this.onBackToRide,
    required this.onStopRide,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: (dark ? AppColors.bgDark : AppColors.bgLight).withValues(alpha: 0.96),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 64,
                color: dark ? AppColors.warningDark : AppColors.warningLight,
              ),
              const SizedBox(height: 16),
              Text(
                'Paused for your safety',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                'Detailed screens are locked while moving at '
                '${speedKmph.toStringAsFixed(0)} km/h. Slow to a stop to inspect '
                'maps, reports, or settings.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, height: 1.4),
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: onBackToRide,
                  icon: const Icon(Icons.navigation_rounded),
                  label: const Text('Back to Ride'),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: onStopRide,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: const Text('Stop Ride'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class EmptyOrErrorView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const EmptyOrErrorView({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              ElevatedButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Compact colour-coded road-type chip (NH/SH/CITY/URB/SUB/VIL/?).
class RoadClassChip extends StatelessWidget {
  final String label;
  final Color color;

  const RoadClassChip({
    super.key,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

/// Honest pothole photo preview card (shows real blurred image when uploaded,
/// otherwise clearly states "No photo uploaded yet" — never fabricates a photo).
class PotholeImageCard extends StatelessWidget {
  final String? imageUrl;
  final Map<String, String> authHeaders;
  final double height;
  final double width;

  const PotholeImageCard({
    super.key,
    this.imageUrl,
    this.authHeaders = const {},
    this.height = 120,
    this.width = double.infinity,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? AppColors.surfaceDark : const Color(0xFFEBF2F2);
    final border = dark ? const Color(0xFF284040) : const Color(0xFFC9DBDB);

    if (imageUrl == null || imageUrl!.isEmpty) {
      return Container(
        height: height,
        width: width,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.hide_image_outlined,
              size: 24,
              color: dark ? AppColors.mutedDark : AppColors.mutedLight,
            ),
            const SizedBox(height: 4),
            Text(
              'No blurred photo yet',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: dark ? AppColors.mutedDark : AppColors.mutedLight,
              ),
            ),
          ],
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: [
          Image.network(
            imageUrl!,
            headers: authHeaders,
            height: height,
            width: width,
            fit: BoxFit.cover,
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              return Container(
                height: height,
                width: width,
                color: bg,
                alignment: Alignment.center,
                child: const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              );
            },
            errorBuilder: (_, __, ___) => Container(
              height: height,
              width: width,
              color: bg,
              alignment: Alignment.center,
              child: const Icon(Icons.broken_image_outlined, size: 22),
            ),
          ),
          Positioned(
            left: 6,
            bottom: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                'BLURRED',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
