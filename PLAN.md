# Museum Inscription Camera — Implementation Plan

> **Status:** v1, ready to build · **Date:** 2026-12-14
> **Budget:** 3 h 20 m of build time, hard stop at 3 h 30 m.
> **Product:** a real-time *image-quality assistant* for photographing museum inscriptions.

---

## 1. Objective

Build a Flutter application that uses the live camera stream to tell a museum visitor
whether the **current frame is suitable for capturing an inscription**, and what to
physically change if it is not.

The system evaluates the photograph, not the camera's automatic settings. It never
needs to read the inscription.

**Core loop**

```
camera preview ──► throttled frame sampling ──► image-quality metrics
                                                      │
                                                      ▼
                                          priority-based decision engine
                                                      │
                                                      ▼
                                        one primary instruction + capture gate
```

## 2. Non-goals (explicit)

- No OCR and no "what does it say" transcription.
- No automatic material classification, no ML image-quality model.
- No automatic image enhancement or filters. We judge the original photograph.
- No backend, no network calls, no cloud inference.
- No custom Kotlin/Swift in the MVP. The official `camera` plugin already wraps
  CameraX and AVFoundation; we only add native code if a P0 requirement fails.
- No promise of universal thresholds. Every constant is calibrated on hardware and
  every known failure mode is documented in `LOG.md`.

## 3. Definition of done

1. Live preview plus live quality analysis runs on a **physical Android phone**
   (iOS is a stretch goal, see ADR-008).
2. The UI shows **one primary problem and one instruction**, never a wall of warnings.
3. The capture button is **disabled on a severe defect** and **enables only after
   three consecutive good frames**.
4. The seven target problems are addressed at the stated scope below.
5. `flutter analyze` is clean, unit tests pass, and the demo is recorded (< 2 min).
6. `LOG.md` contains real measured numbers, false positives found, and the
   calibration method — not just "implemented blur detection".

## 4. Scope

| Priority | Feature | Acceptance criterion |
|---|---|---|
| **P0** | Live preview + image stream on device | Preview renders; frames arrive with logged format/dimensions |
| **P0** | Frame throttling + overlap guard | Analysis runs at 3–5 FPS; one analysis in flight; stale results dropped |
| **P0** | Brightness / exposure clipping | Flags underexposed and clipped-highlight frames on synthetic + real input |
| **P0** | Sharpness (blur) | Flags deliberately blurred frames; does not flag a sharp textured frame |
| **P0** | Priority decision engine | Exactly one primary issue; severe defects override the aggregate score |
| **P0** | Capture gating with hysteresis | Disabled on severe issue; enabled after 3 consecutive good frames |
| **P1** | Contrast | Flags flat, low-contrast engraving surfaces; tuned via calibration run |
| **P1** | Glare / reflection heuristic | Flags large clipped bright regions overlapping the ROI with lost local detail |
| **P1** | Tilt estimation | Reports apparent deviation from horizontal/vertical with a confidence guard |
| **P1** | User guidance + indicators | Each issue maps to one actionable sentence in plain language |
| **P1** | Offline calibration harness | `tool/calibrate.dart` prints a metrics table for saved test images |
| **P2** | Material profiles (glass, metal, manuscript) | Configurable, only glass profiled if time remains after M5 |
| **P2** | OpenCV adapter (`opencv_dart`) | Only if M2 lands early and > 25 min remain (ADR-002) |
| **P1** | iOS build + device validation | iOS target compiles; preview/stream verified on an iPhone (Simulator cannot supply camera frames) |
| **Out** | OCR, perspective correction, manual ISO/shutter, auto-enhancement, GPU pipeline | Documented as future work |

## 5. Architectural decisions (ADR summary)

