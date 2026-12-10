# Machine screens

Some 8-bit home computers couldn't color every pixel freely. Their screens
are divided into **cells**, and each cell may use only a few colors: on the
ZX Spectrum and in the Commodore 64's hires mode, two per 8×8 cell, in
the C64's multicolor mode up to four, one of them shared by the whole
screen, and on the MSX1 two per row of 8 pixels.
puregrain dithers a picture to such a
screen, cell by cell, so the result is a picture the machine could really
show.

This page describes what all these screens share. Each machine has a page
of its own:

| Machine | Cells | Colors per cell | On the command line | Page |
|---|---|---|---|---|
| ZX Spectrum | 8×8 | 2 of 15: an ink and a paper, both normal or both bright | `--machine zx-spectrum` | [zx-spectrum.md](zx-spectrum.md) |
| Commodore 64, hires mode | 8×8 | 2 of 16, any two: a foreground and a background | `--machine c64-hires` | [c64.md](c64.md) |
| Commodore 64, multicolor mode | 8×8, in pixels twice as wide | the screen's background and up to 3 of 16 | `--machine c64-multicolor` | [c64.md](c64.md#the-multicolor-screen) |
| MSX1, SCREEN 2 | 8×1 | 2 of 15, any two: a foreground and a background | `--machine msx1-screen2` | [msx.md](msx.md) |

