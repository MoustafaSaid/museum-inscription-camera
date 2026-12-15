# AI prompts used for this task

This file exists because the brief asks for the AI chat history, or the key prompts, *as
they are*. Turns 2–7 are reproduced verbatim, in order. Longer assistant turns are
summarised only where they produced a decision that is already recorded in `LOG.md §4`.

> Provenance note: the original task brief (objective, constraints, budget) was given in
> the same chat before this repository existed. Its exact wording was not saved to the
> repository, so it is **not** reproduced here — only the constraints it imposed are
> restated in `PLAN.md §1–§3`. The turns below are the ones that drove implementation and
> delivery.

---

## Turn 1 — scope confirmation

```text
[Original brief, condensed in PLAN.md §1–§2: build a Flutter museum-inscription camera
that judges live frame quality (exposure, blur, contrast, glare, tilt) and gates capture;
classical CV only; no OCR/ML; no auto-enhancement; iOS + Android; thresholds documented
as placeholders; 3 h 20 m budget.]
```

## Turn 2

```text
continue since m0 is done
```

## Turn 3

```text
continue
```

## Turn 4

```text
continue
```

## Turn 5

```text
how much work is still and how much time did you consumed till now since starting the work
```

## Turn 6

```text
if we removed the build on iphone wireless and just calculate the real time for developing suppose the build is run from first time
```

## Turn 7 — delivery instructions (this iteration)

```text
okay now for the next 4 h i want you to commit and push the work not on one commit but on itration with addding the log and following the next


WHAT TO SEND
1. A Git repository.
2. A LOG.md file. This is the part we read first. Write it as you go:
   • What you tried, in order, and what happened
   • Where a suggestion from an AI tool or the docs turned out wrong,
     and how you found out
   • What you measured (frame rate, false alarms, device used)
   • The decisions you made and what you gave up for each
   • What still does not work, and what you would try next
   • If you reused code from earlier work, say what
3. Your AI chat history or the key prompts for this task, as they are.
4. A screen recording, under 2 minutes, of it running on your phone.
```

---

## What each prompt changed

| Prompt | Effect |
|---|---|
| Turn 2–4 | Autonomous progression through M1–M5; no scope questions were asked, so decisions were recorded in `LOG.md §4` instead of being confirmed with the user. |
| Turn 5 | Produced the time accounting in `LOG.md §11` and exposed that the hard stop had been passed. |
| Turn 6 | Separated tooling waste from genuine development; conclusion: ~3 h 35 m of real work, i.e. the plan's M2/M5 estimates were the problem, not only the wireless debug failure. |
| Turn 7 | Drove the commit-by-iteration delivery, this file, `docs/RECORDING.md`, and the repository push. |

## Where AI/docs advice was wrong (detail lives in `LOG.md §6`)

1. `Plane.pixelStride` does not exist in `camera` 0.12.2 — the field is `bytesPerPixel`.
2. "hard reject + score" capture rule allowed capture while the UI said "out of focus".
3. The tilt hard-reject omitted the near-axis guard, so diagonal decoration was flagged.
4. A widget test calling `availableCameras()` hangs forever without a mocked platform
   channel; the "tooling hang" was a test bug.
5. `flutter.ndkVersion` (28.2) is pulled in by `jni` via `path_provider_android`, so
   pinning only `:app` to NDK 27 was not enough; the override is now applied to every
   Android module.
