# Fit and background: the spec (branch `fit-background`)

Step 4 of the road to 1.0 (TODO.md, "Before 1.0"): the lab's two ways of
preparing a picture, fitting it to a machine's screen (decision 22 in
`web/ROADMAP.md`) and putting its transparent parts onto a background color
(decision 27), move into the library, and the CLI gets them as `--fit` and
`--background`. Then the lab and the CLI give the same pixels for every
setting, and the lab's command line has a command for every result.

This file holds the findings and decisions while the work is on the branch;
at the end they move into the user docs, CLAUDE.md and the CHANGELOG, and
this file is deleted, kept in git history like the earlier specs.

Status: **phases 1 to 3 done** (2026-12-08/09): `Puregrain.Preprocess` and
its spec; the lab on its rules; the CLI's `--background` and `--fit`. **Decided** (the user, 2026-12-08): Q1 `Puregrain.Preprocess`, not
in the facade; Q2 as proposed; Q3 rounded and clamped; Q4 hex as `RRGGBB`
only, without `#`.

**Phase 1:** `flatten`, `placement` and `fit` as proposed below, the
lab's arithmetic in its order (the light's sums row by row, each row's
columns in order), so phase 2 can pin the lab's loops to them byte for
byte. `PreprocessSpec` checks `fit` against an independent reference
(each overlap as a plain fraction over every picture pixel; with `gammaOff`
whole numbers, rounded halves up; under a curve the half-steps counted one
by one), `flatten` against the mix in whole numbers (no mix is exactly
half-way) and by the curves, and `placement` by properties (never up,
covering, the shape kept within a rounding, centered). Mutation-checked:
15 mutations, each caught but one, a cut compared with `<` in place of `<=`,
which differs only for a mix whose light is exactly a half-step's, which no
mix of bytes seems to reach.

**Phase 2:** the lab's own rules went (`flattenChannel`, `flattenChannelIn`,
`placementOn`): it places by the library's `placement`, and its loops stay
in `Prepare.js` (speed, one byte array). `PrepareSpec` compares them with
`Puregrain.Preprocess` byte for byte under every gamma: `flatten` on every
value at every alpha onto six backgrounds (three random), `fit` on 150
random pictures (sides 1–60, screens 1–16, random backgrounds) and 300 × 220
onto 256 × 192; no tolerance at half-steps any more (the old hand-made
reference summed in another order). Its independent references went: the
library's spec has them. Mutation-checked, 14 mutations of the loops and the
tables, each caught but one: the columns' light summed right to left. Of
601,768 means (random pictures, four curves), 17% then differ in the last
bits, but none came within 2·10⁻⁶ of a half-step, so no byte changes: the
order matters to the bits, not in practice to the bytes, and no test on
bytes can see it; the loops keep the library's order by reading.

