import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:museum_inscription_camera/core/analysis/gray_frame.dart';
import 'package:museum_inscription_camera/core/analysis/image_quality_analyzer.dart';

/// Calibration harness: one CSV row of raw metrics per image.
///
/// Usage:
///   dart run tool/calibrate.dart path/to/*.jpg
///
/// Feed the output into the procedure in `docs/02-algorithms.md §11`. The tool
/// never decides anything; it only prints measurements.
void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('usage: dart run tool/calibrate.dart <image> [image...]');
    exitCode = 64;
    return;
  }

  final analyzer = ImageQualityAnalyzer();
  const maxEdge = 480;

  stdout.writeln(
    'file,width,height,mean,std,p05,p50,p95,clipHi,lapVar,tenengrad,'
    'glare,largestGlare,tiltDeg,R,edgeSupport',
  );

  for (final path in args) {
    final file = File(path);
    if (!file.existsSync()) {
      stderr.writeln('skip (missing): $path');
      continue;
    }

    final decoded = img.decodeImage(file.readAsBytesSync());
    if (decoded == null) {
      stderr.writeln('skip (not an image): $path');
      continue;
    }

    final frame = _toGrayFrame(decoded, maxEdge);
    final m = analyzer.analyze(frame);

    stdout.writeln([
      path,
      m.width,
      m.height,
      _f(m.meanLuma),
      _f(m.stdDev),
      m.p05,
      m.p50,
      m.p95,
      _f(m.clipHighRatio, 4),
      _f(m.lapVar, 1),
      _f(m.tenengrad, 0),
      _f(m.glareRatio, 4),
      _f(m.largestGlare, 4),
      _f(m.tiltDeviation, 1),
      _f(m.tiltConfidence, 2),
      _f(m.edgeSupport, 3),
    ].join(','));
  }
}

String _f(double value, [int digits = 1]) => value.toStringAsFixed(digits);

GrayFrame _toGrayFrame(img.Image source, int maxEdge) {
  final longest = source.width > source.height ? source.width : source.height;
  final resized = longest > maxEdge
      ? img.copyResize(
          source,
          width: source.width >= source.height ? maxEdge : null,
          height: source.height > source.width ? maxEdge : null,
          interpolation: img.Interpolation.average,
        )
      : source;
  final gray = resized.convert(numChannels: 1);

  final w = gray.width;
  final h = gray.height;
  final luma = Uint8List(w * h);
  var i = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      luma[i++] = gray.getPixel(x, y).r.toInt();
    }
  }
  return GrayFrame(luma: luma, width: w, height: h);
}
