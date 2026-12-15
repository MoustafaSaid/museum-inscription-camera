# Architecture

Small, feature-first, dependency-light. The only hard rule: **the quality logic must
not import Flutter, and the UI must not contain image math.** That makes the core
unit-testable and lets the analyzer be swapped without touching the screen.

## 1. Layers

```
┌──────────────────────────────────────────────────────────────┐
│ presentation   ArtifactCameraScreen · widgets                │
│                CameraCubit (state only, no math)             │
├──────────────────────────────────────────────────────────────┤
│ domain         GrayFrame · QualityMetrics · FrameQualityResult│
│                QualityIssue · QualityProfile                 │
│                QualityDecisionEngine · CaptureStreak          │
├──────────────────────────────────────────────────────────────┤
│ data           ImageQualityAnalyzer (+ metric functions)      │
│                (pure Dart, no plugin imports)                 │
├──────────────────────────────────────────────────────────────┤
│ core           CameraService (plugin lifecycle + stream)      │
│                FrameConverter (YUV/BGRA → GrayFrame)          │
│                FrameScheduler (throttle + overlap guard)      │
│                Roi (normalized framing rect → pixel rect)     │
└──────────────────────────────────────────────────────────────┘
```

Dependencies point downward only. `domain` and `data` have no Flutter imports, so they
run in plain `dart test`-style unit tests.

## 2. File map

```
lib/
├── main.dart                      runApp only
├── app.dart                       MaterialApp, theme, home
├── core/
│   ├── camera/
│   │   ├── camera_service.dart    controller lifecycle, stream, dispose
│   │   ├── frame_converter.dart   CameraImage → GrayFrame (stride-safe)
│   │   ├── frame_scheduler.dart   min-interval throttle, single in-flight
│   │   ├── roi.dart               normalized rect → pixel crop
│   │   └── camera_exception.dart  normalized error surface
│   └── logging/
│       └── metrics_logger.dart    debug-only CSV/console sink for calibration
├── features/artifact_camera/
│   ├── data/
│   │   └── image_quality_analyzer.dart
│   ├── domain/
│   │   ├── enums/quality_issue.dart
│   │   ├── models/gray_frame.dart
│   │   ├── models/quality_metrics.dart
│   │   ├── models/frame_quality_result.dart
│   │   ├── models/quality_profile.dart
│   │   ├── quality_decision_engine.dart
│   │   └── capture_streak.dart
│   └── presentation/
│       ├── camera_cubit.dart
│       ├── camera_state.dart
│       ├── artifact_camera_screen.dart
│       └── widgets/
│           ├── camera_preview_panel.dart
│           ├── framing_overlay.dart
│           ├── quality_feedback_card.dart
│           ├── quality_indicators.dart
│           └── capture_button.dart
test/
├── fixtures/synthetic_frames.dart
├── frame_converter_test.dart
├── frame_scheduler_test.dart
├── image_quality_analyzer_test.dart
└── quality_decision_engine_test.dart
tool/
└── calibrate.dart                 offline metrics table for saved images
```

## 3. Frame flow (one frame, end to end)

```
CameraController.startImageStream
        │  CameraImage (YUV420 / BGRA8888)
        ▼
FrameScheduler.onFrame
        │  drop if busy, drop if < 200 ms since last accepted frame
        ▼
FrameConverter.toGray
        │  luma plane for YUV, integer luma for BGRA,
        │  respect bytesPerRow (+ bytesPerPixel when set), 2×2 box-downscale
        ▼
Roi.crop(centerGuide)  → GrayFrame (~480 px longest edge)
        ▼
ImageQualityAnalyzer.analyze  → QualityMetrics  (pure numbers, no verdict)
        ▼
QualityDecisionEngine.evaluate(metrics, profile) → FrameQualityResult
        ▼
CaptureStreak.update(result.hardReject) → goodStreak
        ▼
CameraCubit.emit(CameraState(...))   (generation-checked, stale results dropped)
        ▼
UI: one primary message + indicators + capture button
```

## 4. State model

```dart
enum CameraStatus { uninitialized, initializing, ready, permissionDenied, error }

class CameraState {
  final CameraStatus status;
  final String? errorMessage;
  final FrameQualityResult? quality; // last accepted analysis
  final int goodStreak;
  final bool isCapturing;
  final String? lastCapturePath;
}
```

`CameraCubit` responsibilities, and nothing else:

- own `CameraService`, `FrameScheduler`, analyzer, engine, streak;
- convert plugin events into `CameraState`;
- guard against stale async results with a monotonically increasing `_generation`;
- expose `capture()` that is a no-op unless `canCapture` is true.

## 5. Concurrency rules

1. **One analysis in flight.** `FrameScheduler` sets `busy` before work and clears it in
   `finally`. Frames arriving while busy are counted as dropped, never queued.
2. **Throttle by time, not frame count.** Minimum interval 200 ms (5 FPS ceiling);
   the analyzer is the real limiter.
3. **Generation guard.** Each accepted frame increments `_generation`; a result whose
   generation is stale is discarded before touching state.
4. **No `setState` from the stream.** Only cubit emissions.
5. **Disposal is idempotent.** `stopImageStream` → `dispose` is safe to call twice and
   from `deactivate`/`dispose`/lifecycle callbacks.

## 6. Lifecycle

`ArtifactCameraScreen` is a `WidgetsBindingObserver`:

| Event | Action |
|---|---|
| `initState` | request permission via plugin, initialize, start stream |
| `inactive` / `paused` | stop stream, dispose controller, reset streak, keep last state visible but dimmed |
| `resumed` | re-initialize on the same camera description, restart stream |
| `dispose` | cancel subscription, stop stream, dispose controller |

The cubit never holds a disposed controller: `CameraService` exposes `isInitialized`
and the cubit re-reads it after each lifecycle transition.

## 7. Error handling

- `CameraException` → `CameraStatus.error` with a human message and a **Retry** action.
- Permission denied → `CameraStatus.permissionDenied` with a hint; no crash loop.
- Analyzer exceptions are caught per frame, logged once, and do not kill the stream.
- Capture failure → snackbar, `isCapturing=false`, stream continues.

## 8. Extension points (deliberately left open)

| Extension | Where it plugs in | Not built now because |
|---|---|---|
| OpenCV adapter | implement `ImageQualityAnalyzer` against the same `QualityMetrics` output | timebox + native-asset risk (ADR-002) |
| Material profiles | `QualityProfile` presets (stone / glass / metal / manuscript) | only stone is in MVP scope |
| Text ROI detection | replace `Roi` center guide with a detected bounding box | needs OCR/segmentation; out of budget |
| Native camera metadata | new `CameraService` implementation (CameraX/AVFoundation) | plugin exposes no ISO/shutter; consequences are measured instead |
| Cutout/GrabCut glare mask | inside glare metric, same interface | P2 |

## 9. Why not full Clean Architecture

Three layers of indirection (entity/use-case/repository/mapper) would add files without
adding a single working measurement in a 3.5-hour window. The boundary that actually
matters here is **pure analysis code vs platform/UI code**, and that boundary is kept.
