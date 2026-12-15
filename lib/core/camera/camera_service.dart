import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

/// Owns the platform camera controller and the image stream.
///
/// Deliberately small: no analysis, no UI. The screen talks to this service and
/// the analyzer consumes the frames it delivers.
class CameraService {
  CameraController? _controller;
  bool _streaming = false;
  void Function(CameraImage image)? _frameCallback;

  CameraController? get controller => _controller;

  bool get isInitialized => _controller?.value.isInitialized ?? false;

  bool get isStreaming => _streaming;

  /// Opens the rear camera with a preview-sized stream.
  ///
  /// Android delivers YUV420, iOS delivers BGRA8888. Analysis code branches on
  /// the format group; this service only chooses the format the platform
  /// supports.
  Future<void> initialize() async {
    await dispose();

    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw const CameraUnavailableException(
        'No camera was found on this device.',
      );
    }

    final camera = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );

    final controller = CameraController(
      camera,
      // `high` (720p) keeps the still useful while the stream stays affordable;
      // `max` stills would need a separate photo session (see README limits).
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: defaultTargetPlatform == TargetPlatform.android
          ? ImageFormatGroup.yuv420
          : ImageFormatGroup.bgra8888,
    );

    await controller.initialize();
    _controller = controller;
  }

  Future<void> startImageStream(
    void Function(CameraImage image) onFrame,
  ) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _streaming) {
      return;
    }
    _frameCallback = onFrame;
    _streaming = true;
    await controller.startImageStream(onFrame);
  }

  Future<void> stopImageStream() async {
    final controller = _controller;
    if (!_streaming || controller == null) return;
    _streaming = false;
    if (controller.value.isStreamingImages) {
      await controller.stopImageStream();
    }
  }

  /// Takes a still. The image stream is stopped first: platforms refuse or
  /// degrade `takePicture` while frames are being delivered.
  Future<XFile> takePicture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      throw const CameraUnavailableException('The camera is not ready yet.');
    }

    final callback = _frameCallback;
    await stopImageStream();
    try {
      return await controller.takePicture();
    } finally {
      if (callback != null && _controller != null) {
        try {
          await startImageStream(callback);
        } catch (error) {
          debugPrint('[camera] could not restart image stream: $error');
        }
      }
    }
  }

  /// Idempotent: safe from lifecycle callbacks and widget disposal.
  Future<void> dispose() async {
    final controller = _controller;
    _controller = null;
    _streaming = false;
    _frameCallback = null;
    if (controller == null) return;

    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (error) {
      debugPrint('[camera] stopImageStream during dispose failed: $error');
    }

    try {
      await controller.dispose();
    } catch (error) {
      debugPrint('[camera] controller dispose failed: $error');
    }
  }
}

class CameraUnavailableException implements Exception {
  const CameraUnavailableException(this.message);

  final String message;

  @override
  String toString() => message;
}
