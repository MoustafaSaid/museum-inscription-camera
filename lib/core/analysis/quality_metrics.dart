/// Raw measurements for one analyzed frame.
///
/// Every field is a number; there is no judgment here. The decision engine
/// turns these into guidance. Keeping the two apart is what makes the engine
/// unit-testable without a camera.
class QualityMetrics {
  const QualityMetrics({
    required this.width,
    required this.height,
    required this.meanLuma,
    required this.stdDev,
    required this.p05,
    required this.p50,
    required this.p95,
    required this.clipLowRatio,
    required this.clipHighRatio,
    required this.lapVar,
    required this.tenengrad,
    required this.glareRatio,
    required this.largestGlare,
    required this.glareDetailLoss,
    required this.tiltDeviation,
    required this.tiltConfidence,
    required this.edgeSupport,
  });

  /// Dimensions of the analyzed ROI after downscale.
  final int width;
  final int height;

  final double meanLuma;
  final double stdDev;
  final int p05;
  final int p50;
  final int p95;
  final double clipLowRatio;
  final double clipHighRatio;

  /// Variance of the 4-neighbour Laplacian over ROI interiors.
  final double lapVar;

  /// Mean squared Sobel gradient over edges above the magnitude floor.
  final double tenengrad;

  final double glareRatio;
  final double largestGlare;
  final double glareDetailLoss;

  /// Degrees away from the nearest horizontal/vertical axis, `0..45`.
  final double tiltDeviation;

  /// Resultant length of the orientation histogram, `0..1`.
  final double tiltConfidence;

  /// Fraction of ROI pixels with a Sobel magnitude above the floor.
  final double edgeSupport;

  @override
  String toString() =>
      'QualityMetrics(${width}x$height mean=${meanLuma.toStringAsFixed(1)} '
      'std=${stdDev.toStringAsFixed(1)} p05=$p05 p50=$p50 p95=$p95 '
      'clipHi=${clipHighRatio.toStringAsFixed(3)} '
      'lapVar=${lapVar.toStringAsFixed(1)} '
      'ten=${tenengrad.toStringAsFixed(0)} '
      'glare=${glareRatio.toStringAsFixed(3)} '
      'tilt=${tiltDeviation.toStringAsFixed(1)}° '
      'R=${tiltConfidence.toStringAsFixed(2)})';
}
