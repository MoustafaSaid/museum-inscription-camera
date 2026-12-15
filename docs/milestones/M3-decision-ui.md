# M3 — Decision engine and UI

**Time box: 50 min** · Budget position 01:30–02:20

## Goal

Turn measurements into one sentence a museum visitor can act on, and gate the capture
button on temporal stability.

## Sub-budget

| Time | Task |
|---|---|
| 15 m | `QualityIssue`, `QualityMetrics`, `FrameQualityResult`, `QualityProfile.stone`, normalization + score + hard rejects |
| 10 m | Guidance copy + secondary-issue selection |
| 10 m | `CaptureStreak` (3 consecutive) wired into the cubit |
| 15 m | Screen: preview, framing guide, primary card, 5 indicators, capture button |

## Tasks

- [x] Priority order exactly as `PLAN.md §7.1` (frame → blur → exposure → glare → tilt → contrast → ready)
- [x] Hard-reject precedence over score; secondary issue capped at one
- [x] `QualityProfile.stone` with every threshold named, documented and marked `CALIBRATE`
- [x] `guidanceFor(issue)` returns an imperative sentence; no raw metric names in UI
- [x] Streak: `goodStreak++` / reset to 0; `canCapture = streak >= 3`
- [x] UI states: initializing, permission denied, camera error (retry), analyzing, ready
- [x] Indicators: Sharpness, Exposure, Glare, Tilt, Contrast — colour bands only
- [x] Capture actually works: `takePicture()`, save path shown in a snackbar
- [x] Disable the button while a severe issue exists, with `Semantics` label
- [x] Do **not** enable flash, filters, or auto-enhancement

## Exit criteria

- [x] Engine tests pass: severe blur beats a high score; glare + good sharpness → glare primary
- [ ] On the emulator with a synthetic defect (or injected metrics), the correct single
      message appears
- [x] Capture disabled on severe, enabled only after 3 consecutive good results
      (unit-tested in `test/quality_decision_engine_test.dart`)
- [ ] No Flutter widget overflows at 360×640; long guidance wraps
- [ ] Every UI string is plain language, ≤ 2 lines

## Copy table (draft)

| Issue | Primary message |
|---|---|
| `frameUnavailable` | Point the camera at the inscription |
| `severeBlur` | Hold still — the engraving is out of focus |
| `tooDark` | Move toward better light |
| `overexposed` | Avoid the bright light or reflection |
| `strongGlare` | Change your angle to reduce the reflection |
| `tilted` | Line the camera up with the inscription |
| `lowContrast` | Shift position so light rakes across the surface |
| `ready` | Looks good — tap to capture |

## Deliverable

A usable assistant: defect → instruction → correction → enabled capture.
