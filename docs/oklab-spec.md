# Spec: a perceptual color distance, OKLab

A working document (begun 2026-12-01, on the branch `oklab`), the
specification for choosing colors by how alike they look rather than by
plain RGB distance, in the library, the CLI and the web UI. After the
merge it's deleted: what lasts moves to the reference docs, `CLAUDE.md`
or `TODO.md`, and the spec stays in git history.

Read first: `CLAUDE.md` (the project's decisions and conventions, in
particular "Linear light" and "`Puregrain.Palette`") and
`CONTRIBUTING.md` (branches, checks, versions, releases).

**Status:** concluded (2026-12-02). OKLab as the dithering's distance
was measured and not adopted ([phase 1](#phase-1-measured)); the
conversion, `Puregrain.Internal.Oklab`, is kept for palettes chosen from
the picture (the user's choice). The findings are in docs/palettes.md,
"Why RGB distance", and CLAUDE.md; this spec is removed from the branch
before the merge.

## The problem

A palette's nearest color is chosen today by `distance2`, the squared
distance between two colors' stored RGB values. RGB isn't how the eye
compares colors: pure green is nearer to black than to white by it (a
test pins that), and its choices for skin tones, browns and blues are
often not the ones a person would make. The same distance chooses a
machine cell's two colors (`Puregrain.Cells`).

A perceptual color space places colors so that equal distances look
about equally different. OKLab (Björn Ottosson, 2020) is the modern one:
simpler than CIELAB (no white point to choose) and steadier in hue, blues
especially. ditherit.com uses it for its palette distance.

## The method

From a stored sRGB color to OKLab:

1. each channel to linear light by the sRGB curve (`Puregrain.Gamma`'s
   `gammaSrgb`, exact on every engine);
2. a 3 × 3 matrix to an LMS-like space;
3. the cube root of each of the three, keeping the sign;
4. a second 3 × 3 matrix to L (lightness), a and b.

The distance is the plain Euclidean distance in (L, a, b), squared for
comparing, as `distance2` is. The values: [phase 0](#phase-0-the-conversion).

## Agreed

With the user, 2026-12-01:

- **OKLab first, CIELAB after it,** if the measurements show it chooses
  differently in a way that matters; then only CIELAB's plain distance
  (ΔE 1976), not ΔE 2000, which is a long formula, much slower, and no
  plain distance that `compilePalette` could take.
- **RGB stays the default,** so existing pictures don't change; the
  perceptual distance is chosen, as a gamma is.
- **Names:** `--color-distance rgb|oklab` in the CLI, "Color distance" in
  the lab. `--distance` alone was rejected: a kernel has a reach and a
  Bayer map a size, and the CLI's other options name their subject.
- **Exact on every engine,** as linear light is: the cube root from
  `Puregrain.Internal.Exact`, and OKLab's conversion in the engine check,
  with stored digests.
- **Machine cells, measure first:** the cell choice's question (below) is
  answered by measuring how much the cells change; then the decision
  whether to approximate, and with how many points.
- **The cost, and the palette search with it, an architecture question
  for both of us:** discussed in detail when the implementation reaches
  it; no design chosen in advance.

## Open decisions

### D1. Machine cells: the line between a cell's two colors

A cell has two colors, black and red say, and dithering mixes them:
every mix it can show lies on the straight line between the two in RGB.
A candidate pair is scored by each original pixel's distance to that
line (`Puregrain.Cells`), and the pair with the smallest sum wins. In
OKLab the mixes lie on a curve, not a line, and the distance to a curve
isn't as simple. The options:

- **a)** RGB for choosing the cell's pair, OKLab only where one color is
  chosen from a few (palettes, and `nearestInCell`'s choice between the
  cell's two);
- **b)** the curve approximated by points, N mixes along it, the nearest
  taken: N distances per candidate pair;
- **c)** first measure whether the cells chosen change enough to matter.

Agreed: c first, then b if it matters, with N from the measurement;
until then a, so that OKLab doesn't wait on the cells.

### D2. The cost, and the palette search (architecture, with the user)

OKLab makes each comparison dearer: a pixel's color after diffusion
isn't a byte, so its conversion (three curves, two matrices, three cube
roots) can't come from a table of 256. The palette search
(`nearestColorFast`) is already the slowest part, and its time switches
between two speeds from one run to the next (TODO.md, "Palette search").
Questions for the discussion, not answers:

- what `CompiledPalette` holds: today the colors and a distance function
  `RGB -> RGB -> Number`; a perceptual distance wants the palette
  converted once, so perhaps a metric with a preparation step;
- whether a pixel's conversion is cached, and how (most pixels after
  diffusion differ, but flat areas repeat);
