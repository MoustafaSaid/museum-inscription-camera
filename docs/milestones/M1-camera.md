# M1 — Live camera and frame stream

**Time box: 12 min** · Budget position 00:08–00:20

## Goal

Camera preview on the device plus a reliable `CameraImage` callback, with the real
frame format logged. This is the riskiest 12 minutes: nothing else can be developed
without it.

## Tasks

- [ ] `CameraService`: pick the rear camera from `availableCameras()`
- [ ] `CameraController(..., ResolutionPreset.medium, enableAudio: false, imageFormatGroup: ...)`
      — `yuv420` on Android, `bgra8888` on iOS
- [ ] `initialize()` with a permission-aware error path (`CameraException` → state)
- [ ] Display `controller.value.isInitialized ? CameraPreview(controller) : ...`
- [ ] `startImageStream(onFrame)` after initialization; stop on teardown
- [ ] Log **once per session**: format group, dimensions, `planes.length`,
      `bytesPerRow`, `bytesPerPixel` (null on iOS) per plane
- [ ] `WidgetsBindingObserver`: pause → stop stream + dispose; resume → re-init
- [ ] Debug counter: frames received / second (a `ValueNotifier`, not `setState`)

## Exit criteria

- [ ] Preview is visible and not rotated/stretched on the emulator
- [ ] Log shows real format data, e.g. `yuv420 1280x720 planes=3 strides=[1,2,2] rows=[1280,640,640]`
- [ ] Frame counter shows a plausible rate (≈ 30 FPS preview, stream depends on device)
- [ ] Background → foreground returns to a working preview without restarting the app
- [ ] No exception on disposal

## Traps

| Trap | Symptom | Fix |
|---|---|---|
| `bytesPerRow` ignored | diagonal stripes, nonsense metrics | always index with row stride |
| assuming 3 planes | crash on iOS | branch on `format.group` |
| starting the stream before init | `CameraException` | await `initialize()` |
| disposing controller twice | platform exception | idempotent dispose guard |
| hot reload without re-init | black preview | restart the app, log it |

## Deliverable

A preview screen that prints truthful frame metadata. No image math yet.
