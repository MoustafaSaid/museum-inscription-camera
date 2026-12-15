# Museum Inscription Camera — Engineering Log

> Written **during** the build, not reconstructed afterwards. Raw numbers, dead ends and
> prompt notes are the point. Template sections marked `TODO` are filled as milestones land.

## 1. Objective

Build a Flutter camera app that judges whether the live frame is suitable for
photographing a museum inscription, and tells the visitor what to change. No OCR, no
recognition, no enhancement.

## 2. Environment

| Item | Value |
|---|---|
| Flutter | 3.50.3 (stable) — upgraded from 3.44.6 on 2026-12-14 |
| Dart | 3.14.3 (was 3.12.2) |
| Device | iPhone 15 Pro Max (iPhone16,2), iOS 27.2.1 — connected 2026-12-15 |
| OS version | iOS 27.2.1 (24B156) |
| Emulator used for plumbing | Pixel_8_Pro_API_35 — keyguard wedged, see docs/00 |
| Camera plugin | `camera` 0.12.2 |
| Processing | pure Dart (no OpenCV) — see ADR-002 |

## 3. Initial assumptions

- Image quality can be judged from luma alone for this MVP.
- Auto-exposure and auto-focus stay enabled; we measure their consequences.
- 3–5 FPS analysis is enough for human-in-the-loop guidance.
- The center framing guide is an acceptable ROI proxy.
- Thresholds must be calibrated per device/profile; defaults are placeholders.

## 4. Implementation decisions

### 4.1 Camera

- **What:** official `camera` plugin, rear camera, `ResolutionPreset.medium`,
  `ImageFormatGroup.yuv420` on Android / `bgra8888` on iOS.
- **Why:** maintained by the Flutter team; CameraX/AVFoundation without custom native code.
- **Alternatives rejected:** `iris_camera` (unverified publisher, old release),
  custom MethodChannel (no P0 need), `camera_web` (no image stream).
- **Limitations:** no ISO/shutter metadata; no guaranteed manual focus/WB.
- **Gave up:** full sensor-resolution stills (the stream preset is the still size; a
  separate photo session is P2), flash control, and native per-platform tuning. Chosen
  because a single analyzer over both platforms was worth more than still quality at
  this stage.

### 4.2 Analysis engine

- Pure Dart on the luma plane. Analyzer returns `QualityMetrics`; the engine turns it
  into a verdict. See `docs/02-algorithms.md`.
- **Gave up:** OpenCV's optimised filters and (for now) any learned quality model, OCR
  text-region detection, perspective correction and multi-frame reflection tracking.
  Accepted consequence: thresholds are placeholders and can misread smooth or shiny
  surfaces; that trade was preferred to a native dependency that might not build in the
  time box.

| Metric | Algorithm | Initial threshold | Calibrated? | False positives seen |
|---|---|---|---|---|
| Exposure | 256-bin histogram | dark < 55 mean, clip > 8 % | no | none in synthetic fixtures; stone untested |
| Sharpness | Laplacian variance @480 px | reject < 15, warn < 40 | no | smooth/low-contrast surfaces read soft (flat field → `lapVar 0`) |
| Contrast | ROI std-dev | low < 18 | no | a dark stone with deep carving can land in the low band |
| Glare | clipped CC + low interior std | ratio ≥ 0.5 %, blob ≥ 0.3 % | no | a bright *textured* plaque is not flagged (tested); thin blown highlights on a shiny surface can qualify |
| Tilt | Sobel orientation, mod-90 | > 4° with R ≥ 0.3 | no | diagonal 30° structure suppressed by the 25° near-axis guard |

### 4.3 State and UI

- **Deviation from the plan:** no Cubit. The screen owns a `FramePipeline` whose
  `ValueNotifier<LiveQuality?>` drives the overlay, and `dispose()` tears down the
  pipeline and the controller. The planned Cubit added a layer without adding behaviour
  at this size; the state machine (starting / ready / denied / error) lives in the widget.
