import 'package:flutter/foundation.dart';

import 'quality_decision_engine.dart';
import 'quality_metrics.dart';

/// Writes one line per analyzed frame to the debug console.
///
/// Throttled deliberately: a frame is logged on the first analysis, whenever the
/// primary issue changes, and otherwise every [everyN] frames. At 5 FPS an
/// unthrottled log is unreadable and slows the debug run.
class FrameMetricsLogger {
  FrameMetricsLogger({this.everyN = 20, this.onRecord}) : assert(everyN >= 1);

  final int everyN;

  /// Called for every analyzed frame, before the console throttle, so a session
  /// log can capture all measurements.
  final void Function(QualityMetrics, FrameQualityResult, Duration)? onRecord;

  int _frames = 0;
  QualityIssue? _lastIssue;

  void log(
    QualityMetrics m,
    FrameQualityResult result, {
    Duration elapsed = Duration.zero,
  }) {
    onRecord?.call(m, result, elapsed);

    _frames++;
    final changed = result.primaryIssue != _lastIssue;
    if (!changed && _frames % everyN != 0) return;
    _lastIssue = result.primaryIssue;

    debugPrint(
      '[quality] #$_frames ${m.width}x${m.height} '
      'mean=${m.meanLuma.toStringAsFixed(0)} '
      'p95=${m.p95} '
      'clipHi=${(m.clipHighRatio * 100).toStringAsFixed(1)}% '
      'lapVar=${m.lapVar.toStringAsFixed(0)} '
      'std=${m.stdDev.toStringAsFixed(0)} '
      'glare=${(m.glareRatio * 100).toStringAsFixed(1)}% '
      'tilt=${m.tiltDeviation.toStringAsFixed(1)}°/${m.tiltConfidence.toStringAsFixed(2)} '
      '${result.primaryIssue.name} '
      'score=${result.score.toStringAsFixed(0)} '
      'capture=${result.canCaptureNow ? 'yes' : 'no'} '
      'took=${elapsed.inMicroseconds}µs',
    );
  }

  void reset() => _frames = 0;
}
