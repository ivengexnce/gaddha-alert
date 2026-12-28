import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import '../services/camera_analyzer.dart';
import '../theme/app_theme.dart';

/// Full-screen prototype mobile camera scanner for testing road-surface anomaly
/// detection + real photo capture & blurred upload to the backend.
///
/// Honest note: uses CameraPotholeAnalyzer (untrained Y-plane luminance heuristic)
/// until Phase 5 exports verified Apache-2.0 detector weights (.tflite / .onnx).
class CameraScannerScreen extends StatefulWidget {
  final double speedKmph;
  final double gpsAccuracyM;
  final double? gyroRadS;
  final Future<String> Function(String imagePath, double confidence) onCaptureReport;
  final VoidCallback? onSustainedCandidate;

  const CameraScannerScreen({
    super.key,
    required this.speedKmph,
    required this.gpsAccuracyM,
    this.gyroRadS,
    required this.onCaptureReport,
    this.onSustainedCandidate,
  });

  @override
  State<CameraScannerScreen> createState() => _CameraScannerScreenState();
}

class _CameraScannerScreenState extends State<CameraScannerScreen> {
  CameraController? _controller;
  String? _initError;
  bool _initializing = true;
  bool _analyzing = false;
  bool _capturing = false;
  bool _autoScan = true;
  DateTime _lastFrameAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastAlertAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _consecutiveHits = 0;
  CameraCandidate? _candidate;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        setState(() {
          _initError = 'No camera found on this device.';
          _initializing = false;
        });
        return;
      }
      final rear = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      final ctrl = CameraController(
        rear,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await ctrl.initialize();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      _controller = ctrl;
      setState(() => _initializing = false);
      await _startStream();
    } catch (e) {
      if (mounted) {
        setState(() {
          _initError = 'Camera unavailable: $e';
          _initializing = false;
        });
      }
    }
  }

  Future<void> _startStream() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || ctrl.value.isStreamingImages) {
      return;
    }
    await ctrl.startImageStream((CameraImage image) {
      if (!_autoScan || _analyzing || _capturing) return;
      final now = DateTime.now();
      if (now.difference(_lastFrameAt).inMilliseconds < 250) return; // ~4 FPS throttle
      _lastFrameAt = now;
      _analyzing = true;
      try {
        final plane = image.planes.first;
        final result = CameraPotholeAnalyzer.analyzeYPlane(
          yBytes: plane.bytes,
          width: image.width,
          height: image.height,
          bytesPerRow: plane.bytesPerRow,
        );
        if (result != null) {
          _consecutiveHits++;
          if (_consecutiveHits >= 3 &&
              now.difference(_lastAlertAt).inSeconds >= 8) {
            _lastAlertAt = now;
            widget.onSustainedCandidate?.call();
          }
        } else {
          _consecutiveHits = 0;
        }
        if (mounted) setState(() => _candidate = result);
      } finally {
        _analyzing = false;
      }
    });
  }

  Future<void> _captureAndReport() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _capturing) return;
    setState(() {
      _capturing = true;
      _statusMessage = 'Capturing & preparing blurred upload...';
    });
    try {
      if (ctrl.value.isStreamingImages) {
        await ctrl.stopImageStream();
      }
      final file = await ctrl.takePicture();
      final conf = _candidate?.score ?? 0.55;
      final outcome = await widget.onCaptureReport(file.path, conf);
      if (mounted) {
        setState(() => _statusMessage = outcome);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _statusMessage = 'Capture failed: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _capturing = false);
        if (_autoScan) {
          try {
            await _startStream();
          } catch (_) {}
        }
      }
    }
  }

  @override
  void dispose() {
    final ctrl = _controller;
    if (ctrl != null) {
      if (ctrl.value.isStreamingImages) {
        ctrl.stopImageStream().catchError((_) {});
      }
      ctrl.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    final cand = _candidate;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Live Camera Scanner'),
        actions: [
          IconButton(
            tooltip: _autoScan ? 'Pause live scan' : 'Resume live scan',
            onPressed: () => setState(() {
              _autoScan = !_autoScan;
              if (!_autoScan) _candidate = null;
            }),
            icon: Icon(_autoScan ? Icons.visibility : Icons.visibility_off),
          ),
        ],
      ),
      body: SafeArea(
        child: _initializing
            ? const Center(child: CircularProgressIndicator(color: AppColors.primaryDark))
            : _initError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.videocam_off, size: 52, color: AppColors.warningDark),
                          const SizedBox(height: 12),
                          Text(
                            _initError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 15),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Back to Ride'),
                          ),
                        ],
                      ),
                    ),
                  )
                : Column(
                    children: [
                      // Live camera preview with honest ROI + candidate box overlay
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (ctrl != null) CameraPreview(ctrl),
                            CustomPaint(painter: _ScannerOverlayPainter(candidate: cand)),
                            Positioned(
                              top: 10,
                              left: 10,
                              right: 10,
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  _Pill(
                                    label: 'CV HEURISTIC (Untrained)',
                                    color: AppColors.warningDark,
                                    icon: Icons.science_outlined,
                                  ),
                                  _Pill(
                                    label: 'GPS ±${widget.gpsAccuracyM.toStringAsFixed(0)} m',
                                    color: AppColors.primaryDark,
                                    icon: Icons.gps_fixed,
                                  ),
                                  if (widget.gyroRadS != null)
                                    _Pill(
                                      label: 'Gyro ${widget.gyroRadS!.toStringAsFixed(1)} rad/s',
                                      color: AppColors.primaryDark,
                                      icon: Icons.screen_rotation_alt,
                                    ),
                                ],
                              ),
                            ),
                            if (cand != null)
                              Positioned(
                                bottom: 12,
                                left: 12,
                                right: 12,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: AppColors.warningBgDark.withValues(alpha: 0.92),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: AppColors.warningDark, width: 2),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.warning_amber_rounded,
                                          color: AppColors.warningDark),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Dark road anomaly candidate (${(cand.score * 100).toStringAsFixed(0)}% heuristic) — tap Capture to report.',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Container(
                        width: double.infinity,
                        color: AppColors.bgDark,
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_statusMessage != null) ...[
                              Text(
                                _statusMessage!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: AppColors.successDark,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            ElevatedButton.icon(
                              onPressed: _capturing ? null : _captureAndReport,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryDark,
                                foregroundColor: const Color(0xFF062020),
                                minimumSize: const Size.fromHeight(58),
                              ),
                              icon: _capturing
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.camera_alt_rounded, size: 24),
                              label: Text(_capturing ? 'Uploading...' : 'Capture & Report Pothole'),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Server blurs faces & plates on upload. Trained AI model (Phase 5) not loaded yet.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: AppColors.mutedDark, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;

  const _Pill({required this.label, required this.color, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _ScannerOverlayPainter extends CustomPainter {
  final CameraCandidate? candidate;
  const _ScannerOverlayPainter({this.candidate});

  @override
  void paint(Canvas canvas, Size size) {
    // Dashed/subtle ROI guide line for lower 55% road surface
    final roiY = size.height * CameraPotholeAnalyzer.roiTopFraction;
    final guidePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(0, roiY), Offset(size.width, roiY), guidePaint);

    final c = candidate;
    if (c == null) return;
    final rect = Rect.fromLTRB(
      c.x1 * size.width,
      c.y1 * size.height,
      c.x2 * size.width,
      c.y2 * size.height,
    );
    final boxPaint = Paint()
      ..color = AppColors.warningDark
      ..strokeWidth = 3.5
      ..style = PaintingStyle.stroke;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(8)),
      boxPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ScannerOverlayPainter oldDelegate) =>
      oldDelegate.candidate != candidate;
}
