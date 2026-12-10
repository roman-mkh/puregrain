# puregrain, the command-line tool

Error-diffusion and ordered dithering of PNG images from the command
line, built on the puregrain library in this repository. It reads a PNG,
dithers it with an error-diffusion kernel (Floyd–Steinberg, Atkinson,
Jarvis–Judice–Ninke or one of eight more), with ordered (Bayer)
dithering, or with both combined, and writes the result as a PNG: 1-bit
black and white, a few gray or color levels, a fixed palette, or the
screen of a ZX Spectrum or a Commodore 64, which it can also write as the
machines' own files.

## Install

It needs Node.js 22 or later. On npm it's the package `puregrain`:

```bash
npx puregrain photo.png out.png --palette c64   # without installing anything
npm install --global puregrain                  # or as the command puregrain
```

The examples here run it from a checkout, as `npm run dither-cli -- …`;
with the npm package, write `puregrain …` instead.

## Quick start

From the root of a checkout of this repository:

```bash
npm install               # once: the PureScript toolchain and pngjs
npm run build             # compiles the library and the CLI
npm run generate-images   # test images in samples/: gray and color 512×512, color 256×192

# 1-bit black and white, Floyd–Steinberg
npm run dither-cli -- samples/gray-512.png samples/out-bw.png

# a color image reduced to the 216 web-safe colors
npm run dither-cli -- samples/color-512.png samples/out-websafe.png --palette websafe216

# a color image as 4 levels of gray
npm run dither-cli -- samples/color-512.png samples/out-gray4.png --gray --levels 4

# ordered dithering with the 4×4 Bayer map, no error diffusion
npm run dither-cli -- samples/gray-512.png samples/out-bayer4.png --bayer 4

# a ZX Spectrum screen: two colors per 8×8 cell, in the 2×2 Bayer pattern
npm run dither-cli -- samples/color-256x192.png samples/out-zx.png --machine zx-spectrum --bayer 2

# the sample picture, a photo (pictures/README.md), in the IBM PC's 16 colors
npm run dither-cli -- pictures/macaw-and-toucan.png samples/out-birds.png --palette cga16
```

View the results at **100% zoom**. Any other zoom level resamples the dot
pattern, averaging dots into grays or creating moiré that isn't in the file.

Everything after `--` is passed to the CLI. You can also call the launcher
directly: `node cli/bin/puregrain-cli.mjs INPUT.png OUTPUT ...`. Your
own PNGs work the same way, and `samples/` (gitignored) is a good place to
keep them.

## Usage

```
puregrain INPUT.png OUTPUT [-k|--kernel NAME] [--serpentine]
          [--threshold T | --levels N | --palette NAME] [--bayer N]
          [--machine NAME] [--machine-palette NAME] [--machine-background COLOR]
          [--format NAME] [--tape-name NAME] [--gray] [--gamma NAME]
          [--background RRGGBB] [--fit]
puregrain --check-engine
puregrain --version
```

## Options

