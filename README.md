# <img src="logo/zx/lockup.svg" width="540" alt="puregrain">

[![CI](https://github.com/roman-mkh/puregrain/actions/workflows/ci.yml/badge.svg)](https://github.com/roman-mkh/puregrain/actions/workflows/ci.yml)
[![Pursuit](https://pursuit.purescript.org/packages/purescript-puregrain/badge)](https://pursuit.purescript.org/packages/purescript-puregrain)
[![npm](https://img.shields.io/npm/v/puregrain)](https://www.npmjs.com/package/puregrain)
[![npm downloads](https://img.shields.io/npm/dm/puregrain)](https://www.npmjs.com/package/puregrain)
[![License: MIT](https://img.shields.io/github/license/roman-mkh/puregrain)](LICENSE)
[![Try online: puregrain lab](https://img.shields.io/badge/try_online-puregrain_lab-blue)](https://roman-mkh.github.io/puregrain/)

Error-diffusion and ordered dithering in PureScript: Floyd–Steinberg,
Atkinson, Jarvis–Judice–Ninke and Bayer, for grayscale and color images,
down to a few gray levels, a few levels per color channel, or a fixed
palette such as CGA or the Commodore 64. It comes with a
[command-line tool](cli/README.md) for PNG images, and
[puregrain lab](https://roman-mkh.github.io/puregrain/), a web app that
dithers pictures in the browser.

![A scarlet macaw's head three times: the original photo, dithered to 16 colors, and to black and white; under each, a circle magnifies the eye seven times, where the single pixels show](pictures/showcase.png)

The macaw from the [sample picture](pictures/README.md): as it is,
dithered to the PC's 16 colors (CGA), and to black and white, both with
Floyd–Steinberg. The circles magnify the eye seven times. Made with the
command-line tool, without installing anything (Node.js 22 or later):

```bash
npx puregrain macaw-and-toucan.png colors.png --palette cga16
npx puregrain macaw-and-toucan.png bw.png --palette bw
```

To run them, save [the picture](https://raw.githubusercontent.com/roman-mkh/puregrain/master/pictures/macaw-and-toucan.png)
first, or download it with
`curl -LO https://raw.githubusercontent.com/roman-mkh/puregrain/master/pictures/macaw-and-toucan.png`
(in Windows PowerShell, `curl.exe`).

> **Status: first release (0.x).** The library works and is tested.
> Before 1.0, a breaking change raises the minor version (0.1 → 0.2);
> [CHANGELOG.md](CHANGELOG.md) lists the changes. API reference:
> [Pursuit](https://pursuit.purescript.org/packages/purescript-puregrain).
> The command-line tool is on npm, as the package `puregrain`; a
> JavaScript API for the library comes later.

## What it does

- **Error diffusion with a choice of kernel:** Floyd–Steinberg, Atkinson,
  Jarvis–Judice–Ninke, Stucki, Burkes, three Sierras, Fan and two by Shiau
  and Fan, or your own (a list of neighbour offsets and weights, checked
  when you build it); every row left to right, or serpentine, every other
  row right to left. See [docs/error-diffusion.md](docs/error-diffusion.md).
- **Weights by tone:** Ostromoukhov's variable-coefficient error diffusion,
  one set of weights per gray, for even patterns in flat areas, and Zhou
  and Fang's, which adds a threshold raised by noise against the patterns
  that remain in the mid-tones. See
  [docs/weights-by-tone/](docs/weights-by-tone/README.md).
- **Grayscale and color.** For color there are two approaches:
  - dither each channel on its own, e.g. 4 levels per channel;
  - or pick the nearest color from a palette, looking at the whole pixel.
- **Ordered (Bayer) dithering:** Bayer matrices of any power-of-2 size,
  or your own threshold map; on its own, or combined with error diffusion.
  See [docs/ordered-dithering.md](docs/ordered-dithering.md).
- **Linear light, when you want it:** a gamma (sRGB's curve, or 1.2, 1.5
  or 1.8) makes the dithering keep the light a screen gives off, not the
  average of the stored values; off by default. Its arithmetic is exact,
  so the library, the command-line tool and puregrain lab give the same
  results on every JavaScript engine. See [docs/gamma.md](docs/gamma.md).
- **Ready-made palettes:** black & white, web-safe, CGA/EGA/VGA, ANSI
  16/256 (xterm), Commodore 64, ZX Spectrum. Every palette's values are
  checked against a cited source. See [docs/palettes.md](docs/palettes.md).
- **Machine screens:** the real look of 8-bit machines whose cells allow
  only a few colors: the ZX Spectrum and the Commodore 64's hires mode,
  two colors per 8×8 cell, with ordered dithering or error diffusion
  inside the cells. Written as a PNG, or as the machine's own files: the
  Spectrum's screen file and a tape that loads it, a C64 program that
  shows the picture, and an Art Studio picture. See
  [docs/machine-screens/](docs/machine-screens/README.md).
- **In memory or as a stream:** dither a whole image at once, or a lazy
  stream of rows, each dithered only when it's needed, so only the rows in
  flight are in memory and the input can even be endless. Or go one row
  at a time from any source, a network stream for example, with your own
  loop.
- **Time grows linearly with the pixel count** (measured up to
  1024×1024). See [docs/benchmarks-dithering.md](docs/benchmarks-dithering.md).

## When to use it, and when not

**Use it when:**

- **You need dithering inside a PureScript program.** Pure functions,
  written entirely in PureScript, with no native dependencies: it runs
  wherever JavaScript runs (Node, browsers).
- **Images are large or streamed.** Rows are dithered one at a time, so
  memory stays small, and the source can be a file or a network stream.

**Look elsewhere when:**

- **Speed matters.** It runs as plain JavaScript; timings per mode and
  kernel are in [the benchmarks](docs/benchmarks-dithering.md). For batches
  of large images or interactive use, a native tool such as ImageMagick
  is the better choice.
- **You need the best photo quality.** Linear light
  ([gamma](docs/gamma.md)) and serpentine scanning are there, but no
  perceptual color distance and no color profiles yet
  (see [Limitations](cli/README.md#limitations)).

## Getting started

### In your browser, without installing anything

[Open the quick start in Try PureScript](https://try.purescript.org/?github=roman-mkh/puregrain/master/examples/try/TryQuickStart.purs),
the language's online editor, which has puregrain among its packages
(the version in its package set, which can lag the latest release).
It's the program below: change the kernel or the threshold, and compare.

### Setting up PureScript

You need Node.js, the PureScript compiler and spago. The official
[Getting Started](https://github.com/purescript/documentation/blob/master/guides/Getting-Started.md)
guide installs them; [spago's documentation](https://github.com/purescript/spago)
covers the current spago (the guide still shows the older `spago.dhall`
files). Tools installed locally, with
`npm install --save-dev purescript spago`, run through `npx`:
`npx spago init`.

### In your PureScript project

```bash
spago init                # only for a new project
spago install puregrain
```

If spago doesn't find puregrain, your project's package set is older than
puregrain; `spago upgrade` moves the project to the latest set.

A first program: a small gray gradient, made in code, and the same gradient
dithered to black and white with Floyd–Steinberg, both printed as text.

```purescript
import Puregrain as P

-- | A small gray image: 8 rows of 32 pixels, from black (0.0) on the left
-- | to white (255.0) on the right.
gradient :: Array (Array Number)
gradient = Array.replicate 8 (map (\x -> toNumber x * 255.0 / 31.0) (Array.range 0 31))

main :: Effect Unit
main = do
  log "The original gradient (shown with 5 shades):"
  log (render gradient)
  log ""
  log "Dithered to black and white with Floyd-Steinberg:"
  log (render (P.ditherImage P.floydSteinberg (P.threshold 128.0) gradient))
```

`ditherImage` takes a kernel (where each pixel's rounding error goes), a
quantizer (which values a pixel may take) and the image: an array of rows,
each an array of pixels. Here a pixel is a gray `Number` from 0.0 (black)
to 255.0 (white); for color, it's `P.RGB`. `render` turns an image into
text; the whole program, ready to run, is
[QuickStart.purs](examples/src/Puregrain/Examples/QuickStart.purs). To
compile it in your own project, also install the packages it imports:
`spago install arrays integers maybe strings`. Run it with
`spago run -m Puregrain.Examples.QuickStart` (in this repository, see
[examples/](examples/README.md)) and your terminal shows the
gradient twice: in 5 shades of gray, then dithered to just black and white,
as dots whose density follows the gray. The examples also compare more ways
to dither the same gradient, and show how to try your own variations in the
REPL.

The library works on arrays of pixels; reading and writing image files is
up to your application (the command-line tool below does it in Node, with
pngjs).

### The command-line tool

Dithers PNG images, without writing code. On npm it's the package
`puregrain`, for Node.js 22 or later:

```bash
npx puregrain photo.png dithered.png --palette c64
```

From a checkout of this repository:

```bash
npm install     # the PureScript compiler, spago, pngjs
npm run build   # compiles the library, the tool and the examples
npm run dither-cli -- photo.png dithered.png --palette c64
```

More examples, every option, and how gray and color output are chosen:
[cli/README.md](cli/README.md).

### puregrain lab, in the browser

Dithers pictures in the browser, with nothing to install:
[roman-mkh.github.io/puregrain](https://roman-mkh.github.io/puregrain/).
The picture stays on your computer. Its settings are the command-line
tool's, and it saves a machine's screen as the machine's own files too.
How to use it, and how to run it from a checkout:
[web/README.md](web/README.md).

### Working on this repository

After `npm install` and `npm run build`:

```bash
npm test                  # the test suites of the library, the tool and the web UI
npm run check             # what CI runs: strict build, tests, end-to-end checks (needs Docker)
npm run generate-images   # test images in samples/
```

How work is done (branches, CI, releases): [CONTRIBUTING.md](CONTRIBUTING.md).

## Repository layout

| Path | What |
|---|---|
| `src/`, `test/` | The library (`Puregrain.*` modules; `Puregrain.Internal.*` are internal) and its tests |
| `cli/` | The command-line tool, a separate package that uses the library |
| `npm/` | The npm package `puregrain`, the command-line tool bundled: its manifest, its page and its build |
| `examples/` | Small example programs, among them the quick start above; a separate package |
| `web/` | puregrain lab, the web UI: the package `puregrain-web`, in Halogen |
| `scripts/` | Test-image generator, benchmark, benchmark chart, end-to-end checks of the CLI, of the npm package and, in three browsers, of the web UI, and the bundles' third-party notices |
| `.github/workflows/` | CI: build, tests and end-to-end checks on every push; on `master` also publishing the web UI on GitHub Pages; on version tags also the release checks and the GitHub Release |
| `docs/` | Documentation (below) |
| `logo/` | The logo, and the script that makes it with puregrain; under its own terms (see [License](#license)) |
| `pictures/` | The sample picture, to try puregrain on: an AI-generated photo of two birds |

The four packages live in one [spago](https://github.com/purescript/spago)
workspace and are built together.

## Documentation

| Document | Contents |
|---|---|
| [examples/README.md](examples/README.md) | The example programs: what each shows, how to run them, the REPL |
| [cli/README.md](cli/README.md) | The command-line tool: installing, quick start, options, examples |
| [npm/README.md](npm/README.md) | The npm package's page: running the command-line tool from npm |
| [web/README.md](web/README.md) | puregrain lab: using it, its settings as the tool's options, browsers, accessibility, development and the manual checklist |
| [pictures/README.md](pictures/README.md) | The sample picture: what it shows, how to try it, where it comes from |
| [docs/error-diffusion.md](docs/error-diffusion.md) | Error diffusion: the 11 kernels, their tables, names and sources, your own kernels, and serpentine scanning |
| [docs/weights-by-tone/](docs/weights-by-tone/README.md) | Methods whose weights depend on the pixel's tone: Ostromoukhov's and Zhou–Fang's |
| [docs/ordered-dithering.md](docs/ordered-dithering.md) | Ordered (Bayer) dithering: thresholds, the matrices, combining it with error diffusion |
| [docs/gamma.md](docs/gamma.md) | Gamma and linear light: the five values, which for which view, measured, and the engine check |
| [docs/exact-arithmetic.md](docs/exact-arithmetic.md) | Why the light curves give the same bits on every JavaScript engine, and how |
| [docs/palettes.md](docs/palettes.md) | The preset palettes: values, sources, equivalences |
| [docs/machine-screens/](docs/machine-screens/README.md) | Machine screens: dithering with cells, which mode for which picture; one page per machine, the ZX Spectrum and the Commodore 64 |
| [docs/test-images.md](docs/test-images.md) | The generated test images, and what to look for in the results |
| [docs/benchmarks-dithering.md](docs/benchmarks-dithering.md) | Current performance, per mode and kernel |
| [docs/benchmarks-fifo.md](docs/benchmarks-fifo.md) | History: how an O(N³) slowdown was found and fixed |
| [CLAUDE.md](CLAUDE.md) | Design decisions and their reasons (kept up to date for the AI assistant used in development) |
| [CHANGELOG.md](CHANGELOG.md) | Changes to the library, per version |
| [CONTRIBUTING.md](CONTRIBUTING.md) | How work is done: setup, branches, CI, versions, releases |
| [TODO.md](TODO.md) | Open work and ideas |

## License

MIT: use it in any project, open or closed, free or commercial; keep the
copyright and license notice. See [LICENSE](LICENSE).

The logo is the exception. It was dithered by puregrain itself, in the
colors of the ZX Spectrum and the Commodore 64, but it isn't under MIT:
its own terms let you use it to refer to puregrain, not as your own
project's logo. See [logo/LICENSE.md](logo/LICENSE.md).