| ID | Decision | Rationale |
|---|---|---|
| ADR-001 | Flutter-first with the official `camera` plugin; no custom native layer | The plugin already owns CameraX/AVFoundation integration, lifecycle, focus/exposure modes. Native work buys metadata we explicitly do not need. |
| ADR-002 | The P0 analysis engine is **pure Dart on the luma plane**; `opencv_dart` is opt-in, timeboxed | Camera frames already give us luminance. Adding native-asset OpenCV inside a 3.5 h window is the highest-risk dependency for the lowest incremental value at MVP scope. Every P0 metric is implementable in a few dozen lines and is unit-testable off-device. |
| ADR-003 | ROI = the user-aligned **center framing guide (~70 %)**, not detected text | Cheap, honest, and avoids OCR/segmentation. The guide makes the visitor responsible for framing; we score the region they intend to capture. |
| ADR-004 | Thresholds live in a `QualityProfile` config and are marked `CALIBRATE` | Laplacian variance, brightness and glare ratios are resolution-, surface- and device-dependent. Hardcoding "100 = sharp" would be pseudo-science. |
| ADR-005 | Hard rejects override the aggregate score | A high mean score must never hide one fatal defect (blur, clipping, glare over the inscription). |
| ADR-006 | Capture gating uses temporal hysteresis | Prevents the button from flickering between enabled/disabled on noisy frame-to-frame metrics. |
| ADR-007 | Flash is never enabled automatically; no digital enhancement | Museum rules and glass reflections. We advise moving instead. |
| ADR-008 | **Android and iOS are both targets**; Android is validated first because the build machine is ready for it | Owner requirement. iOS shares the same Dart code; only the build/validation path differs. iOS needs CocoaPods (or SPM plugin support) and a physical iPhone — the iOS Simulator provides no camera stream. |

## 6. Milestones and schedule

| ID | Milestone | Time | Exit criteria | Doc |
|---|---|---|---|---|
| M0 | Baseline, scaffold, permissions | 8 m | App builds and runs; `flutter test` green | [M0](docs/milestones/M0-baseline.md) |
| M1 | Live camera + frame stream | 12 m | Preview on device; frame format/dimensions logged; lifecycle safe | [M1](docs/milestones/M1-camera.md) |
| M2 | Quality analyzer | 70 m | Brightness (15), sharpness (20), contrast (15), glare (15), tilt (5) each measured and unit-tested | [M2](docs/milestones/M2-analysis.md) |
| M3 | Decision engine + UI | 50 m | One primary issue + instruction; capture gate with 3-frame streak | [M3](docs/milestones/M3-decision-ui.md) |
| M4 | Performance, lifecycle, hardening | 20 m | 3–5 FPS, no queue growth, no stale overwrite, safe background/foreground | [M4](docs/milestones/M4-hardening.md) |
| M5 | Physical validation + delivery | 40 m | Test matrix T1–T9 recorded; measurements in `LOG.md`; recording done | [M5](docs/milestones/M5-validation.md) |

Clock starts at M0 sign-off (environment pre-work is already done and is not charged
to the build budget). The 10 minutes between 3:20 and the 3:30 hard stop are a reserved
buffer — not extra scope.

## 7. Quality policy (contract between analyzer and UI)

### 7.1 Issue priority

The engine returns **one** primary issue, plus at most one secondary warning:

| Rank | Issue | User-facing meaning |
|---|---|---|
| 0 | `frameUnavailable` | Camera not ready — nothing to judge |
| 1 | `severeBlur` | Cannot see the engraving detail |
| 2 | `tooDark` / `overexposed` | Exposure is beyond recovery |
| 3 | `strongGlare` | A reflection is covering the inscription |
| 4 | `tilted` | Camera is not square to the text |
| 5 | `lowContrast` | Engraving does not separate from the surface |
| 6 | `ready` | Hold still and capture |

Ranking is a starting policy, not photographic law. It is recorded as tunable in
`QualityProfile`.

### 7.2 Score (advisory, never sufficient alone)

```
Q = 0.35·S + 0.20·E + 0.20·C + 0.15·G + 0.10·A        (each normalized 0–100)

S sharpness · E exposure · C contrast · G glare (100 = no glare) · A alignment
```

`canCapture = no hard reject  AND  Q ≥ profile.minScore  AND  goodStreak ≥ 3`

A visible warning (soft, dark, bright, possible glare) also keeps the shutter closed:
showing "out of focus" next to an enabled capture button would contradict the
instruction. Slight tilt stays advisory — it is corrected naturally when re-framing.

### 7.3 Placeholder thresholds (must be calibrated)

| Metric | Initial value | Status |
|---|---|---|
| Mean luma (0–255) for too-dark | < 55, or p95 < 90 | CALIBRATE |
| Highlight clip ratio (> 250) | > 8 % | CALIBRATE |
| Laplacian variance at 480 px width | < 40 | CALIBRATE |
| ROI luminance std-dev for low contrast | < 18 | CALIBRATE |
| Glare blob ≥ 0.3 % of ROI and ratio ≥ 0.5 % | yes | CALIBRATE |
| Tilt deviation | > 4° | CALIBRATE |
| Minimum overall score | 70 | CALIBRATE (raised from 65, see `LOG.md`)|

