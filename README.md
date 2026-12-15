# Museum Inscription Camera

A real-time **image-quality assistant** for photographing museum inscriptions.

It does not read the inscription and it does not recognise objects. It answers one
question:

> Is the current camera frame good enough to capture this inscription — and if not,
> what should I change?

```
insufficient light · motion blur / soft focus · tilt and perspective
glare through glass · low stone-to-text contrast · clipping
inscription too small in frame
```

**Demo recording (108 s, on the iPhone):**
[Google Drive original](https://drive.google.com/file/d/1VEHUrqsp-_hYRuQ1j30fmwDEMdIgdiQc/view?usp=sharing)
· [copy in this repo](docs/media/demo.mp4)

**Starter planning conversation (ChatGPT):**
<https://chatgpt.com/share/6b21257e-0150-83e9-bef1-112e131aa604>

**AI models used:** all implementation work was done in **OpenCode with free models
only** — **DeepSeek V4.1 Flash Free** performed the full implementation (owner-reported);
this delivery session ran on **Muse Ember 1.1 Free** (`opencode/muse-ember-1.1-free`),
also a free model. No premium/top-tier models (e.g. Fable/Opus-class or paid ChatGPT
models) were used. The starter planning chat above was held in ChatGPT. Prompts are
transcribed in [`docs/AI-PROMPTS.md`](docs/AI-PROMPTS.md).

## Status

| Area | State |
|---|---|
| Planning and technical spec | **complete** (this repository, `docs/`) |
| Environment baseline | verified, Flutter upgraded 3.44.6 → 3.50.3 |
| App implementation | **M0–M4 complete**: preview, analyzer, decision engine, guidance, capture gate |
| iPhone measurements | 720p stream, ROI 270×480, 4.3 analyses/s, p50 13 ms / p95 15 ms |
| Tests | 54 passing (`flutter test`), `flutter analyze` clean |
| iOS build + install | verified on iPhone 15 Pro Max (iOS 27.2.1, Xcode 16.2) |
| iOS on-screen validation | partially — session CSV + on-phone demo recorded; wireless debug session cannot attach; see `LOG.md §5` |
| Android | release APK builds and runs on the Pixel 8 Pro API 35 emulator (`yuv420` 720p, ROI 480×270, 17 ms emulator AOT); profile launch was flaky on the emulator; no Android handset attached |
| Demo recording | [`docs/media/demo.mp4`](docs/media/demo.mp4) — 108 s on the iPhone (Ready → blur refusal → tilt advisory → Ready; no shutter tap) |
| Acceptance map | [`docs/ACCEPTANCE.md`](docs/ACCEPTANCE.md) — every plan criterion mapped to evidence or an honest gap |

## How it works (design intent)

```
camera preview → throttled frame (3–5 FPS)
              → luma plane → ROI from the framing guide (~70 %)
              → metrics: histogram exposure, Laplacian sharpness,
                          contrast, glare blobs, edge-orientation tilt
              → priority decision engine (one primary issue)
              → one instruction + capture gate (3 consecutive good frames)
```

- **Classical CV, no model.** Deterministic, fast, debuggable, measurable.
- **Pure Dart on the luma plane.** No OpenCV in the MVP; see ADR-002 in `PLAN.md`.
- **Judge the photograph, not the settings.** ISO/shutter/WB are not reliably exposed by
  the camera plugin, so their *consequences* are measured instead.
- **No auto-enhancement, no flash.** The app tells you how to move, then takes the photo.

## Quick start

```bash
flutter pub get
flutter test
flutter run -d <android-device-id>   # Android phone, or the emulator for plumbing
flutter run -d <ios-device-id>       # iPhone (Simulator has no camera stream)

# This machine's iPhone is wireless-only; the debug session cannot attach, so:
flutter build ios --profile
xcrun devicectl device install app --device <id> build/ios/iphoneos/Runner.app
xcrun devicectl device process launch --device <id> com.example.museumInscriptionCamera
```

**On device:** long-press the fps pill to toggle a live metrics panel (mean, p95,
clipping, Laplacian variance, std-dev, glare, tilt/confidence, score, streak, dropped
frames). It exists for calibration, not for visitors.

The image stream is not available on web or macOS, so the core feature cannot be
exercised in Chrome or as a desktop app. Android and iOS are both targets; Android is
validated first because the build machine is ready for it.

### Pre-flight (one-time, owner actions)

```bash
flutter doctor                      # expect Android toolchain ✓
flutter doctor --android-licenses   # accept SDK licences
# iOS only (P2):  brew install cocoapods
```

## Repository map

```
PLAN.md                 master plan: scope, ADRs, schedule, quality contract, risks
LOG.md                  engineering log: measurements, dead ends, limitations
docs/
  00-environment.md     verified toolchain, package matrix, blockers
  01-architecture.md    layers, file map, frame flow, state, lifecycle
  02-algorithms.md      exact metric math, thresholds, failure modes
  03-testing.md         synthetic fixtures, matrix T1–T9, calibration protocol
  AI-PROMPTS.md         key prompts from the build session, verbatim
  ACCEPTANCE.md         acceptance criteria mapped to evidence / gaps
  RECORDING.md          shot list and capture notes for the phone recording
  media/demo.mp4        108 s on-phone demo recording
  milestones/M0..M5.md  actionable runbooks with exit criteria
```

## Non-goals

OCR/transcription, material classification, ML quality models, backend inference,
manual ISO/shutter control, automatic perspective correction.

## Links

- Demo recording — Drive: <https://drive.google.com/file/d/1VEHUrqsp-_hYRuQ1j30fmwDEMdIgdiQc/view?usp=sharing>
- Demo recording — in repo: [`docs/media/demo.mp4`](docs/media/demo.mp4) (108 s)
- Starter planning chat (ChatGPT): <https://chatgpt.com/share/6b21257e-0150-83e9-bef1-112e131aa604>
- AI models used: **DeepSeek V4.1 Flash Free** (full implementation, owner-reported) and **Muse Ember 1.1 Free** (`opencode/muse-ember-1.1-free`), both free models via OpenCode; no premium models (Fable/Opus-class, paid ChatGPT) were used. ChatGPT was used only for the starter planning conversation. See [`docs/AI-PROMPTS.md`](docs/AI-PROMPTS.md).

## Known constraints

- Thresholds are **placeholders until calibrated** on the target phone. Synthetic
  fixtures only prove the math, not the museum lighting.
- Saved captures are written to the app's temporary directory; the path is shown after
  each shot. Stills are 1280×720 (the stream preset), not the sensor's full resolution —
  full-resolution capture needs a separate photo session (P2).
- Glare detection is a clipped-region heuristic, not reflection recognition.
- Blur thresholds are surface- and scale-dependent; the severe band is deliberately
  conservative.
- Emulator camera input is synthetic; only physical-device results count.