- Generation counter drops results computed before a stream restart.
- One primary message + one secondary; capture requires 3 consecutive good frames and
  no blocking warning.
- **Gave up:** Cubit/BLoC (the dependency remains in `pubspec.yaml` for a later P1, but
  is unused in P0), per-frame widget rebuilds, and a separate state class per screen.
  Keeping the pipeline in the screen made the hot path easy to audit; the cost is that
  the state machine is tested through widget tests rather than pure bloc tests.

## 5. Experiments

### Experiment 1 — First Android build failed on a full disk

- **Scenario:** `flutter build apk --debug` on a clean Flutter 3.50.3 scaffold with
  `camera 0.12.2`.
- **Expected:** debug APK in a few minutes.
- **Observed:** Gradle failed while configuring `:app` because `sdkmanager` exited 1.
  The log showed `Downloading android-ndk-r28c-darwin` at 13 %. A second attempt failed
  with dozens of `java.io.IOException: No space left on device` errors, including
  corrupted Gradle transform-cache metadata.
- **Measurements:** 437 MiB free of 460 GiB at the first failure; `sdkmanager --install
  ndk;28.2.13676358` could not even write its output. `ndk/28.2.13676358` contained only
  `.installer` (4 KB); `ndk/27.0.12077973` was complete.
- **Conclusion:** not a Flutter or camera-plugin defect. The default `flutter.ndkVersion`
  (28.2.13676358) triggers a ~2 GB download that cannot fit. Pinned the app to the
  installed NDK 27 and asked the owner to free space (≈9.8 GB after cleanup). Cascading
  errors such as `'kotlin-android' plugin requires one of the Android Gradle plugins`
  were consequences of the disk failure, not real configuration problems.

### Experiment 2 — `flutter test` appeared to hang; it was a test waiting on an unmocked plugin

- **Scenario:** `flutter test` after adding the M1 screen. No output for 5 minutes.
- **Expected:** the widget test to fail or pass within seconds.
- **Observed:** two stale `flutter test` processes had been running for 30–40 min. Re-running
  with a 45 s cap showed the test actually finished in **6.7 s** — it was the *test body*
  that never completed, not the runner. `availableCameras()` never resolved because widget
  tests have no camera plugin: unmocked platform channels are forwarded to the real
  messenger and never answer.
- **Conclusion:** widget tests must mock `plugins.flutter.io/camera`; otherwise the
  `Future` hangs and `pumpAndSettle` waits forever. The suite now mocks the channel and
  covers loading, "no camera", and denied-permission states (3 tests).

### Experiment 3 — First iOS device run: build OK, VM service unreachable

- **Scenario:** `flutter run --profile --no-resident -d <iPhone>` on iPhone 15 Pro Max
  (iOS 27.2.1) with Xcode 16.2 (iOS 18.2 SDK), phone connected wirelessly.
- **Expected:** build, install, launch, attach for logs.
- **Observed:** the iOS build succeeded in 16.4 s
  (`build/ios/iphoneos/Runner.app`, 22.6 MB). `devicectl` launched the app and two
  `Runner.app/Runner` processes stayed alive on the device. Flutter then retried the Dart
  VM service at `192.168.100.20:51xxx` 158 times with `Connection refused` and exited.
- **Measurements:** Mac `192.168.100.18/24`, phone `192.168.100.20`; no USB iPhone in
  `system_profiler`; several `utun` VPN interfaces active.
- **Conclusion:** compile/deploy is fine, including the Xcode 16.2 vs iOS 27.2.1 gap.
  The blocker is VM-service discovery over the wireless CoreDevice path (likely mDNS /
  VPN routing). Workaround for now: `flutter build ios` + `devicectl` install/launch and
  read logs via `--console`. Proper fix: connect USB for `flutter run`.

### Experiment 4 — Analyzer measurement without a camera

