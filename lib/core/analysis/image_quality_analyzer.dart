import 'dart:math' as math;
import 'dart:typed_data';

import 'gray_frame.dart';
import 'quality_metrics.dart';

/// Computes [QualityMetrics] from a luma frame.
///
/// Cost is a handful of linear passes over the ROI (≈ 480×360). The only
/// allocation that scales with the frame is the glare `visited` mask; the
/// flood-fill stack is a single reusable [Int32List].
class ImageQualityAnalyzer {
  ImageQualityAnalyzer({
    this.glareLuma = 245,
    this.glareClipLuma = 250,
    this.sobelFloor = 30,
  })  : assert(glareLuma > 0 && glareLuma <= 255),
        assert(glareClipLuma >= glareLuma && glareClipLuma <= 255),
        assert(sobelFloor >= 0);

  /// Brightness at or above which a pixel can be part of a glare blob.
  final int glareLuma;

  /// Brightness counted as fully clipped when grading a glare blob.
  final int glareClipLuma;

  /// Sobel magnitude below which a pixel is ignored for tilt/Tenengrad.
  final int sobelFloor;

  // Reused across frames: the analyzer runs once per frame and allocating a
  // 256-bin histogram plus two frame-sized arrays each time is pure GC churn.
  Int32List? _histogram;
  Uint8List? _visited;
  Int32List? _stack;

  QualityMetrics analyze(GrayFrame frame) {
    final width = frame.width;
    final height = frame.height;
    final data = frame.luma;
    final n = width * height;

    // --- exposure: one histogram, everything derives from it ----------------
    final histogram = _histogram ??= Int32List(256);
    histogram.fillRange(0, 256, 0);
    var sum = 0;
    var sumSq = 0;
    for (var i = 0; i < n; i++) {
      final v = data[i];
      histogram[v]++;
      sum += v;
      sumSq += v * v;
    }

    final mean = sum / n;
    final variance = math.max(0.0, sumSq / n - mean * mean);
    final stdDev = math.sqrt(variance);

    var clippedLow = 0;
    var clippedHigh = 0;
    for (var v = 0; v <= 12; v++) {
      clippedLow += histogram[v];
    }
    for (var v = 250; v <= 255; v++) {
      clippedHigh += histogram[v];
    }

    // --- sharpness: Laplacian variance over interiors ----------------------
    var lapSum = 0.0;
    var lapSumSq = 0.0;
    var lapCount = 0;
    for (var y = 1; y < height - 1; y++) {
      final row = y * width;
      for (var x = 1; x < width - 1; x++) {
        final i = row + x;
        final lap =
            -4 * data[i] + data[i - 1] + data[i + 1] + data[i - width] +
                data[i + width];
        lapSum += lap;
        lapSumSq += lap * lap;
        lapCount++;
      }
    }
    final lapVar = lapCount == 0
        ? 0.0
        : math.max(0.0, lapSumSq / lapCount - (lapSum / lapCount) * (lapSum / lapCount));

    // --- Sobel: tilt orientation + Tenengrad cross-check --------------------
    var cosSum = 0.0;
    var sinSum = 0.0;
    var weightSum = 0.0;
    var tenengradSum = 0.0;
    var edgePixels = 0;
    var interiorPixels = 0;
    const quarterTurn = math.pi / 2;

    for (var y = 1; y < height - 1; y++) {
      final row = y * width;
      for (var x = 1; x < width - 1; x++) {
        final i = row + x;
        final tl = data[i - width - 1];
        final tc = data[i - width];
        final tr = data[i - width + 1];
        final ml = data[i - 1];
        final mr = data[i + 1];
        final bl = data[i + width - 1];
        final bc = data[i + width];
        final br = data[i + width + 1];

        final gx = (tr + 2 * mr + br) - (tl + 2 * ml + bl);
        final gy = (bl + 2 * bc + br) - (tl + 2 * tc + tr);
        interiorPixels++;

        final magSq = gx * gx + gy * gy;
        if (magSq == 0) continue;
        final mag = math.sqrt(magSq.toDouble());
        if (mag < sobelFloor) continue;

        edgePixels++;
        tenengradSum += magSq.toDouble();

        // Edge direction is perpendicular to the gradient; fold onto 90°.
        final phi = (math.atan2(gy.toDouble(), gx.toDouble()) + quarterTurn) %
            quarterTurn;
        cosSum += mag * math.cos(4 * phi);
        sinSum += mag * math.sin(4 * phi);
        weightSum += mag;
      }
    }

    final tiltConfidence =
        weightSum > 0 ? math.sqrt(cosSum * cosSum + sinSum * sinSum) / weightSum : 0.0;
    final tiltRadians = weightSum > 0 ? math.atan2(sinSum, cosSum) / 4 : 0.0;
    final tiltDeviation = (tiltRadians * 180 / math.pi).abs();

    // --- glare: bright, clipped, detail-free connected components -----------
    final glare = _glareMetrics(data, width, height, n);

    return QualityMetrics(
      width: width,
      height: height,
      meanLuma: mean,
      stdDev: stdDev,
      p05: _percentile(histogram, n, 0.05),
      p50: _percentile(histogram, n, 0.50),
      p95: _percentile(histogram, n, 0.95),
      clipLowRatio: clippedLow / n,
      clipHighRatio: clippedHigh / n,
      lapVar: lapVar,
      tenengrad: edgePixels == 0 ? 0.0 : tenengradSum / edgePixels,
      glareRatio: glare.ratio,
      largestGlare: glare.largest,
      glareDetailLoss: glare.detailLoss,
      tiltDeviation: tiltDeviation,
      tiltConfidence: tiltConfidence,
      edgeSupport: interiorPixels == 0 ? 0.0 : edgePixels / interiorPixels,
    );
  }

