import 'dart:async';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/analysis/frame_metrics_logger.dart';
import '../../../core/analysis/frame_pipeline.dart';
import '../../../core/analysis/quality_decision_engine.dart';
import '../../../core/analysis/quality_metrics.dart';
import '../../../core/analysis/quality_profile.dart';
import '../../../core/analysis/quality_session_log.dart';
import '../../../core/camera/camera_service.dart';

enum _CameraStatus { starting, ready, permissionDenied, error }

/// Live camera screen: preview, framing guide, one instruction, and a shutter
/// that only opens when three consecutive frames pass every gate.
class ArtifactCameraScreen extends StatefulWidget {
  const ArtifactCameraScreen({super.key});

  @override
  State<ArtifactCameraScreen> createState() => _ArtifactCameraScreenState();
}

class _ArtifactCameraScreenState extends State<ArtifactCameraScreen>
    with WidgetsBindingObserver {
  final CameraService _camera = CameraService();
  final ValueNotifier<int> _fps = ValueNotifier<int>(0);

  late final FramePipeline _pipeline;
  QualitySessionLog? _sessionLog;

  _CameraStatus _status = _CameraStatus.starting;
  String? _errorMessage;
  bool _initializing = false;
  bool _formatLogged = false;
  bool _capturing = false;
  bool _showDebugMetrics = false;
  String? _formatSummary;
  Timer? _fpsTimer;
  int _frames = 0;
  int _lastFpsCount = 0;

  static const QualityProfile _profile = QualityProfile.defaults;

  @override
  void initState() {
    super.initState();
    _pipeline = FramePipeline(
      profile: _profile,
      logger: FrameMetricsLogger(
        onRecord: (metrics, result, elapsed) {
          _sessionLog?.record(
            metrics,
            result,
            elapsed: elapsed,
            streak: _pipeline.goodStreak,
          );
        },
      ),
    );
    WidgetsBinding.instance.addObserver(this);
    unawaited(_openSessionLog());
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _fpsTimer?.cancel();
    _fps.dispose();
    _pipeline.dispose();
    unawaited(_sessionLog?.close() ?? Future<void>.value());
    unawaited(_camera.dispose());
    super.dispose();
  }

  /// The session log is what makes device numbers readable without a debug
  /// session: the file is copied off the phone with `devicectl`.
  Future<void> _openSessionLog() async {
    final log = await QualitySessionLog.open();
    if (!mounted) {
      unawaited(log?.close() ?? Future<void>.value());
      return;
    }
    setState(() => _sessionLog = log);
    if (log != null) {
      debugPrint('[quality-log] writing to ${log.path}');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _start();
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _stop();
      case AppLifecycleState.inactive:
        // iOS reports inactive while the permission sheet is visible; do not
        // tear the controller down or initialization races itself.
        break;
    }
  }

  Future<void> _start() async {
    if (_initializing || _camera.isInitialized) return;
    _initializing = true;
    _setStatus(_CameraStatus.starting);

    try {
      await _camera.initialize();
      if (!mounted) {
        await _camera.dispose();
        return;
      }
      _pipeline.resetStreak();
      await _camera.startImageStream(_onFrame);
      if (!mounted) return;
      _startFpsTimer();
      _setStatus(_CameraStatus.ready);
    } on CameraException catch (error) {
      if (!mounted) return;
      final denied =
          error.code == 'CameraAccessDenied' ||
          error.code == 'CameraAccessDeniedWithoutPrompt' ||
          error.code == 'CameraAccessRestricted';
      _setStatus(
        denied ? _CameraStatus.permissionDenied : _CameraStatus.error,
        denied
            ? 'Camera access is needed to evaluate the inscription. '
                  'Enable it in Settings and try again.'
            : 'The camera could not start: ${error.description ?? error.code}',
      );
    } catch (error) {
      if (!mounted) return;
      _setStatus(_CameraStatus.error, 'The camera could not start: $error');
    } finally {
      _initializing = false;
    }
  }

  Future<void> _stop() async {
    _fpsTimer?.cancel();
    _fpsTimer = null;
    await _camera.stopImageStream();
    await _camera.dispose();
    if (mounted) {
      _fps.value = 0;
      _setStatus(_CameraStatus.starting);
    }
  }

  void _startFpsTimer() {
    _fpsTimer?.cancel();
    _frames = 0;
    _lastFpsCount = 0;
    _fpsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final delta = _frames - _lastFpsCount;
      _lastFpsCount = _frames;
      _fps.value = delta;
    });
  }

  void _onFrame(CameraImage image) {
    _frames++;
    if (!_formatLogged) {
      _formatLogged = true;
      final planes = image.planes;
      final summary =
          '${image.format.group.name} · ${image.width}×${image.height} · '
          '${planes.length} plane${planes.length == 1 ? '' : 's'}';
      _formatSummary = summary;
      debugPrint('[camera] frame format: $summary');
      for (var i = 0; i < planes.length; i++) {
        final plane = planes[i];
        debugPrint(
          '[camera] plane[$i] bytesPerRow=${plane.bytesPerRow} '
          'bytesPerPixel=${plane.bytesPerPixel} '
          'size=${plane.width ?? 0}x${plane.height ?? 0} '
          'bytes=${plane.bytes.length}',
        );
      }
      if (mounted) setState(() {});
    }
    _pipeline.onImage(image);
  }

  void _setStatus(_CameraStatus status, [String? message]) {
    if (!mounted) return;
    setState(() {
      _status = status;
      _errorMessage = message;
    });
  }

  Future<void> _capture() async {
    if (_capturing) return;
    setState(() => _capturing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await _camera.takePicture();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Saved to ${file.path}'),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Capture failed: $error')));
    } finally {
      unawaited(_sessionLog?.flush() ?? Future<void>.value());
      _pipeline.resetStreak();
      if (mounted) setState(() => _capturing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _camera.controller;
    final ready =
        _status == _CameraStatus.ready &&
        controller != null &&
        controller.value.isInitialized;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (ready)
            Center(child: _previewWithGuide(controller))
          else
            _statusPanel(),
          if (ready) _overlay(),
        ],
      ),
    );
  }

  /// The guide is drawn *inside the preview box*, not the screen, so it marks
  /// the same 70 % of the sensor frame that the analyzer crops.
  Widget _previewWithGuide(CameraController controller) {
    return Stack(
      children: [
        CameraPreview(controller),
        Positioned.fill(
          child: IgnorePointer(
            child: FractionallySizedBox(
              widthFactor: _profile.roiFraction,
              heightFactor: _profile.roiFraction,
              child: CustomPaint(painter: _GuidePainter()),
            ),
          ),
        ),
      ],
    );
  }

  Widget _overlay() {
    return SafeArea(
      child: Column(
        children: [
          _topBar(),
          if (_showDebugMetrics) _debugPanel(),
          const Spacer(),
          _bottomCard(),
        ],
      ),
    );
  }

  Widget _topBar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black87, Colors.transparent],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Museum Inscription Camera',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatSummary ?? 'Measuring frame stream…',
                  style: const TextStyle(color: Colors.white60, fontSize: 11),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          _fpsPill(),
        ],
      ),
    );
  }

  Widget _debugPanel() {
    return ValueListenableBuilder<LiveQuality?>(
      valueListenable: _pipeline.latest,
      builder: (context, live, _) {
        final m = live?.result.metrics;
        final text = m == null
            ? 'waiting for first frame…'
            : 'mean ${m.meanLuma.toStringAsFixed(0)}  p95 ${m.p95}  '
                  'clipHi ${(m.clipHighRatio * 100).toStringAsFixed(1)}%\n'
                  'lap ${m.lapVar.toStringAsFixed(0)}  std ${m.stdDev.toStringAsFixed(0)}  '
                  'ten ${m.tenengrad.toStringAsFixed(0)}\n'
                  'glare ${(m.glareRatio * 100).toStringAsFixed(1)}%  '
                  'tilt ${m.tiltDeviation.toStringAsFixed(1)}° '
                  'R ${m.tiltConfidence.toStringAsFixed(2)}\n'
                  'score ${live!.result.score.toStringAsFixed(0)}  '
                  'streak ${live.goodStreak}/${_profile.streakRequired}  '
                  'frames ${_pipeline.analyzed}  dropped ${_pipeline.skipped}';
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            text,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 10,
              height: 1.4,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        );
      },
    );
  }

  Widget _fpsPill() {
    return GestureDetector(
      onLongPress: () => setState(() => _showDebugMetrics = !_showDebugMetrics),
      child: ValueListenableBuilder<int>(
        valueListenable: _fps,
        builder: (context, fps, _) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white24),
            ),
            child: Text(
              '$fps fps',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _bottomCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.black, Colors.transparent],
        ),
      ),
      child: ValueListenableBuilder<LiveQuality?>(
        valueListenable: _pipeline.latest,
        builder: (context, live, _) {
          final result = live?.result;
          final metrics = result?.metrics;
          final canCapture = live?.canCapture ?? false;

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                result == null
                    ? 'Point the camera at the inscription'
                    : result.guidance,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: canCapture ? const Color(0xFF8BE0A8) : Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                ),
              ),
              if (result != null && result.secondaryIssue != null) ...[
                const SizedBox(height: 4),
                Text(
                  qualityGuidance(result.secondaryIssue!),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
              const SizedBox(height: 12),
              _indicators(metrics),
              const SizedBox(height: 14),
              _captureButton(live),
            ],
          );
        },
      ),
    );
  }

  Widget _indicators(QualityMetrics? m) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _indicator('Sharp', m == null ? null : _sharpnessColor(m)),
        _indicator('Exposure', m == null ? null : _exposureColor(m)),
        _indicator('Glare', m == null ? null : _glareColor(m)),
        _indicator('Tilt', m == null ? null : _tiltColor(m)),
        _indicator('Contrast', m == null ? null : _contrastColor(m)),
      ],
    );
  }

  Widget _indicator(String label, Color? color) {
    return Semantics(
      label: '$label: ${_colorName(color)}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color ?? Colors.white24,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 10),
          ),
        ],
      ),
    );
  }

  String _colorName(Color? color) {
    if (color == null) return 'waiting';
    if (color == _good) return 'good';
    if (color == _warn) return 'marginal';
    return 'poor';
  }

  Widget _captureButton(LiveQuality? live) {
    final canCapture = (live?.canCapture ?? false) && !_capturing;
    final streak = live?.goodStreak ?? 0;
    final required = _profile.streakRequired;

    return Semantics(
      button: true,
      enabled: canCapture,
      label: canCapture
          ? 'Capture the inscription'
          : 'Capture disabled until the frame is clear',
      child: FilledButton.icon(
        onPressed: canCapture ? _capture : null,
        icon: _capturing
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.camera_alt_outlined),
        label: Text(
          canCapture
              ? 'Capture'
              : live == null
              ? 'Analyzing…'
              : 'Hold steady · $streak/$required',
        ),
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          padding: const EdgeInsets.symmetric(horizontal: 24),
        ),
      ),
    );
  }

  Widget _statusPanel() {
    final theme = Theme.of(context);
    final isError =
        _status == _CameraStatus.error ||
        _status == _CameraStatus.permissionDenied;

    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isError ? Icons.no_photography_outlined : Icons.photo_camera,
                size: 56,
                color: isError ? theme.colorScheme.error : Colors.white70,
              ),
              const SizedBox(height: 16),
              Text(
                isError ? 'Camera unavailable' : 'Starting camera…',
                style: theme.textTheme.titleMedium,
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorMessage!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.white70,
                  ),
                ),
              ],
              if (isError) ...[
                const SizedBox(height: 20),
                FilledButton.tonal(
                  onPressed: _start,
                  child: const Text('Retry'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // --- indicator bands -----------------------------------------------------

  static const Color _good = Color(0xFF64D18A);
  static const Color _warn = Color(0xFFE8C46A);
  static const Color _bad = Color(0xFFE57373);

  Color _sharpnessColor(QualityMetrics m) {
    if (m.lapVar < _profile.lapVarReject) return _bad;
    if (m.lapVar < _profile.lapVarWarn) return _warn;
    return _good;
  }

  Color _exposureColor(QualityMetrics m) {
    if (m.meanLuma < _profile.darkRejectMean ||
        m.p95 < _profile.darkRejectP95 ||
        (m.clipHighRatio > _profile.clipHighReject &&
            m.meanLuma > _profile.brightRejectMean)) {
      return _bad;
    }
    if (m.meanLuma < _profile.darkWarnMean ||
        m.p95 < _profile.darkWarnP95 ||
        m.clipHighRatio > _profile.clipHighWarn) {
      return _warn;
    }
    return _good;
  }

  Color _glareColor(QualityMetrics m) {
    if (m.glareRatio >= _profile.glareReject) return _bad;
    if (m.glareRatio >= _profile.glareWarn) return _warn;
    return _good;
  }

  Color _tiltColor(QualityMetrics m) {
    if (m.tiltConfidence < _profile.tiltMinConfidence) return _warn;
    if (m.tiltDeviation > _profile.tiltReject) return _bad;
    if (m.tiltDeviation > _profile.tiltWarn) return _warn;
    return _good;
  }

  Color _contrastColor(QualityMetrics m) {
    if (m.stdDev < _profile.contrastReject) return _bad;
    if (m.stdDev < _profile.contrastMin) return _warn;
    return _good;
  }
}

/// Corner ticks for the framing guide; no text, no chrome.
class _GuidePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = Colors.white70
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final faint = Paint()
      ..color = Colors.white24
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(10));
    canvas.drawRRect(rrect, faint);

    const arm = 22.0;
    final path = Path()
      ..moveTo(0, arm)
      ..lineTo(0, 0)
      ..lineTo(arm, 0)
      ..moveTo(size.width - arm, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, arm)
      ..moveTo(size.width, size.height - arm)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width - arm, size.height)
      ..moveTo(arm, size.height)
      ..lineTo(0, size.height)
      ..lineTo(0, size.height - arm);
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(covariant _GuidePainter oldDelegate) => false;
}