- **Scenario:** synthetic images through `tool/calibrate.dart` plus
  `tool/bench_analyzer.dart` (480×360, 300 runs, host JIT).
- **Observed (JIT, analyzer + engine only):** mean **3.2 ms**, p50 3.1 ms, p95 3.7 ms.
  Calibration rows behaved as designed: blurred checker `lapVar` 16 vs sharp 18 373;
  a 255 blob read `glare 7.7 %`; 8° stripes read **7.4°** with `R = 0.95`; a flat field
  reported `lapVar 0`, `R = 0.00`.
- **Conclusion:** the analysis stage is far below the 150 ms budget even in JIT, so the
  only real cost is the platform→Dart frame copy and the forced 6 FPS throttle.
  AOT numbers must still be read from the device log (`[quality] … took=…µs`).

### Experiment 5 — M4 hot-path allocation removal

- **Scenario:** `tool/bench_analyzer.dart` before/after reusing the histogram, glare mask
  and flood-fill stack inside `ImageQualityAnalyzer`, and the crop/downscale buffers inside
  `FrameConverter`.
- **Observed:** mean 3.20 → **3.13 ms**, p95 3.72 → **3.29 ms**, max 5.03 → **3.50 ms**
  (300 runs, host JIT, 480×360).
- **Conclusion:** allocation churn was a small but real tail-latency contributor. The
  remaining cost is the pixel passes themselves, so no isolate is warranted.

### Experiment 6 — Reading real numbers off the phone without a debug session

- **Problem:** wireless `flutter run` cannot attach (Experiment 3), and macOS `log` has no
  `--device` flag (`log: unrecognized option`), so `debugPrint` output is unreachable.
- **Solution:** `QualitySessionLog` appends one CSV row per analyzed frame to
  `Documents/quality_session.csv`; the file is copied with
  `xcrun devicectl device copy from --domain-type appDataContainer
  --domain-identifier com.example.museumInscriptionCamera --source Documents/quality_session.csv`.
- **Observed (session A, phone aimed at a detailed surface):** 50 rows / 12.1 s = **4.12
  rows/s**; ROI **336×448** (70 % of a 480×640 `bgra8888` stream); latency p50 **18.4 ms**,
  p95 **20.9 ms**; `lapVar` p05 10.5 / p50 59.0 / p95 250.7; 27 verdicts `ready`, capture
  enabled, streak reached 8; one `severeBlur` + `tooDark` on the first dark frame.
- **Observed (session B, phone flat/dark):** 75 rows, `lapVar` 0.7, `std` 0.4 → every frame
  `severeBlur`, capture never enabled. Latency p50 10.2 ms.
- **Correctness checks that passed:** no false `tilted` (all rows with `R ≥ 0.3` had
  `deviation > 25°` or `edgeSupport < 0.02`); `blurry` appeared at `lapVar 28` and capture
  resumed at `lapVar 54`.
- **Bug found by the data:** the sub-score fallback was reported as `lowContrast` even when
  `std` was healthy. Added `notReady` ("Hold steady — the frame is not clear enough yet").
- **Conclusion:** the gate works on hardware, the 5 FPS ceiling holds, and 480 px is
  affordable (≈ 10–20 ms AOT). It is still **not calibrated on an inscription** — the
  sessions show whatever the phone was pointed at.

### Experiment 7 — 720p session, and the priority inversion it exposed

- **Change:** stream preset `medium` (480×640) → `high` (720×1280 portrait) so the still is
  usable; ROI is now 270×480 after the 480 px downscale.
- **Observed:** 75 rows / 17.3 s = **4.34 rows/s**; latency p50 **13.0 ms**, p95
  **14.6 ms** (slightly *below* the 480p session, because the ROI has fewer pixels after
  downscale). Verdicts: 65 `ready`, 9 `dark`, 1 `severeBlur`.
