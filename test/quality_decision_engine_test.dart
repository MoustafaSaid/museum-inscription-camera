import 'package:flutter_test/flutter_test.dart';
import 'package:museum_inscription_camera/core/analysis/capture_streak.dart';
import 'package:museum_inscription_camera/core/analysis/quality_decision_engine.dart';
import 'package:museum_inscription_camera/core/analysis/quality_metrics.dart';
import 'package:museum_inscription_camera/core/analysis/quality_profile.dart';

QualityMetrics _metrics({
  double mean = 120,
  double std = 45,
  int p05 = 60,
  int p50 = 120,
  int p95 = 180,
  double clipLow = 0.01,
  double clipHigh = 0.01,
  double lapVar = 140,
  double tenengrad = 500,
  double glare = 0,
  double largestGlare = 0,
  double glareDetailLoss = 0,
  double tilt = 0.5,
  double tiltConfidence = 0.9,
  double edgeSupport = 0.12,
}) {
  return QualityMetrics(
    width: 480,
    height: 360,
    meanLuma: mean,
    stdDev: std,
    p05: p05,
    p50: p50,
    p95: p95,
    clipLowRatio: clipLow,
    clipHighRatio: clipHigh,
    lapVar: lapVar,
    tenengrad: tenengrad,
    glareRatio: glare,
    largestGlare: largestGlare,
    glareDetailLoss: glareDetailLoss,
    tiltDeviation: tilt,
    tiltConfidence: tiltConfidence,
    edgeSupport: edgeSupport,
  );
}

FrameQualityResult _evaluate(QualityMetrics m, {QualityProfile? profile}) =>
    QualityDecisionEngine().evaluate(m, profile ?? QualityProfile.defaults);

