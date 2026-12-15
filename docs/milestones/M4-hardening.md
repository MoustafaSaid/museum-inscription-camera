# M4 — Performance, lifecycle, hardening

**Time box: 20 min** · Budget position 02:20–02:40

## Goal

Make the analysis loop survive real use: throttled, non-overlapping, stale-safe, and
clean across lifecycle transitions.

## Tasks

- [x] `FrameScheduler` minimum interval 200 ms (5 FPS ceiling)
- [x] Single in-flight rule with `try/finally`; count dropped frames
- [x] Generation counter: discard results from older frames
- [x] Reuse `GrayFrame` buffers; no per-frame `List` allocation in hot paths
- [x] Per-frame exceptions caught and logged once, stream stays alive
- [ ] Lifecycle: pause/resume/dispose verified; streak reset on resume
      — implemented, device verification pending (wireless debug session unavailable)
- [x] State owner `dispose()` disposes the pipeline and the controller (no Cubit:
      see `LOG.md §4.3` for the deviation)
- [ ] Profile-mode run: measure FPS, p50/p95 latency, memory trend — blocked by the
      wireless VM-service failure; host JIT recorded instead
- [x] If p95 > 150 ms: 320 px → isolate, in that order — not triggered (p95 3.3 ms JIT)

## Exit criteria

- [x] Analysis rate 3–5 FPS on the target device/emulator — enforced at 5 FPS
      (`minInterval` 200 ms); on-device confirmation pending
- [x] Latency p95 < 150 ms at 480 px — 3.3 ms JIT host; device AOT pending
- [x] Dropped-frame counter rises while busy — it never buffers (unit-tested)
- [ ] Rotate, background, resume, repeat 5× — no crash, no black preview, no leaked controller
- [ ] 2-minute profile run: flat memory, no `setState after dispose` warnings
- [ ] `flutter analyze` clean

## Explicitly out of scope

- GPU/isolate pipeline unless the latency gate fails
- Reconnection after camera hardware removal (documented limitation)