  int _percentile(Int32List histogram, int total, double fraction) {
    final target = (total * fraction).floor();
    var running = 0;
    for (var v = 0; v < 256; v++) {
      running += histogram[v];
      if (running > target) return v;
    }
    return 255;
  }

  _GlareStats _glareMetrics(Uint8List data, int width, int height, int n) {
    var visited = _visited;
    if (visited == null || visited.length != n) {
      visited = _visited = Uint8List(n);
    } else {
      visited.fillRange(0, n, 0);
    }
    var stack = _stack;
    if (stack == null || stack.length < n) {
      stack = _stack = Int32List(n);
    }
    final roiArea = n.toDouble();

    var glareArea = 0.0;
    var largest = 0.0;
    var detailSum = 0.0;
    var detailArea = 0.0;

    for (var start = 0; start < n; start++) {
      if (visited[start] != 0 || data[start] < glareLuma) continue;

      var top = 0;
      stack[top++] = start;
      visited[start] = 1;

      var area = 0;
      var clipped = 0;
      var sum = 0.0;
      var sumSq = 0.0;

      while (top > 0) {
        final index = stack[--top];
        final value = data[index];
        area++;
        sum += value;
        sumSq += value * value;
        if (value >= glareClipLuma) clipped++;

        final x = index % width;
        final y = index ~/ width;

        if (x > 0) {
          final nb = index - 1;
          if (visited[nb] == 0 && data[nb] >= glareLuma) {
            visited[nb] = 1;
            stack[top++] = nb;
          }
        }
        if (x < width - 1) {
          final nb = index + 1;
          if (visited[nb] == 0 && data[nb] >= glareLuma) {
            visited[nb] = 1;
            stack[top++] = nb;
          }
        }
        if (y > 0) {
          final nb = index - width;
          if (visited[nb] == 0 && data[nb] >= glareLuma) {
            visited[nb] = 1;
            stack[top++] = nb;
          }
        }
        if (y < height - 1) {
          final nb = index + width;
          if (visited[nb] == 0 && data[nb] >= glareLuma) {
            visited[nb] = 1;
            stack[top++] = nb;
          }
        }
      }

      final areaFraction = area / roiArea;
      final clippedFraction = clipped / area;
      final mean = sum / area;
      final interiorStd = math.sqrt(math.max(0.0, sumSq / area - mean * mean));

      final suspicious = areaFraction >= 0.003 &&
          clippedFraction >= 0.8 &&
          interiorStd <= 6;
      if (suspicious) {
        glareArea += areaFraction;
        if (areaFraction > largest) largest = areaFraction;
        detailSum += interiorStd * areaFraction;
        detailArea += areaFraction;
      }
    }

    final meanDetail = detailArea > 0 ? detailSum / detailArea : 6.0;
    return _GlareStats(
      ratio: glareArea,
      largest: largest,
      detailLoss: 1 - (meanDetail / 6).clamp(0.0, 1.0),
    );
  }
}

class _GlareStats {
  const _GlareStats({
    required this.ratio,
    required this.largest,
    required this.detailLoss,
  });

  final double ratio;
  final double largest;
  final double detailLoss;
}