- a faster search for both distances (a grid or tree over the palette's
  colors), and how the two speeds are measured first;
- the measured price per pixel that's acceptable.

### D3. OKLab under a gamma

OKLab is defined on sRGB's linear light, whatever the dithering's own
gamma. Linear light's decision 3 chooses colors on stored values (the
pixel brought back from light first). So the distance would always take
stored values through the sRGB curve, independent of `--gamma`: to
confirm, and to measure against the gammas' results.

### D4. Values outside 0..255

After diffusion a channel can be below 0 or above 255. The sRGB curve is
mirrored for negatives already (CSS Color 4's way); above 255 it goes on
rising; the cube root keeps the sign. To confirm that such values give
sensible choices (the nearest color at the end of the range).

### D5. Where it applies, and where the CLI rejects it

Only where a whole color is chosen from several: palettes
(`nearestColor`), and machine screens (per D1). Not levels per channel,
a threshold or gray, which compare one number at a time. With those,
the CLI rejects `--color-distance oklab`, as it rejects `--serpentine`
where nothing is diffused (it would silently change nothing); the lab
disables its setting there, with a note.

### D6. The public API

A distance value next to `distance2` for `compilePalette`, the facade's
share, and the names, depend on D2's design. Start closed: as little
public as the CLI and the lab need.

## Phase 0: the conversion

**The sources, read 2026-12-01:**

- Ottosson's article (published 2020-12-23, matrices updated
  2021-01-25, "a higher precision sRGB matrix and with exactly matching
  D65 values"): code from linear sRGB straight to LMS, then L, a, b, with
  10-digit matrices; the XYZ-based M1 and M2; a table of four XYZ inputs
  with their OKLab to three decimals. The code is in the public domain,
  or MIT for those who need it. It assumes D65 and leaves the transfer
  function to the user.
- The W3C's sample code for CSS Color 4 (`css-color-4/conversions.js`
  in w3c/csswg-drafts, read raw; the spec itself was a Candidate
  Recommendation Draft of 2026-11-23): sRGB to linear light, mirrored for
  negative values; sRGB's own matrix to XYZ in exact fractions; XYZ to
  LMS and LMS to OKLab with 16-digit matrices, "recalculated for
  consistent reference white" and "for 64bit precision" (w3c/csswg-drafts
  issue 6642, color.js pull request 357); `Math.cbrt`, keeping the sign.
- color.js (`src/spaces/oklab.js`, read raw): the same 16 digits.

**The choice:** the W3C's way and digits. They're a standard's, what
the browsers' `oklab()` computes, 16 digits rather than 10, and consistent
in their white point; Ottosson's direct matrix differs from them in
about the eighth digit, which only a near tie between two colors could
notice. The order of the sums is the sample code's (`multiplyMatrices`,
left to right).

**The module,** `Puregrain.Internal.Oklab` (internal: no public promise
before D2 and D6): `oklabOf` (a stored RGB, any value, to OKLab),
`xyzOf` and `xyzToOklab`. Exact on every engine: the curve is
`Puregrain.Internal.Gamma`'s sRGB (a byte's light from its table), the cube
root `Puregrain.Internal.Exact`'s (keeping the sign, as `Math.cbrt`), and
the rest are products and sums in a fixed order.

**Checked:**

- the module's 18 matrix numbers and 9 fractions against the W3C file,
  as text, number for number: identical;
- `OklabSpec`: Ottosson's table, to its three decimals; Ottosson's own
  code, written in the spec independently (10 digits, `pow` for the
  curve and the cube root), within 1e-6 on random colors from −128 to
  383; white's lightness 1 and black 0, without color; every gray byte
  without color, its lightness rising; exactly odd (a negated color gives
  its OKLab negated); and six colors pinned to every digit;
