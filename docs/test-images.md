# Test images

One generator, `scripts/generate-images.mjs`, produces every image used for
visual dithering checks and for benchmarks. Everything is drawn procedurally
and deterministically: no randomness, so every run on every machine produces
byte-identical files. All geometry is proportional to the image size, so every
size shows the same composition.

There are two **composites**, `gray` and `color`. Each is built from named
**tiles**. A tile is one region with one purpose, and any tile can also be
rendered on its own at full size.

## Generating

```bash
npm run generate-images                         # samples/: gray and color at 512², color at 256×192 and 320×200
node scripts/generate-images.mjs --list         # composites, their tiles, one line each
node scripts/generate-images.mjs --pattern gray:zone-plate               # one tile, full frame
node scripts/generate-images.mjs --pattern gray --sizes 64,256,1024x256 --out samples/bench
npm run docs:images                             # refresh the previews in this document
```

| Option | Meaning | Default |
|---|---|---|
| `--pattern` | `all`, `gray`, `color`, or a tile id such as `color:sphere` | `all` |
| `--size` | `N` (square) or `WxH`, e.g. `512`, `1024x256` | `512` |
| `--sizes` | several sizes at once, comma-separated (instead of `--size`) | |
| `--out` | output directory | `samples` |
| `--list` | print composites and tiles, then exit | |

Files are named `<pattern>-<size>.png`, for example `gray-512.png`,
`color-1024x256.png`, `gray-zone-plate-512.png`. Gray images are written as
8-bit grayscale PNGs, color images as 8-bit RGB without alpha.

`samples/` is gitignored, because everything in it can be regenerated. The
only generated images in git are the two previews below, in
`docs/images/test-images/`. Refresh them with `npm run docs:images` whenever
a tile changes.

**Why 512² by default:** dither patterns have to be viewed at 1:1 (see
below), and 512 fits on screen at 100% while leaving each tile about 170 px
of interior. Benchmarks pass their sizes explicitly. Non-square sizes are
useful there: 1024×64 against 64×1024 separates cost per row from the number
of rows. `npm run generate-images` also writes the color composite at
256×192, the ZX Spectrum's screen size, for `--machine zx-spectrum`
(`npm run dither:zx`) and the MSX1's for `--machine msx1-screen2`
(`npm run dither:msx1`), and at 320×200, the C64's screen, for
`--machine c64-hires` (`npm run dither:c64`) and `--machine
c64-multicolor` (`npm run dither:c64mc`).

## How to look at dithered output

- **At 1:1 only.** At any zoom other than 100%, including desktop or HiDPI
  scaling, the viewer resamples the dot pattern. That averages dots into
  grays and creates moiré that isn't in the file. An exact multiple (200%,
  300%) is fine too if the viewer scales without smoothing, which helps
  with the small 256×192 ZX Spectrum screens.
