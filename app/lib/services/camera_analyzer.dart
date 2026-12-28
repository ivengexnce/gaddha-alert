import 'dart:math' as math;
import 'dart:typed_data';

class CameraCandidate {
  /// Normalized coordinates [0..1] relative to the upright preview frame.
  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final double score; // 0..1 heuristic anomaly score (NOT calibrated AI probability)
  final String label;

  const CameraCandidate({
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    required this.score,
    this.label = 'CV candidate (untrained)',
  });
}

/// Real frame-level road-surface anomaly pre-screener operating on the camera
/// Y-plane (luminance). Clearly labelled as an UNTRAINED HEURISTIC until Phase 5
/// exports verified Apache-2.0 detector weights (.tflite / .onnx).
class CameraPotholeAnalyzer {
  static const int gridCols = 10;
  static const int gridRows = 6;
  static const double roiTopFraction = 0.45; // Lower 55% of frame (road surface)
  static const double minDarkDrop = 28.0; // Luminance drop below road mean
  static const double minContrastRatio = 1.15;

  /// Analyzes grayscale Y-plane bytes (`width x height`, row stride `bytesPerRow`).
  /// Returns null when road surface looks uniform or frame data is too small.
  static CameraCandidate? analyzeYPlane({
    required Uint8List yBytes,
    required int width,
    required int height,
    required int bytesPerRow,
  }) {
    if (width < gridCols * 2 || height < gridRows * 2 || yBytes.isEmpty) {
      return null;
    }

    final roiYStart = (height * roiTopFraction).floor();
    final roiHeight = height - roiYStart;
    if (roiHeight < gridRows * 2) return null;

    final cellW = width / gridCols;
    final cellH = roiHeight / gridRows;
    final cellMeans = List<double>.filled(gridCols * gridRows, 0.0);

    // Subsample every 4th pixel for fast (~2-4 ms) on-phone live analysis.
    const step = 4;
    double globalSum = 0.0;
    int globalCount = 0;

    for (var r = 0; r < gridRows; r++) {
      final y0 = roiYStart + (r * cellH).floor();
      final y1 = math.min(height, roiYStart + ((r + 1) * cellH).floor());
      for (var c = 0; c < gridCols; c++) {
        final x0 = (c * cellW).floor();
        final x1 = math.min(width, ((c + 1) * cellW).floor());
        double s = 0.0;
        int n = 0;
        for (var y = y0; y < y1; y += step) {
          final rowOffset = y * bytesPerRow;
          for (var x = x0; x < x1; x += step) {
            final idx = rowOffset + x;
            if (idx < yBytes.length) {
              s += yBytes[idx];
              n++;
            }
          }
        }
        final mean = n > 0 ? s / n : 0.0;
        cellMeans[r * gridCols + c] = mean;
        globalSum += s;
        globalCount += n;
      }
    }

    if (globalCount == 0) return null;
    final roadMean = globalSum / globalCount;

    // Ignore very dark/night frames where heuristic contrast is unreliable.
    if (roadMean < 35.0) return null;

    double varianceSum = 0.0;
    for (final m in cellMeans) {
      final d = m - roadMean;
      varianceSum += d * d;
    }
    final roadStd = math.sqrt(varianceSum / cellMeans.length);
    if (roadStd < 8.0) return null;

    // Mark dark recessed cells significantly below the surrounding road luminance.
    final threshold = roadMean - math.max(minDarkDrop, roadStd * minContrastRatio);
    int bestR = -1;
    int bestC = -1;
    double darkest = roadMean;
    final hot = List<bool>.filled(gridCols * gridRows, false);

    for (var r = 0; r < gridRows; r++) {
      for (var c = 0; c < gridCols; c++) {
        final m = cellMeans[r * gridCols + c];
        if (m <= threshold) {
          hot[r * gridCols + c] = true;
          if (m < darkest) {
            darkest = m;
            bestR = r;
            bestC = c;
          }
        }
      }
    }

    if (bestR == -1) return null;

    // Reject single-edge border shadows spanning entire row (e.g. tree/building band).
    final hotCount = hot.where((h) => h).length;
    if (hotCount > (gridCols * gridRows * 0.45)) return null;

    // Expand one bounding box around cells adjacent to the darkest cell.
    var minR = bestR;
    var maxR = bestR;
    var minC = bestC;
    var maxC = bestC;
    final visited = List<bool>.filled(gridCols * gridRows, false);
    final stack = <(int, int)>[(bestR, bestC)];
    visited[bestR * gridCols + bestC] = true;

    while (stack.isNotEmpty) {
      final (cr, cc) = stack.removeLast();
      minR = math.min(minR, cr);
      maxR = math.max(maxR, cr);
      minC = math.min(minC, cc);
      maxC = math.max(maxC, cc);
      for (final (dr, dc) in const [(-1, 0), (1, 0), (0, -1), (0, 1)]) {
        final nr = cr + dr;
        final nc = cc + dc;
        if (nr < 0 || nr >= gridRows || nc < 0 || nc >= gridCols) continue;
        final ni = nr * gridCols + nc;
        if (!visited[ni] && hot[ni]) {
          visited[ni] = true;
          stack.add((nr, nc));
        }
      }
    }

    final drop = roadMean - darkest;
    final score = ((drop / roadMean) * 1.1).clamp(0.30, 0.78);

    return CameraCandidate(
      x1: (minC / gridCols).clamp(0.0, 1.0),
      y1: (roiTopFraction + (minR / gridRows) * (1.0 - roiTopFraction)).clamp(0.0, 1.0),
      x2: ((maxC + 1) / gridCols).clamp(0.0, 1.0),
      y2: (roiTopFraction + ((maxR + 1) / gridRows) * (1.0 - roiTopFraction)).clamp(0.0, 1.0),
      score: score,
    );
  }
}
