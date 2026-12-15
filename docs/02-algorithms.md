# Algorithm Specification

Every metric below is a *measurement*. Judgment happens later in the decision engine.
Constants are placeholders marked `CALIBRATE` and live in `QualityProfile` — never as
bare literals in the metric code.

Conventions: luma is 8-bit `0..255`; coordinates are top-left origin; the analyzed
image is the ROI, downscaled so the longest edge ≤ `maxAnalysisEdge` (480 px).

---

## 1. Frame conversion

### 1.1 Android — YUV420 (`ImageFormatGroup.yuv420`)

Three planes: Y, U, V. Luma is **plane 0**. Never assume tightly packed rows:

```
srcY = plane.bytes
for y in 0..height-1:
    rowStart = y * plane.bytesPerRow
    for x in 0..width-1:
        yVal = srcY[rowStart + x * yPixelStride]
```

`bytesPerRow` is often larger than `width` (padding), so it must always be read from
the plane. For the Y plane of `YUV_420_888` the pixel stride is 1; only the U/V planes
are interleaved with stride 2. Read `plane.bytesPerPixel` when it is non-null and fall
back to 1 (Android sets it; **iOS always reports null**). Some devices deliver a single
interleaved plane; if `planes.length == 1` treat it as packed and read with the same
stride logic.

### 1.2 iOS — BGRA8888 (`ImageFormatGroup.bgra8888`)

Single plane, 4 bytes per pixel (`bytesPerPixel` is `null` on iOS — hardcode 4).
Integer luma (avoids float work):

```
luma = (77 * b + 150 * g + 29 * r) >> 8
```

Byte order in memory is B,G,R,A. **Do not** reuse Android's Y-plane path here.

### 1.3 Downscale

1. Crop the ROI at native luma resolution.
2. Box-average 2×2 blocks (or 3×3 when still > 480 px) until longest edge ≤ 480.
3. Reuse a preallocated buffer keyed by `(outW, outH)`; allocate at most once per size.

Box averaging (not nearest-neighbour) is intentional: naive subsampling aliases
high-frequency texture into fake sharpness, which corrupts the blur metric.

**Trap:** getting `bytesPerRow` wrong produces diagonal striping and absurd metrics.
The debug overlay prints source dimensions, format, plane count and strides once per
session so this is caught immediately.

---

## 2. Exposure — histogram

One pass over the ROI builds a 256-bin histogram. Everything derives from it:

| Value | Definition |
|---|---|
| `meanLuma` | `Σ i·h[i] / N` |
| `stdDev` | `sqrt(Σ (i-mean)²·h[i] / N)` |
| `p05`, `p50`, `p95` | cumulative histogram percentiles |
| `clipLowRatio` | `count(i ≤ 12) / N` |
| `clipHighRatio` | `count(i ≥ 250) / N` |

Initial judgments (`CALIBRATE`):

- **too dark:** `meanLuma < 55` or `p95 < 90`
- **severe dark:** `meanLuma < 35` or `p95 < 60`
- **overexposed:** `clipHighRatio > 0.08` and `p95 ≥ 250`
- **severe overexposure:** `clipHighRatio > 0.25` and `meanLuma > 180`

Clipping is reported separately from "bright": a specular reflection can be bright
without being clipped, and a clipped highlight can cover a small area.

**Limitation:** a legitimately black background drags the mean down. That is why the
hard-dark gate also requires a low `p95` — if the bright half of the histogram is
missing, the whole frame really is underexposed.

---

## 3. Sharpness — Laplacian variance

Grayscale Laplacian, 4-neighbour kernel:

```
     0  1  0
L =  1 -4  1
     0  1  0
```

For interior pixels only (1 px border excluded):

```
lap = -4·I(x,y) + I(x±1,y) + I(x,y±1)
lapVar = variance(lap) over ROI interiors
```

`lapVar` is **scale-dependent**: blurring the same scene more, or analyzing at a
different width, changes the number. Therefore:

- analysis width is fixed at 480 px (or the ROI if smaller);
- the threshold is stored per profile as `lapVarMin` / `lapVarGood`;
- the variance is computed on the ROI, never on the full frame with background.

Initial values at 480 px (`CALIBRATE`):

| Band | `lapVar` | Judgment |
|---|---|---|
| severe blur | `< 15` | hard reject |
| blurry | `15 … 40` | warn / score penalty |
| acceptable | `40 … 90` | ready |
| sharp | `> 90` | ready |