- **Bug found:** in the earlier 480p session a frame with `lapVar 21` (soft) and 24° tilt
  reported `tilted`, because all hard rejects were checked before any warning. The
  visitor would have been told to square up a smeared frame. The engine now selects the
  headline from one interleaved priority list (`severeBlur → blurry → exposure → glare →
  tilt → contrast`), while capture gating still uses hard rejects plus blocking warnings.
- **After the fix:** zero `tilted` verdicts in the 720p session, and the soft frames read
  `severeBlur` / `blurry` as they should.

### Experiment 8 — Getting Android to build and run: three separate obstacles

1. **`:jni` wanted NDK 28.2.** `path_provider_android` pulls in `:jni`, whose Gradle
   script sets `ndkVersion = flutter.ndkVersion` (28.2.13676358). That directory held only
   `.installer` (a half-finished download from Experiment 1), so configuration failed with
   `[CXX1101] NDK at …/28.2.13676358 did not have a source.properties file`. Pinning only
   `:app` was not enough. The first version of the fix — a second `subprojects {}` block —
   failed with `Cannot run Project.afterEvaluate(Action) when the project is already
   evaluated`, because the existing block calls `evaluationDependsOn(":app")` and so
   evaluates `:app` immediately. Moving the override before `evaluationDependsOn(":app")`
   inside the same block fixed it.
2. **Stale Gradle lock after the disk-full crash.** `Could not create service of type
   ExecutionHistoryStore … already been locked by this process`. Killing the daemon and
   deleting `android/.gradle` cleared it.
3. **Release lint crashes on AGP 9.3.1.** `lintVitalAnalyzeRelease` for
   `camera_android_camerax` dies with `NoSuchMethodError: java.util.List.removeLast` in
   `CommentDetector` while parsing generated `AnalyzerProxyApi.java`. This is a tooling
   bug in a dependency's generated source, not in our code; release lint is disabled in
   `android/app/build.gradle.kts` with a comment, and `flutter analyze` + tests still gate
   Dart changes.

**Observed:**

- **Release APK** (16.8 MB, arm64): installs and runs on the Pixel 8 Pro API 35 emulator
  (arm64 host). Log: `[camera] frame format: yuv420 · 1280×720 · 3 planes` (strides
  1280/640/640), `[quality] #1 480x270 mean=87 p95=127 clipHi=0.0% lapVar=431 std=32
  glare=0.0% tilt=0.3°/0.77 ready score=84 capture=yes took=17362µs`. No crash.
  Release is not debuggable, so `run-as` cannot pull the CSV.
- **Debug APK** (earlier session): `yuv420 · 640×480 · 3 planes` (strides 640/320/320),
  ROI 448×336, first-frame line `ready score=94 took=649259µs` (debug JIT warm-up).
- **Profile APK** (65.2 MB) builds, but on the emulator its runtime was unreliable: the
  first launch died with `IllegalArgumentException: Unsupported value:
  'androidx.camera.lifecycle.ProcessCameraProvider'` from the camera plugin's Pigeon
  codec, and a later launch never produced a camera frame and wedged the emulator
  (`adb screencap` hung). Not diagnosed; could not be checked on a real Android handset
  because none is attached.
- **Disk pressure** remained part of every build: at one point 270 MiB free and the release
  build failed with `No space left on device`; `build/`, `~/.gradle/caches/transforms-4`
  and Xcode `ModuleCache.noindex` were removed to recover ~3.7 GB.

**Conclusion:** Android compiles in debug/release/profile, and release runs end-to-end on
the emulator with the same analyzer as iOS. No Android AOT latency on real hardware is
claimed; the 17 ms figure is an emulator on a desktop CPU with a synthetic camera.

### Experiment 9 — Re-verification of the final build on the iPhone (delivery window)

- **Scenario:** fresh install of the final profile build (`8de6eda` code) launched via
  `devicectl`; 50-frame session written to `Documents/quality_session.csv` and pulled.
