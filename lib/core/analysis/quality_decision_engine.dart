import 'quality_metrics.dart';
import 'quality_profile.dart';

/// One actionable problem (or `ready`).
enum QualityIssue {
  severeBlur,
  tooDark,
  overexposed,
  strongGlare,
  tilted,
  lowContrast,
  blurry,
  dark,
  bright,
  possibleGlare,
  slightTilt,
  notReady,
  ready,
}

extension QualityIssueOrder on QualityIssue {
  /// Hard rejects are evaluated in this order, matching `PLAN.md §7.1`.
  static const List<QualityIssue> hardRejects = <QualityIssue>[
    QualityIssue.severeBlur,
    QualityIssue.tooDark,
    QualityIssue.overexposed,
    QualityIssue.strongGlare,
    QualityIssue.tilted,
    QualityIssue.lowContrast,
  ];

  /// Warnings use the same severity order, so the secondary hint is stable.
  static const List<QualityIssue> warnings = <QualityIssue>[
    QualityIssue.blurry,
    QualityIssue.dark,
    QualityIssue.bright,
    QualityIssue.possibleGlare,
    QualityIssue.slightTilt,
    QualityIssue.lowContrast,
  ];

  /// The single ordering the UI follows, hard rejects and warnings interleaved
  /// by severity (`PLAN.md §7.1`). Selecting hard rejects first would let a
  /// "tilted" frame outrank a blur warning and tell the visitor to square up a
  /// frame that is merely smeared.
  static const List<QualityIssue> priority = <QualityIssue>[
    QualityIssue.severeBlur,
    QualityIssue.blurry,
    QualityIssue.tooDark,
    QualityIssue.dark,
    QualityIssue.overexposed,
    QualityIssue.bright,
    QualityIssue.strongGlare,
    QualityIssue.possibleGlare,
    QualityIssue.tilted,
    QualityIssue.slightTilt,
    QualityIssue.lowContrast,
  ];

  bool get isHardReject => hardRejects.contains(this);
}

/// The engine's verdict for a single frame.
class FrameQualityResult {
  const FrameQualityResult({
    required this.metrics,
    required this.score,
    required this.primaryIssue,
    required this.secondaryIssue,
    required this.canCaptureNow,
  });

  final QualityMetrics metrics;
  final double score;
  final QualityIssue primaryIssue;
  final QualityIssue? secondaryIssue;
  final bool canCaptureNow;

  bool get isReady => primaryIssue == QualityIssue.ready;

  String get guidance => qualityGuidance(primaryIssue);

  @override
  String toString() =>
      'FrameQualityResult(${primaryIssue.name} score=${score.toStringAsFixed(0)} '
      'capture=$canCaptureNow)';
}

/// Turns measurements into a verdict and one imperative sentence.
///
/// Pure function: no camera, no widgets, no timers. That keeps it trivially
/// testable and makes the on-screen guidance reproducible from logged metrics.
class QualityDecisionEngine {
  const QualityDecisionEngine();

