# Spec: a perceptual color distance, OKLab

A working document (begun 2026-12-01, on the branch `oklab`), the
specification for choosing colors by how alike they look rather than by
plain RGB distance, in the library, the CLI and the web UI. After the
merge it's deleted: what lasts moves to the reference docs, `CLAUDE.md`
or `TODO.md`, and the spec stays in git history.

Read first: `CLAUDE.md` (the project's decisions and conventions, in
particular "Linear light" and "`Puregrain.Palette`") and
`CONTRIBUTING.md` (branches, checks, versions, releases).

**Status:** the goal and the [agreed](#agreed) points settled with the
user (2026-12-01). Phase 0 done (2026-12-01): the sources read and
compared, the conversion an internal module with its tests,
`Puregrain.Internal.Oklab` ([below](#phase-0-the-conversion)). Phase 1,
the measurements, is next.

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
