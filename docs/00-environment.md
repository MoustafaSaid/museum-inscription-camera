# Environment Baseline

Verified on **2026-12-14** (macOS 15.3.1, arm64) before starting the build clock.
This file is the reference for reproducing or debugging the setup.

## 1. Toolchain

| Tool | Value | Notes |
|---|---|---|
| Flutter | 3.44.6 → **3.50.3** (verified) | channel `stable`; 3.50.3 released 2026-12-10 |
| Dart | 3.12.2 → **3.14.3** (verified) | not upgraded separately: Dart ships with Flutter |
| Xcode | 16.2 (16C5032a) | iOS/macOS builds only |
| CocoaPods | **not installed** | blocks iOS plugin builds |
| Android SDK | 35.0.0 (platform android-36) | `sdkmanager` present |
| JDK | 17 (Android Studio bundled JBR) | used by Gradle |
| Emulators | Pixel 8 Pro API 35, Medium Phone API 30, Medium Tablet API 35, iOS Simulator | available |
| Physical devices | **none attached** during setup | see §4 |

Path notes:

- Flutter SDK: `/Users/moustafa/development/flutter` (git clone, channel `stable`).
- Android SDK: `/Users/moustafa/Library/Android/sdk`.

### Upgrade record

The installed SDK was 3.44.6 with the `stable` branch 67 commits ahead / 3013 commits
behind upstream. A trivial machine-generated change to the SDK's own `pubspec.lock`
(`objective_c` 9.2.3 → 9.3.0) would have blocked `git pull`, so it was stashed, not
discarded:

**Result:** upgrade completed successfully on 2026-12-14. `flutter --version` reports
`Flutter 3.50.3 • stable • revision 493b58a7f9 • Dart 3.14.3 • DevTools 2.61.0`.
Engine artifacts were re-precached for Android during the upgrade.

One follow-up: Flutter 3.50 is newer than the SDK level the package matrix was checked
against. Re-run `flutter pub get` at M0 and confirm the resolved `camera_android_camerax`
version still builds — if a plugin lags behind the framework, pin Flutter back before
changing the app design.


```bash
git -C /Users/moustafa/development/flutter stash list
# stash@{0}: On stable: opencode: pre-upgrade pubspec.lock bump
```

Rollback options, in order of preference:

1. `flutter downgrade` (returns to the previous stable version recorded by the tool).
2. `git -C /Users/moustafa/development/flutter checkout 3.44.6 && flutter precache`.
3. `git -C /Users/moustafa/development/flutter stash pop` to restore the lock tweak.

## 2. `flutter doctor` status at baseline

```
[✓] Flutter 3.44.6 (stable, macOS arm64)
[!] Android toolchain  — some Android licences not accepted
[!] Xcode 16.2          — CocoaPods not installed
[✓] Chrome
[✓] Connected devices   — macOS desktop, Chrome only
[✓] Network resources
```

## 3. Package compatibility (queried from pub.dev API, 2026-12-14)

| Package | Latest | SDK / Flutter constraint | Decision |
|---|---|---|---|
| `camera` | **0.12.2** | Dart `^3.12.0`, Flutter `>=3.44.0` | **Use.** Satisfied by both old and new SDK. Wraps CameraX (Android) / AVFoundation (iOS). |
| `opencv_dart` | 2.3.3 | Dart `>=3.10.0 <4`, Flutter `>=3.38.1` | **Defer** (ADR-002). Native assets via `dartcv4`; build-time risk inside the budget. |
| `image` | 4.13.1 | Dart `^3.0.0` | `dev_dependency` only, for the offline calibration harness. |
| `permission_handler` | 13.1.1 | Dart `^3.12.0`, Flutter `>=3.44.0` | **Not needed.** The `camera` plugin triggers the OS prompt. Add only if we want a curated "permission permanently denied → open settings" flow. |
| `iris_camera` | 1.0.6 (2025-12) | Dart `>=3.3.0`, Flutter `>=3.19.0` | **Rejected.** Advanced ISO/WB/BGRA exposure is attractive, but unverified publisher + old release + low adoption is unacceptable as a primary dependency in a timed assessment. |