- **Observed:** 50 rows / 11.4 s = **4.37 rows/s**; ROI **270×480**; latency p50 **13.3 ms**,
  p95 **15.5 ms**. Verdicts: 17 `ready`, 16 `severeBlur`, 5 `dark`, 3 `blurry`, 5
  `slightTilt`. Capture enabled on 22 frames; max streak 8.
- **Gate consistency check:** every `ready` frame allowed capture; all 5 non-ready frames
  with capture enabled are `slightTilt` (advisory by design, scores 83–96). No `tilted`
  headline appeared in this sample.
- **Conclusion:** the same behaviour measured in Experiment 7 persists on a fresh
  install. This is still not an inscription test — the phone was aimed at whatever was
  in front of it.

### Experiment 10 — Phone screen recording of the final build (delivery window)

- **Scenario:** owner recorded the iPhone screen (1290×2796 HEVC, 108.5 s, silent) and
  uploaded it to Google Drive; the file was transcoded to `docs/media/demo.mp4`
  (720×1560 H.264, 16.6 MB) for the repository.
- **Observed in the recording:** live preview of an embossed coin / printed banknote /
  coffee glass; guidance cycles `Ready — hold still.` (score 90–94, streak ≥ 3/3,
  capture enabled) → `Hold still — the inscription is out of focus.` with capture
  disabled (`Hold steady · 0/3`) → `Square up the camera with the text.` (tilt advisory,
  capture still enabled) → recovery to `Ready`. The debug panel was visible for the
  whole clip (`720×1280` 1-plane BGRA, ~30 fps pill). **No shutter tap is visible** — the
  clip ends on `Ready`; capture itself is covered by unit tests, not by this video.
- **Conclusion:** the recording is an on-device demonstration, not a T1–T9 validation.
  The surfaces are embossed/printed subjects, not museum stone; thresholds remain
  placeholder values until calibrated on stone under museum light.

### Threshold changes

| Date | Threshold | Old → new | Evidence | Side effect |
|---|---|---|---|---|
| 2026-12-15 | `minScore` | 65 → 70 | At 65 a frame with `lapVar 30` scored 72 and would have unlocked the shutter while the UI said "out of focus" | Slightly stricter; the streak still governs arming |
| 2026-12-15 | Capture gate | score only → score **and** no blocking warning | Same contradiction: guidance said "hold still" while capture was enabled | Slight tilt stays advisory; soft/dark/bright/glare block |
| 2026-12-15 | Tilt hard reject | no upper bound → `< tiltMaxDeviation (25°)` | A synthetic 30° diagonal was rejected as "tilted", contradicting the near-axis guard in §6 | Diagonal decoration is never called tilted |

## 6. AI assistance

- **Prompts used:** planning/research brief (camera vs OCR framing, package selection,
  3.5 h milestone split). Full text kept with the submission notes. The prompts that
  actually drove this session are transcribed verbatim in
  [`docs/AI-PROMPTS.md`](docs/AI-PROMPTS.md).
- **Models used:** all implementation was done in OpenCode with free models only —
  DeepSeek V4.1 Flash Free performed the full implementation (owner-reported); the
  delivery session ran on Muse Ember 1.1 Free (`opencode/muse-ember-1.1-free`), also
  free. No premium models (Fable/Opus-class or paid ChatGPT models) were used; ChatGPT
  was used only for the starter planning conversation.
- **Code provenance:** no code was copied from an earlier project. Everything under
  `lib/`, `test/` and `tool/` was written in this repository for this task, except the
  `flutter create` template (`main.dart` shell, Android/iOS runner projects, launcher
  icons), which is generated boilerplate and has been modified rather than reused
  verbatim. The synthetic fixtures in `test/` and `tool/calibrate.dart` are generated at
  runtime, not copied from a dataset.
- **What the AI suggested:** pure classical CV pipeline, `camera` + `opencv_dart`,
  priority-based guidance, 3-frame stability, image ROI over full frame.
