# Acceptance criteria — evidence map

Maps every criterion in `PLAN.md §3` (definition done), `PLAN.md §4` (scope) and the
four delivery items in the brief to where it is proven in this repository. Anything not
proven is labelled a gap rather than implied.

## What to send back (brief)

| # | Deliverable | Evidence | Status |
|---|---|---|---|
| 1 | Git repository | <https://github.com/MoustafaSaid/museum-inscription-camera> (public, incremental commits from 13:18 on 2026-12-15) | ✅ |
| 2 | `LOG.md` written as you go | [`LOG.md`](../LOG.md) — experiments in order, AI/docs wrong turns in §6, measurements in §5/§7, decisions + trade-offs in §4, gaps in §8, reused code stated in §6 | ✅ |
| 3 | AI chat history / key prompts as they are | [`docs/AI-PROMPTS.md`](AI-PROMPTS.md) — user turns verbatim, starter ChatGPT share linked | ✅ |
| 4 | Screen recording < 2 min on your phone | [`docs/media/demo.mp4`](media/demo.mp4) — 108 s, iPhone screen, original in Google Drive | ✅ (no shutter tap visible, see `LOG.md` Experiment 10) |

## Definition of done (`PLAN.md §3`)

| # | Criterion | Evidence | Status |
|---|---|---|---|
| 1 | Live preview + live analysis on a **physical Android phone** (iOS stretch) | Android ran on the Pixel 8 Pro **emulator** only (LOG Experiment 8); the physical device validated is the **iPhone 15 Pro Max** (Experiments 6, 7, 9, 10) | ⚠️ Partial — platform swapped vs plan; no Android handset was attached |
| 2 | One primary problem + one instruction, never a wall of warnings | `quality_decision_engine.dart` priority list; one headline + one secondary in the UI; visible in the demo | ✅ |
| 3 | Capture disabled on severe defect; enabled only after 3 consecutive good frames | `frame_pipeline.dart` streak + engine gate; unit tests `capture streak…`, `frame_pipeline_test.dart`; demo shows `Hold steady · 0/3` → `Ready` | ✅ (streak is 3; slight tilt stays advisory by design) |
| 4 | Seven target problems addressed at stated scope | See scope table below | ✅ at P0/P1 scope; tilt/glare are heuristics, thresholds uncalibrated |
| 5 | `flutter analyze` clean, tests pass, demo < 2 min | analyze clean; **54 tests pass**; `docs/media/demo.mp4` = 108 s | ✅ |
| 6 | `LOG.md` has real numbers, false positives, calibration method | §5 Experiments 4, 6, 7, 9 (latency, verdicts, correctness checks), §8 false positives, `docs/03-testing.md` calibration protocol | ✅ numbers measured; calibration on real stone still pending |

## Scope (`PLAN.md §4`)

| Priority | Feature | Acceptance criterion | Status |
|---|---|---|---|
| P0 | Live preview + image stream | Preview renders; format/dimensions logged | ✅ iPhone `bgra8888 720×1280`; Android emulator `yuv420 1280×720` |
| P0 | Throttling + overlap guard | 3–5 FPS; one in flight; stale dropped | ✅ 4.3 analyses/s on iPhone; 200 ms throttle + generation token + in-flight guard |
| P0 | Exposure / clipping | Flags underexposed + clipped | ✅ synthetic tests + `dark` verdicts in device sessions |
| P0 | Sharpness (blur) | Flags blurred; sharp textured frame passes | ✅ `severeBlur`/`blurry` in sessions and demo; `lapVar` fixtures tested |
| P0 | Priority decision engine | Exactly one primary; severe overrides score | ✅ single interleaved priority list (Experiment 7 fix) |
| P0 | Capture gating with hysteresis | Disabled on severe; 3 good frames to arm | ✅ |
| P1 | Contrast | Flags flat low-contrast surfaces | ✅ std-dev band + tests; not yet tuned on stone |
| P1 | Glare heuristic | Flags large clipped blobs with lost detail | ✅ unit-tested; never triggered live in sessions (honest gap) |
| P1 | Tilt estimation | Deviation + confidence guard | ✅ Sobel orientation, R ≥ 0.3, < 25° near-axis guard |
| P1 | Guidance + indicators | One actionable sentence per issue | ✅ five indicators + plain-language messages |
| P1 | Calibration harness | `tool/calibrate.dart` prints metrics table | ✅ |
| P1 | iOS build + device validation | Compiles; stream verified on iPhone | ✅ built/installed/launched; wireless debug session still blocked |
| P2 | Material profiles / OpenCV | Only if time remains | ❌ deferred by ADR-002 (documented trade-off) |

## Performance budget (`PLAN.md §8`)

| Target | Measured | Status |
|---|---|---|
| 3–5 FPS analysis | 4.1–4.4 /s on iPhone (session CSV) | ✅ |
| Latency < 150 ms @ ≤480 px | iPhone p50 13.0–13.3 ms, p95 14.6–15.5 ms | ✅ |
| No growing queue | Throttle drops frames; one-error logging; no drift in 75-frame sessions | ✅ |
| Memory flat over 2 min | **Not measured** (no VM service over wireless) | ❌ gap, stated in `LOG.md §7` |

## Known gaps (not hidden)

1. No physical **Android** handset — Android evidence is emulator + builds only.
2. Formal **T1–T9** matrix on museum stone unrun; thresholds are documented placeholders.
3. **Glare** never fired on a real device yet.
4. Demo shows refusal/recovery but **not a shutter tap**.
5. Wireless `flutter run` debug session unreachable; captures save to temp dir, not the
   photo library.