  FrameQualityResult evaluate(QualityMetrics m, QualityProfile p) {
    final hard = <QualityIssue>{
      if (m.lapVar < p.lapVarReject) QualityIssue.severeBlur,
      if (m.meanLuma < p.darkRejectMean || m.p95 < p.darkRejectP95)
        QualityIssue.tooDark,
      if (m.clipHighRatio > p.clipHighReject && m.meanLuma > p.brightRejectMean)
        QualityIssue.overexposed,
      if (m.glareRatio > p.glareReject && m.largestGlare > p.glareBlobReject)
        QualityIssue.strongGlare,
      if (m.tiltDeviation > p.tiltReject &&
          m.tiltDeviation < p.tiltMaxDeviation &&
          m.tiltConfidence >= p.tiltMinConfidence &&
          m.edgeSupport >= p.tiltMinSupport)
        QualityIssue.tilted,
      // Flat and soft at the same time is not recoverable by waiting.
      if (m.lapVar < p.lapVarWarn && m.stdDev < p.contrastReject)
        QualityIssue.lowContrast,
    };

    final warns = <QualityIssue>{
      if (!hard.contains(QualityIssue.severeBlur) &&
          m.lapVar < p.lapVarWarn)
        QualityIssue.blurry,
      if (!hard.contains(QualityIssue.tooDark) &&
          (m.meanLuma < p.darkWarnMean || m.p95 < p.darkWarnP95))
        QualityIssue.dark,
      if (!hard.contains(QualityIssue.overexposed) &&
          m.clipHighRatio > p.clipHighWarn &&
          m.p95 >= 250)
        QualityIssue.bright,
      if (!hard.contains(QualityIssue.strongGlare) &&
          m.glareRatio >= p.glareWarn)
        QualityIssue.possibleGlare,
      if (!hard.contains(QualityIssue.tilted) &&
          m.tiltDeviation > p.tiltWarn &&
          m.tiltDeviation < p.tiltMaxDeviation &&
          m.tiltConfidence >= p.tiltMinConfidence &&
          m.edgeSupport >= p.tiltMinSupport)
        QualityIssue.slightTilt,
    };

    final score = weightedScore(m, p);

    final active = <QualityIssue>{...hard, ...warns};

    final primary = _firstOf(active, QualityIssueOrder.priority) ??
        (score < p.minScore ? QualityIssue.notReady : QualityIssue.ready);

    final secondary =
        _firstOf(active, QualityIssueOrder.priority, skip: primary);

    // A visible condition (soft, dark, bright, glare) must also keep the shutter
    // closed — telling the visitor "out of focus" while allowing capture would
    // contradict the guidance. Slight tilt stays advisory: it is corrected
    // naturally when the visitor re-frames.
    final blockingWarnings =
        warns.difference(const {QualityIssue.slightTilt});

    return FrameQualityResult(
      metrics: m,
      score: score,
      primaryIssue: primary,
      secondaryIssue: secondary,
      canCaptureNow:
          hard.isEmpty && blockingWarnings.isEmpty && score >= p.minScore,
    );
  }

  /// Weighted 0–100 quality score, `PLAN.md §7.2`.
  double weightedScore(QualityMetrics m, QualityProfile p) {
    final sharpness =
        100 * _clamp01((m.lapVar - p.lapVarReject) / (p.lapVarGood - p.lapVarReject));

    final darkTerm = _clamp01((m.meanLuma - 20) / (p.targetMean - 20));
    final highlightTerm =
        1 - _clamp01((m.clipHighRatio - 0.02) / (0.20 - 0.02));
    final exposure = 100 * _min(darkTerm, highlightTerm);

    final contrast =
        100 * _clamp01((m.stdDev - p.contrastMin) / (p.contrastGood - p.contrastMin));

    final glare = 100 * (1 - _clamp01(m.glareRatio / p.glareReject));

    final alignment = 100 * _clamp01(1 - m.tiltDeviation / 15);

    return 0.35 * sharpness +
        0.20 * exposure +
        0.20 * contrast +
        0.15 * glare +
        0.10 * alignment;
  }

  QualityIssue? _firstOf(
    Set<QualityIssue> issues,
    List<QualityIssue> order, {
    QualityIssue? skip,
  }) {
    for (final issue in order) {
      if (issue != skip && issues.contains(issue)) return issue;
    }
    return null;
  }

  double _clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

  double _min(double a, double b) => a < b ? a : b;
}

/// One sentence, imperative, never a metric name.
String qualityGuidance(QualityIssue issue) {
  switch (issue) {
    case QualityIssue.severeBlur:
    case QualityIssue.blurry:
      return 'Hold still — the inscription is out of focus.';
    case QualityIssue.tooDark:
    case QualityIssue.dark:
      return 'Add more light — the inscription is too dark.';
    case QualityIssue.overexposed:
    case QualityIssue.bright:
      return 'Reduce the light — highlights are blown out.';
    case QualityIssue.strongGlare:
    case QualityIssue.possibleGlare:
      return 'Change your angle — a reflection is covering the surface.';
    case QualityIssue.tilted:
    case QualityIssue.slightTilt:
      return 'Square up the camera with the text.';
    case QualityIssue.lowContrast:
      return 'Move closer so the carving fills the guide.';
    case QualityIssue.notReady:
      return 'Hold steady — the frame is not clear enough yet.';
    case QualityIssue.ready:
      return 'Ready — hold still.';
  }
}
