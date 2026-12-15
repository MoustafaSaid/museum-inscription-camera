import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';

import 'gray_frame.dart';

/// Thrown when a frame arrives in a format the converter does not understand.
class UnsupportedFrameFormatException implements Exception {
  const UnsupportedFrameFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Converts a platform `CameraImage` into a tightly packed [GrayFrame].
///
/// Two platform layouts are supported:
/// - Android `yuv420`: luma is plane 0; rows can be padded (`bytesPerRow`);
/// - iOS `bgra8888`: one plane, 4 bytes per pixel, B,G,R,A in memory.
///
/// The conversion crops the centered framing guide first, then box-averages the
/// crop down to [maxEdge] on its longest side. Both steps are intentional:
/// background outside the guide is not part of the inscription, and downscaling
/// to a fixed width keeps `lapVar` comparable between devices.
///
/// **Buffer reuse:** the returned frame points at internal scratch buffers that
/// the next [convert] call overwrites. That is safe because analysis is
/// synchronous and never retains a frame; do not store the result.
class FrameConverter {
  FrameConverter();

  /// Center crop + analysis width used by the quality profile.
  static const double defaultRoiFraction = 0.7;
  static const int defaultMaxEdge = 480;

  Uint8List? _cropBuffer;
  Uint8List? _outBuffer;

  GrayFrame convert(
    CameraImage image, {
    double roiFraction = defaultRoiFraction,
    int maxEdge = defaultMaxEdge,
  }) {
    final srcW = image.width;
    final srcH = image.height;
    if (srcW <= 0 || srcH <= 0) {
      throw UnsupportedFrameFormatException(
        'CameraImage has invalid dimensions ${srcW}x$srcH',
      );
    }

    final bounds = Roi.center(roiFraction).toPixels(srcW, srcH);
    final roiW = bounds.width;
    final roiH = bounds.height;

    final crop = _scratch(roiW * roiH, forCrop: true);
    _extractLuma(image, bounds, crop);

    return _downscale(crop, roiW, roiH, maxEdge);
  }

  Uint8List _scratch(int size, {required bool forCrop}) {
    if (forCrop) {
      final buffer = _cropBuffer;
      if (buffer != null && buffer.length == size) return buffer;
      return _cropBuffer = Uint8List(size);
    }
    final buffer = _outBuffer;
    if (buffer != null && buffer.length == size) return buffer;
    return _outBuffer = Uint8List(size);
  }

  /// Copies the ROI out of the platform buffer, honouring row and pixel strides.
  void _extractLuma(CameraImage image, PixelBounds bounds, Uint8List out) {
    final roiW = bounds.width;
    final roiH = bounds.height;
    final x0 = bounds.x;
    final y0 = bounds.y;
    final planes = image.planes;
    if (planes.isEmpty) {
      throw const UnsupportedFrameFormatException('CameraImage has no planes');
    }

    switch (image.format.group) {
      case ImageFormatGroup.yuv420:
        final y = planes.first;
        // Android reports the luma stride; iOS never sends yuv420, but stay safe.
        final pixelStride = y.bytesPerPixel ?? 1;
        final rowStride = y.bytesPerRow;
        final bytes = y.bytes;
        for (var row = 0; row < roiH; row++) {
          var src = (y0 + row) * rowStride + x0 * pixelStride;
          var dst = row * roiW;
          for (var col = 0; col < roiW; col++) {
            out[dst++] = bytes[src];
            src += pixelStride;
          }
        }

      case ImageFormatGroup.bgra8888:
        final plane = planes.first;
        const bytesPerPixel = 4; // iOS reports `bytesPerPixel == null`.
        final rowStride = plane.bytesPerRow;
        final bytes = plane.bytes;
        for (var row = 0; row < roiH; row++) {
          var src = (y0 + row) * rowStride + x0 * bytesPerPixel;
          var dst = row * roiW;
          for (var col = 0; col < roiW; col++) {
            final b = bytes[src];
            final g = bytes[src + 1];
            final r = bytes[src + 2];
            out[dst++] = (77 * b + 150 * g + 29 * r) >> 8;
            src += bytesPerPixel;
          }
        }

      case ImageFormatGroup.jpeg:
        throw const UnsupportedFrameFormatException(
          'JPEG frames are not streamed; enable an image stream format',
        );

      default:
        throw UnsupportedFrameFormatException(
          'Unsupported image format: ${image.format.group.name}',
        );
    }
  }

  /// Integer area-average downscale; keeps high-frequency noise from aliasing
  /// into fake sharpness (which would corrupt the blur metric).
  GrayFrame _downscale(Uint8List src, int srcW, int srcH, int maxEdge) {
    final longest = math.max(srcW, srcH);
    if (longest <= maxEdge) {
      return GrayFrame(luma: src, width: srcW, height: srcH);
    }

    final scale = maxEdge / longest;
    final outW = math.max(1, (srcW * scale).round());
    final outH = math.max(1, (srcH * scale).round());
    final out = _scratch(outW * outH, forCrop: false);

    for (var oy = 0; oy < outH; oy++) {
      final sy0 = oy * srcH ~/ outH;
      final sy1 = math.max(sy0 + 1, (oy + 1) * srcH ~/ outH);
      for (var ox = 0; ox < outW; ox++) {
        final sx0 = ox * srcW ~/ outW;
        final sx1 = math.max(sx0 + 1, (ox + 1) * srcW ~/ outW);
        var sum = 0;
        var count = 0;
        for (var sy = sy0; sy < sy1; sy++) {
          final rowStart = sy * srcW;
          for (var sx = sx0; sx < sx1; sx++) {
            sum += src[rowStart + sx];
            count++;
          }
        }
        out[oy * outW + ox] = sum ~/ count;
      }
    }

    return GrayFrame(luma: out, width: outW, height: outH);
  }
}
