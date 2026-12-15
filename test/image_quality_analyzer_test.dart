import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:museum_inscription_camera/core/analysis/gray_frame.dart';
import 'package:museum_inscription_camera/core/analysis/image_quality_analyzer.dart';
import 'package:museum_inscription_camera/core/analysis/quality_metrics.dart';

GrayFrame _frame(int w, int h, int Function(int x, int y) value) {
  final luma = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      luma[y * w + x] = value(x, y).clamp(0, 255);
    }
  }
  return GrayFrame(luma: luma, width: w, height: h);
}

QualityMetrics _analyze(GrayFrame frame) => ImageQualityAnalyzer().analyze(frame);

void main() {
  group('exposure', () {
    test('uniform mid-grey has no variance and no clipping', () {
      final m = _analyze(_frame(64, 64, (x, y) => 120));

      expect(m.meanLuma, closeTo(120, 0.01));
      expect(m.stdDev, closeTo(0, 0.01));
      expect(m.p05, 120);
      expect(m.p50, 120);
      expect(m.p95, 120);
      expect(m.clipLowRatio, 0);
      expect(m.clipHighRatio, 0);
    });

    test('a dark scene reports a low mean and low p95', () {
      final m = _analyze(_frame(64, 64, (x, y) => 12 + (x % 16)));

      expect(m.meanLuma, lessThan(35));
      expect(m.p95, lessThan(60));
    });

    test('a clipped scene reports a high clip ratio', () {
      // Left third saturated, rest mid-grey.
      final m = _analyze(_frame(60, 60, (x, y) => x < 20 ? 255 : 60));

      expect(m.clipHighRatio, closeTo(1 / 3, 0.02));
      expect(m.p50, 60);
    });

    test('percentiles follow the histogram', () {
      final m = _analyze(_frame(100, 10, (x, y) => x));
      expect(m.p05, inInclusiveRange(4, 6));
      expect(m.p50, inInclusiveRange(49, 51));
      expect(m.p95, inInclusiveRange(94, 96));
    });
  });

  group('sharpness', () {
    test('a sharp checkerboard has high Laplacian variance', () {
      final sharp = _analyze(_frame(64, 64, (x, y) => ((x ~/ 2 + y ~/ 2) % 2 == 0) ? 20 : 220));
      expect(sharp.lapVar, greaterThan(400));
    });

    test('a blurred checkerboard has much lower Laplacian variance', () {
      final sharp = _frame(64, 64, (x, y) => ((x ~/ 2 + y ~/ 2) % 2 == 0) ? 20 : 220);
      // 5×5 box blur, applied twice, emulates defocus.
      var blurred = sharp;
      for (var pass = 0; pass < 2; pass++) {
        blurred = _boxBlur(blurred, 5);
      }

      expect(_analyze(blurred).lapVar, lessThan(_analyze(sharp).lapVar / 10));
    });

    test('a flat field has no edge energy', () {
      final m = _analyze(_frame(64, 64, (x, y) => 100));
      expect(m.lapVar, 0);
      expect(m.tenengrad, 0);
      expect(m.edgeSupport, 0);
    });
  });

  group('glare', () {
    test('a large clipped detail-free blob is glare', () {
      final m = _analyze(_frame(100, 100, (x, y) {
        final inBlob = x >= 35 && x < 65 && y >= 35 && y < 65;
        return inBlob ? 252 : 40;
      }));

      expect(m.glareRatio, greaterThan(0.03));
      expect(m.largestGlare, greaterThan(0.01));
      expect(m.glareDetailLoss, greaterThan(0.9));
    });

    test('a bright but textured plaque is not glare', () {
      // Marble plaque: bright, full of detail, never fully clipped.
      final m = _analyze(_frame(100, 100, (x, y) {
        final inPlaque = x >= 20 && x < 80 && y >= 20 && y < 80;
        if (!inPlaque) return 40;
        return 200 + ((x * 7 + y * 11) % 40);
      }));

      expect(m.glareRatio, lessThan(0.005));
    });

    test('a tiny specular dot does not count as glare', () {
      final m = _analyze(_frame(100, 100, (x, y) {
        final dot = (x - 50) * (x - 50) + (y - 50) * (y - 50) <= 9; // r = 3 px
        return dot ? 255 : 80;
      }));

      expect(m.glareRatio, closeTo(0, 1e-9));
    });
  });

  group('tilt', () {
    test('horizontal stripes read as level with full confidence', () {
      final m = _analyze(_frame(120, 120, (x, y) => (y ~/ 4) % 2 == 0 ? 40 : 210));

      expect(m.tiltDeviation, lessThan(1));
      expect(m.tiltConfidence, greaterThan(0.9));
      expect(m.edgeSupport, greaterThan(0.02));
    });

    test('stripes rotated by 8° read as 8° away from level', () {
      // A smooth sinusoid avoids the staircase aliasing of hard-edged stripes,
      // which biases the gradient direction on a pixel grid.
      final rad = 8 * math.pi / 180;
      const period = 9.0;
      final m = _analyze(_frame(160, 160, (x, y) {
        final phase = 2 * math.pi * (x * math.cos(rad) + y * math.sin(rad)) / period;
        return (127 + 80 * math.sin(phase)).round();
      }));

      expect(m.tiltDeviation, closeTo(8, 1.5));
      expect(m.tiltConfidence, greaterThan(0.5));
    });

    test('vertical stripes are level too (90° folds to 0°)', () {
      final m = _analyze(_frame(120, 120, (x, y) => (x ~/ 4) % 2 == 0 ? 40 : 210));
      expect(m.tiltDeviation, lessThan(1));
    });

    test('a featureless frame never reports confidence', () {
      final m = _analyze(_frame(32, 32, (x, y) => 128));
      expect(m.tiltConfidence, 0);
      expect(m.tiltDeviation, 0);
    });
  });

  group('robustness', () {
    test('tiny frames do not crash or divide by zero', () {
      final m = _analyze(_frame(2, 2, (x, y) => 100));
      expect(m.lapVar, 0);
      expect(m.tiltConfidence, 0);
      expect(m.stdDev, 0);
    });

    test('all-255 frame is clipped and flat', () {
      final m = _analyze(_frame(16, 16, (x, y) => 255));
      expect(m.clipHighRatio, 1);
      expect(m.lapVar, 0);
      expect(m.glareRatio, greaterThan(0.9));
    });
  });
}

/// Simple separable box blur for the defocus counter-case.
GrayFrame _boxBlur(GrayFrame src, int radius) {
  final w = src.width;
  final h = src.height;
  final half = radius ~/ 2;
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var sum = 0;
      var count = 0;
      for (var dy = -half; dy <= half; dy++) {
        final sy = (y + dy).clamp(0, h - 1);
        for (var dx = -half; dx <= half; dx++) {
          final sx = (x + dx).clamp(0, w - 1);
          sum += src.valueAt(sx, sy);
          count++;
        }
      }
      out[y * w + x] = sum ~/ count;
    }
  }
  return GrayFrame(luma: out, width: w, height: h);
}
