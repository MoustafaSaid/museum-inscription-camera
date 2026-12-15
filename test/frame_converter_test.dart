import 'dart:typed_data';

import 'package:camera/camera.dart' show CameraImage;
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:museum_inscription_camera/core/analysis/frame_converter.dart';

/// Builds a `CameraImage` the way the platform plugin would.
CameraImage _image({
  required int width,
  required int height,
  required ImageFormatGroup group,
  required List<CameraImagePlane> planes,
}) {
  return CameraImage.fromPlatformInterface(
    CameraImageData(
      format: CameraImageFormat(group, raw: group.name),
      planes: planes,
      width: width,
      height: height,
    ),
  );
}

void main() {
  final converter = FrameConverter();

  test('YUV420 honours padded rows and pixel stride on plane 0', () {
    const w = 4;
    const h = 3;
    const rowStride = 6; // two padding bytes per row
    final y = Uint8List(rowStride * h);
    for (var row = 0; row < h; row++) {
      for (var col = 0; col < w; col++) {
        y[row * rowStride + col] = 10 + row * 10 + col;
      }
      // Padding must never leak into the luma frame.
      y[row * rowStride + 4] = 255;
      y[row * rowStride + 5] = 255;
    }

    final image = _image(
      width: w,
      height: h,
      group: ImageFormatGroup.yuv420,
      planes: [
        CameraImagePlane(bytes: y, bytesPerRow: rowStride, bytesPerPixel: 1),
        CameraImagePlane(bytes: Uint8List(0), bytesPerRow: 0),
        CameraImagePlane(bytes: Uint8List(0), bytesPerRow: 0),
      ],
    );

    final frame = converter.convert(image, roiFraction: 1, maxEdge: 480);

    expect(frame.width, w);
    expect(frame.height, h);
    expect(frame.valueAt(0, 0), 10);
    expect(frame.valueAt(1, 0), 11);
    expect(frame.valueAt(0, 1), 20);
    expect(frame.valueAt(3, 2), 33);
  });

  test('BGRA8888 uses B,G,R order and 4 bytes per pixel', () {
    const w = 2;
    const h = 1;
    // Pixel 0: pure red, pixel 1: pure blue.
    final bgra = Uint8List.fromList([
      0, 0, 255, 255, // B G R A
      255, 0, 0, 255,
    ]);

    final image = _image(
      width: w,
      height: h,
      group: ImageFormatGroup.bgra8888,
      planes: [CameraImagePlane(bytes: bgra, bytesPerRow: w * 4)],
    );

    final frame = converter.convert(image, roiFraction: 1, maxEdge: 480);

    expect(frame.valueAt(0, 0), (29 * 255) >> 8); // red
    expect(frame.valueAt(1, 0), (77 * 255) >> 8); // blue
  });

  test('crops the centered guide before downscaling', () {
    const w = 8;
    const h = 8;
    final y = Uint8List(w * h);
    for (var row = 0; row < h; row++) {
      for (var col = 0; col < w; col++) {
        y[row * w + col] = col < 4 ? 20 : 200;
      }
    }

    final image = _image(
      width: w,
      height: h,
      group: ImageFormatGroup.yuv420,
      planes: [CameraImagePlane(bytes: y, bytesPerRow: w, bytesPerPixel: 1)],
    );

    // 50 % center crop of a left/right split: the left half is 20, right 200.
    final half = converter.convert(image, roiFraction: 0.5, maxEdge: 480);
    expect(half.width, 4);
    expect(half.height, 4);
    expect(half.valueAt(0, 0), 20);
    expect(half.valueAt(3, 0), 200);
  });

  test('downscales so the longest edge equals maxEdge', () {
    const w = 1000;
    const h = 800;
    final y = Uint8List.fromList(List<int>.filled(w * h, 128));

    final image = _image(
      width: w,
      height: h,
      group: ImageFormatGroup.yuv420,
      planes: [CameraImagePlane(bytes: y, bytesPerRow: w, bytesPerPixel: 1)],
    );

    final frame = converter.convert(image, roiFraction: 1, maxEdge: 480);
    expect(frame.width, 480);
    expect(frame.height, 384);
    expect(frame.valueAt(0, 0), 128);
  });

  test('flat color survives downscale without ringing', () {
    const w = 640;
    const h = 480;
    final y = Uint8List.fromList(List<int>.filled(w * h, 77));
    final image = _image(
      width: w,
      height: h,
      group: ImageFormatGroup.yuv420,
      planes: [CameraImagePlane(bytes: y, bytesPerRow: w, bytesPerPixel: 1)],
    );

    final frame = converter.convert(image, roiFraction: 1, maxEdge: 480);
    expect(frame.luma.every((v) => v == 77), isTrue);
  });

  test('reuses scratch buffers between frames of the same size', () {
    const w = 320;
    const h = 240;
    final y = Uint8List.fromList(List<int>.filled(w * h, 90));
    final image = _image(
      width: w,
      height: h,
      group: ImageFormatGroup.yuv420,
      planes: [CameraImagePlane(bytes: y, bytesPerRow: w, bytesPerPixel: 1)],
    );

    final first = converter.convert(image, roiFraction: 1, maxEdge: 480);
    final second = converter.convert(image, roiFraction: 1, maxEdge: 480);

    // Same underlying buffer: no per-frame allocation in the hot path.
    expect(identical(first.luma, second.luma), isTrue);
  });

  test('rejects formats the analyzer cannot read', () {
    final image = _image(
      width: 2,
      height: 2,
      group: ImageFormatGroup.jpeg,
      planes: [CameraImagePlane(bytes: Uint8List(16), bytesPerRow: 8)],
    );

    expect(
      () => converter.convert(image),
      throwsA(isA<UnsupportedFrameFormatException>()),
    );
  });
}