Optional second opinion: **Tenengrad** (mean of `gx²+gy²` above a magnitude floor).
It is cheap and available from the Sobel pass used by tilt, so it is logged as a
cross-check. If Laplacian and Tenengrad disagree strongly, the result is marked
low-confidence and the UI keeps the previous primary issue instead of flapping.

**Known false positives (must appear in `LOG.md`):**
- dark, rough stone → low contrast reduces `lapVar` even when correctly focused;
- smooth marble → genuinely smooth surface has low high-frequency energy;
- JPEG/denoise smoothing by the camera pipeline → real detail already destroyed.

Mitigation: ROI-only measurement, fixed scale, cross-check, conservative severe band.

---

## 4. Contrast

Global ROI standard deviation, from the same histogram:

```
contrast = stdDev(ROI)
```

Initial values (`CALIBRATE`):

| Band | `stdDev` | Judgment |
|---|---|---|
| flat | `< 12` | hard reject only if combined with blur |
| low | `12 … 18` | warn |
| sufficient | `> 18` | ready |

Contrast is **not** graded on a fixed absolute scale only: a dark stone with deep
carving legitimately has `stdDev` around 25–40 while a bright plaque can read 60+.
A per-profile `contrastMin` is therefore required.

`P2 improvement:` local contrast (grid of 8×8 tiles, mean tile std-dev) so a small
inscription on a large uniform wall is not averaged away.

---

## 5. Glare / reflection heuristic

Glare **is not** "overexposure". The detector looks for *large, clipped, detail-free
bright regions inside the ROI*, which is what a specular reflection looks like.

```
mask(x,y) = luma(x,y) >= glareLumaThreshold          // default 245
components = connectedComponents4(mask)              // explicit stack, no recursion
for each component c:
    areaFrac      = area(c) / roiArea
    clippedFrac   = pixels(c, luma >= 250) / area(c)
    interiorStd   = stdDev(luma in c)
    isSuspicious  = areaFrac >= 0.003
                 && clippedFrac >= 0.8
                 && interiorStd  <= 6
glareRatio     = Σ area(suspicious) / roiArea
largestGlare   = max area(suspicious) / roiArea
glareDetailLoss = 1 - clamp01(mean interiorStd / 6)
```

Initial values (`CALIBRATE`): warn at `glareRatio ≥ 0.005`; hard reject at
`glareRatio ≥ 0.03` **and** `largestGlare ≥ 0.01`.

Why the triple condition: white marble, a bright label or an overexposed wall are
bright but usually still carry texture (`interiorStd` high) or are outside the ROI.
Requiring clipped + detail-free + large suppresses most false glare.

**Honest limitation:** from one frame, a naturally polished surface and a reflection
can be indistinguishable. The app therefore phrases this as *"possible reflection"*
and recommends changing the angle — which resolves real glare and costs nothing if the
surface was merely shiny. `P2` adds temporal evidence: a reflection changes when the
phone moves, a surface feature does not.

---

## 6. Tilt estimate

Goal: estimate how far the dominant straight structure departs from horizontal or
vertical. Not perspective correction, and not "every image must be level".

1. Sobel on the ROI (computed once, reused by Tenengrad):
   `gx`, `gy`, magnitude `m = sqrt(gx²+gy²)`.
2. Keep samples with `m > 30` (ignore flat stone).
3. Edge orientation `θ = (atan2(gy, gx) + π/2)` folded modulo 90°:
   `φ = θ mod 90°` → deviation from the nearest axis is `min(φ, 90°-φ)`.
4. Weighted circular mean over 4φ to handle the 90° ambiguity:
   ```
   C = Σ m·cos(4φ)   S = Σ m·sin(4φ)
   meanDeviation = atan2(S, C) / 4          // 0..45°
   concentration R = sqrt(C²+S²) / Σm        // 0..1 confidence
   edgeSupport     = count(m > 30) / N
   ```
5. Judgment (`CALIBRATE`): `tilted` when `meanDeviation > 4°` **and** `R ≥ 0.3`
   **and** `edgeSupport ≥ 0.02`; hard reject when `meanDeviation > 10°` with the same
   confidence.
6. **Near-axis guard:** only claim tilt when `meanDeviation < 25°`. If the dominant
   structure is genuinely diagonal (a 45° decoration), the estimate is ambiguous and
   the UI stays quiet rather than inventing a problem.

**Limitation:** the inscription may have no horizontal lines at all. The center guide
is what tells the visitor which edge to align; tilt detection is an advisory heuristic,
not a measurement of the artifact's true axis.

---

## 7. Normalization and score

Each metric maps to `0..100`, then:

```
Q = 0.35·S + 0.20·E + 0.20·C + 0.15·G + 0.10·A
```

```
S = 100·clamp01((lapVar - lapVarMin) / (lapVarGood - lapVarMin))
E = 100·min(darkTerm, highlightTerm)
    darkTerm      = clamp01((meanLuma - 20) / (targetMean - 20))
    highlightTerm = 1 - clamp01((clipHighRatio - 0.02) / (0.20 - 0.02))
C = 100·clamp01((stdDev - contrastMin) / (contrastGood - contrastMin))
G = 100·(1 - clamp01(glareRatio / glareReject))
A = 100·clamp01(1 - meanDeviation / 15)
```

`clamp01` clamps to `[0,1]`. All inputs come from `QualityMetrics`; the engine is a
pure function and fully unit-testable with hand-built metric objects.

## 8. Decision engine

```dart
FrameQualityResult evaluate(QualityMetrics m, QualityProfile p) {
  final flags = <QualityIssue, bool>{
    QualityIssue.severeBlur:   m.lapVar < p.lapVarReject,
    QualityIssue.tooDark:      m.meanLuma < p.darkRejectMean || m.p95 < p.darkRejectP95,
    QualityIssue.overexposed:  m.clipHighRatio > p.clipHighReject && m.meanLuma > p.brightRejectMean,
    QualityIssue.strongGlare:  m.glareRatio > p.glareReject && m.largestGlare > p.glareBlobReject,
    QualityIssue.tilted:       m.tiltDeviation > p.tiltReject && m.tiltConfidence >= p.tiltMinConfidence,
  };

  final hardReject = flags.entries.where((e) => e.value).map((e) => e.key).firstOrNull
      ?? (m.lapVar < p.lapVarWarn && m.stdDev < p.contrastReject
            ? QualityIssue.lowContrast
            : null);

  final score = weightedScore(m, p);
  final primary = hardReject ?? firstWarn(m, p) ??
      (score < p.minScore ? QualityIssue.lowContrast : QualityIssue.ready);

  return FrameQualityResult(
    metrics: m, score: score, issues: flags,
    primaryIssue: primary,
    secondaryIssue: pickSecondary(primary, flags, m, p),
    guidance: guidanceFor(primary),
    canCaptureNow: hardReject == null && score >= p.minScore,
  );
}
```

- **Hard rejects** are ordered by the priority table in `PLAN.md §7.1`, not by map order.
- **Secondary** is the highest-ranked non-primary issue; it is shown smaller.
- `guidanceFor` returns one imperative sentence (see `PLAN.md §7.1`), never a metric name.
- The engine never calls the camera and never renders anything.

## 9. Temporal stability

`CaptureStreak`:

```dart
// good frame  → streak++
// bad frame   → streak = 0
// canCapture  → streak >= profile.streakRequired (3)
```

A single severe frame disables capture immediately (safety-first). Enabling requires
three consecutive good results, which at 5 FPS is ~600 ms — fast enough to feel
responsive, slow enough to suppress noise.

## 10. Complexity and performance

| Stage | Cost per frame (480×360 ROI) | Notes |
|---|---|---|
| convert + downscale | O(N) ~ 170k reads | stride-safe, buffer reused |
| histogram | O(N) single pass | drives 6 metrics |
| Laplacian variance | O(N) | integer math |
| Sobel + orientation | O(N) | reuse for Tenengrad |
| glare components | O(N) | BFS with explicit `Int32List` stack |
| total | ~5N integer ops | target < 150 ms; expect far less in AOT |

No floats in hot loops except the tilt angle accumulation. No per-frame allocations
beyond the reused buffers.

## 11. Calibration (do not skip)

`tool/calibrate.dart path/to/images/*.jpg` prints:

```
file  WxH  mean  p05  p95  clipHi  lapVar  std  tenengrad  tilt  R
```

Procedure — for each defect class, capture 3–5 images, then:

1. `lapVarMin` = p10 of sharp images; `lapVarGood` = median of sharp images.
2. `darkRejectMean` = midpoint between median dark and median good `meanLuma`.
3. `clipHighReject` = p90 of good images, clamped to `[0.05, 0.25]`.
4. `glareReject` = p95 of glare-free images, clamped to `[0.005, 0.05]`.
5. `contrastMin` = p10 of good stone images; `contrastGood` = median.
6. `tiltReject` / `tiltMinConfidence` = observed spread on deliberately tilted vs square frames.

Record every number and every surprise in `LOG.md`. If a class cannot be separated by
a threshold, say so and ship the conservative side of the threshold.