In the library, `Puregrain.Cells` dithers with cells of any size and any
candidate colors, and a `Puregrain.Machine.<Name>` module describes one
machine. On the command line, `--machine NAME` picks the machine, and
`--machine-palette NAME` which of its colors the cells may use, and
`--machine-background NAME` the C64 multicolor screen's background (see
[cli/README.md](../../cli/README.md#machine-screens)).

## How it works

The picture is processed in **bands**, one row of cells at a time. In each
band:

1. **Every cell gets its colors.** Each candidate, one to four colors,
   gets a score: the sum, over the cell's pixels in the original picture,
   of each pixel's squared distance (in r, g and b) to the nearest color
   the candidate can produce. For two colors, that's the nearest point on
   the straight line between them, since dithering can mix any share of
   the two; for one color, it's that color; for three or four, the
   nearest point in the triangle or the solid between them. The lowest
   score wins; on a tie, the candidate listed first. A middle gray, for
   example, fits black and white perfectly, but blue and white poorly.
   A screen mode may add a cost for the dots a mix needs, as the C64's
   multicolor screen does, so that its cells don't mix far-apart colors
   into confetti ([c64.md](c64.md#the-multicolor-screen)).
2. **The band's pixels are dithered** with their cells' colors, by one of
   the two rules below, and the error-diffusion kernel passes each pixel's
   error on to its neighbours, across cell and band borders as usual.

The cells are chosen from the original picture, not from a dithered one,
so the choice doesn't depend on the kernel or the rule. Distances are
measured in the stored sRGB values, under every gamma; with a gamma
(`--gamma`), only the dithering inside the cells works in the curve's
light (see the rules below).

## The two rules inside a cell

- **The nearer color** (`nearestInCell` in the library; the command
  line's default): each pixel becomes the nearest of its cell's colors, nearer on stored values under every gamma. With a kernel, that's error diffusion inside the cells; without
  one (`--kernel none`), flat cells.
- **Ordered** (`orderedInCell`; `--bayer N`): each pixel lies some share of
  the way from its cell's first color to the second. It becomes the second
  color where that share is above the threshold map's value at the pixel's
  position, and the first otherwise. Without a kernel, the default with
  `--bayer`, that's pure ordered dithering: regular patterns, no error
  passed on. With a kernel, it's the hybrid, which also passes on the
  difference between a pixel's value and its color. Under a gamma, the
  share is measured in light. In a cell of more than two colors, the
  rule works between the two the pixel is best mixed from.

Under a gamma, the error a kernel passes on is an amount of light, with
either rule.

The threshold comes from the pixel's position in the picture, not in its
cell, so a map of any size works. A map whose side divides the cell's
repeats in every cell: the 2×2, 4×4 and 8×8 Bayer maps on 8×8 cells.
On the MSX's cells of 8×1, the map's rows run on through the cells
below, so its patterns are whole as on the other machines. The 16×16 map spreads its 257 tone steps over 2×2 cells.
How ordered dithering works in general: [ordered-dithering.md](../ordered-dithering.md).

## Which mode for which picture

It depends on the picture, so try them on yours, and look at the results
at 100% zoom.

| Picture | Best | Why |
|---|---|---|
| The look of the time: drawn graphics, logos, pixel art | Ordered: `--bayer 2` | The patterns the period's artists filled areas with: checkerboards, and dots for a quarter or three quarters. Only 5 tones per pair of colors, as in their pictures. There are no streaks, since no error flows. |
| Smooth shading, gradients | Ordered: `--bayer 4` | Tones become patterns of the cell's two colors, shadows included: 17 steps per pair, which after blurring keep the tones as faithfully as `--bayer 8`'s 65, in a coarser pattern. `--bayer 8` and `--bayer 16` are smoother still. |
| Photos with fine detail, especially on a light background | Error diffusion: `--kernel atkinson` | The dots go where the detail is, and Atkinson's extra contrast keeps edges crisp. A Bayer map lays the same pattern over everything, so small details turn into texture. |

How the ordered ones were chosen (2026-11-03): in 300 ZX Spectrum loading
screens of 1982 to 1989, the original `.scr` files of the 150 most voted
games in [ZXDB](https://spectrumcomputing.co.uk) and 150 more drawn at
random, 95% of the cells that show both their colors are drawn by hand.
Where areas are filled with a regular pattern, it's a 2×2 one (in 22 of
the screens) or stripes and hatching (in 28); patterns that need the 4×4
map show in 4 screens, and patterns of the 8×8 map in none. After
blurring, as the eye blends at a distance, `--bayer 4` keeps the tones of
the test images as well as `--bayer 8`, and `--bayer 2` about as well as
Atkinson. Only the Spectrum's screens were counted: the C64's hires mode, with
the same two colors per 8×8 cell, follows by analogy. On the MSX1, whose
cells are a row of 8 pixels, the 2×2, 4×4 and 8×8 maps keep the tones
equally well after blurring, so `--bayer 2` costs nothing there
([msx.md](msx.md#which-mode)), and so they do on the C64's multicolor
screen, where Atkinson keeps the tones best
([c64.md](c64.md#which-mode)).

On the Spectrum, an alternative worth trying for photos is two steps:
`--palette zx15 --kernel atkinson` first, then `--machine zx-spectrum
--kernel none` on the result. It gives a grain-like look, but keeps the
tones less faithfully.

Two things to know about error diffusion inside cells:

- **Atkinson loses dark and light tones.** It passes on only 3/4 of each
  error, so tones near black and near white get pushed to them. On the
  test images, the shadow side of a shaded sphere turns solid black.
- **Floyd–Steinberg can leave streaks,** thin lines of extreme pixels,
  mostly vertical. A cell can only mix along the line between its two
  colors, so error that points elsewhere, green error arriving in a
  red-and-black cell, say, can't be used up there. Floyd–Steinberg passes
  all of it on, so it builds up to the right and downwards, until a cell
  whose colors can express it turns it into a line of extreme pixels.
  Atkinson passes on only 3/4 of each error, so such error dies out.
  On the MSX1, whose cells of one row can use up even less of it, the
  streaks are long and horizontal: avoid Floyd–Steinberg there.

**Keep `--gamma off`,** the default, on these screens. Each cell's two
colors decide most of how close the result comes, under any gamma: a
curve brings it closer when the screen is seen at 100% (up to 31% on the
ZX Spectrum, 4% to 6% on the C64), makes it 17% to 96% worse when the
screen is scaled, and with `--bayer 2` under `srgb` turns
the dark tones black. The measurements: [gamma.md](../gamma.md#machine-screens).

The rest of this advice comes from the generated [test
images](../test-images.md), on every screen, and from a portrait photo
at 256×192. On the C64's test image too, ordered dithering and Atkinson
keep the tones about equally well, and Floyd–Steinberg streaks.

## What it looks like

- **Attribute clash:** where colors change, the cell grid shows, and a
  colored edge steps from cell to cell. On the Spectrum this was called
  *attribute clash*; the C64's and the MSX1's screens show it too. It's much of what
  makes the pictures look authentic.
- **Inside a cell,** smooth shading becomes a pattern of the cell's two
  colors: regular with ordered dithering, irregular with error diffusion.
- **A cell that fits several candidates equally well** gets the one listed
  first. A machine lists the narrowest first, single colors and then pairs
  of near colors, which gives the calmest cells.

## Size

Any size works, for a poster in a machine's style, say. If the size isn't
a multiple of the cell size, the cells at the right and bottom edges are
smaller. A machine's own files need the exact size of its screen,
256×192 on the Spectrum and the MSX1, 320×200 on the C64. To bring a
picture to that size, fit it: the command-line tool's `--fit` and
puregrain lab's "Fit the picture to the screen" scale it down, never up, until it
covers the screen, center it and crop what overflows; a smaller picture
is centered on the background color. Scaling averages the pixels each
screen pixel covers, by their share of it, in the chosen gamma's light,
the same in both and on every computer:

```bash
puregrain photo.png screen.scr --machine zx-spectrum --fit --bayer 2
```

In the library, that's `Puregrain.Preprocess`'s `fit`. Another tool
works too, for a fit of your own: ImageMagick's `magick photo.png -resize
'256x192!' screen.png` stretches the picture to the screen (the `!`
ignores the aspect ratio).

## In the library

```purescript
import Puregrain.Cells (ditherCells, nearestInCell, orderedInCell)
import Puregrain.Kernel (atkinson, noDiffusion)
import Puregrain.Machine.ZxSpectrum as Zx
import Puregrain.Ordered (bayer)

-- ordered dithering inside the cells, with the 8 × 8 Bayer map
ordered = map (\m -> ditherCells noDiffusion (orderedInCell m) Zx.screen picture) (bayer 8)

-- error diffusion inside the cells, with Atkinson
diffused = ditherCells atkinson nearestInCell Zx.screen picture
```

`ditherCells` returns `{ cells, image }`: the candidate chosen for each
cell, row by row, and the dithered picture. `ditherBands` does the same
for a lazy stream of rows, one band at a time, so only one band is in
memory. `ditherCellsBy` and `ditherBandsBy` take their settings as a
`DitherParams` in place of the kernel, a gamma among them
(`defaults # withKernel atkinson # withGamma gammaSrgb`).

A machine's screen mode is a `CellMode`: the cell size, the candidates,
each candidate's colors, and two settings, a noise weight and a pixel
width (`Zx.screen` for the Spectrum, `C64.hiresScreen` and
`C64.multicolorScreen` for the C64, `Msx.screen2` for the MSX1). For
cells of your own, build one with `cellMode`; the candidates can be the
palettes themselves, of one color (`singleColor`), two (`colorPair`), or
up to four (`colorSet`):

```purescript
import Data.Array.NonEmpty as NEA
import Puregrain.Cells (CellMode, CellPalette, cellMode, colorPair)

-- 4 × 4 cells, each black and white, or blue and yellow
-- (black, white, blue and yellow are RGB values of your own)
mode :: CellMode CellPalette
mode = cellMode
  { size: { width: 4, height: 4 }
  , palette: identity
  , candidates: NEA.cons' (colorPair black white) [ colorPair blue yellow ]
  }
```

To change one part of a mode, use its `with…` function, as in
`Zx.screen # withCandidates fewer`; `withNoiseWeight` sets the cost of
a mix's dots (0, none, by default), and `withPixelWidth 2` makes the
pixels twice as wide. The order of a pair's two colors matters only for
the ordered rule: the first is the base, and the second's dots come in as
a pixel nears it.

## Not supported (yet)

- **Other machines,** such as the MSX2's screens and pseudo-graphics with
  characters. They're in
  [TODO.md](../../TODO.md).
- **Choosing the C64 multicolor screen's background** from the picture:
  it's a setting, black by default.
- **Calmer error diffusion inside cells,** by clamping the error or by
  stopping it at cell borders: an idea in [TODO.md](../../TODO.md).