void main() {
  const profile = QualityProfile.defaults;

  group('ready', () {
    test('a clean frame is ready and lets capture through', () {
      final r = _evaluate(_metrics());

      expect(r.primaryIssue, QualityIssue.ready);
      expect(r.secondaryIssue, isNull);
      expect(r.score, greaterThanOrEqualTo(profile.minScore));
      expect(r.canCaptureNow, isTrue);
      expect(r.guidance, 'Ready — hold still.');
    });
  });

  group('hard rejects', () {
    test('severe blur outranks darkness', () {
      final r = _evaluate(_metrics(lapVar: 5, mean: 20, p95: 40));

      expect(r.primaryIssue, QualityIssue.severeBlur);
      expect(r.secondaryIssue, QualityIssue.tooDark);
      expect(r.canCaptureNow, isFalse);
    });

    test('dark frame is rejected on mean and p95', () {
      final r = _evaluate(_metrics(mean: 30, p95: 50));
      expect(r.primaryIssue, QualityIssue.tooDark);
    });

    test('p95 alone can reject a frame with a black background', () {
      final r = _evaluate(_metrics(mean: 60, p95: 55));
      expect(r.primaryIssue, QualityIssue.tooDark);
    });

    test('overexposure needs both clipping and a bright mean', () {
      final darkButClipped = _evaluate(_metrics(mean: 120, clipHigh: 0.4, p95: 255));
      expect(darkButClipped.primaryIssue, QualityIssue.bright);

      final brightAndClipped = _evaluate(_metrics(mean: 200, clipHigh: 0.4, p95: 255));
      expect(brightAndClipped.primaryIssue, QualityIssue.overexposed);
    });

    test('strong glare needs both area and a large blob', () {
      final spread = _evaluate(_metrics(glare: 0.05, largestGlare: 0.004));
      expect(spread.primaryIssue, QualityIssue.possibleGlare);

      final blob = _evaluate(_metrics(glare: 0.05, largestGlare: 0.03));
      expect(blob.primaryIssue, QualityIssue.strongGlare);
    });

    test('tilt is rejected only with confidence and edge support', () {
      expect(
        _evaluate(_metrics(tilt: 12, tiltConfidence: 0.6)).primaryIssue,
        QualityIssue.tilted,
      );
      expect(
        _evaluate(_metrics(tilt: 12, tiltConfidence: 0.1)).primaryIssue,
        isNot(QualityIssue.tilted),
      );
      expect(
        _evaluate(_metrics(tilt: 12, edgeSupport: 0.001)).primaryIssue,
        isNot(QualityIssue.tilted),
      );
    });

    test('a blur warning outranks a tilt hard reject in the message', () {
      final r = _evaluate(_metrics(lapVar: 21, std: 45, tilt: 24, tiltConfidence: 0.9));

      expect(r.primaryIssue, QualityIssue.blurry);
      expect(r.secondaryIssue, QualityIssue.tilted);
      expect(r.canCaptureNow, isFalse);
    });

    test('soft and flat together is a hard low-contrast reject', () {
      final r = _evaluate(_metrics(lapVar: 25, std: 10));

      // Blur outranks contrast for the headline, but the flatness is still
      // reported as the secondary action and blocks capture.
      expect(r.primaryIssue, QualityIssue.blurry);
      expect(r.secondaryIssue, QualityIssue.lowContrast);
      expect(r.canCaptureNow, isFalse);
    });

    test('a low score below the floor blocks capture without a hard issue', () {
      final r = _evaluate(_metrics(lapVar: 45, std: 20, mean: 70, glare: 0.001, tilt: 2));

      expect(r.canCaptureNow, isFalse);
      expect(r.primaryIssue, QualityIssue.notReady);
    });
  });

  group('warnings', () {
    test('a merely soft frame warns but does not hard reject', () {
      final r = _evaluate(_metrics(lapVar: 30, std: 45));
      expect(r.primaryIssue, QualityIssue.blurry);
      expect(r.canCaptureNow, isFalse,
          reason: 'a visible blur warning keeps the shutter closed');
    });

    test('slight tilt is advisory below the reject band', () {
      final r = _evaluate(_metrics(tilt: 6, tiltConfidence: 0.5));
      expect(r.primaryIssue, QualityIssue.slightTilt);
    });

    test('a diagonal-dominant frame is not called tilted', () {
      final r = _evaluate(_metrics(tilt: 30, tiltConfidence: 0.9));
      expect(r.primaryIssue, QualityIssue.ready);
    });
  });

  group('score', () {
    test('is clamped to 0..100 at the extremes', () {
      final awful = QualityDecisionEngine().weightedScore(
        _metrics(lapVar: 0, mean: 0, std: 0, clipHigh: 1, p95: 0, glare: 1, tilt: 45),
        profile,
      );
      final perfect = QualityDecisionEngine().weightedScore(
        _metrics(lapVar: 300, mean: 120, std: 80, clipHigh: 0, glare: 0, tilt: 0),
        profile,
      );

      expect(awful, inInclusiveRange(0, 100));
      expect(perfect, inInclusiveRange(0, 100));
      expect(perfect, greaterThan(awful));
      expect(perfect, closeTo(100, 0.001));
    });

    test('sharper frames score higher, all else equal', () {
      final engine = QualityDecisionEngine();
      final soft = engine.weightedScore(_metrics(lapVar: 50), profile);
      final sharp = engine.weightedScore(_metrics(lapVar: 150), profile);
      expect(sharp, greaterThan(soft));
    });
  });

  group('guidance', () {
    test('every issue has one actionable sentence', () {
      for (final issue in QualityIssue.values) {
        final text = qualityGuidance(issue);
        expect(text.trim(), isNotEmpty);
        expect(text.endsWith('.'), isTrue, reason: 'issue $issue');
        expect(text.contains('lapVar'), isFalse);
        expect(text.contains('stdDev'), isFalse);
      }
    });
  });

  group('capture streak', () {
    test('arms after three acceptable frames and resets on one bad frame', () {
      final streak = CaptureStreak();

      streak.record(acceptable: true);
      streak.record(acceptable: true);
      expect(streak.isArmed, isFalse);

      streak.record(acceptable: true);
      expect(streak.isArmed, isTrue);

      streak.record(acceptable: false);
      expect(streak.isArmed, isFalse);
      expect(streak.goodFrames, 0);
    });
  });
}