**Phase 3:** the PNG reader keeps the alpha (`readRgbaRows`); `Options`
has `background` (white by default; `#` rejected with "write the
background without its #: --background 2a5ac8"; anything but six hex
digits rejected) and `fit` (rejected without `--machine`); `Pipeline.prepare`
(pure, tested) flattens a picture with transparency, then fits it when
`--fit` is given and the size isn't the screen's, in the gamma's light, and
gives the report's lines in the lab's words: "Transparent parts put onto
the background, 2a5ac8", "Fitted to a ZX Spectrum screen, 256x192: scaled
down from 512x384 to 256x192" (or "not scaled", "cropped to the screen",
"the background, 2a5ac8, around it"). `Main` reads, prepares, prints the
lines after "Read …", then dithers as before; `screenSizeCheck` sees the
prepared size, and its note and error now mention `--fit`. The screens'
sizes in one place, `screenOf`. Q5 as proposed: `--background` silent
where it doesn't show, and an opaque picture gives the old bytes.
`check:cli` check 23: every value at every alpha (`--levels 256 --kernel
none` writes a picture of bytes back as it is, checked under off and srgb)
onto white and 2a5ac8, under off against the mix in whole numbers written
out in the check, under srgb against the library's compiled `flatten`; an
opaque picture the same with any background; `#` rejected. Check 24:
every machine's every file for the 512² composite, and a PNG for 160 × 120
and 600 × 150, under off and srgb, the same bytes as the run without
`--fit` on the picture fitted in Node by the library's `fit`; `--fit`
without `--machine` rejected. They add about 35 s. `check:npm`: two more
configurations, a picture with transparency onto 2a5ac8 under srgb, and an
`.sc2` with `--fit`.
Mutation-checked: 15 mutations, each caught (the options' and `prepare`'s
by the CLI's specs, `Main`'s and the reader's by checks 23 and 24), one
only after a case was added, "cropped" for a picture overflowing in
height alone.

**Phase 4:** `Command.commandFor` takes `fitted` and `background` (a hex
or `Nothing`) and writes `--fit` and `--background RRGGBB` after the
colors; `State.shownBackground` (the background when it shows and isn't
white, Q6) feeds the line and the download's name alike. The reasons for
no line (`NotFitted`, `NotTransparent`) and their texts are gone. Lab
v2.14. check:web: the references are the CLI's runs with `--fit` and
`--background` on the original pictures, the shown original of every
alpha the CLI's `--levels 256 --kernel none`; four cases (the 512²
composite fitted to the ZX Spectrum, the alpha ramps on white and on
2a5ac8 through the color input, a 160 × 120 picture fitted to the MSX1 on
2a5ac8), each download's line checked for `--fit` and `--background`
exactly where expected, and run: 267 checks in three engines.
Mutation-checked: the line never with `--fit`, never with `--background`,
or with `#` (each caught by `CommandSpec`); in the built page, the line
never with `--fit` (12 checks failed, the two fitted cases in each engine),
or always with `--background` (9: `ffffff` where it shouldn't be named),
each failing only the lines' checks.

## What the lab does today

`Puregrain.Web.Prepare` (rules in PureScript) and `Prepare.js` (the loops
over the pixels, on the browser's byte arrays: 73 ms for 12.6 megapixels),
pinned to each other by `PrepareSpec`. In `App.prepare`: the picture
flattened if it has transparency, then fitted if asked for; both before the
gray conversion and the dithering.

- **Flattening,** per channel: `round(c × a + bg × (1 − a))`, a = alpha / 255,
  `Math.round` (halves up). Under a gamma, in the curve's light: `light[c] × a
  + light[bg] × (1 − a)`, back to a byte by the half-steps: the count of
  `toLight(b + 0.5)`, b = 0 to 254, at or below it (`byteOfLight`, linear
  light's decision 6). Each byte's own light gives that byte back, so an
  opaque pixel stays as it is under every gamma.
- **The placement** (`placementOn screen picture`): scaled down, never up, to
  cover the screen; one side fills it exactly, the other rounded to the
  nearest pixel, halves up; centered, `left` and `top` rounded down (negative
  where cropped). 6000 × 4000 on 256 × 192: 288 × 192 at (−16, 0). A picture
  that already reaches the screen on one side isn't scaled.
- **Fitting** (`fitOnto`): a screen of the background, the placed picture on
  it. Not scaled: copied. Scaled: area averaging; along an axis of n pixels
  scaled to m, scaled pixel t covers [t·n, (t+1)·n) and pixel i [i·m,
  (i+1)·m), in units of 1/m pixel, so every overlap is a whole number.
  Without a gamma every sum is a whole number below 2^53, exact, the mean
  `Math.round(sum / (n_x · n_y))`. In light: per screen row, for each
  picture row j it covers (in order) and each screen column, the column's
  sum Σ wx · light (in order), then the row's sums += wy · that; the mean
  back by `byteOfLight`. Not whole numbers, but the order is fixed and
  JavaScript doesn't fuse a multiply and an add, so the bits are the same
  on every engine. Only the screen pixels the picture covers are computed.
- **The background shows** under transparent parts, and around a fitted
  picture that doesn't fill the screen; the lab's color picker appears then,
  and the download's name gets `bg-RRGGBB` when it shows and isn't white.
  `--fit` is a checkbox in the size note, off by default, for a machine
  only, and does nothing for a picture of the screen's size.

**check:web today** prepares the two pictures with transparency or a fit in
Node with the lab's compiled `Prepare`, has the CLI dither that, and compares
the lab's downloads with it; the lab's command line says "No command gives
this result yet".

**The CLI today** reads RGBA with pngjs and drops the alpha: it dithers the
colors stored under transparent parts. `screenSizeCheck` notes a size other
than the screen's for a PNG, and rejects it for a machine's file.

## Proposal

### The library: `Puregrain.Preprocess` (new, public)

```purescript
-- | A pixel put onto a background color, under a gamma.
flatten :: Gamma -> RGB -> RGBA -> RGB

-- | Where a picture of a size goes on a screen of a size.
placement :: { width :: Int, height :: Int } -> { width :: Int, height :: Int }
  -> { width :: Int, height :: Int, left :: Int, top :: Int }

-- | An opaque picture fitted to a screen of a size, the background where
-- | it doesn't reach, under a gamma.
fit :: Gamma -> { width :: Int, height :: Int } -> RGB -> Array (Array RGB) -> Array (Array RGB)
```

- `flatten g bg` builds its tables once: `map (map (flatten g bg))` flattens
  a picture, row by row, so it streams too.
- `fit` takes the whole picture (the averaging reads several rows per screen
  row); a streaming version can be added later.
- Channels are bytes: values that aren't whole numbers from 0 to 255 are
  rounded and clamped first (as the PNG readers give them anyway).
- Exact on every engine: the same expressions, in the same order, as the
  lab's loops; the light from the library's own curves (`toLight`), as now.
- The lab then imports `placement` and the rules from the library (its own
  copies go), keeps its JavaScript loops for speed and memory, and
  `PrepareSpec` pins them to the library's functions byte for byte on random
  pictures, sizes, backgrounds and every gamma.

### The CLI

- **`--background COLOR`:** `RRGGBB`, any case, white by default (Q4);
  for every mode. The PNG reader keeps the alpha; a picture with transparency
  is flattened onto it, in the gamma's light, before the gray conversion and
  the dithering. **An output change:** a picture with transparency no longer
  gives the colors stored under its transparent parts. So 0.7.0.
- **`--fit`:** a switch; `resolve` rejects it without `--machine` (only a
  machine has a screen). A picture of another size is fitted to the screen,
  onto the background; then a machine's files work at any size. A picture of
  the screen's size: nothing to do.
- **The report:** a line for what was prepared, as the lab's note says it
  ("Fitted to 256 × 192: scaled down to 288 × 192, cropped to the screen";
  "Transparent parts put onto #ffffff").

### The lab

- The command line gives a line for fitted pictures and pictures with
  transparency (`--fit`, `--background` when the background shows and isn't
  white), so its "No command yet" texts go.
- check:web compares the lab's fitted and flattened results with the CLI's
  own `--fit` and `--background` runs, without the Node reference, and runs
  their command lines.
- v2.14.

### Phases

1. The library module, its specs against an independent reference (the
   averaging written as plain fractions), the CHANGELOG.
2. The lab on the library's rules; `PrepareSpec` pins its loops to them.
3. The CLI: the alpha, `--background`, `--fit`, the report; `check:cli`
   checks (a picture at every alpha, onto white and another color, under
   off and srgb; a fitted picture larger and smaller than the screen, with
   each machine's file).
4. The lab's command line, check:web against the CLI directly.
5. The docs.

## Questions

- **Q1. The module's name and place:** `Puregrain.Prepare` (the lab's word),
  or `Puregrain.Picture`? In the facade, or not (start closed, as
  `Puregrain.Cells`)?
- **Q2. The shapes:** `flatten` per pixel (streams; tables built once per
  `flatten g bg`) and `fit` on the whole picture, as above? Or both on whole
  pictures, for symmetry?
- **Q3. Channels that aren't bytes:** rounded and clamped first (proposed), or
  required, with a crash or `Either` otherwise?
- **Q4. `--background`'s values:** hex only, `RRGGBB` and `#RRGGBB` (the `#`
  needs quoting in shells)? Or also names (`white`, `black`)?
- **Q5. `--background` where it doesn't show** (an opaque picture, not
  fitted): accepted silently (proposed: the CLI knows only after reading the
  picture, and a default that does nothing is normal), or a note?
- **Q6. The lab's command line:** `--background` only when the background
  shows and isn't white (proposed, as the download's name), or whenever it
  shows?