The calibration procedure and the synthetic unit-test fixtures are specified in
[`docs/03-testing.md`](docs/03-testing.md). The measured numbers go into `LOG.md`.

## 8. Performance budget

| Target | Value | Measurement method |
|---|---|---|
| Analysis rate | 3–5 FPS | Rolling count of completed analyses per second |
| Analysis latency | < 150 ms per frame @ 480 px longest edge | In-app stopwatch, logged p50/p95 |
| UI | No visible preview stutter | Manual observation + Flutter frame timings |
| Memory | No growing frame queue | One in-flight analysis, no buffering |
| Capture | 3 consecutive good frames | Streak counter exposed in debug overlay |

If latency is exceeded: first drop analysis width to 320 px, then move the analyzer to
an isolate. Both are documented fallbacks, not pre-emptive complexity.

## 9. Risk register

| ID | Risk | Impact | Mitigation / trigger |
|---|---|---|---|
| R1 | No physical phone attached right now | Blocks M5 and the core acceptance claim | Develop on the Android emulator; request the phone before M5. Emulator camera is synthetic and cannot satisfy the "real carved surface" test. |
| R2 | Android SDK licences not accepted | `flutter run` fails | Owner runs `flutter doctor --android-licenses` once (owner action, not automated) |
| R3 | CocoaPods missing | iOS build impossible | iOS stays P2; install CocoaPods before attempting |
| R4 | YUV/BGRA plane indexing bugs (striding) | Garbage metrics, striped images | Respect `bytesPerRow`/`pixelStride`; unit-test converter with synthetic planes; debug overlay |
| R5 | Laplacian variance is not a universal blur metric | False blur on smooth stone / dark texture | Fixed analysis width, ROI-only measurement, profile calibration, documented failure mode |
| R6 | Bright stone misread as glare | False glare warnings | Require size + clipping + local-detail loss + ROI overlap; never flag bare white texture alone |
| R7 | Main-isolate jank | Dropped preview frames | Measure first; 320 px then isolate fallback |
| R8 | Flutter SDK upgrade affects other projects | Build breakage elsewhere | Upgrade is explicit and reproducible; rollback path recorded in `docs/00-environment.md` |
| R9 | Time overrun while tuning thresholds | Missed delivery | Timebox rule below; ship calibrated-but-conservative defaults with documented gaps |
| R10 | Xcode 16.2 ships the iOS 18.2 SDK, but the test iPhone runs iOS 27.2.1 | Device deployment may be refused or hang; iOS validation blocked | Try the build with verbose logs; if Xcode rejects the OS, install a current Xcode (needs ≥ 30 GB free — disk is at ~7 GB). Android remains the fallback validation platform. |

## 10. Rules of engagement

1. **Hard stop at 3:30.** At 3:20, feature work stops; only packaging, log and recording remain.
2. **10-minute OpenCV rule** (if ADR-002 is revisited): if `opencv_dart` does not build
   and produce one correct grayscale conversion in 10 minutes, revert and continue in pure Dart.
3. **One metric at a time.** A metric is "done" only when a unit test proves it detects
   the synthetic defect and a debug log shows a plausible number.
4. **No invisible work.** Every decision, threshold change and dead end goes into
   `LOG.md` while it is fresh.
5. **No unverified claims.** Anything not reproduced on the phone is labelled
   "emulator only" or "not validated" in the final status.

## 11. Deliverables

- [x] Flutter app (`lib/`), analyzer + engine separated and unit-tested
- [x] `test/` suite with synthetic fixtures, green (54 tests)
- [x] `tool/calibrate.dart` offline metrics harness
- [x] `PLAN.md`, `LOG.md`, `README.md`, `docs/`
- [x] Git history with incremental commits (from 2026-12-15 13:18)
- [x] Screen recording (< 2 min) on the phone, including a deliberate failure case (`docs/media/demo.mp4`, 108 s)
- [x] Known-limitations section, written honestly (`LOG.md §8`, `docs/ACCEPTANCE.md` gaps)

## 12. Open decisions (need owner input)

1. **Validation phones** — an Android handset and an iPhone for M5. Thresholds are
   calibrated per device; the emulator cannot supply a real camera feed, and the iOS
   Simulator supplies none at all.
2. **Deliverable file layout** — this repo is currently the project root
   (`camera_assest/`) and also holds the Flutter app.
3. **Glass profile in MVP** — default answer is no; revisit only if M3 finishes early.
