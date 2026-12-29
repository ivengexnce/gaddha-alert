import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaddha_alert_app/services/camera_analyzer.dart';

Uint8List _makeFrame(int w, int h, int fill) =>
    Uint8List.fromList(List<int>.filled(w * h, fill));

void main() {
  test('returns null on uniform road frame', () {
    final y = _makeFrame(100, 100, 140);
    expect(
      CameraPotholeAnalyzer.analyzeYPlane(
        yBytes: y,
        width: 100,
        height: 100,
        bytesPerRow: 100,
      ),
      isNull,
    );
  });

  test('returns null on very dark/night frame where heuristic is unreliable', () {
    final y = _makeFrame(100, 100, 20);
    expect(
      CameraPotholeAnalyzer.analyzeYPlane(
        yBytes: y,
        width: 100,
        height: 100,
        bytesPerRow: 100,
      ),
      isNull,
    );
  });

  test('detects localized dark recessed patch inside road ROI', () {
    const w = 100;
    const h = 100;
    final y = _makeFrame(w, h, 160);
    // Paint a dark pothole patch inside lower 55% road ROI (rows 65..82, cols 35..55)
    for (var r = 65; r < 82; r++) {
      for (var c = 35; c < 55; c++) {
        y[r * w + c] = 40;
      }
    }
    final cand = CameraPotholeAnalyzer.analyzeYPlane(
      yBytes: y,
      width: w,
      height: h,
      bytesPerRow: w,
    );
    expect(cand, isNotNull);
    expect(cand!.y1, greaterThanOrEqualTo(CameraPotholeAnalyzer.roiTopFraction));
    expect(cand.x1, lessThan(0.55));
    expect(cand.x2, greaterThan(0.35));
    expect(cand.score, inInclusiveRange(0.30, 0.78));
  });

  test('ignores large shadow covering more than 45% of road ROI', () {
    const w = 100;
    const h = 100;
    final y = _makeFrame(w, h, 170);
    for (var r = 45; r < 80; r++) {
      for (var c = 0; c < 100; c++) {
        y[r * w + c] = 40;
      }
    }
    expect(
      CameraPotholeAnalyzer.analyzeYPlane(
        yBytes: y,
        width: w,
        height: h,
        bytesPerRow: w,
      ),
      isNull,
    );
  });
}
