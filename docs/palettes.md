# Palettes

Ready-made fixed palettes for dithering to a limited set of colors. With a
palette, each pixel becomes the **nearest palette color, choosing all
three channels together**. This project calls that *vectorED*, as
opposed to dithering each channel on its own with `--levels` (*scalarED*).

In the library they're plain `NonEmptyArray RGB` values in
`Puregrain.Palette.Presets`. On the command line you name them with
`--palette NAME` (see [cli/README.md](../cli/README.md)).

## Overview

| Preset | CLI name | Colors | What it is | Source of the values |
|---|---|---:|---|---|
| `blackWhite` | `bw` | 2 | Black and white | — |
| `websafe216` | `websafe216` | 216 | The web-safe colors | Defined by a formula (below) |
| `cga16` | `cga16` | 16 | IBM PC: CGA's colors, EGA's and VGA's defaults, the DOS/Linux console | [Wikipedia: Color Graphics Adapter](https://en.wikipedia.org/wiki/Color_Graphics_Adapter) |
| `ansi16` | `ansi16` | 16 | The ANSI terminal colors, as xterm's defaults | xterm's [XTerm-col.ad](https://raw.githubusercontent.com/ThomasDickey/xterm-snapshots/master/XTerm-col.ad); matches [Wikipedia: ANSI escape code](https://en.wikipedia.org/wiki/ANSI_escape_code) |
| `ansi256` | `ansi256` | 256 (249 distinct) | xterm's 256 colors | xterm's [256colres.pl](https://raw.githubusercontent.com/ThomasDickey/xterm-snapshots/master/256colres.pl) |
| `c64` | `c64` | 16 | Commodore 64 | [Colodore](https://www.pepto.de/projects/colorvic/), as in VICE's [colodore.vpl](https://raw.githubusercontent.com/VICE-Team/svn-mirror/main/vice/data/C64/colodore.vpl) |
| `zxSpectrum` | `zx15` | 15 | ZX Spectrum, normal and bright | [lospec](https://lospec.com/palette-list/zx-spectrum), from the 85% rule in [Wikipedia: ZX Spectrum graphic modes](https://en.wikipedia.org/wiki/ZX_Spectrum_graphic_modes) |
| `msx1` | `msx1` | 15 | MSX1 (the TMS9918A video chip) | WebMSX's default palette, "V9928", in its [ColorCache.js](https://github.com/ppeccin/WebMSX/blob/master/src/main/msx/video/ColorCache.js) |

Old computers had analog video, and terminals let users change their
colors, so most of these palettes have **no single official set of RGB
values**. Each preset here uses one well-known, cited version; the
values were checked against those sources, and the tests pin them.

**Order matters in one case:** when a pixel is exactly as near to two
palette colors, the one listed first wins.

## Using a preset

In the library, a palette becomes a quantizer with `nearestColor`, which
is passed to `ditherImage` like any other quantizer:

```purescript
import Puregrain as P

quantizer = P.nearestColor P.c64   -- :: Quantize RGB
```

`nearestColor` compares colors by plain RGB distance, on purpose: see
[Why RGB distance](#why-rgb-distance). To choose the distance measure
yourself, use `compilePalette distance2 c64` with `nearestColorFast`.

On the command line:

```bash
npm run dither-cli -- samples/color-512.png samples/c64.png --palette c64
```

## Equivalences worth knowing

Some palettes are a complete grid of per-channel values. For those, the
nearest palette color is exactly the nearest value in each channel
separately, so per-channel levels give the **same result**, a little
faster:

| This palette | gives exactly the same result as | because |
|---|---|---|
| `websafe216` | `--levels 6` (`perChannel (nearestLevel (evenRamp 6))`) | its 216 colors are every combination of 0, 51, 102, 153, 204, 255 |
| EGA's full 64 colors (no preset needed) | `--levels 4` | EGA's 64 colors are every combination of 0, 85, 170, 255 |

For `websafe216` the equivalence is tested byte for byte (see [Exact
checks](test-images.md#exact-checks)), under every gamma too: both choose
on stored values ([gamma](gamma.md)). The palette search took about
1.1–1.4× as long as the per-channel lookup
([benchmarks](benchmarks-dithering.md)).

`ansi256` *contains* a grid (its 6×6×6 cube), but it also has 16 theme
colors and 24 grays, so it isn't one, and needs the full palette search.

## Notes on each palette

### `blackWhite` (`bw`)

Black, then white. Each pixel becomes whichever is nearer **in RGB**,
which isn't the same as brightness. Pure green `(0, 255, 0)` looks bright,
yet it's nearer to black (distance² 255² against 2·255²), so saturated
colors can come out darker than expected. To go by brightness, convert
to gray first (`--gray`, or the default `--threshold` mode). On a gray
image, `bw` makes the same decisions as a threshold at 127.5, with an
exact tie at 127.5 going to black.

### `websafe216`

The 216 "web-safe" colors: every combination of 0, 51, 102, 153, 204 and
255, with red varying slowest, so the list starts at black and ends at
white. See the equivalence with `--levels 6` above.

### `cga16`

The IBM PC's 16 colors, in index order 0–15. CGA built them from four
bits, "RGBI": each set red, green or blue bit gives that channel `0xAA`,
and the intensity bit adds `0x55` to all three. IBM's monitor made one
exception, turning color 6 from dark yellow into brown (`#AA5500`).

The same 16 colors are EGA's and VGA's defaults and the DOS text-mode
colors. VGA stores 6 bits per channel, so some tables write `A8` instead
of `AA`. The Linux text console uses exactly these 16 values too
(`drivers/tty/vt/vt.c` in the kernel), but in ANSI order, where 1 is red
and 4 is blue, the reverse of CGA's 1 blue and 4 red.

Not every "CGA/EGA/VGA" table agrees. Wikipedia's comparison of terminal
colors
([ANSI escape code](https://en.wikipedia.org/wiki/ANSI_escape_code))
has a column of that name with different numbers, such as red 196
instead of 170 and dark gray 78 instead of 85, apparently adjusted for
how the colors looked on screen. This preset uses the digital values,
as the CGA article and the Linux kernel do.

### `ansi16`

The 16 terminal colors in index order: black, red, green, yellow, blue,
magenta, cyan, white, then the bright versions. The ANSI standard names
these colors but defines no RGB values, and every terminal shows them
differently. This preset uses xterm's defaults, which are X11 color
names: red3 `(205, 0, 0)`, blue2 `(0, 0, 238)`, gray90, gray50, and so on;
bright blue is `(92, 92, 255)`. For the Linux console's colors, use
`cga16`: the same values, in a different order.

### `ansi256`

xterm's 256-color palette:

| Indices | What | Values |
|---|---|---|
| 0–15 | the 16 terminal colors (`ansi16`) | follow the terminal's theme in real terminals |
| 16–231 | a 6×6×6 color cube, index 16 + 36r + 6g + b | each channel one of 0, 95, 135, 175, 215, 255 |
| 232–255 | 24 grays | 8, 18, 28, …, 238 |

Seven colors appear twice: the cube repeats black, white, and the bright
red, green, yellow, magenta and cyan (xterm's bright blue isn't in the
cube). That leaves 249 distinct colors.

### `c64`

The Commodore 64's 16 colors in VIC-II index order: black, white, red,
cyan, purple, green, blue, yellow, orange, brown, light red, dark grey,
grey, light green, light blue, light grey. There's no official RGB
definition. These are the values of Colodore (2017), Pepto's own revision
of his 2001 model, which was long the usual reference. Its colors are
more saturated, so dithered pictures keep more of their color. The model
takes a display's settings; these values, as in VICE's `colodore.vpl`,
are brightness 47.5, contrast 100 and saturation 70 (its defaults, 50,
100 and 50, give duller colors). Versions up to 0.1.1 used the 2001
values.

### `zxSpectrum` (`zx15`)

The ZX Spectrum's 8 colors (black, blue, red, magenta, green, cyan,
yellow, white) at normal brightness, then the 7 non-black ones at
BRIGHT, since bright black is just black: 15 colors. The real colors
were never measured. This preset uses the common model of normal = 85%
of bright: `0xD8` against `0xFF`. Many emulators use `0xD7` or `0xCD`
instead.

As a palette, it gives each pixel a Spectrum color, but **not the real
Spectrum look**: the machine allowed only 2 colors in each 8×8 cell, an
ink and a paper, both normal or both bright. For that look, use the CLI's
`--machine zx-spectrum`, or in the library `Puregrain.Machine.ZxSpectrum`
with `Puregrain.Cells` (see
[machine-screens/zx-spectrum.md](machine-screens/zx-spectrum.md)).

### `msx1`

The MSX1's 15 colors, in color-code order from 1 to 15 (code 0 is
transparent): black, medium green, light green, dark blue, light blue,
dark red, cyan, medium red, light red, dark yellow, light yellow, dark
green, magenta, gray, white. So a color's code is its index plus 1. The
video chip, Texas Instruments' TMS9918A and its family (the same chip
drives the ColecoVision, the SG-1000 and the TI-99/4A), puts out analog
signals, not RGB, and emulators differ widely: some show the colors at
about half their full saturation, others at full. These are WebMSX's
default, its palette "V9928", which it credits to Fabio R. Schmidlin:
about half the full saturation, as WebMSX and RECOIL show the colors by
default and openMSX most machines, with neutral black, gray and white,
so gray pictures dither among true grays. The library also has MAME's
values, more vivid, as `Puregrain.Machine.Msx.mamePalette`.

As a palette, it gives each pixel an MSX color, but **not the real MSX1
look**: SCREEN 2 allows only 2 colors in each 8×1 cell. For that look,
use the CLI's `--machine msx1-screen2`, or in the library
`Puregrain.Machine.Msx` with `Puregrain.Cells` (see
[machine-screens/msx.md](machine-screens/msx.md)).

## Why RGB distance

Plain RGB distance isn't how the eye compares colors; a perceptual
color space such as OKLab (Björn Ottosson, 2020) is closer. So choosing
each pixel's palette color by OKLab distance looked like an improvement.
Measured on the test composite and the sample picture (2026-12-01 and
02), it isn't one:

- **Choosing by OKLab, the error still in RGB:** worse with error
  diffusion. With Floyd–Steinberg, by CIELAB ΔE after a blur, `cga16`
  came out about 55% worse, `c64` 30–45%, `websafe216` 20–30%; and worse
  by OKLab's own measure too. The color is chosen by one measure while
  the error is passed on in another, so the choice stops cancelling the
  error, which piles up: decisions on values outside 0–255 rose, on the
  sample picture with `c64` from 37% to 81%.
- **Without diffusion,** measures disagree: by CIELAB, OKLab's choices
  were worse than RGB's, by OKLab better. With sparse palettes the
  distances are large, beyond what either formula was fitted to.
- **Diffusing the error in OKLab too** is the wrong idea: dots mix in
  light, not in a perceptual space, so the average of the dots comes out
  off. With a dense palette (`websafe216`) it looked good; with `zx15`
  and `c64` like a green dot net over the picture.
- **Machine cells,** each cell's pair chosen by OKLab along the curve of
  the pair's mixes (the mixes in the real space, OKLab only judging
  them): no consistent gain. In six comparisons, ZX and C64, the test
  composite, the sample picture and a picture of a user's, Bayer 2 and 4,
  OKLab looked better in two, RGB in two, and the same in two; ΔE within
  4% either way.

Error diffusion reproduces the *average* of a group of dots, and RGB
distance and an RGB (or light) error do that consistently: the choice
leaves the error the neighbours can best cancel. A perceptual measure
pays off where nothing is diffused, such as choosing a palette for a
picture (planned, [TODO.md](../TODO.md)). The library keeps an exact OKLab
conversion for that (`Puregrain.Internal.Oklab`: CSS Color 4's way and
digits, identical to color.js's results, the same on every engine).

## Not included (yet)

- **Other terminal themes** (Windows' Campbell, Solarized, …): user
  choices rather than standards. Pass your own palette instead:
  `nearestColor` takes any non-empty array of colors.
- **More block-restricted looks:** C64 multicolor modes, and
  pseudo-graphics from block characters (ANSI/Unicode blocks, PETSCII,
  teletext). Like the ZX Spectrum's screen (see above), they choose
  colors per block rather than per pixel, but with other rules. Listed
  as a future extension in [TODO.md](../TODO.md).
- **A perceptual distance measure** (OKLab, CIELAB): measured and not
  adopted; see [Why RGB distance](#why-rgb-distance).