- the pinned red and blue agree with CSS Color 4's examples,
  oklch(62.8% 0.2577 29.23) and oklch(0.452 0.313 264.1) (those two from
  a summary of the spec, not read verbatim);
- mutations, each caught: a digit swapped in the 16th place and one off
  in the 11th (only the pinned values see them, which is why they're
  there), one off in the 5th, and the curve left out.

Not yet: the engine check's digests (with the finished design), and
color.js's own values, which couldn't be computed here (installing it was
refused by the session's permissions; not needed, the digits being
identical).

## Phase 1: measured

Scratch scripts (`measure-oklab.mjs`, `oklab-diag.mjs`,
`oklab-diffused.mjs`, outside the repository), calling the compiled
library: its drivers (`ditherImageBy`) with its `nearestColor` against a
quantizer that picks the nearest color by `Puregrain.Internal.Oklab`.
Pictures: the color composite at 512² and the sample picture at 576 × 360
(area averaged); for cells, the composites at 256 × 192 and 320 × 200 and
the sample picture averaged to those sizes. Judged as
`scripts/measure-gamma.mjs` judges: blurred (sigma 1.5), CIELAB ΔE 1976
(RMS), in the light view and the stored view; and, as a second judge,
the same distance in OKLab (×100). The dithered pictures are in
`samples/oklab/` (gitignored).

