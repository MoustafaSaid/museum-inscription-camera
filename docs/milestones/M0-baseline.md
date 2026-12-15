# M0 — Baseline and scaffold

**Time box: 8 min** · Budget position 00:00–00:08

## Goal

A running Flutter app on the Android emulator, with dependencies resolved, platform
permissions declared, and a git history started. No camera work yet.

## Tasks

- [ ] Confirm the upgraded toolchain: `flutter --version` (expect 3.50.3), `dart --version`
- [ ] Scaffold in place:
      `flutter create --project-name museum_inscription_camera --org com.example --platforms=android,ios .`
- [ ] Add dependencies: `flutter pub add camera flutter_bloc`
- [ ] Add dev dependency for the offline harness: `flutter pub add dev:image`
- [ ] **Do not** add `opencv_dart` (ADR-002)
- [ ] Android: declare `<uses-permission android:name="android.permission.CAMERA"/>` and
      `<uses-feature android:name="android.hardware.camera" android:required="false"/>`
- [ ] iOS: `NSCameraUsageDescription` in `Info.plist`; confirm min iOS ≥ 13
- [ ] Check iOS tooling: `pod --version` (or confirm SPM resolves `camera_avfoundation`)
- [ ] `git init -b main`, add `.gitignore`, first commit of plan + scaffold
- [ ] Replace the counter demo with a placeholder screen
- [ ] Launch on `Pixel_8_Pro_API_35`

## Exit criteria

- [ ] App launches on the emulator without exceptions
- [ ] `flutter analyze` clean
- [ ] `flutter test` green (default test replaced or removed)
- [ ] `flutter build apk --debug` succeeds
- [ ] iOS: `flutter build ios --simulator --no-codesign` succeeds, or the exact blocker is recorded in `LOG.md`
- [ ] `git log --oneline` shows the baseline commit
- [ ] `flutter pub deps --style=compact | grep -E "camera|bloc|image"` shows resolved versions

## Fallbacks / notes

- If `flutter_bloc` cannot resolve against the current SDK, fall back to
  `ChangeNotifier` immediately and note it in `LOG.md` — do not lose time to a state
  management dependency.
- Android licence errors surface here; they are an owner action
  (`flutter doctor --android-licenses`), not a coding task.
- If the emulator is too slow, use the `Medium_Phone_API_30` AVD; do not switch to web
  (no image stream).
- If Gradle fails while configuring `:app` with `sdkmanager` exit 1, check free disk
  before anything else. NDK 28 needs ~2 GB; the machine has ~1 GB free, so this project
  pins NDK 27 (`ndkVersion = "27.0.12077973"`) until space is freed.
