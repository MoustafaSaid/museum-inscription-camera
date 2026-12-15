import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

import 'capture_streak.dart';
import 'frame_converter.dart';
import 'frame_metrics_logger.dart';
import 'image_quality_analyzer.dart';
import 'quality_decision_engine.dart';
import 'quality_profile.dart';

/// What the UI needs to know about the most recent frame.
class LiveQuality {
  const LiveQuality({
    required this.result,
    required this.goodStreak,
    required this.armed,
  });

  final FrameQualityResult result;
  final int goodStreak;

  /// True once the streak gate has been satisfied.
  final bool armed;

  /// The shutter may fire only when this frame is acceptable *and* the streak
  /// is armed; the streak alone never authorizes a bad frame.
  bool get canCapture => result.canCaptureNow && armed;
}

/// Turns the raw image stream into throttled, judged frames.
///
/// Analysis is synchronous and single-isolate on purpose: at 480 px it costs a
/// few milliseconds, so a worker isolate would add latency and complexity for
/// nothing. The pipeline throttles instead, keeping the preview smooth.
///
/// Invariants:
/// - at most one analysis is in flight (a re-entrant frame is dropped, not queued);
/// - frames inside [minInterval] are dropped, not buffered;
/// - a result computed before a streak reset is discarded (generation guard);
/// - one malformed frame is logged once and never kills the stream.
class FramePipeline {
  FramePipeline({
    FrameConverter? converter,
    ImageQualityAnalyzer? analyzer,
    this.engine = const QualityDecisionEngine(),
    this.profile = QualityProfile.defaults,
    this.logger,
    this.minInterval = const Duration(milliseconds: 200),
  })  : converter = converter ?? FrameConverter(),
        _analyzer = analyzer ?? ImageQualityAnalyzer();

  final FrameConverter converter;
  final ImageQualityAnalyzer _analyzer;
  final QualityDecisionEngine engine;
  final FrameMetricsLogger? logger;
  final QualityProfile profile;

  /// Minimum spacing between analyzed frames (5 FPS ceiling).
  final Duration minInterval;

  final ValueNotifier<LiveQuality?> latest = ValueNotifier<LiveQuality?>(null);

  late final CaptureStreak _streak =
      CaptureStreak(required: profile.streakRequired);
  final Stopwatch _sinceLast = Stopwatch();

  bool _hasAccepted = false;
  bool _inFlight = false;
  bool _disposed = false;
  bool _errorLogged = false;
  int _generation = 0;

  int analyzed = 0;
  int skipped = 0;
  int errors = 0;

  int get goodStreak => _streak.goodFrames;

  void onImage(CameraImage image) {
    if (_disposed) return;

    if (_inFlight) {
      skipped++;
      return;
    }
    if (_hasAccepted && _sinceLast.elapsed < minInterval) {
      skipped++;
      return;
    }

    _inFlight = true;
    final generation = _generation;
    try {
      final stopwatch = Stopwatch()..start();
      final frame = converter.convert(
        image,
        roiFraction: profile.roiFraction,
        maxEdge: profile.maxEdge,
      );
      final metrics = _analyzer.analyze(frame);
      final result = engine.evaluate(metrics, profile);
      stopwatch.stop();

      // The stream may have been restarted while this pass ran.
      if (generation != _generation) return;

      _sinceLast
        ..reset()
        ..start();
      _hasAccepted = true;

      _streak.record(acceptable: result.canCaptureNow);
      analyzed++;

      logger?.log(metrics, result, elapsed: stopwatch.elapsed);

      latest.value = LiveQuality(
        result: result,
        goodStreak: _streak.goodFrames,
        armed: _streak.isArmed,
      );
    } on UnsupportedFrameFormatException catch (error) {
      errors++;
      _logOnce(error);
    } catch (error, stack) {
      errors++;
      _logOnce(error, stack);
    } finally {
      _inFlight = false;
    }
  }

  void _logOnce(Object error, [StackTrace? stack]) {
    if (_errorLogged) return;
    _errorLogged = true;
    debugPrint('[quality] frame rejected: $error${stack == null ? '' : '\n$stack'}');
  }

  /// Called when the stream restarts, so the streak cannot survive a gap and
  /// in-flight work is discarded.
  void resetStreak() {
    _generation++;
    _streak.reset();
    _hasAccepted = false;
    if (!_disposed) latest.value = null;
  }

  void dispose() {
    _disposed = true;
    latest.dispose();
  }
}