- **What I verified myself:** pub.dev SDK constraints (camera 0.12.2 needs Flutter
  ≥ 3.44 / Dart ^3.12), `camera` image-stream platform support, emulator-only vs
  device-only testing, `flutter doctor` blockers.
- **Where I disagreed:** deferred `opencv_dart` to P2 (native-asset risk > value at MVP
  scope); used pure-Dart metrics on the Y plane instead of adding a native dependency.
- **Incorrect/incomplete advice caught:**
  1. `Plane.pixelStride` does not exist in `camera` 0.12.2 — the field is `bytesPerPixel`
     (nullable, Android-only). The docs and code were corrected.
  2. The suggested capture rule (hard reject + score only) allowed capture while the UI
     displayed "out of focus"; fixed by treating visible warnings as blocking and raising
     `minScore` to 70.
  3. The tilt hard-reject was missing the near-axis guard from the algorithm spec, so a
     genuinely diagonal decoration was reported as tilted.
  4. A widget test that calls `availableCameras()` hangs forever without a mocked
     platform channel — the "flutter test hangs" symptom was a test bug, not tooling.

## 7. Performance

| Metric | Target | Measured |
|---|---|---|
| Analysis rate | 3–5 FPS | **4.1–4.3 FPS** on the iPhone (session log, 5 FPS ceiling) |
| Latency p50 / p95 | < 150 ms | iPhone AOT at 720p: **13.0 / 14.6 ms**. At 480p: 18.4 / 20.9 ms (detailed), 10.2 / 11.2 ms (flat). Host JIT: 3.1 / 3.3 ms |
| Source frame | — | iOS `bgra8888` **720×1280** (`ResolutionPreset.high`); Android emulator `yuv420` **1280×720** (release) and **640×480** (debug) |
| ROI / analysis size | ≤ 480 px long edge | iOS **270×480**, Android emulator **480×270** (70 % center crop) |
| Android emulator, release AOT | — | first-frame analysis 17.4 ms, `ready score=84` (desktop CPU, synthetic camera; **not** a handset number) |
| Dropped frames | not queued | frames inside the 200 ms window are counted and discarded |
| Memory | flat over 2 min | not measured (no `--console`/VM service); 75-frame session showed no latency drift |

## 8. Known limitations

- **Glare vs bright surface:** single-frame heuristic; a polished white surface can be
  misread. Phrased as "possible reflection".
- **Blur threshold is surface- and scale-dependent:** conservative severe band; smooth
  marble may warn without being out of focus.
- **Tilt:** measures dominant image edges, not the artifact's true axis; diagonal
  structures are deliberately not flagged.
- **No perspective correction / no ROI detection:** the center guide is a proxy.
- **No white-balance judgment:** wrong colour cast is observable but not scored.
- **Emulator camera is synthetic:** calibration only on the physical phone.
- **iOS partially verified:** builds, installs and launches on the physical iPhone via
  `devicectl`; wireless `flutter run` cannot attach a debug session (see §5), so the
  on-screen result still needs a manual hardware pass.
- **No manual ISO/shutter:** plugin does not expose it consistently.

## 9. Future improvements

1. ROI detection (OCR/text-region) instead of a fixed center guide.
2. Temporal evidence: reflection moves when the phone moves; surface detail does not.
3. Local-contrast tiling for small inscriptions on large surfaces.
4. Adaptive thresholds from device + resolution + profile.
5. Native CameraX/AVFoundation metadata and optional manual focus/exposure.
6. GPU/isolate pipeline if analysis resolution grows.

## 10. Final status

- **Works:** pure-Dart analyzer and decision engine (54 tests); live preview, framing
  guide, one-instruction guidance, five indicators and the 3-frame capture gate on iOS;
  on-phone demo recorded (`docs/media/demo.mp4`, 108 s: `Ready` → blur refusal → tilt
  advisory → recovery; no shutter tap shown); Android release APK builds and runs on the
  emulator (`yuv420` 720p, ROI 480×270); Android debug/profile APKs build; iOS profile
  build installs and launches on the iPhone.
