# Screen recording (< 2 minutes) — shot list and capture notes

The submission asks for a recording of the app **running on the phone**, under two
minutes. `devicectl` can install, launch and copy files, but it cannot capture the
iPhone's display, so this one recording needs a human with the device.

Target file: `docs/media/demo.mp4` (or `.mov`). Target length: **80–100 seconds**.

**Status:** recorded by the owner on the iPhone and uploaded to Google Drive
(<https://drive.google.com/file/d/1VEHUrqsp-_hYRuQ1j30fmwDEMdIgdiQc/view?usp=sharing>);
transcoded to `docs/media/demo.mp4` (108 s, 720×1560) in this repository. The clip shows
`Ready` → blur refusal → tilt advisory → recovery on a coin/banknote/glass; it does not
show a shutter tap. See `LOG.md` Experiment 10.

## Recording the phone

1. On the iPhone, add **Screen Recording** to Control Center
   (Settings → Control Center) if it is not there.
2. Swipe down from the top-right, tap the Screen Recording button, wait for the 3-second
   countdown, then open **Inscription Camera**.
3. Follow the shot list below in one continuous take. No narration or editing is needed.
4. Stop the recording from Control Center (or the red pill). The clip lands in **Photos**.
5. Send it to the Mac:
   - AirDrop the video to the Mac and save it to `~/Downloads`, or
   - drag it into `docs/media/demo.mp4` in this folder.
   (If the phone is on the same iCloud account, it can also be saved to Files/iCloud
   Drive and copied on the Mac.)

## Shot list (~90 seconds)

| Time | Do | What should be visible |
|---|---|---|
| 0:00–0:08 | Home screen → open **Inscription Camera** | App launches, preview fills the screen |
| 0:08–0:15 | (Only on a fresh install) allow camera access | System permission prompt |
| 0:15–0:30 | Aim at any textured carved/embossed surface, or a book cover / coin / plaque; hold steady | Green `Ready` state, framing guide, five indicators, capture button enabled |
| 0:30–0:42 | Deliberately move the phone while shooting, or defocus | Blurry/soft warning (or `severeBlur`) and capture button disabled |
| 0:42–0:52 | Aim at a lamp, window or shiny reflection | Glare/reflection warning if present |
| 0:52–1:02 | Tilt the phone noticeably, then straighten | Tilt indicator; `slightTilt` is advisory, large tilt blocks capture |
| 1:02–1:10 | Cover the lens partly (dark) and point at the lamp (bright) | Dark / too-bright guidance |
| 1:10–1:22 | Restore a good frame; hold steady until capture unlocks; tap the shutter | Capture snackbar with the saved file path |
| 1:22–1:32 | Long-press the `fps` pill (optional, calibration view) | Live metrics panel appears / disappears |

If the phone is aimed at real stone, even better — that is the T1–T9 scenario too. If a
warning does not trigger (for example the chosen lamp is not bright enough), do not hide
it: note it in `LOG.md §5` and keep going; honest gaps are expected at this stage.

## What must be true of the final clip

- [x] Under 2 minutes (108 s)
- [x] Shows the **phone screen** (iPhone status bar / Dynamic Island visible), not the
      Android emulator
- [x] Shows at least one rejection state and the recovery back to `Ready` (capture
      button enabled; **no shutter tap is visible** — capture is covered by unit tests)
- [x] No personal notifications, full-screen ads, or unrelated windows
- [x] File stored in the repo at `docs/media/demo.mp4` (16.6 MB)

## Why this is manual

- `xcrun devicectl` in Xcode 16.2 has no display capture/record subcommand, and the
  iPhone is wireless-only (QuickTime's screen-recording source needs USB).
- iPhone Mirroring is installed and running on the Mac, but exposes no window while the
  phone requires a passcode, and driving it would still need a human to point the camera.

The Android emulator can be recorded with `adb shell screenrecord`, but emulator footage
does not satisfy the "on your phone" requirement and would be labelled as plumbing only.