- **Tones depend on the gamma and the view.** At 1:1, the eye averages
  the dots' light, so a result with `--gamma off`, the default, looks
  lighter than the original, and one with `--gamma srgb` matches it; a
  viewer that scales averages the stored values instead, so there `off`
  matches and `srgb` looks darker. See [gamma.md](gamma.md#which-value-for-which-view).
- **Judge interiors, not borders.** Error diffusion scans rows left to right
  and pushes each pixel's error to its right and into the rows below,
  including down-left. So a region receives error from its left, upper and
  upper-right neighbours, and its top and left edges can show stray dots
  that aren't a bug. Its bottom and right edges receive nothing from the
  neighbours there.
- **Patterns need room to settle.** At the top-left of a flat area, and
  especially near black or white, dots only appear once enough error has
  built up (onset delay). The first rows of the whole image also start with
  empty error buffers, so they look different.
- **Clean and exact checks need a tile on its own:** `--pattern <tile-id>`.
  In the composite, neighbours send each other error, and some regions are
  too small to settle, such as the extreme wedge patches.
- **Ordered dithering without diffusion** (`--bayer N --kernel none`) has
  none of the border, onset and settling effects above: each pixel is
  decided on its own, so even narrow regions in the composites show their
  exact pattern. What to look for there is in
  [ordered-dithering.md](ordered-dithering.md#what-to-look-for).
- **For benchmarks, content doesn't matter.** Threshold, `nearestLevel` and
  `nearestColor` do the same work per pixel whatever its value. So timing
  runs can use the composites at any size, even 64², where regions are only
  a few pixels across and useless to look at.

## Gray composite

![Gray composite, 512×512](images/test-images/gray-512.png)

```
+---------------------------------------------------+
| gray:ramp                                         |  1/8
| gray:wedges                                       |  1/8
+----------------+----------------+-----------------+
| gray:vramp     | gray:sphere    | gray:zone-plate |  3/8
+----------------+----------------+-----------------+
| gray:shadows-  | gray:lines     | gray:edges      |  3/8
|   highlights   |                |                 |
+----------------+----------------+-----------------+
```

### `gray:ramp`
- **What:** a horizontal ramp, 0 at the left edge to 255 at the right. At
  widths of 256 or more, every one of the 256 levels appears.
- **Why:** the basic tone-reproduction test.
- **Look for:** dot density should change smoothly, from sparse white dots
  on black, through a checkerboard-like pattern at 50%, to sparse black dots
  on white. There should be no bands or jumps in density, and no directional
  streaks below the first few rows of the image.

### `gray:wedges`
- **What:** two rows of 11 flat patches. The dark row is 0, 1, 2, 4, 8, 16,
  32, 64, 96, 126, 127. The light row mirrors it (`v → 255 − v`): 128, 129,
  159, 191, 223, 239, 247, 251, 253, 254, 255.
- **Why:** exact levels where error diffusion is weakest, near black and
  white, plus the 50% point. Flat areas show the steady-state texture.
- **Look for:**
  - 0 and 255 should stay solid away from their top and left edges.
  - 1–8 and 247–254 should show sparse, evenly spread dots. Clumps, lines
    or empty stretches are artifacts.
  - The two rows should look roughly like negatives of each other. Not
    exactly: a threshold of 128 isn't symmetric around 127.5.
  - In the composite the patches are too narrow for the extreme levels to
    settle. Render `--pattern gray:wedges` alone to judge those.

### `gray:vramp`
- **What:** a vertical ramp, 0 at the top to 255 at the bottom.
- **Why:** the same tones as `gray:ramp`, changing along the other axis.
  Error diffusion is directional (rows left to right, error pushed right
  and down), so its artifacts depend on orientation.
- **Look for:** differences from `gray:ramp`. Rows of constant tone tend to
  form horizontal structures. The usual remedy for error diffusion's
  directional artifacts is serpentine scanning (`--serpentine`), which
  alternates the direction from row to row; seen here, the row of dots
  where the first dots appear stays with it
  ([error-diffusion.md](error-diffusion.md#serpentine-scanning)).

### `gray:sphere`
- **What:** a sphere lit from the upper left, with a specular highlight, on
  a dark background. The rim is anti-aliased.
- **Why:** smooth shading in every direction, and a highlight that rolls off
  to pure white. It's the closest thing to natural image content here.
- **Look for:** banding in the shading. The highlight's edge should fade out
  rather than end in a hard ring. Also check the dark rim on the shadow side
  against the background.

### `gray:zone-plate`
- **What:** concentric rings, `cos(k·r²)`, whose frequency rises from zero
  at the center to the Nyquist limit at the edge of the circle. Nyquist is
  one light/dark cycle every 2 px, the finest detail pixels can hold.
  Outside the circle it's flat mid-gray.
- **Why:** the standard test for fine, regular detail. When the rings
  interfere with the dither's own texture, the result shows up as moiré.
- **Look for:** ring patterns or blotches that aren't in the input (compare
  with the preview). Some moiré near the rim is expected, because the input
  itself is at the limit of what pixels can show there. Floyd–Steinberg
  output shows clear moiré in the outer rings.

### `gray:shadows-highlights`
- **What:** two ramps covering only the extremes: 0→32 in the top half and
  223→255 in the bottom half. With 8-bit input, each level becomes a flat
  run several pixels wide.
- **Why:** it magnifies the tonal ranges where error diffusion produces its
  best-known artifacts.
- **Look for:** "worms", where dots line up into curved diagonal strings,
  and an empty strip at the start where no dots have appeared yet (onset
  delay). Floyd–Steinberg output shows both; with `--serpentine`, the worms
  go and the strip stays
  ([error-diffusion.md](error-diffusion.md#serpentine-scanning)).

### `gray:lines`
- **What:** dark (32) line segments on light gray (224). Rows are line
  widths 1, 2 and 3 px; columns are angles 0°, 22.5°, 45°, 67.5° and 90°.
  Horizontal and vertical lines are pixel-aligned and crisp; the others are
  anti-aliased.
- **Why:** thin detail inside a textured (dithered) background.
- **Look for:** whether 1-px lines survive or break up into dots, and
  whether some angles suffer more than others. With Floyd–Steinberg and a
  threshold, the 1-px lines break up noticeably while 2–3 px lines survive.

### `gray:edges`
- **What:** a solid black block and a solid white block on mid-gray (128),
  crossed by a 2-px mid-gray diagonal.
- **Why:** hard edges between the extremes and a textured area. The
  diagonal is only visible where it crosses the blocks.
- **Look for:** stray dots leaking into the solid blocks. They're expected
  near the blocks' top and left edges (error arriving from the gray area),
  and should thin out quickly with distance from the edge. The diagonal
  should stay a visible dotted line on both black and white.

## Color composite

![Color composite, 512×512](images/test-images/color-512.png)

```
+----------------------------------------------------+
| color:hue-lightness                                |  3/16
| color:hue-saturation                               |  2/16
| color:channel-ramps  (gray, R, G, B)               |  3/16
| color:pastels-skin                                 |  2/16
+-----------------+----------------+-----------------+
| color:palette-  | color:sphere   | color:palette-  |  6/16
|   exact         |                |   midpoints     |
+-----------------+----------------+-----------------+
```

The sphere sits between the two patch grids on purpose. Side by side they
would read as one grid, and they carry opposite expectations: noise-free on
the left, a ~50/50 mix on the right.

### `color:hue-lightness`
- **What:** hue 0→360° across (red at both ends). Lightness runs from white
  at the top, through fully saturated in the middle row, to black at the
  bottom.
- **Why:** it covers the surface of the RGB gamut: every fully saturated
  hue at every lightness.
- **Look for:** hue shifts and banding where a palette covers a region
  poorly. With a small fixed palette (web-safe, black/white), check how well
  the colors the palette lacks are mixed from the ones it has.

### `color:hue-saturation`
- **What:** hue across, saturation from full at the top to zero at the
  bottom, at 50% lightness. The bottom row is neutral gray (128).
- **Why:** near-neutral colors are where color dithering most often adds
  colored noise.
- **Look for:** colored speckle in the lower, nearly gray rows. The bottom
  row should look neutral from a normal viewing distance.

### `color:channel-ramps`
- **What:** four stripes, top to bottom: gray `(v, v, v)`, red `(v, 0, 0)`,
  green `(0, v, 0)` and blue `(0, 0, v)`, each 0→255 from left to right.
- **Why:** each channel on its own. This is the scalarED view, where every
  channel is dithered independently.
- **Look for:** each stripe should behave like `gray:ramp` in its own
  channel. Gray comes first on purpose; see the exact checks below.

### `color:pastels-skin`
- **What:** a pastel hue sweep (high lightness, moderate saturation) in the
  top half. In the bottom half, a hand-picked light → dark range of skin
  tones (not a standard scale).
- **Why:** low-saturation, subtle colors, where noise and hue shifts are
  most visible to people.
- **Look for:** blotchy or colored noise, and hue shifts such as skin tones
  turning greenish or gray.

### `color:palette-exact`
- **What:** 12 flat patches in which every channel is one of the web-safe
  steps 0, 51, 102, 153, 204 or 255. They are black, white, two grays, the
  six primaries and secondaries, and two mixed colors.
- **Why:** every pixel is already a palette color, so the quantization
  error is exactly zero.
- **Look for:** with the web-safe palette the patches must come out
  noise-free. That means vectorED `nearestColor websafe216` (CLI:
  `--palette websafe216`), or the equivalent scalarED `perChannel
  (nearestLevel (evenRamp 6))` (CLI: `--levels 6`). Any dot is a bug. With
  other palettes they just dither normally.

### `color:sphere`
- **What:** a red-orange sphere lit from the upper left, with a white
  specular highlight, on a dark bluish-gray background.
- **Why:** smooth color shading. The highlight blends a hue into white, and
  the background is a dark near-neutral.
- **Look for:** banding and hue shifts across the shading, a hard ring
  around the highlight, and colored noise in the background.

### `color:palette-midpoints`
- **What:** 12 flat patches halfway between neighbouring web-safe steps in
  one or more channels. Exact midpoints (25.5, 76.5, 127.5, …) can't be
  stored in 8 bits, so each is rounded up by 0.5 (26, 77, 128, …), which
  puts it slightly closer to the upper step.
- **Why:** the settled mix of two neighbouring palette entries, i.e. the
  texture you get between palette colors.
- **Look for:** an even, fine ~50/50 pattern in each affected channel, with
  slightly more of the upper step. Clumping or visible structure is an
  artifact.

### `color:zx-cells`
- **What:** ZX Spectrum screen cells: each 8×8 cell shows only the ink and
  paper of one attribute, cycling through all 71 attributes, with four
  patterns of ink and paper (a checkerboard, stripes, a half, sparse dots).
  Rendered alone only (`--pattern color:zx-cells`, at 256×192 for the
  check): not placed in the composite, because its cells line up with the
  Spectrum's 8×8 grid only when the tile starts at the image's corner.
- **Why:** an exact check for `--machine zx-spectrum` (see below). Its
  attributes are written out in the generator independently of the
  library.
- **Look for:** nothing to judge by eye; it's a test image.

For the visual check of `--machine zx-spectrum`, use the color composite at
256×192. `npm run dither:zx` writes it three times, to compare the ways
of dithering inside the cells: with ordered dithering, `--bayer 2`, as
`samples/output-zx-bayer2.png` (and as `samples/output-zx-bayer2.scr` for
an emulator) and `--bayer 4` as `samples/output-zx-bayer4.png`, and with
error diffusion, Atkinson, as `samples/output-zx-atkinson.png`. Look for,
in all three: every 8×8 cell in at most two colors, both normal or both
bright; where colors change, a visible block grid, the edge stepping cell
by cell ("attribute clash"; the sphere's outline shows it clearly); flat
patches in exact Spectrum colors (pure red, green, blue, black) staying
flat. In the Bayer versions, smooth shading becomes a regular pattern of
a cell's two colors. With `--bayer 2` it falls into coarse steps,
checkerboards and dots, 5 per pair of colors, so the sphere shades in
bands; with `--bayer 4` the steps are finer and the tones are kept: the
sphere's shadow side shades from red to black, and the dark and light
gray patches stay gray patterns. In the Atkinson version, the
dots are irregular, and dark and light tones are pushed to black and
white: the sphere's shadow side turns solid black. With Floyd–Steinberg,
thin streaks of extreme pixels can appear, mostly vertical: error a
cell's two colors can't use builds up (see [which mode for which
picture](machine-screens/README.md#which-mode-for-which-picture)); that's
a known limit of error diffusion in cells, not a regression.

### `color:c64-cells`
- **What:** C64 hires cells: each 8×8 cell shows only the two colors of
  one hires cell, cycling through all 136 (the 16 single colors and the
  120 pairs), with the same four patterns as `color:zx-cells`. Rendered
  alone only (`--pattern color:c64-cells`, at 320×200 for the check), for
  the same reason.
- **Why:** an exact check for `--machine c64-hires` (see below). Its
  colors, Colodore's values (see [palettes.md](palettes.md#c64)), are
  written out in the generator independently of the library.
- **Look for:** nothing to judge by eye; it's a test image.

### `color:c64-multicolor-cells`
- **What:** C64 multicolor cells on a black background: each 8×8 cell,
  4×8 wide pixels (two equal pixels each), shows only black and the colors
  of one multicolor cell, cycling through all 576 (black alone, and black
  with one, two or three of the other 15 colors), with four patterns of
  its own, each using all of the cell's colors. Rendered alone only
  (`--pattern color:c64-multicolor-cells`, at 320×200 for the check), for
  the same reason as `color:zx-cells`; drawn from an even x, so the wide
  pixels line up with the screen's.
- **Why:** an exact check for `--machine c64-multicolor` (see below),
  with Colodore's values written out in the generator, as for
  `color:c64-cells`.
- **Look for:** nothing to judge by eye; it's a test image.

### `color:msx1-cells`
- **What:** MSX1 SCREEN 2 cells: each cell of 8×1 pixels shows only the
  two colors of one cell, cycling through all 120 (the 15 single colors
  and the 105 pairs), with the same four patterns as `color:zx-cells`,
  each pattern's rows in turn down the screen. Rendered alone only
  (`--pattern color:msx1-cells`, at 256×192 for the check), for the same
  reason.
- **Why:** an exact check for `--machine msx1-screen2` (see below). Its
  colors, WebMSX's V9928 values (see [palettes.md](palettes.md#msx1)), are
  written out in the generator independently of the library.
- **Look for:** nothing to judge by eye; it's a test image.

For the visual check of `--machine c64-hires`, use the color composite at
320×200. `npm run dither:c64` writes it as for the Spectrum: with
ordered dithering, `--bayer 2`, as `samples/output-c64-bayer2.png` (and
as `.prg` and `.art`, for an emulator and a viewer) and `--bayer 4` as
`samples/output-c64-bayer4.png`, and with Atkinson as
`samples/output-c64-atkinson.png`. Look for the same as on the Spectrum:
every 8×8 cell in at most two colors, the cell grid where colors change,
and patterns of a cell's two colors in smooth shading. The colors are
the C64's, softer than the Spectrum's: the hue bands come out in its
reds, greens and blues, and the patches with exact Spectrum colors don't
stay flat, since the C64 has no pure red, green or blue. Bayer 4, Bayer
8 and Atkinson keep the tones equally well here (measured after
blurring, 2026-10-18); with Floyd–Steinberg, the streaks known from the
Spectrum appear.

For the visual check of `--machine c64-multicolor`, use the same
composite. `npm run dither:c64mc` writes it with Atkinson, the closest
mode there, as `samples/output-c64mc-atkinson.png` (and as `.prg` and
`.koa`, for an emulator and a viewer), and with `--bayer 2` and `--bayer
4` as `samples/output-c64mc-bayer2.png` and `-bayer4.png`, on the
default black background. Look for pixels two wide everywhere, every
8×8 cell in black and at most three other colors, and smooth shading
mixed from a few near colors, not confetti of far-apart ones. Bayer 2, 4 and 8
keep the tones equally well, Atkinson a little better, and
Floyd–Steinberg streaks (measured after blurring, 2026-12-07,
[c64.md](machine-screens/c64.md#which-mode)).

For the visual check of `--machine msx1-screen2`, use the color
composite at 256×192. `npm run dither:msx1` writes it with `--bayer 2`
as `samples/output-msx1-bayer2.png` (and as `.sc2`, for an emulator)
and `--bayer 4` as `samples/output-msx1-bayer4.png`, and with Atkinson
as `samples/output-msx1-atkinson.png`. Look for every row of 8 pixels
in at most two colors: vertical edges step by 8 pixels, horizontal ones
don't step at all. The colors are about half saturated, so the patches
with exact Spectrum colors don't stay flat. Bayer 2, 4 and 8 and
Atkinson keep the tones equally well here (measured after blurring,
2026-12-05); Floyd–Steinberg leaves long horizontal streaks, worse than
on the other machines.

## Exact checks

`npm run check:cli` runs all of these through the real CLI (after
`npm run build`) and fails on the first one that doesn't hold.

Two tiles have exact, checkable expectations when rendered on their own
(`--pattern <tile-id>`), where no neighbouring region sends them error:

- **`color:palette-exact`, with the web-safe palette** (`--palette
  websafe216` or `--levels 6`): output equals input byte for byte, with any
  kernel. Every pixel is a palette color, so the error is zero everywhere.
  The check tries every kernel, on the tile at 128×128.
- **`color:channel-ramps`, with scalarED (`--levels N`) or vectorED
  web-safe (`--palette websafe216`):** every pixel of the gray stripe stays
  exactly neutral (`r = g = b`). It's the first stripe, so all three
  channels start with zero error and identical input, and therefore produce
  identical output.

Neither holds in the composite. Neighbouring regions send in error, and
below colored content the three channels enter a gray area with different
error. Their dot patterns then fall out of step, so even a neutral area
shows colored dots: with `--levels 4`, 47% of the composite's gray-stripe
pixels came out colored. That's a property of dithering each channel
independently, not a bug.

One check covers the whole color composite: **`--palette websafe216` and
`--levels 6` must produce byte-identical files.** The web-safe palette is a
full 6×6×6 cube, so its nearest color is exactly the nearest step in each
channel separately, and vectorED and scalarED are the same computation (a
property also tested in `Test.Puregrain.PaletteSpec`). The two differ only in
cost: the palette search takes about twice as long (see
[benchmarks-dithering.md](benchmarks-dithering.md)).

Two more checks cover ordered dithering (`--bayer`), which passes no error
between pixels without a kernel, and keeps exact levels:

- **The whole color composite, with `--bayer 4 --kernel none --levels 4`:**
  every neutral pixel stays exactly neutral, wherever it is. All three
  channels of a pixel get the same value and the same threshold, and no
  error arrives from colored neighbours. (With error diffusion this only
  holds for a gray area rendered on its own; see above.)
- **`color:palette-exact`, with `--levels 6 --bayer 4`:** output equals
  input byte for byte, both with `--kernel none` and combined with
  Floyd–Steinberg. Every channel value is a level, and a level stays that
  level, so the error is zero everywhere.

Both are also properties in `Test.Puregrain.OrderedSpec`, for arbitrary
images, maps and levels.

The machine screens have checks of their own:

- **`color:zx-cells` at 256×192, with `--machine zx-spectrum`:** output
  equals input byte for byte, with every kernel, `none` included, and with
  `--bayer 8`, pure and combined with Floyd–Steinberg. Every cell
  holds only one attribute's colors, so it fits that attribute exactly,
  the error is zero everywhere, and nothing changes; with `--bayer`, every
  threshold lies strictly between a cell's two colors, so each stays. It
  also checks the order in which the cells' pairs are tried: normal white
  lies on the segment from black to bright white, so a cell of black and
  normal white fits both pairs perfectly, and only the nearer pair, tried
  first, leaves it unchanged. Also a property in
  `Test.Puregrain.ZxSpectrumSpec`, for arbitrary screens and kernels.
- **`color:c64-cells` at 320×200, with `--machine c64-hires`:** the same
  for the C64's hires cells, in the same modes. Here the grays test
  the order: grey lies on the segment from black to white, so a cell of
  black and grey fits black and white perfectly too, and only the nearer
  pair, tried first, leaves it unchanged. Also a property in
  `Test.Puregrain.C64HiresSpec`.
- **`color:c64-multicolor-cells` at 320×200, with `--machine
  c64-multicolor`:** the same for the C64's multicolor cells, on the
  default black background, in the same modes: every wide pixel keeps its
  color, its two halves alike. Also a property in
  `Test.Puregrain.C64MulticolorSpec`.
- **`color:msx1-cells` at 256×192, with `--machine msx1-screen2`:** the
  same for the MSX1's SCREEN 2 cells, 8×1, in the same modes; gray lies on
  the segment from black to white here too. Also a property in
  `Test.Puregrain.MsxSpec`.
- **The color composite at 256×192, as a PNG and as a screen file
  (`--format scr`), with Atkinson:** the `.scr` file is 6912 bytes long,
  has FLASH off in every cell, and holds the PNG's picture pixel for pixel.
  The check decodes it on its own: each pixel's byte by the Spectrum's
  address formula, its bit (1 for the ink), its cell's attribute byte, and
  the colors from the color codes' bits. `Test.Puregrain.ZxSpectrumSpec`
  reads arbitrary screens back the same way.
- **The color composite at 512×512, with `--format scr` and with
  `--format tap`, with `--machine c64-hires --format prg` and `--format
  art`, with `--machine c64-multicolor --format prg` and `--format koa`,
  and with `--machine msx1-screen2 --format sc2`:** rejected
  before dithering, with exit code 1 and an error naming the required
  size, 256×192 or 320×200, and no file written. Each of these files holds
  exactly one screen.
- **The color composite at 256×192, as a tape (`.tap`, the format from
  the extension, without `--format`), with
  Atkinson:** read on its own, block by block, every block's length and
  checksum are right. The tape holds the BASIC loader, byte for byte as
  the Spectrum stores `10 LOAD "" SCREEN$: PAUSE 0`, with its header
  (autostart at line 10), then the screen's header (6912 bytes at 16384),
  both named after the output file, and the screen's bytes, equal to the
  `.scr` of the same run. `Test.Puregrain.ZxSpectrumSpec` reads arbitrary
  screens' tapes back the same way.
- **The color composite at 256×192, with `--machine-palette normal` and
  `bright` (and `--bayer 8`):** with `normal`, every channel of every pixel
  is 0 or 216 (`0xD8`), the Spectrum's colors without BRIGHT; with
  `bright`, 0 or 255 (black is the same either way).
- **The color composite at 320×200, with `--machine c64-hires --bayer 8`,
  as a PNG and as a C64 program (`.prg`, the format from the
  extension):** the program is 14,145 bytes and loads at 2049. Read on
  its own, line by line through each line's link, its BASIC viewer lists
  as the five lines it should, every keyword stored as its token. Its
  colors (at 3072) and bitmap (at 8192) decode to the PNG's picture, pixel
  for pixel. `Test.Puregrain.C64HiresSpec` reads arbitrary screens back
  the same way.
- **The same picture as an Art Studio file (`.art`):** 9009 bytes, loading
  at 8192. Read as RECOIL, the library behind many C64 picture viewers,
  reads one (the bitmap from offset 2, the colors from offset 8002, a 0
  bit the lower half of a cell's color byte), it decodes to the PNG's
  picture, pixel for pixel, and its bitmap and colors are the `.prg`'s.
  `Test.Puregrain.C64HiresSpec` reads arbitrary screens back the same way.
- **The color composite at 256×192, with `--machine msx1-screen2 --bayer
  4`, as a PNG and as an `.sc2` (the format from the extension):** 14,343
  bytes, the header `BSAVE` writes (254, then 0, 14,335 and 0), the names 0
  to 255 three times, the 32 sprites above the screen (Y 209), and zeros up
  to the colors. Read as RECOIL reads one (a pixel's pattern through the
  name table, its color byte 8192 further on, a 1 bit the upper half), it
  decodes to the PNG's picture, pixel for pixel. `Test.Puregrain.MsxSpec`
  reads arbitrary screens back the same way.
- **The color composite at 320×200, with `--machine c64-multicolor
  --machine-background blue --bayer 2`, as a PNG, a Koala Painter file
  (`.koa`, and `.kla` with the background given as `6`) and a
  program (`.prg`):** the Koala file is 10,003 bytes, loads at 24576 and
  ends with the background, 6; the `.kla` is the same file. Read as RECOIL
  reads one (the bitmap from offset 2, two bits a wide pixel; the screen
  memory from 8002, the color RAM's bytes from 9002; 00 the background, 01
  the screen byte's upper half, 10 its lower, 11 the color RAM's), it
  decodes to the PNG's picture, pixel for pixel. The program is 14,145
  bytes, loads at 2049, and holds the Koala file's bitmap (at 8192),
  screen memory (at 3072) and color RAM's bytes (at 4096); its viewer lists
  as the seven lines it should, setting the border and the background to
  6, every keyword stored as its token, and its routine at 5120, which
  swaps the colors into color RAM, is the one written out in the check.
  `Test.Puregrain.C64MulticolorSpec` reads arbitrary screens back the same
  way.

Four more cover the gamma (`--gamma`, see [gamma.md](gamma.md)):

- **`--gamma off`, `1.0` and `1`:** the same bytes as without `--gamma`,
  on the color composite at 256×192: gray first (`--gray`), 4 levels with
  Atkinson, a ZX Spectrum `.scr` with `--bayer 2`, and an MSX `.sc2` with
  Atkinson; and a C64 Koala file on blue with `--bayer 2`, on the color
  composite at 320×200. `off` converts
  nothing.
- **The checks above, under each curve** (`1.2`, `1.5`, `1.8` and
  `srgb`): `--palette websafe216` and `--levels 6` give identical files
  (on the color composite at 256×192, for time); `color:palette-exact`
  comes back unchanged with both, with Floyd–Steinberg and with Atkinson;
  with `--bayer 4 --kernel none --levels 4`, every neutral pixel of the
  color composite stays neutral; and `color:zx-cells`, `color:c64-cells`,
  `color:c64-multicolor-cells` and `color:msx1-cells` come back unchanged, with Floyd–Steinberg and with
  `--bayer 8`. They still hold because the levels and the palettes' and
  the machines' colors are whole bytes, whose light comes back exactly,
  and because the nearest level, color and cell are still chosen on
  stored values. Two kernels each: where the error is zero, the kernel
  can't matter, and the library's properties cover any kernel
  (`Test.Puregrain.InLightSpec`, `ZxSpectrumSpec`, `C64HiresSpec` and
  `C64MulticolorSpec`).
- **A flat gray 128 with `--bayer 8 --gamma srgb`:** 128 gives off 21.6%
  of white's light, so pure ordered dithering puts a dot where the map's
  threshold, (rank + 0.5) / 64, is below that: exactly 14 dots in every
  64, where `off` gives 32. Checked through each of the CLI's three
  pipelines, so that each must pass the gamma on: gray; per channel, on a
  flat (128, 128, 0) with `--levels 2`; and a ZX Spectrum screen, where
  every cell is black and white (216), and 128 lies 0.314 of the way
  between them in light: 20 dots in 64 (38 with `off`).
- **`--check-engine`:** exits with 0 and says the check passed: this Node
  computes the light curves exactly as the reference does
  (`Test.Puregrain.SelfCheckSpec` checks the same in the library's
  tests).

Last, not about images, the tool's own name: **`--version`** prints
`puregrain` and the version in the root `spago.yaml`, with exit code 0;
the help's usage line names `puregrain` too, not the launcher's file; and a
rejected command line exits with 1, its usage on standard error.