| Option | Argument | Default | What it does |
|---|---|---|---|
| `INPUT.png` | path | required | The image to dither: any PNG pngjs can decode (grayscale, RGB, indexed, with or without alpha). Transparent parts are put onto `--background`. |
| `OUTPUT` | path | required | Where to write the result. Its extension picks the format: `.png`, `.scr`, `.tap`, `.prg`, `.art`, `.koa` or `.kla` (both Koala), or `.sc2`, in any case; `--format` overrides it. An existing file is overwritten; the directory must already exist. |
| `-k`, `--kernel` | `floyd-steinberg`, `atkinson`, `jjn`, `stucki`, `burkes`, `sierra-3`, `sierra-2`, `sierra-lite`, `fan`, `shiau-fan`, `shiau-fan-2`, `ostromoukhov`, `zhou-fang`, `none` | `floyd-steinberg`; `none` with `--bayer` | The error-diffusion kernel; `none` passes no error on. `zhou-fang` doesn't combine with `--bayer`. See [Kernels](#kernels). |
| `--serpentine` | | off | Serpentine scanning: every other row runs right to left, starting with the second, with the kernel mirrored on those rows. Needs error diffusion. `ostromoukhov` and `zhou-fang` always scan so. See [Kernels](#kernels). |
| `--threshold` | number `T` | `128` | 1-bit gray: a pixel, with the error diffused into it, becomes black below `T` and white otherwise. |
| `--levels` | whole number `N` ≥ 2 | | `N` evenly spaced levels from 0 to 255, rounded to whole numbers (3 levels: 0, 128, 255). Gray input gets `N` grays; color input gets `N` levels per channel (up to `N`³ colors). |
| `--palette` | `bw`, `websafe216`, `cga16`, `ansi16`, `ansi256`, `c64`, `zx15`, `msx1` | | Each pixel becomes the nearest palette color, with all three channels chosen together. See [Palettes](#palettes). |
| `--bayer` | `N` = 2, 4, 8 or 16 | | Ordered dithering with the `N`×`N` Bayer map, over the `--levels` (2 without it), or inside `--machine`'s cells. Pure by default; combined with error diffusion when `--kernel` names a kernel. See [Ordered dithering](#ordered-dithering). |
| `--machine` | `zx-spectrum`, `c64-hires`, `c64-multicolor`, `msx1-screen2` | | Dithers to a machine's screen, where each cell may use only a few colors, chosen per cell: the ZX Spectrum's, the Commodore 64's hires or multicolor screen, or the MSX1's SCREEN 2. See [Machine screens](#machine-screens). |
| `--machine-palette` | `full`, `normal`, `bright` | `full` | Which of the machine's colors the cells may use. On the ZX Spectrum, `normal` is without BRIGHT, `bright` is BRIGHT only, with black; the other machines offer only `full`. Needs `--machine`. |
| `--machine-background` | a C64 color's name or code: `black` (0), `white` (1), `red` (2), `cyan` (3), `purple` (4), `green` (5), `blue` (6), `yellow` (7), `orange` (8), `brown` (9), `light-red` (10), `dark-grey` (11), `grey` (12), `light-green` (13), `light-blue` (14), `light-grey` (15) | `black` | The background of `--machine c64-multicolor`: the one color every cell may use, besides up to three of its own; also the border in a `.prg`. Only that screen has one. |
| `--format` | `png`, `scr`, `tap`, `prg`, `art`, `koa`, `sc2` | from `OUTPUT`'s extension | The output file's format, for an output name whose extension doesn't say it, or to override it: `--format png` writes a PNG under any name. `scr` is the ZX Spectrum's own screen file, `tap` a tape image that loads and shows it, both for `--machine zx-spectrum` on a 256×192 image; `prg` is a C64 program that shows it, for `--machine c64-hires` or `c64-multicolor` on a 320×200 image, `art` an Art Studio picture, for `c64-hires`, and `koa` a Koala Painter picture, for `c64-multicolor`; `sc2` is the MSX's screen file, which Disk BASIC's `BLOAD` shows, for `--machine msx1-screen2` on a 256×192 image. See [Machine screens](#machine-screens). |
| `--tape-name` | `NAME`, 1 to 10 printable ASCII characters | the output file's name | The name on a tape (`.tap` output), which the Spectrum shows while loading it. Without it, the output file's name without its directory and extension, printable ASCII only, cut to 10 characters; `puregrain` when nothing is left (`фото.tap`). Needs a tape output. |
| `--gray` | | off | Converts a color input to gray before dithering: by luma with `--gamma off`, else to the gray that gives off as much light as the color. See [How the output is chosen](#how-the-output-is-chosen). |
| `--gamma` | `off`, `1.2`, `1.5`, `1.8`, `srgb` | `off` | How the screen turns the stored values into light, which the dithering then keeps: the error and the ordered patterns work in that light. `off` (also `1.0` or `1`) keeps the stored values' average, as dithering traditionally does; `srgb` is linear light. It doesn't adjust the picture. See [Gamma](#gamma). |
| `--background` | `RRGGBB`, six hex digits without `#`, in any case | `ffffff` (white) | The color under a picture's transparent parts, and around a picture `--fit` doesn't stretch to the screen's edges. Mixed in the light of `--gamma`. Accepted where it doesn't show. See [Transparency and fitting](#transparency-and-fitting). |
| `--fit` | | off | Fits a picture of any size to `--machine`'s screen: scaled down, never up, to cover it, centered, cropped where it overflows. Needs `--machine`. See [Transparency and fitting](#transparency-and-fitting). |
| `--check-engine` | | | Checks that this JavaScript engine computes the light curves exactly as the reference does, then exits: 0 if it does, 1 if not. Takes no other arguments. |
| `--version` | | | Prints the version, `puregrain X.Y.Z`, and exits. It's the library's: the CLI isn't released on its own, and a release holds both. |
| `-h`, `--help` | | | Shows the help and exits. |

`--threshold`, `--levels` and `--palette` are alternatives; give at most
one. With none of them, the CLI behaves as `--threshold 128`. `--bayer`
works over levels: give it alone or with `--levels`, not with `--threshold`
or `--palette`. Without `--kernel`, it passes no error on: pure ordered
dithering. Every other mode uses Floyd–Steinberg unless `--kernel` says
otherwise. `--machine` defines all the colors itself, so it combines
with none of `--threshold`, `--levels` and `--palette`; with `--bayer`,
it uses ordered dithering inside the cells. `--machine-palette` and `--fit`
need `--machine`, and `--machine-background` needs `--machine c64-multicolor`. `--kernel`, `--gray`, `--gamma` and `--background` work with every mode,
except `--kernel zhou-fang` with `--bayer`: Zhou–Fang raises the
threshold by noise, and the Bayer map sets it already.
`--serpentine` works with every mode that diffuses error; with
`--kernel none`, or `--bayer` without `--kernel`, no error is passed on,
so the rows' direction would change nothing, and it's rejected. A `.scr` or `.tap` output, or `--format scr` or `tap`,
holds the ZX Spectrum's screen, so it needs `--machine zx-spectrum`; a
`.prg` holds a C64 screen, so it needs `--machine c64-hires` or
`c64-multicolor`; an `.art` holds a hires screen, so it needs `--machine
c64-hires`; a `.koa` or `.kla` holds a multicolor screen, so it needs
`--machine c64-multicolor`; an `.sc2` holds an MSX1 SCREEN 2, so it needs `--machine msx1-screen2`; `--tape-name` needs a tape. An
output whose extension names no format, `out.jpg` say, is rejected
unless `--format` says what to write.

## How the output is chosen

| Mode | Gray input (or `--gray`) | Color input |
|---|---|---|
| `--threshold T` (default) | gray, 1-bit | converted to gray, then 1-bit |
| `--levels N` | gray, `N` levels | each channel on its own, `N` levels per channel |
| `--bayer N`, with or without `--levels L` | gray, ordered over `L` levels (2 without `--levels`) | each channel on its own, ordered over `L` levels per channel |
| `--palette NAME` | whole pixel → nearest palette color | whole pixel → nearest palette color |
| `--machine NAME` | the machine's colors, cell by cell | the machine's colors, cell by cell |

- **Gray or color?** An input counts as gray when every pixel has
  r = g = b, whatever color type the PNG file declares.
- **Output file type:** gray results are written as 8-bit grayscale PNGs,
  everything else as 8-bit RGB PNGs. Alpha is never written. As `.scr`
  or `.tap`, the output is the ZX Spectrum's screen file or a tape image
  instead, as `.prg`, `.art` or `.koa` a C64 program, an Art Studio
  picture or a Koala Painter picture, and as `.sc2` the MSX's screen file.
- **Per channel versus whole pixel.** There are two ways to dither color:
  - `--levels` treats red, green and blue as three independent gray
    images (the project calls this *scalarED*).
  - `--palette` picks one palette color for the whole pixel, comparing all
    three channels at once (*vectorED*). That's the only way to reach a
    palette that isn't a regular grid of per-channel levels.
- **Gray conversion** (`--gray`, or `--threshold` on a color input) uses
  Rec. 601 luma, 0.299 R + 0.587 G + 0.114 B, on the stored values, with
  `--gamma off`. Under a curve, it gives the gray that gives off as much
  light as the color, 0.2126 R + 0.7152 G + 0.0722 B on the channels'
  light, so saturated colors come out lighter: pure blue is 76 instead of
  29. A pixel that is already gray keeps its exact value, under every
  gamma. The weighted sum would land
  one floating-point step low for 65 of the 256 gray levels, and that can
  flip a dot exactly at a threshold.

## Gamma

```bash
# keep the light: for a picture seen at 100%, one dot per screen pixel
npm run dither-cli -- samples/gray-512.png samples/out-srgb.png --gamma srgb

# the compromise, for a picture seen both at 100% and scaled
npm run dither-cli -- samples/color-512.png samples/out-g15.png --levels 4 --kernel atkinson --gamma 1.5

# check this engine's arithmetic for the curves
npm run dither-cli -- --check-engine
```

A screen gives off only about a fifth of white's light for the stored
gray 128, and the eye averages the dots' light. With `--gamma off`, the
default, the dithering keeps the average of the stored values, as it
always has: right where the picture is scaled before it's seen (a phone,
a HiDPI screen, a page that fits it), too light at 100%. With `srgb` it
keeps the light: right at 100%, too dark when scaled. `1.5` is the
compromise, never far off either way. For machine screens, keep `off`.
The nearest level or palette color is still chosen on the stored values,
thresholds and levels mean what you type, and the output is exactly the
levels', the palette's or the machine's colors. Every input counts as
sRGB: color profiles aren't read.

Which value for which view, measured, and what it costs:
[docs/gamma.md](../docs/gamma.md). The curves are computed exactly, so
every correct JavaScript engine gives the same results; `--check-engine`
makes sure on this one; if it fails, it lists what differed on standard
error.

## Kernels

| Name | Error goes to | Character |
|---|---|---|
| `floyd-steinberg` | 4 neighbours: 1 to the right, 3 in the row below | The classic. Fine texture; at tones very near black or white, dots tend to line up into curved diagonal strings ("worms"). |
| `atkinson` | 6 neighbours over the next 2 rows, but only **3/4** of the error | Throws a quarter of the error away on purpose: crisper, higher contrast, but dark and light tones get pushed toward solid black and white, losing detail there. About 1.5× Floyd–Steinberg's time. |
| `jjn` (Jarvis–Judice–Ninke) | 12 neighbours over the next 2 rows | Error spread widest, for the smoothest texture. Slow: about 2.5× Floyd–Steinberg's time. |
| `stucki` | 12 neighbours over the next 2 rows | Like `jjn`, with other weights, for a clean, sharp result. |
| `burkes` | 7 neighbours: 2 to the right, 5 in the row below | `stucki` without its last row: faster, at a small cost in quality. |
| `sierra-3` | 10 neighbours over the next 2 rows | Results like `jjn`'s, with fewer neighbours. |
| `sierra-2` | 7 neighbours: 2 to the right, 5 in the row below | A faster `sierra-3`, over one row below. |
| `sierra-lite` | 3 neighbours: 1 to the right, 2 in the row below | Results like Floyd–Steinberg's, with one neighbour fewer. |
| `fan` | 4 neighbours: 1 to the right, 3 in the row below | Floyd–Steinberg with one weight moved: its 1/16 from below-right to two columns left. |
| `shiau-fan` | 4 neighbours: 1 to the right, 3 in the row below | Made to reduce Floyd–Steinberg's worms, with weights in eighths. |
| `shiau-fan-2` | 5 neighbours: 1 to the right, 4 in the row below | The same aim, reaching three columns to the left. |
| `ostromoukhov` | 3 neighbours: 1 to the right, 2 in the row below, with weights that depend on the pixel's tone | Ostromoukhov's variable-coefficient error diffusion: one set of weights per gray, tuned so that flat areas come out as even patterns, without the lines and lattices Floyd–Steinberg draws in its worst grays. With more than two levels, a pixel's weights follow where its value lies between the two levels around it. Always scans serpentine, as the method is defined. See [docs/weights-by-tone/ostromoukhov.md](../docs/weights-by-tone/ostromoukhov.md). |
| `zhou-fang` | the same 3, with weights of its own by tone | Zhou and Fang's error diffusion with threshold modulation: Ostromoukhov's method with its own weights, and a threshold raised at random by a strength that depends on the tone. The noise breaks up the regular patterns Ostromoukhov's method still shows in the mid-tones, for a little more grain. With more than two levels, the threshold between two levels is raised by a share of their interval; per channel, by each channel's tone; in machine cells, along the cell's two colors. A palette has no threshold to raise, so with `--palette` it diffuses with its weights alone. The noise comes from the pixel's position, so the same picture comes out the same every time. Always scans serpentine. Not with `--bayer`, whose map sets the threshold already. See [docs/weights-by-tone/zhou-fang.md](../docs/weights-by-tone/zhou-fang.md). |
| `none` | nowhere | No error diffusion: each pixel is decided on its own. With `--bayer`, that's pure ordered dithering, and the default there. With `--threshold` or `--levels`, each pixel is just rounded to a level (posterization). |

For `stucki` to `shiau-fan-2`, the character is as their sources
describe it; they haven't been compared here yet.

`ostromoukhov` and `zhou-fang` always scan serpentine, with or without
`--serpentine`, and the report line says so.

Rows run left to right by default. With `--serpentine`, every other row
runs right to left, starting with the second, and the kernel is mirrored
on those rows, so the error still goes to pixels not yet processed. It's
the usual remedy for the patterns error diffusion draws when every row
runs the same way, and works with every kernel and every mode that
diffuses error, machine screens included. On the test images it breaks up
Floyd–Steinberg's worms, at no measurable cost; what it changes and what
it doesn't: [docs/error-diffusion.md](../docs/error-diffusion.md#serpentine-scanning).

Each kernel's weights, sources and history are in
[docs/error-diffusion.md](../docs/error-diffusion.md). Time grows with the
number of neighbours, because each one costs the same per pixel; the
measurements are in [the benchmarks](../docs/benchmarks-dithering.md).

## Ordered dithering

`--bayer N` compares each pixel against a threshold that depends on its
position, taken from the `N`×`N` Bayer matrix repeated across the image.

- **Pure, the default:** regular crosshatch patterns, the same for
  the same gray everywhere, and no "worms". An `N`×`N` map gives `N`² + 1
  patterns between two levels: 17 for `--bayer 4`, 65 for `--bayer 8`.
- **Combined with a kernel,** named with `--kernel`: the Bayer pattern
  decides where the dots land, and error diffusion keeps the tones right.
  The texture is the Bayer one, broken up where diffusion moves a dot.
  Every kernel but `zhou-fang`, whose noise the map would override.
- **Levels and color** work as for `--levels`: `--bayer 4 --levels 4` gives
  4 grays, or 4 levels per channel on color input.
- **Inside a machine's cells:** `--machine NAME --bayer N` puts each
  cell's two colors in the Bayer pattern. See
  [Machine screens](#machine-screens).
- **Not with palettes.** `--bayer` with `--palette` is rejected: ordered
  dithering against a palette needs a different method. For palettes that
  are a grid of per-channel levels, use `--levels` instead: `--bayer 4
  --levels 6` gives exactly the web-safe colors.

The math, the matrices, and what to look for in the results are in
[docs/ordered-dithering.md](../docs/ordered-dithering.md).

## Palettes

| Name | Colors | What it is |
|---|---:|---|
| `bw` | 2 | Black and white |
| `websafe216` | 216 | The web-safe colors |
| `cga16` | 16 | The IBM PC palette (CGA, EGA/VGA default, DOS/Linux console) |
| `ansi16` | 16 | The 16 ANSI terminal colors, as xterm's defaults |
| `ansi256` | 256 | xterm's 256 colors |
| `c64` | 16 | Commodore 64 |
| `zx15` | 15 | ZX Spectrum colors, normal and bright |
| `msx1` | 15 | MSX1 (Texas Instruments' TMS9918A video chip), as WebMSX shows them by default |

Where each palette's values come from, and notes on each, are in
[docs/palettes.md](../docs/palettes.md). Three things matter when using
the CLI:

- **`bw` goes by RGB distance, not brightness.** Pure green comes out
  black. To go by brightness, use the default `--threshold` mode or add
  `--gray`.
- **`--palette websafe216` and `--levels 6` produce byte-identical
  files,** and `--levels 6` is a little faster. The same holds for EGA's
  full 64 colors and `--levels 4`.
- **`--palette zx15` gives each pixel a Spectrum color, not the real
  Spectrum look.** The machine allowed only 2 colors per 8×8 cell:
  for that, use `--machine zx-spectrum` (see [Machine screens](#machine-screens)).
  The same holds for `--palette c64` and `--machine c64-hires` or
  `c64-multicolor`, and for
  `--palette msx1` and `--machine msx1-screen2`.

## Machine screens

`--machine NAME` dithers to a machine's screen, where each cell, 8×8
pixels or on the MSX 8×1, may use only a few colors: two, or on the C64's
multicolor screen the background and up to three of its own. Each cell
gets the colors that fit its pixels best, and its pixels are dithered with
just those.

| `--machine` | Screen | Colors per cell | Its own files |
|---|---|---|---|
| `zx-spectrum` | ZX Spectrum, 256×192 | an ink and a paper, both normal or both bright | `.scr`, `.tap` |
| `c64-hires` | Commodore 64, hires mode, 320×200 | any two of 16, a foreground and a background | `.prg`, `.art` |
| `c64-multicolor` | Commodore 64, multicolor mode, 320×200 in pixels twice as wide (160×200) | the screen's background (`--machine-background`, black by default) and up to three of the other 15 | `.prg`, `.koa` (`.kla`) |
| `msx1-screen2` | MSX1, SCREEN 2, 256×192, cells of 8×1 | any two of 15, a foreground and a background | `.sc2` |

How that works, what it looks like, and each machine's colors and files
are described in [docs/machine-screens/](../docs/machine-screens/README.md).

- **Which mode:** it depends on the picture. Ordered dithering inside the
  cells: `--bayer 2` gives the look of the time, the patterns the
  period's artists used; `--bayer 4` suits smooth shading, and `--bayer 8`
  and `--bayer 16` are smoother still. `--kernel atkinson`, error
  diffusion, suits photos with fine detail; on the Spectrum, two steps
  are an alternative worth trying for photos. Floyd–Steinberg, the default without `--bayer`, can leave streaks, long ones on the MSX1: avoid it there. Details, and how this was
  found: [which mode for which
  picture](../docs/machine-screens/README.md#which-mode-for-which-picture).
- **Options:** any `--kernel` works; `--kernel none` gives flat cells.
  `--bayer N` gives ordered dithering inside the cells, with no error
  passed on unless `--kernel` names a kernel. On the Spectrum,
  `--machine-palette normal` uses normal brightness only: neighbouring
  cells never switch between normal and BRIGHT, so large light areas stay
  even, and the picture is calmer; `--machine-palette bright` uses BRIGHT
  only, for vivid pictures. The other machines offer only `full`. On the
  C64's multicolor screen, `--machine-background` sets the color every
  cell shares, by name or code, `--machine-background blue` or `6`; it's
  not searched for, so pick one that's common in the picture. `--gray`
  converts the input to gray first.
- **Size:** a PNG can have any size, a poster in a machine's style, say;
  the CLI then prints a note. A machine's own files need exactly its
  screen's size, 256×192 (the Spectrum, the MSX) or 320×200 (the C64): for
  any other size the CLI stops with an error before dithering, unless
  `--fit` fits the picture to the screen first (see [Transparency and
  fitting](#transparency-and-fitting)). Resizing with another tool works
  too, for a fit of your own: ImageMagick's `magick photo.png -resize
  '256x192!' screen.png` stretches the picture to the screen (the `!`
  ignores the aspect ratio).
- **Output:** an RGB PNG, or a machine's own file, by the output's
  extension:
  - `.scr`: the Spectrum's screen memory, 6912 bytes, which emulators
    open (Fuse: File → Open SCR Screenshot).
  - `.tap`: a Spectrum tape that loads and shows the picture by itself.
    Open it in an emulator, or type `LOAD ""` on a Spectrum. The name on
    the tape is `--tape-name`'s, or else the output file's name, without
    its directory and extension, cut to 10 characters.
  - `.prg`: a C64 program that shows the picture by itself, 14,145 bytes,
    hires or multicolor. Open it in an emulator, which starts it, or
    `LOAD` and `RUN` it on a C64; a key ends it, and the screen is as
    before.
  - `.art`: an Art Studio picture, 9009 bytes, the C64's best-known hires
    picture format, which many viewers and converters open, such as those
    built on [RECOIL](https://recoil.sourceforge.net/).
  - `.koa` or `.kla`: a Koala Painter picture, 10,003 bytes, the C64's
    best-known multicolor format, which those viewers open too; the two
    extensions name the same file.
  - `.sc2`: the MSX's video memory as Disk BASIC's `BSAVE` saves it,
    14,343 bytes, which many viewers open too. To show it on an MSX1 with
    a disk drive, or in an emulator such as [WebMSX](https://webmsx.org/)
    with the file on its disk, run
    `10 COLOR 15,1,1:SCREEN 2:BLOAD "PIC.SC2",S` and `20 GOTO 20`
    (keep the space after `BLOAD`; CTRL+STOP ends it).

  The CLI writes only the format you choose; for several, run it once per
  format, as `npm run dither:zx`, `npm run dither:c64`, `npm run dither:c64mc`
  and `npm run dither:msx1` do. The files'
  layouts, and emulators and viewers to try them in:
  [zx-spectrum.md](../docs/machine-screens/zx-spectrum.md),
  [c64.md](../docs/machine-screens/c64.md), [msx.md](../docs/machine-screens/msx.md).
- **Speed:** like the other color modes, it's several times slower than
  gray dithering; a large poster can take minutes. Pure ordered dithering
  is faster than error diffusion, since no error is passed on.

The library side is `Puregrain.Cells` (cells of any size, with any
candidate colors), `Puregrain.Machine.ZxSpectrum` (the Spectrum's
screen mode, and `toScr` and `toTap` for its files),
`Puregrain.Machine.C64` (the C64's hires and multicolor screen modes, and
`toHiresPrg`, `toArtStudio`, `toMulticolorPrg` and `toKoala` for their
files) and `Puregrain.Machine.Msx` (the MSX1's SCREEN 2, and `toSc2` for
its file).

## Transparency and fitting

Before dithering, the CLI prepares the picture as
[puregrain lab](../web/README.md) does, by the same rules, so the two give
the same pixels:

- **Transparent parts** are put onto `--background`, white unless you
  give another color, `--background 2a5ac8` say (six hex digits, without
  the `#` of CSS, which a shell would need quoted). Each channel is mixed
  as color × alpha + background × (1 − alpha), rounded; under a `--gamma`
  other than `off`, in that curve's light. An opaque picture is left as it
  is, whatever the background.
- **`--fit`**, with `--machine`, fits a picture of any size to the
  machine's screen: scaled down, never up, until it covers the screen,
  centered, and cropped where it overflows; a picture smaller than the
  screen stays as it is, centered on `--background`. Scaling averages
  the pixels each screen pixel covers, by their share of it (in the
  curve's light under a `--gamma`), the same on every computer. Then a
  machine's own files work for any picture. A picture of the screen's
  size is left as it is.

The report says what was done, after the `Read` line:

```
Read photo.png: 512x512, color
Fitted to a ZX Spectrum screen, 256x192: scaled down from 512x512 to 256x256, cropped to the screen
```

or `Transparent parts put onto the background, ffffff`, and for a small
picture `Fitted to …: not scaled, the background, 2a5ac8, around it`.

The library side is `Puregrain.Preprocess` (`flatten`, `placement`,
`fit`).

## Examples

### Gray

```bash
# three kernels on the same image
npm run dither-cli -- samples/gray-512.png samples/fs.png  --kernel floyd-steinberg
npm run dither-cli -- samples/gray-512.png samples/atk.png --kernel atkinson
npm run dither-cli -- samples/gray-512.png samples/jjn.png --kernel jjn

# Floyd-Steinberg with serpentine scanning: every other row right to left
npm run dither-cli -- samples/gray-512.png samples/fs-serpentine.png --serpentine

# 4 gray levels instead of 2
npm run dither-cli -- samples/gray-512.png samples/gray4.png --levels 4

# a different threshold
npm run dither-cli -- samples/gray-512.png samples/t96.png --threshold 96
```

Moving the threshold doesn't make the image lighter or darker, because
error diffusion preserves the average tone. On `samples/gray-512.png` the
input's average brightness is 135.5, and the outputs average 135.7, 135.5
and 135.4 at thresholds 64, 128 and 192. What changes is the texture, and
where the first dots appear in very dark or very light areas.

### Color

```bash
# 2 levels per channel: the 8 corners of the RGB cube
npm run dither-cli -- samples/color-512.png samples/c8.png --levels 2

# 4 levels per channel: up to 64 colors (also EGA's full palette)
npm run dither-cli -- samples/color-512.png samples/levels4.png --levels 4

# the web-safe palette (same result as --levels 6)
npm run dither-cli -- samples/color-512.png samples/websafe.png --palette websafe216

# pure black and white, chosen per color pixel ...
npm run dither-cli -- samples/color-512.png samples/bw-color.png --palette bw
# ... versus by brightness
npm run dither-cli -- samples/color-512.png samples/bw-gray.png
```

### Retro and terminal palettes

```bash
npm run dither-cli -- samples/color-512.png samples/cga.png --palette cga16
npm run dither-cli -- samples/color-512.png samples/c64.png --palette c64
npm run dither-cli -- samples/color-512.png samples/zx15.png --palette zx15   # colors only, see Machine screens

# xterm's 256 colors, e.g. as the basis for terminal art
npm run dither-cli -- samples/color-512.png samples/xterm.png --palette ansi256
```

A different kernel changes the character of the result as much as the
palette does: try `--kernel atkinson` with `c64` or `zx15`.

### Ordered (Bayer)

```bash
# pure ordered dithering with the 4×4 and the 8×8 map
npm run dither-cli -- samples/gray-512.png samples/bayer4.png --bayer 4
npm run dither-cli -- samples/gray-512.png samples/bayer8.png --bayer 8

# the 4×4 map combined with Floyd–Steinberg
npm run dither-cli -- samples/gray-512.png samples/bayer4-fs.png --bayer 4 --kernel floyd-steinberg

# color: 4 levels per channel, or exactly the web-safe colors (6 levels)
npm run dither-cli -- samples/color-512.png samples/bayer4-color.png --bayer 4 --levels 4
npm run dither-cli -- samples/color-512.png samples/bayer4-websafe.png --bayer 4 --levels 6
```

### Machine screens

```bash
# a ZX Spectrum screen, ordered dithering inside the cells with the 2×2 and the 4×4 Bayer map
npm run dither-cli -- samples/color-256x192.png samples/zx-bayer2.png --machine zx-spectrum --bayer 2
npm run dither-cli -- samples/color-256x192.png samples/zx-bayer4.png --machine zx-spectrum --bayer 4

# error diffusion inside the cells, with Floyd–Steinberg (the default without --bayer) and with Atkinson
npm run dither-cli -- samples/color-256x192.png samples/zx.png --machine zx-spectrum
npm run dither-cli -- samples/color-256x192.png samples/zx-atk.png --machine zx-spectrum --kernel atkinson

# flat cells: each pixel just the nearer of its cell's two colors
npm run dither-cli -- samples/color-256x192.png samples/zx-flat.png --machine zx-spectrum --kernel none

# a poster in the Spectrum's style, at 512×512 (the CLI notes the size)
npm run dither-cli -- samples/color-512.png samples/zx-poster.png --machine zx-spectrum --bayer 2

# the Spectrum's own screen file, and a tape that loads it (256×192 only),
# the tape named COLORS while it loads
npm run dither-cli -- samples/color-256x192.png samples/zx-bayer2.scr --machine zx-spectrum --bayer 2
npm run dither-cli -- samples/color-256x192.png samples/zx-bayer2.tap --machine zx-spectrum --bayer 2 --tape-name COLORS

# the C64's hires screen, with the 2×2 Bayer map and with Atkinson
npm run dither-cli -- samples/color-320x200.png samples/c64-bayer2.png --machine c64-hires --bayer 2
npm run dither-cli -- samples/color-320x200.png samples/c64-atk.png --machine c64-hires --kernel atkinson

# a C64 program that shows the picture, and an Art Studio picture (320×200 only)
npm run dither-cli -- samples/color-320x200.png samples/c64-bayer2.prg --machine c64-hires --bayer 2
npm run dither-cli -- samples/color-320x200.png samples/c64-bayer2.art --machine c64-hires --bayer 2

# any picture fitted to the Spectrum's screen, as a tape; a smaller one centered on the C64's, on blue
npm run dither-cli -- samples/color-512.png samples/zx-fit.tap --machine zx-spectrum --fit --bayer 2
npm run dither-cli -- samples/color-256x192.png samples/c64-fit.png --machine c64-hires --fit --background 2a5ac8 --bayer 2

# the C64's multicolor screen on a blue background, as a PNG and a Koala picture
npm run dither-cli -- samples/color-320x200.png samples/c64mc-bayer2.png --machine c64-multicolor --machine-background blue --bayer 2
npm run dither-cli -- samples/color-320x200.png samples/c64mc-bayer2.koa --machine c64-multicolor --machine-background blue --bayer 2
```

### Shortcuts

`package.json` has ready-made scripts, all writing to `samples/output-*`:

| Script | Runs |
|---|---|
| `npm run dither:fs` / `dither:atkinson` / `dither:jjn` | `gray-512.png`, 1-bit, with that kernel |
| `npm run dither:color:levels` | `color-512.png` with `--levels 4` |
| `npm run dither:color:websafe` | `color-512.png` with `--palette websafe216` |
| `npm run dither:color:bw` | `color-512.png` with `--palette bw` |
| `npm run dither:bayer` | `gray-512.png` with `--bayer 4 --kernel none` |
| `npm run dither:bayer:fs` | `gray-512.png` with `--bayer 4 --kernel floyd-steinberg` |
| `npm run dither:color:bayer` | `color-512.png` with `--bayer 4 --kernel none --levels 4` |
| `npm run dither:zx` | `color-256x192.png` with `--machine zx-spectrum`: `--bayer 2` as a PNG, a screen file and a tape (`.scr`, `.tap`), and `--bayer 4` and `--kernel atkinson` as PNGs, to compare |
| `npm run dither:c64` | `color-320x200.png` with `--machine c64-hires`: `--bayer 2` as a PNG, a program and an Art Studio picture (`.prg`, `.art`), and `--bayer 4` and `--kernel atkinson` as PNGs, to compare |
| `npm run dither:c64mc` | `color-320x200.png` with `--machine c64-multicolor`: `--kernel atkinson` as a PNG, a program and a Koala Painter picture (`.prg`, `.koa`), and `--bayer 2` and `--bayer 4` as PNGs, to compare |
| `npm run dither:msx1` | `color-256x192.png` with `--machine msx1-screen2`: `--bayer 2` as a PNG and a screen file (`.sc2`), and `--bayer 4` and `--kernel atkinson` as PNGs, to compare |

## Output and timing

The CLI reports each step on standard output:

```
Read samples/gray-512.png: 512x512, gray
Dithered in 458.1 ms (floyd-steinberg, threshold 128.0, gray)
Wrote samples/out-bw.png (grayscale PNG)
```

With a gamma other than `off`, the `Dithered in` line names it:
`(floyd-steinberg, threshold 128.0, gamma srgb, gray)`.

The `Dithered in` time covers the dithering only. It excludes PNG
decoding and encoding, gray conversion and Node startup, so it's the
number to use for benchmarks. Expect it to vary noticeably from run to
run; compare the median of several runs. Error messages go to standard
error.

## Exit codes

| Code | When |
|---|---|
| `0` | Success, `--help`, `--version`, or `--check-engine` passing. |
| `1` | Anything else: `--check-engine` failing, invalid options, an input that can't be read or decoded, an image that isn't 256×192 for a `.scr`, `.tap` or `.sc2` output or 320×200 for a `.prg`, `.art` or `.koa` (without `--fit`), an output that can't be written, or the CLI not built yet. |

## Limitations

- PNG only, apart from the ZX Spectrum's screen file and tape as output.
- Transparency is put onto a background on input, never written.
- Every input counts as sRGB: color profiles aren't read, so a picture in
  Adobe RGB, say, comes out a little off under `--gamma` (see [Gamma](#gamma)).
- Palette matching uses plain RGB distance, which isn't perceptual (see
  `bw` above).
- Ordered dithering works over levels or inside a machine's cells, not
  against a palette, and only with the Bayer maps (the library also takes
  custom maps).
- It's pure PureScript on Node: about 2 µs per pixel with Floyd–Steinberg
  and a threshold, so roughly 0.4 s for 512×512 and 2 s for 1024×1024 on
  the development machine. The color modes take about 2 to 5 times as
  long, and ordered dithering without diffusion (`--bayer N` alone) about
  a third. Details, for every mode and for `floyd-steinberg`, `atkinson`
  and `jjn`, are in [the benchmarks](../docs/benchmarks-dithering.md).

## Development

- The CLI is the `puregrain-cli` package of the spago workspace
  (`cli/spago.yaml`), depending on the `puregrain` library package. Its
  sources are in `cli/src/Puregrain/Cli/`:
  - `Main.purs` does the I/O: reads the input, times the dithering, writes
    the output.
  - `Pipeline.purs` makes the decisions, as pure functions: gray or color
    processing, which quantizer, and the gray conversion.
  - `Options.purs` parses the command line with the `optparse` package, a
    port of Haskell's optparse-applicative. Each kernel and palette name is
    defined once there; the parser and the help text are derived from it.
    Checks across options that optparse can't express (`--bayer` only with
    `--levels` or `--machine`, `scr` and `tap` output only with
    `--machine zx-spectrum`, `prg` only with a C64 screen, `art` only with
    `--machine c64-hires`, `koa` only with `--machine c64-multicolor`,
    `sc2` only with `--machine msx1-screen2`, `--machine-background` only
    with `c64-multicolor`) are
    in `resolve`, and reported like
    optparse's own errors. `resolve` also picks the default kernel, which
    depends on `--bayer`, and the format, from `--format` or else the
    output's extension.
  - `Png.purs` and `Png.js` read and write PNGs through pngjs, and
    `Timing.purs` and `Timing.js` time the dithering. That's all the
    JavaScript in the package: the screen file is written from PureScript,
    with the `node-fs` package.
- Tests live in `cli/test/`. `OptionsSpec` checks the command-line
  contract documented here (defaults, options, rejected command lines,
  exit codes) on the real parser. `PipelineSpec` checks the "How the output
  is chosen" table and the gray conversion. `npm test` runs them together
  with the library's tests.
- `cli/bin/puregrain-cli.mjs` is the launcher. It runs the compiled code
  from `output/` without rebuilding, so run `npm run build` after changing
  any source.
- With spago alone, `npx spago run -p puregrain-cli -m Puregrain.Cli.Main
  -- IN.png OUT.png ...` compiles what changed, then runs the tool with
  everything after `--`: handy for a quick try after editing the code.
  For benchmarks use the launcher, which never rebuilds.
- `npm run check:cli` runs end-to-end checks of exact properties, such as
  "`--palette websafe216` and `--levels 6` give identical files". They are
  described in [Test images → Exact checks](../docs/test-images.md#exact-checks).
- What the test images contain and what to look for:
  [docs/test-images.md](../docs/test-images.md).
