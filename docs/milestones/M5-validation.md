# M5 — Physical validation and delivery

**Time box: 40 min** · Budget position 02:40–03:20

## Goal

Prove the assistant on a real phone with a real carved or embossed surface, record the
measurements, and package the submission. Nothing in this milestone may be claimed
without evidence.

## Sub-budget

| Time | Task |
|---|---|
| 10 m | Connect phone, install build, permission + preview smoke test |
| 20 m | Run matrix T1–T9, record numbers in `LOG.md §5`, note false positives |
| 10 m | Screen recording, `LOG.md` status, `README.md`, final commit |

## Tasks

- [ ] `flutter run --release` (or `--profile`) on the Android phone; record model + OS version in `LOG.md §2`
  - partial: no Android handset; release APK ran on the Pixel 8 Pro API 35 emulator (LOG.md §5, Experiment 8)
- [x] iOS smoke test on the iPhone: preview, analysis rows and session CSV recorded
      (`LOG.md §5`, Experiment 6–7). Permission prompt not re-triggered after first grant
- [x] Confirm both platforms share one analyzer: no `Platform.isAndroid` checks inside `data/` or `domain/`
      (one format-group check in `camera_service.dart`, none in the analyzer/engine)
- [ ] Confirm the real carved/embossed subject (coin, plaque, carved wood/stone)
- [ ] Run T1–T9 from `docs/03-testing.md §4`, one row per test in `LOG.md`
- [ ] Run the false-positive probes; if any fail, record it as a limitation — do not hide it
- [ ] Recalibrate the worst-performing threshold; note old → new
- [ ] Record < 2 min: good frame → deliberate blur/glare → guidance → correction → capture enabled
- [ ] Verify recording shows the **phone screen**, not the emulator
- [ ] Fill `LOG.md` final status: works / partially / doesn't / next
- [ ] Final `flutter analyze`, `flutter test`, commit

## Exit criteria

- [ ] All nine matrix rows have measured numbers and a correctness verdict
- [ ] At least one real defect correctly detected on the phone
- [ ] At least one honest false positive or limitation recorded
- [ ] iOS status recorded as validated / build-only / blocked (never implied)
- [ ] Recording exists and is < 2 min
- [ ] Repo state is committed; `LOG.md` has no remaining `TODO` in §5–§10
- [ ] `README.md` states the status truthfully (device-validated vs emulator-only)

## Hard stop

At 3:20 the feature freeze begins. At 3:30 the work stops even if M5 is incomplete —
an incomplete but honest submission beats an unverified "finished" one.
