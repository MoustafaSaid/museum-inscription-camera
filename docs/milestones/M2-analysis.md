# M2 — Quality analyzer

**Time box: 70 min** · Budget position 00:20–01:30

## Goal

A pure-Dart analyzer that turns a `GrayFrame` ROI into `QualityMetrics`, plus a decision
input the engine can trust. No UI work in this milestone.

## Sub-budget

| Time | Task | Test proving it |
|---|---|---|
| 15 m | `GrayFrame`, ROI crop, 2×2 box downscale, histogram + exposure metrics | `uniform`, `darkScene`, `clippedScene` |
| 20 m | Laplacian variance + Tenengrad cross-check | `checker` vs `blurredChecker` |
| 15 m | Contrast (std-dev) + flat/low bands | `flatLowContrast` vs `gradient` |
| 15 m | Glare mask + connected components + clipping/detail tests | `glareBlob` vs `brightTexture` |
| 5 m | Tilt orientation histogram + confidence | `stripes(0°)` vs `stripes(8°)` |

## Tasks

- [x] `GrayFrame` (width, height, `Uint8List pixels`) with bounds-checked accessors
- [x] `Roi` normalized rect → pixel crop, clamped to frame
- [x] Converter integration: `CameraImage` → luma → downscaled ROI (converter lives in
      `core`, analyzer receives `GrayFrame` only)
- [x] Exposure metrics from one histogram pass
- [x] Sharpness: Laplacian variance at fixed analysis width
- [x] Contrast: ROI std-dev
- [x] Glare: threshold mask, explicit-stack CC, area/clipping/interior-std
- [x] Tilt: Sobel (reused), mod-90 weighted circular mean, concentration `R`
- [x] `tool/calibrate.dart`: read image files, print a CSV table of all metrics
- [x] Debug overlay / `metrics_logger`: one line per analyzed frame

## Exit criteria

- [x] `flutter test test/image_quality_analyzer_test.dart` green, including the
      counter-cases (`brightTexture` is not glare, sharp checker not blurry)
- [x] `dart run tool/calibrate.dart <sample>` prints one row per file with all metrics
- [x] Log line per frame: size, `mean/p95/clipHi`, `lapVar`, `std`, `glare`, `tilt/R`,
      elapsed µs
- [ ] Measured latency at 480 px recorded in `LOG.md §7` — host JIT recorded
      (3.2 ms mean); device AOT pending

## Rules

- No thresholds inside metric code; expose raw numbers only.
- No Flutter import in `analyzer` or `metrics`.
- If a metric needs more than its time box, ship the simpler version and add the
  shortfall to `LOG.md §8` — do not silently borrow time from M3.

## Deliverable

`QualityMetrics` + tests + calibration harness. The app still shows only the preview.
