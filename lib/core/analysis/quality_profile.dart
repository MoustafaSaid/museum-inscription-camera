/// Tunable thresholds for the quality judgment.
///
/// Every number here is a starting point from the algorithm spec, not a
/// universal truth: they were chosen for museum stone/plaster under indoor
/// light and must be re-derived by `tool/calibrate.dart` for another domain.
/// The profile is a plain value object so it can be edited, logged and tested.
class QualityProfile {
  const QualityProfile({
    this.roiFraction = 0.7,
    this.maxEdge = 480,
    this.darkWarnMean = 55,
    this.darkWarnP95 = 90,
    this.darkRejectMean = 35,
    this.darkRejectP95 = 60,
    this.clipHighWarn = 0.08,
    this.clipHighReject = 0.25,
    this.brightRejectMean = 180,
    this.lapVarReject = 15,
    this.lapVarWarn = 40,
    this.lapVarGood = 90,
    this.contrastReject = 12,
    this.contrastMin = 18,
    this.contrastGood = 45,
    this.glareWarn = 0.005,
    this.glareReject = 0.03,
    this.glareBlobReject = 0.01,
    this.tiltWarn = 4,
    this.tiltReject = 10,
    this.tiltMinConfidence = 0.3,
    this.tiltMinSupport = 0.02,
    this.tiltMaxDeviation = 25,
    this.targetMean = 120,
    this.minScore = 70,
    this.streakRequired = 3,
  })  : assert(roiFraction > 0 && roiFraction <= 1),
        assert(maxEdge >= 64),
        assert(lapVarGood > lapVarWarn && lapVarWarn > lapVarReject),
        assert(contrastGood > contrastMin && contrastMin > contrastReject),
        assert(glareReject > glareWarn),
        assert(tiltReject > tiltWarn),
        assert(streakRequired >= 1);

  // Geometry.
  final double roiFraction;
  final int maxEdge;

  // Exposure.
  final double darkWarnMean;
  final double darkWarnP95;
  final double darkRejectMean;
  final double darkRejectP95;
  final double clipHighWarn;
  final double clipHighReject;
  final double brightRejectMean;

  // Sharpness.
  final double lapVarReject;
  final double lapVarWarn;
  final double lapVarGood;

  // Contrast.
  final double contrastReject;
  final double contrastMin;
  final double contrastGood;

  // Glare.
  final double glareWarn;
  final double glareReject;
  final double glareBlobReject;

  // Tilt.
  final double tiltWarn;
  final double tiltReject;
  final double tiltMinConfidence;
  final double tiltMinSupport;
  final double tiltMaxDeviation;

  // Score.
  final double targetMean;
  final double minScore;

  /// Consecutive good frames required before capture unlocks.
  final int streakRequired;

  /// The conservative default set used by the app until calibration data from a
  /// real device run replaces it (see `docs/02-algorithms.md §11`).
  static const QualityProfile defaults = QualityProfile();
}
