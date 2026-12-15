# Testing and Calibration

Three levels, in order of cost: **pure unit tests** (fast, deterministic, run on every
change), **widget smoke tests** (the screen builds and shows the right primary message),
and the **physical test matrix** (the only evidence that counts for delivery).

Rule: a metric is not "done" until a test proves it (a) detects the synthetic defect and
(b) reports a plausible number. "It looked blurry in the preview" is not a test.

---

## 1. Synthetic fixtures

`test/fixtures/synthetic_frames.dart` builds `GrayFrame`s directly — no camera, no
plugins, no files. Generators:

| Fixture | Construction | Intended signal |
|---|---|---|
| `uniform(v)` | constant luma | baseline; zero variance |
| `gradient()` | 0→255 horizontal ramp | high contrast, low edge energy |
| `checker(cell)` | alternating 0/255 squares | sharp: high `lapVar` |
| `blurredChecker(cell, radius)` | checker + 5×5 box blur ×3 | blur: low `lapVar` |
| `darkScene(mean: 30)` | gradient scaled to 10–60 | underexposed |
| `clippedScene()` | 35 % of pixels at 255 | overexposed / clipped |
| `glareBlob(clipped: true)` | mid-gray field + 255 disc (20 % width), hard edge | glare hard reject |
| `brightTexture()` | 230–255 noise | bright **but** detailed → must **not** be glare |
| `stripes(angleDeg)` | rotated 4 px stripes | tilt estimate ≈ angle |
| `flatLowContrast()` | 118–132 noise | low contrast |
| `yuv420Padded()` / `bgraFrame()` | raw plane bytes with padding | converter correctness |

Each test asserts:
- the metric lands in the expected band (give ±20 % tolerance — these are physical
  measurements, not arithmetic identities);
- the decision engine produces the expected `primaryIssue`;
- a counter-case does **not** raise that issue (the false-positive guard).

Example counter-cases that must stay green:

| Input | Must **not** produce |
|---|---|
| `brightTexture()` | `strongGlare` or `overexposed` |
| sharp `checker()` | `severeBlur` |
| `gradient()` | `lowContrast` |
| `stripes(0°)` | `tilted` |
| dark-but-textured scene with good `p95` | `tooDark` |

## 2. Unit test inventory

| File | Covers |
|---|---|
| `image_quality_analyzer_test.dart` | histogram stats, Laplacian variance scaling, glare blob area/clipping, tilt angle & confidence, ROI crop bounds |
| `quality_decision_engine_test.dart` | hard-reject precedence, score math, secondary issue selection, `canCaptureNow`, profile-driven thresholds |
| `frame_converter_test.dart` | YUV `bytesPerRow` padding, null `bytesPerPixel` (iOS), BGRA channel order, box-downscale dimensions |
| `frame_scheduler_test.dart` | min-interval drop, single in-flight, generation/stale drop, dispose safety |
| `capture_streak_test.dart` | 3-consecutive rule, reset on severe frame, immediate disable |

Target: **≥ 20 focused tests**, all runnable with `flutter test` in under 10 s.

## 3. Widget smoke tests

- Screen renders with no camera (inject a fake cubit state) and shows the
  `frameUnavailable` guidance without overflow at 360×640.
- A `strongGlare` state shows exactly one primary message and a disabled capture button.
- A `ready` state with `goodStreak = 3` shows an enabled button.
- Long guidance text wraps to at most two lines (no clipping).

## 4. Physical test matrix (M5, on the real phone)