**1. Choosing by OKLab, the error in RGB (the plan's design):** worse.

- With Floyd–Steinberg, by CIELAB (light view): `cga16` +54% (composite)
  and +55% (sample), `c64` +32% and +44%, `websafe216` +18% and +27%,
  `ansi16` +4–5%, `zx15` and `bw` about equal. Under gamma sRGB the same
  pattern, smaller. Judged by OKLab's own distance it's worse too
  (`cga16` 8.23 → 11.60, `c64` on the sample 6.05 → 8.12): the judge
  isn't the cause.
- The cause is the diffusion: the color is chosen by one measure and the
  error passed on in another, so the choice no longer cancels the error,
  which accumulates. Decisions on values outside 0..255 rise (the sample
  with `c64` 37% → 81%, `websafe216` 1% → 11%).
- Without diffusion the two judges disagree: by CIELAB, CIELAB's own
  choice is best, RGB's next, OKLab's worst (`zx15` on the sample 42.8 /
  66.5 against CIELAB's 34.8, per pixel); by OKLab, OKLab's choice is
  best (21.0 against 28.4). With sparse palettes the distances are large,
  beyond what either formula was fitted to; there's no neutral verdict
  there.

**2. The error diffused in OKLab too** (pictures and palette as OKLab
coordinates, the library's engine with plain distance, mapped back):
mixed. Better on the composite by both judges (`cga16` 22.5 → 18.7, `c64`
34.1 → 28.1, `zx15` 21.4 → 19.1), worse on the sample picture (`cga16`
10.7 → 12.6, `c64` 13.6 → 15.1) and with `websafe216`; in the stored
view often much worse (`zx15` 2.9 → 14.3, the sample with `cga16` 5.6 →
11.8): dots mix in light, and an error balanced in OKLab leaves the
average's tone off.

**3. D4, values outside 0..255:** clamping before the conversion helps
where choosing by OKLab destabilized (`cga16`, `c64`) and hurts
elsewhere (`zx15`, `websafe216`); it doesn't remove the problem.

**4. D1, machine cells** (the choice only, no diffusion): the library's
rule reproduced in the script agrees with `ditherCells` on every cell
(768 and 1000). Against OKLab along the curve at 65 points, RGB chooses
otherwise in 23–37% of the cells; OKLab's straight line in 25–76% (no
substitute for the curve); N = 33 is within 3–9% of 65, N = 17 within
12–15%. Whether OKLab's cells look better isn't measured: the judges
would disagree as in 1, and the cells are dithered with diffusion after.

**5. The cells test** (2026-12-02, the user's request): the pairs chosen
by RGB (the library's rule) and by OKLab along the curve of mixes (65
points); step 2 the same for both, ordered dithering inside the cells,
done by the script and checked against `ditherCells` pixel for pixel. One
picture per source, original, changed cells, RGB and OKLab side by side
(`samples/oklab/cells/`, `samples/oklab/cells-player/`).

| Picture, step 2 | cells changed | ΔE light: RGB / OKLab | ΔE stored: RGB / OKLab | the user's verdict |
| :--- | ---: | ---: | ---: | :--- |
| ZX, composite, Bayer 4 | 22.7% | 23.42 / 23.66 | 11.92 / 11.71 | OKLab slightly better |
| C64, composite, Bayer 4 | 37.5% | 22.69 / 22.60 | 19.40 / 19.54 | RGB better (green and magenta squares) |
| ZX, sample picture, Bayer 4 | 27.2% | 24.50 / 25.59 | 14.75 / 14.27 | about the same, perhaps OKLab |
| C64, sample picture, Bayer 4 | 28.8% | 20.88 / 21.31 | 10.60 / 10.51 | about the same |
| C64, the user's `player.png`, Bayer 2 | 13.9% | 16.08 / 15.87 | 14.13 / 14.56 | OKLab a bit better |
| ZX, the user's `player.png`, Bayer 2 | 9.4% | 14.40 / 13.82 | 9.10 / 9.04 | RGB a bit better |

No consistent gain: the numbers within ±4% either way, the eye's
verdicts even. The concept is sound (the mix in the real space, OKLab
only judging it), but the cells' result doesn't improve enough to show.

**6. The user's eye on the per-pixel variants** (the sample picture,
`cga16`, Floyd–Steinberg): the error diffused in OKLab looked best, by
its livelier colors, though both measures rank it below RGB; with
`websafe216` good too, but with `zx15` and `c64` "like a green dot net
put over the picture". The user's point, which settles it: the place
where the error is diffused is a gamma's question (where dots mix: in
light), a distance only measures; diffusing in OKLab uses the measure as
the place, a wrong concept.

**What it suggests:** dithering's job is the average a group of dots
gives, and that average forms in light (or in stored values, when the
picture is scaled). A single pixel's perceptual nearness is a smaller
part of the result than the error's cancelling, which RGB distance and
an RGB error do consistently. Perceptual distance looks more promising
where no error is diffused: choosing the palette from the picture
(clustering), perhaps the machine cells' pair; per-pixel palette
dithering doesn't gain from it in these measurements.

## Research still open

What other dithering tools do: ditherit.com (OKLab), Retro Pixel
Converter (linear light; its distances), Dithertron (perceptual error
functions), libdither.

## Plan (draft)

0. **Research, and the conversion** (done, [above](#phase-0-the-conversion)):
   the formula and the matrices from two sources; the conversion an
   internal module with its tests, so that phase 1 measures with the
   library's own arithmetic.
1. **Measuring, in scratch code** (Node, outside the library, calling the
   compiled `Puregrain.Internal.Oklab`):
   - how much closer OKLab's choices come, by CIELAB ΔE after blurring,
     as `scripts/measure-gamma.mjs` measures, on the test images and the
     sample picture, per palette;
   - D1: how many cells change on the ZX Spectrum and the C64 with option
     b at a few N against option a;
   - D3 and D4 on the same pictures.
2. **The architecture, with the user:** D2 and D6.
3. **The library,** with specs, the engine check's digests, and the
   independent reference.
4. **The CLI:** `--color-distance`, `resolve`'s rules, `check:cli`.
5. **The lab:** the setting, `check:web` against the CLI.
6. **Docs:** a page for the color distance, the palettes page, the
   READMEs.
7. **Benchmark:** the cost, with the palette search's two speeds.
8. **End of the branch:** CLAUDE.md, TODO.md, this spec removed.

## Sources

- Björn Ottosson, "A perceptual color space for image processing",
  2020-12-23, matrices updated 2021-01-25:
  https://bottosson.github.io/posts/oklab/
- W3C, CSS Color Module Level 4, sample code for color conversions:
  https://www.w3.org/TR/css-color-4/#color-conversion-code; the file:
  https://github.com/w3c/csswg-drafts/blob/main/css-color-4/conversions.js
- color.js, `src/spaces/oklab.js`:
  https://github.com/color-js/color.js/blob/main/src/spaces/oklab.js
- The matrices' recalculation: w3c/csswg-drafts issue 6642
  (https://github.com/w3c/csswg-drafts/issues/6642#issuecomment-943521484)
  and color.js pull request 357.
