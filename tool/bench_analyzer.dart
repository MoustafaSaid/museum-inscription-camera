import 'dart:io';
import 'dart:typed_data';

import 'package:museum_inscription_camera/core/analysis/gray_frame.dart';
import 'package:museum_inscription_camera/core/analysis/image_quality_analyzer.dart';
import 'package:museum_inscription_camera/core/analysis/quality_decision_engine.dart';
import 'package:museum_inscription_camera/core/analysis/quality_profile.dart';

/// Micro-benchmark for the analysis pass, without a device or a camera.
///
///   dart run tool/bench_analyzer.dart [runs]
///
/// This measures JIT performance on the host. The number that matters for the
/// app is the AOT measurement logged on the device (`[quality] … took=…µs`).
void main(List<String> args) {
  final runs = args.isEmpty ? 200 : int.parse(args.first);
  final frame = _syntheticFrame(480, 360);
  final analyzer = ImageQualityAnalyzer();
  const engine = QualityDecisionEngine();
  const profile = QualityProfile.defaults;

  for (var i = 0; i < 50; i++) {
    engine.evaluate(analyzer.analyze(frame), profile);
  }

  final samples = <int>[];
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    final metrics = analyzer.analyze(frame);
    engine.evaluate(metrics, profile);
    sw.stop();
    samples.add(sw.elapsedMicroseconds);
  }

  samples.sort();
  final mean = samples.reduce((a, b) => a + b) / samples.length;
  final p50 = samples[samples.length ~/ 2];
  final p95 = samples[(samples.length * 95) ~/ 100];

  stdout.writeln('runs=$runs  mean=${(mean / 1000).toStringAsFixed(2)} ms  '
      'p50=${(p50 / 1000).toStringAsFixed(2)} ms  '
      'p95=${(p95 / 1000).toStringAsFixed(2)} ms  '
      'max=${(samples.last / 1000).toStringAsFixed(2)} ms');
}

GrayFrame _syntheticFrame(int width, int height) {
  final luma = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      // Textured, mid-tone, slightly tilted stripes.
      final stripe = ((x + (y * 0.1)) % 12) < 6 ? 30 : 0;
      luma[y * width + x] = (120 + stripe + ((x * y) % 7)).clamp(0, 255);
    }
  }
  return GrayFrame(luma: luma, width: width, height: height);
}