| # | Action | Expected primary issue |
|---|---|---|
| T1 | Steady phone, decent ambient light, sharp stone | `ready` → capture enabled |
| T2 | Cover the lens partially / dim the lights | `tooDark` |
| T3 | Move the phone during the reading (don't stabilize) | `severeBlur`/`blurry` |
| T4 | Aim at a bright lamp | `overexposed` or `strongGlare` |
| T5 | Shoot a shiny metal coin under a spot | `strongGlare` (possible) |
| T6 | Rotate the phone ~10° against a rectangular plaque | `tilted` |
| T7 | Move closer and let autofocus settle | improves sharpness; capture enables |
| T8 | Shoot an object behind glass with a window reflection | `strongGlare` |
| T9 | Change light colour (warm/cool) | metrics stable; observation recorded (no WB detector in MVP) |

**Reading the numbers without a debug session:** the app writes one CSV row per analyzed
frame to `Documents/quality_session.csv`. Pull it with:

```bash
xcrun devicectl device copy from --device <id> \
  --domain-type appDataContainer --domain-identifier com.example.museumInscriptionCamera \
  --source Documents/quality_session.csv --destination /tmp/quality_session.csv
```

Record for every row: device, resolution, analysis FPS, latency p50/p95, `meanLuma`,
`p95`, `clipHighRatio`, `lapVar`, `stdDev`, `glareRatio`, `tiltDeviation`, primary issue,
capture state, and whether the judgment was **correct**. Numbers go straight into
`LOG.md §5`.

### iOS validation subset

The image stream needs camera hardware, so the iOS Simulator covers only layout,
permission text and error states. On a physical iPhone, run at minimum: T1 (ready),
T2 (dark), T3 (blur), T6 (tilt), plus one glare case. Record BGRA-specific observations
(colour handling, orientation, frame rate) separately — iOS uses `bgra8888`, not YUV.

### False-positive probes (the interesting tests)

| Probe | Why it matters | Expected |
|---|---|---|
| Dark, rough stone, correct focus | dark + texture can fake "blurry" | no `severeBlur` |
| Smooth marble, sharp | smooth surface has low `lapVar` | warn at most, capture allowed |
| Polished white surface, even light | bright + low detail can fake glare | no `strongGlare` |
| Diagonal 45° engraving | tilt estimator is ambiguous | no `tilted` |
| Printed page (not carved) | sanity check of the whole pipeline | `ready`, documented as out-of-scope surface |

## 5. Calibration protocol

1. Collect real captures for each class into `assets/test_images/` (5–10 per class is
   plenty; do not commit faces or personal data).
2. Run `dart run tool/calibrate.dart assets/test_images/*`.
3. Extract percentiles per class (the tool prints a CSV-ready table).
4. Choose thresholds per `docs/02-algorithms.md §11`, write them into
   `QualityProfile.stone`.
5. Re-run the unit suite (fixtures use profile defaults, so update expectations only if
   the band genuinely moved).
6. Append a **Threshold changes** row to `LOG.md` with old → new, reason, evidence.

If two classes overlap in a metric, do not invent a magic number: pick the conservative
side, record the overlap, and add it to Known Limitations.

## 6. Performance measurement

- Log every completed analysis: timestamp, ROI size, elapsed microseconds.
- Compute p50/p95 over ≥ 100 frames and report FPS as completed analyses per second.
- Targets: 3–5 FPS, p95 < 150 ms at 480 px, no visible preview stutter.
- Memory: watch `flutter run --profile` DevTools memory graph for 2 minutes; the frame
  pipeline must be flat (no growth per frame).
- Fallback order if missed: 320 px → isolate → reduce FPS.

## 7. Delivery checks

- [ ] `flutter analyze` clean
- [ ] `flutter test` green
- [ ] Manual matrix T1–T9 executed on the phone and recorded
- [ ] At least one deliberate failure recorded on video (e.g., glare or blur)
- [ ] Screen recording < 2 min: problem → instruction → correction → capture enabled
- [ ] `LOG.md` known limitations match what was actually observed

## 8. What we will not claim

- That glare detection is reflection *recognition* (it is a clipped-region heuristic).
- That blur thresholds generalize across phones (they are calibrated per profile).
- That tilt is measured against the inscription's true axis (it is image-edge based).
- That iOS is verified (it is untested until CocoaPods + device are available).