- **Partially works:** on-device tuning — real latency, frame size, rate and verdicts are
  now recorded from the phone (session CSV), and the demo was filmed on embossed/printed
  subjects (coin, banknote) and glass, but thresholds are still the uncalibrated defaults
  and the formal T1–T9 matrix is unrun.
- **Doesn't work:** `flutter run` (debug or profile) over the wireless link (VM service
  unreachable); Android profile builds crashed or stalled on the emulator (release works,
  no handset to check); no Android handset attached; saved captures go to the app's
  temporary directory, not the photo library.
- **Would do next with more time:** USB debugging session for hot reload and device
  latency/memory numbers; Android handset run; calibrate from real stone under museum
  light; save to the photo library; P2 reflection temporal evidence and local-contrast
  tiling.

## 11. Time accounting

The budget in `PLAN.md §6` was 3 h 20 m from M0 sign-off, hard stop 3 h 30 m. There was
no stopwatch; the numbers below are reconstructed from commit timestamps and the
experiments above, and should be read as ±15 m.

| Block | Actual | Forced by tooling | Genuine work |
|---|---|---|---|
| M0 scaffold | 8 m | — | 8 m |
| M1 camera, preview, lifecycle | 40 m | 10 m (wireless deploy experiments) | 30 m |
| M2 analyzer, metrics, tests, tools | 2 h | 10 m (`flutter test` false hang) | 1 h 50 m |
| iOS first run + VM-service dead end + doc | 25 m | 25 m | — |
| M3 decision engine + guidance UI | 55 m | — | 55 m |
| M4 hardening + benchmark | 25 m | — | 25 m |
| ROI/`notReady`/priority fixes | 15 m | 8 m (no hot reload → full redeploys) | 7 m |
| Session CSV + four device sessions | 15 m | 8 m (no debug session) | 7 m |
| Android `:jni` NDK + disk | 15 m | 15 m | — |
| **Total** | **≈ 4 h 45 m** | **≈ 1 h 15 m** | **≈ 3 h 30 m** |

**Verdict:** even if every build and deploy had worked first time, the work is **≈ 3 h 35 m**
— roughly 15 m over budget, not under it. The tooling waste (~50–70 m of the 75 m above
that sits inside the active window) is real but secondary; the budget was broken by the
M2 estimate (70 m planned, ~1 h 50 m actual) and by M5 validation (40 m planned, ~30 m
spent and still incomplete). The wireless VM-service failure also taxed every later
iteration because it removed hot reload and device logs.

## 12. Submission map

Commit history of this delivery repository starts at **13:18 on 2026-12-15**; earlier
exploration from the 3 h 20 m build is summarised in §5 (Experiments 1–7).

| Deliverable | Where |
|---|---|
| 1. Git repository | [github.com/MoustafaSaid/museum-inscription-camera](https://github.com/MoustafaSaid/museum-inscription-camera) (public) |
| 2. `LOG.md` | this file — experiments 1–10 in order, measurements in §5 and §7, decisions in §4, dead ends in §5, gaps in §8, next steps in §9 |
| 3. AI chat history / key prompts | [`docs/AI-PROMPTS.md`](docs/AI-PROMPTS.md), verbatim prompts from the build session plus the starter ChatGPT share link |
| 4. Screen recording (< 2 min) of the app on the phone | [`docs/media/demo.mp4`](docs/media/demo.mp4) (108 s, iPhone screen, original uploaded to Google Drive by the owner); shot list in [`docs/RECORDING.md`](docs/RECORDING.md) |
| Acceptance criteria | [`docs/ACCEPTANCE.md`](docs/ACCEPTANCE.md) — each `PLAN.md §3–§4` criterion mapped to evidence or an honest gap |

Reproduction: `flutter pub get`, `flutter test`, `flutter run -d <device>`. On-device
measurements are regenerated by the session CSV (see `docs/03-testing.md`).
