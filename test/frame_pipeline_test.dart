import 'dart:typed_data';

import 'package:camera/camera.dart' show CameraImage;
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:museum_inscription_camera/core/analysis/frame_pipeline.dart';
import 'package:museum_inscription_camera/core/analysis/quality_profile.dart';

/// Single-plane YUV420 image; the converter only reads plane 0.
CameraImage _yuv(int width, int height, int Function(int x, int y) luma) {
  final bytes = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      bytes[y * width + x] = luma(x, y).clamp(0, 255);
    }
  }
  return CameraImage.fromPlatformInterface(
    CameraImageData(
      format: CameraImageFormat(ImageFormatGroup.yuv420, raw: 'yuv420'),
      planes: [CameraImagePlane(bytes: bytes, bytesPerRow: width, bytesPerPixel: 1)],
      width: width,
      height: height,
    ),
  );
}

CameraImage _sharpChecker() => _yuv(
      320,
      240,
      (x, y) => ((x ~/ 6 + y ~/ 6) % 2 == 0) ? 30 : 210,
    );

void main() {
  test('analyzes frames and arms only after three good ones', () {
    final pipeline = FramePipeline(
      profile: const QualityProfile(roiFraction: 1, maxEdge: 480),
      minInterval: Duration.zero,
    );

    final frame = _sharpChecker();
    pipeline.onImage(frame);
    expect(pipeline.latest.value, isNotNull);
    expect(pipeline.latest.value!.result.canCaptureNow, isTrue);
    expect(pipeline.latest.value!.armed, isFalse);

    pipeline.onImage(frame);
    pipeline.onImage(frame);
    expect(pipeline.latest.value!.armed, isTrue);
    expect(pipeline.latest.value!.canCapture, isTrue);
  });

  test('a flat frame never arms the shutter', () {
    final pipeline = FramePipeline(
      profile: const QualityProfile(roiFraction: 1, maxEdge: 480),
      minInterval: Duration.zero,
    );
    final flat = _yuv(320, 240, (x, y) => 120);

    for (var i = 0; i < 5; i++) {
      pipeline.onImage(flat);
    }

    expect(pipeline.latest.value!.armed, isFalse);
    expect(pipeline.latest.value!.canCapture, isFalse);
    expect(pipeline.latest.value!.result.primaryIssue.name, isNot('ready'));
  });

  test('frames inside the throttle window are dropped, not queued', () {
    final pipeline = FramePipeline(minInterval: const Duration(minutes: 5));
    final frame = _sharpChecker();

    pipeline.onImage(frame);
    pipeline.onImage(frame);
    pipeline.onImage(frame);

    expect(pipeline.analyzed, 1);
    expect(pipeline.skipped, 2);
  });

  test('one malformed frame is counted and the stream keeps working', () {
    final pipeline = FramePipeline(
      profile: const QualityProfile(roiFraction: 1, maxEdge: 480),
      minInterval: Duration.zero,
    );
    final jpeg = CameraImage.fromPlatformInterface(
      CameraImageData(
        format: CameraImageFormat(ImageFormatGroup.jpeg, raw: 'jpeg'),
        planes: [CameraImagePlane(bytes: Uint8List(16), bytesPerRow: 8)],
        width: 2,
        height: 2,
      ),
    );

    pipeline.onImage(jpeg);
    expect(pipeline.errors, 1);
    expect(pipeline.latest.value, isNull);

    pipeline.onImage(_sharpChecker());
    expect(pipeline.latest.value, isNotNull);
    expect(pipeline.errors, 1);
  });

  test('resetStreak clears the verdict and disarms the shutter', () {
    final pipeline = FramePipeline(
      profile: const QualityProfile(roiFraction: 1, maxEdge: 480),
      minInterval: Duration.zero,
    );
    final good = _sharpChecker();
    pipeline.onImage(good);
    pipeline.onImage(good);
    pipeline.onImage(good);
    expect(pipeline.latest.value!.armed, isTrue);

    pipeline.resetStreak();
    expect(pipeline.latest.value, isNull);
  });

  test('a single bad frame resets the streak', () {
    final pipeline = FramePipeline(
      profile: const QualityProfile(roiFraction: 1, maxEdge: 480),
      minInterval: Duration.zero,
    );
    final good = _sharpChecker();
    final flat = _yuv(320, 240, (x, y) => 120);

    pipeline.onImage(good);
    pipeline.onImage(good);
    pipeline.onImage(good);
    expect(pipeline.latest.value!.armed, isTrue);

    pipeline.onImage(flat);
    expect(pipeline.latest.value!.armed, isFalse);
    expect(pipeline.latest.value!.goodStreak, 0);
  });
}
