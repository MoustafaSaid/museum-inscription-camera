import 'dart:typed_data';

/// A single-channel 8-bit luma image.
///
/// This is the only image type the metrics understand. Conversion from the
/// platform formats (`yuv420`, `bgra8888`) happens once, in `FrameConverter`,
/// so every metric works on tightly packed `width × height` bytes.
class GrayFrame {
  GrayFrame({
    required this.luma,
    required this.width,
    required this.height,
  })  : assert(width > 0, 'width must be positive'),
        assert(height > 0, 'height must be positive'),
        assert(luma.length >= width * height, 'buffer too small for frame');

  /// Allocates a zeroed frame.
  factory GrayFrame.allocate(int width, int height) => GrayFrame(
        luma: Uint8List(width * height),
        width: width,
        height: height,
      );

  final Uint8List luma;
  final int width;
  final int height;

  int get pixelCount => width * height;

  /// Luma at `(x, y)`; caller guarantees `0 <= x < width`, `0 <= y < height`.
  int valueAt(int x, int y) => luma[y * width + x];

  @override
  String toString() => 'GrayFrame(${width}x$height)';
}

/// A normalized rectangle in frame coordinates (`0..1`), used for the framing
/// guide. Cropping is always clamped to the frame, so a bad fraction can never
/// produce out-of-range reads.
class Roi {
  const Roi({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  /// A centered square-ish guide covering [fraction] of both axes.
  factory Roi.center(double fraction) {
    final f = fraction.clamp(0.01, 1.0);
    final inset = (1 - f) / 2;
    return Roi(left: inset, top: inset, width: f, height: f);
  }

  final double left;
  final double top;
  final double width;
  final double height;

  PixelBounds toPixels(int frameWidth, int frameHeight) {
    final x = (left * frameWidth).round().clamp(0, frameWidth - 1);
    final y = (top * frameHeight).round().clamp(0, frameHeight - 1);
    final w = (width * frameWidth)
        .round()
        .clamp(1, frameWidth - x);
    final h = (height * frameHeight)
        .round()
        .clamp(1, frameHeight - y);
    return PixelBounds(x: x, y: y, width: w, height: h);
  }
}

/// Integer pixel rectangle inside a frame.
class PixelBounds {
  const PixelBounds({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final int x;
  final int y;
  final int width;
  final int height;

  @override
  String toString() => 'PixelBounds($x,$y ${width}x$height)';
}