Platform support warning: the `camera` plugin's **image stream is not supported on
web**, and desktop support is limited. The core feature therefore cannot be exercised
in Chrome or on macOS. Development happens on the Android emulator; acceptance happens
on a physical phone.

### Flutter 3.50 template change

`flutter create` in 3.50.3 imports `package:material_ui/material_ui.dart` and adds
`material_ui: ^1.1.0` to `pubspec.yaml`. `package:flutter/material.dart` still exists but
is `@Deprecated` since 3.47. App code therefore imports `material_ui`; the camera,
bloc and test packages are unaffected. Do not "fix" the template back to the old import.

## 4. Blockers and owners

| # | Blocker | Effect | Fix | Owner |
|---|---|---|---|---|
| 1 | Android licences not accepted (doctor warning) | Did not block the M0 build: Build-Tools 36 installed and the APK built | Run `flutter doctor --android-licenses` only if a future build refuses a package | Machine owner (low risk) |
| 2 | CocoaPods missing | **Not blocking:** `camera_avfoundation` 0.11.1 ships Swift Package Manager support, enabled by default in Flutter 3.50 | No action needed unless a future plugin is CocoaPods-only | Machine owner |
| 3 | Android handset not attached; iPhone connected | Android M5 rows blocked; iOS can be validated on real hardware | iPhone 15 Pro Max (iOS 27.2.1) connected 2026-12-15. Connect an Android phone for T1–T9 | Machine owner |
| 4 | Emulator camera is a virtual scene | Good for plumbing, useless for calibration | Do not record calibration numbers from the emulator | Build agent |
| 5 | Disk was 100 % full (≈1 GB free of 460 GB) | NDK 28 auto-install died; builds failed with `ENOSPC` | **Resolved 2026-12-14:** owner freed space (≈9.8 GB). Keep ≥ 10 GB headroom | Machine owner |
| 6 | Xcode 16.2 (iOS 18.2 SDK) vs iPhone on iOS 27.2.1 | Device deployment may be rejected or stall; Simulator is iOS 18.2 | Update Xcode if the build fails on OS compatibility (needs ≥ 30 GB free; ~7 GB available) | Machine owner |

Device status check (2026-12-15): `developerModeStatus: enabled`,
`ddiServicesAvailable: true`, `bootState: booted` — the phone itself is ready; the
question is whether Xcode 16.2 can deploy to a much newer iOS.

Workaround still applied at M0: `android/app/build.gradle.kts` pins
`ndkVersion = "27.0.12077973"` (already installed) instead of `flutter.ndkVersion`
(28.2.13676358), which auto-downloads ~2 GB. Revert the pin once the NDK 28 install is
confirmed safe, and re-test the build.

The remaining owner action is an Android handset for T1–T9. CocoaPods is not required:
the only iOS plugin resolves through Swift Package Manager. The iPhone is connected and
developer-ready; the open question is whether Xcode 16.2 can deploy to iOS 27.2.1.

iOS specifics: the image stream requires real camera hardware, so the iOS Simulator can
validate layout and permissions UI but **not** the analyzer. Android emulator frames come
from a synthetic scene — good for plumbing, not for calibration.

Emulator note (2026-12-14): the `Pixel_8_Pro_API_35` AVD boots into a keyguard state
where `NotificationShade` keeps window focus and launcher activities cannot resolve
(`Activity class ... does not exist`), even after `adb reboot` and `wm dismiss-keyguard`.
The APK installs and the package/activity are registered, so this is an AVD fault, not an
app fault. A physical Android phone is the reliable path.

## 5. Local shell note

On this machine, non-interactive shells start with a minimal `PATH`
(`~/.local/bin:~/development/flutter/bin`), which breaks `#!/usr/bin/env bash` inside
the Flutter/Dart launchers. Commands must be prefixed with:

```bash
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:$PATH"
```

This is a local quirk, not a project requirement.
