# Changelog

All notable changes to the `puregrain` library and, under their own
heading, to its command-line tool, the npm package `puregrain`; the two
share their versions. Versions follow
[semantic versioning](https://semver.org); before 1.0, a breaking change
raises the minor version (0.1 → 0.2). A patch never changes output or
options (since 0.7.0): a change of output is a minor version too.

## Unreleased

## 0.7.0 - 2026-12-10

### Added

- `Puregrain.Preprocess`: preparing a picture before it's dithered, by
  the rules puregrain lab uses. `flatten` puts a pixel with transparency
  onto a background color; `placement` says where a picture goes on a
  screen (scaled down, never up, to cover it, centered); `fit` fits a
  picture to a screen by area averaging, the background where it doesn't
  reach. Both mix in the gamma's light under a curve, and give the same
  bytes on every engine.

### Command-line tool

- **Changed output:** a picture with transparency is put onto a
  background color, white by default, before it's dithered, as puregrain
  lab does; until now the colors stored under its transparent parts were
  dithered. Opaque pictures give the same bytes as before.
- `--background RRGGBB`: that color, six hex digits without `#`, mixed
  in the light of `--gamma`; also the color around a picture `--fit`
  leaves smaller than the screen. A line of the report says when the
  picture had transparent parts.
- `--fit`: fits a picture of any size to `--machine`'s screen, as the
  lab does (scaled down, never up, to cover it, centered, cropped), so
  the machines' files work for any picture; a line of the report says
  how. Without `--machine` it's rejected. The note and the error about a
  picture of another size than the screen's now point to it.
- `--tape-name NAME`: the name on a `.tap`'s tape, which the Spectrum
  shows while loading it, 1 to 10 printable ASCII characters; without it,
  the output file's name, as before. It needs a tape output.
- **Changed output:** a tape whose output file's name leaves nothing
  printable (`фото.tap`) is named `puregrain`, as puregrain lab names it;
  until now its name was 10 spaces.

## 0.6.0 - 2026-12-07

### Added

- `Puregrain.Cells`: cells of up to four colors. `colorSet` makes a
  cell palette of one to four colors (`Nothing` for more). A cell's score
  is still the least, over the mixes of its colors, of each pixel's
  squared distance to the mix; when a palette of three or four colors
  ties exactly, the one whose colors lie nearer the pixels wins. Inside
  such a cell, `nearestInCell` takes the nearest color, and
  `orderedInCell` dithers between the two the pixel is best mixed from.
- `withNoiseWeight` (`Puregrain.Cells`): a cost, from 0 (the default,
  as before) to 1, for the dots a mix of colors needs, so that cells of
  four colors don't mix far-apart colors into confetti.
- `withPixelWidth` (`Puregrain.Cells`): wide pixels, each as wide as
  that many of the image's, as on the C64's multicolor screen. Each run
  is averaged (in light under a gamma), the cells are chosen and the rows
  dithered in wide pixels, and each comes out as that many equal pixels.
- The C64's multicolor screen (`Puregrain.Machine.C64`):
  `multicolorScreen`, on a black background, and `multicolorScreenOn`,
  on any of the 16 colors: pixels twice as wide, each cell with the
  background and up to three colors of its own, `MulticolorCell`.
  `toKoala` writes a Koala Painter file (`.koa`, also called `.kla`),
  `toMulticolorPrg` a C64 program that shows the picture, as
  `toHiresPrg` does for hires, its border the background.

### Changed

- **Breaking:** `CellMode` (`Puregrain.Cells`) is opaque, so that
  settings like these can join it without breaking anyone again. Build
  one with `cellMode`, change it with `withCandidates`, `withNoiseWeight`
  and `withPixelWidth`, read it with `modeSize`, `modeCandidates`,
  `modePalette` and `modePixelWidth`:

  ```purescript
  -- before
  mode = { size: { width: 8, height: 8 }, palette: identity, candidates }
  fewer = Zx.screen { candidates = someAttributes }
  -- after
  mode = cellMode { size: { width: 8, height: 8 }, palette: identity, candidates }
  fewer = Zx.screen # withCandidates someAttributes
  ```

  The machine screens' results stay the same.
- Dithering with cells is faster: the command-line tool's machine screens
  take a fifth to nearly half less time.

### Command-line tool

- `--machine c64-multicolor`: the C64's multicolor screen, pixels twice
  as wide, each cell with the background and up to three colors of its
  own, with every kernel and `--bayer`; `--machine-palette` offers only
  `full`.
- `--machine-background COLOR`: that screen's background, by a C64
  color's name or code (`blue` or `6`), black by default; the report line
  names it when it isn't black. Only `c64-multicolor` takes it.
- `--format koa`, or an output named `.koa` or `.kla`: a Koala Painter
  picture, for `--machine c64-multicolor` on a 320 × 200 image.
- `--format prg` now also writes a multicolor screen, a program that
  shows it with the background as its border.

## 0.5.0 - 2026-12-06

### Added

- `Puregrain.Machine.Msx`: the MSX1's SCREEN 2 for `Puregrain.Cells`:
  cells of 8 × 1 pixels, each with any two of the 15 colors, a
  foreground and a background (`Screen2Cell`, read with `foreground` and
  `background`; `screen2Cells`, the 120 that look different;
  `screen2Palette`; `screen2`, the screen mode). The machine gives no
  RGB values, so `screen2With` builds the mode from any 15 colors, such
  as `mamePalette`, MAME's. `toSc2` writes an `.sc2` file, the video
  memory as Disk BASIC's `BSAVE` saves it, for `BLOAD "PIC.SC2",S`. Described in
  `docs/machine-screens/msx.md`, with how to load the file and which mode
  suits which picture.
- `msx1` (`Puregrain.Palette.Presets`, also in the facade): the MSX1's
  15 colors per pixel, WebMSX's palette V9928.

### Removed

- **Breaking:** the drivers' `…With` twins, which took a gamma and a
  kernel: `ditherImageWith`, `ditherRowsWith` and `initDitheringWith`
  (`Puregrain.Dither`, also in the facade), `ditherCellsWith` and
  `ditherBandsWith` (`Puregrain.Cells`). Each was its `…By` driver with
  the two settings, which is the replacement:

  ```purescript
  -- before
  ditherImageWith gammaSrgb floydSteinberg (threshold 128.0) image
  -- after
  ditherImageBy (defaults # withKernel floydSteinberg # withGamma gammaSrgb) (threshold 128.0) image
  ```

  The `…By` drivers need `MapChannels a` as well, which `Number`, `RGB`
  and `RGBA` have. `ditherImage`, `ditherRows` and `initDithering`, which
  take a kernel alone, stay.

### Command-line tool

- `--machine msx1-screen2`: the MSX1's SCREEN 2, two colors per cell of
  8 × 1 pixels, with every kernel and `--bayer`; `--machine-palette`
  offers only `full`.
- `--format sc2`, or an output named `.sc2`: the MSX's screen file, for
  `--machine msx1-screen2` on a 256 × 192 image; it shows on an MSX1
  with `BLOAD "PIC.SC2",S`.
- `--palette msx1`: the MSX1's 15 colors per pixel.

## 0.4.0 - 2026-11-29

### Added

- Ostromoukhov's variable-coefficient error diffusion (SIGGRAPH 2001):
  `withDiffusion ostromoukhov`. Three neighbours whose weights depend on
  the pixel's tone, from the author's table, so that flat areas of every
  gray come out as even patterns. Each channel looks its weights up by
  its own tone: with more than two levels, the position of its value
  between the two levels around it; with a palette, which decides on the
  whole pixel, the mean of its channels, the same in each; in machine
  cells, the share along the cell's two colors. It always scans serpentine. With it, `Diffusion`,
  the setting `withDiffusion` sets, and `fixedKernel`, a kernel as a
  `Diffusion` (`withKernel k` is `withDiffusion (fixedKernel k)`). In
  `Puregrain.Dither` and the facade.
- Zhou and Fang's error diffusion with threshold modulation (SIGGRAPH
  2003): `withDiffusion zhouFang`. Ostromoukhov's three neighbours with
  the authors' own table, and a threshold raised by noise, with a strength
  by tone, which breaks up the mid-tones' regular patterns. The raise is a
  fraction of the interval between the two levels around a value, per
  channel by each channel's tone, and in machine cells along the cell's
  two colors; palettes, ordered dithering and one's own quantizers ignore
  it. The noise is a hash of the pixel's position with a fixed seed, so
  results are the same everywhere. It always scans serpentine. In
  `Puregrain.Dither` and the facade.

### Changed

- **Breaking:** `ditherImageBy`, `ditherRowsBy` and `initDitheringBy`
  need `MapChannels a`, since the settings may hold a diffusion by tone,
  whose weights are looked up channel by channel; and `initDitheringBy`,
  `initDithering` and `initDitheringWith` (`Puregrain.Dither`, also in the
  facade) need `Ring a` and `Scalable a`, the constraints `ditherRow` has
  always had: the stepper's state now holds the kernel compiled for its
  pixel type. Code with `Number`, `RGB` or `RGBA` pixels is unaffected;
  only code generic in `a` without these constraints, or a pixel type of
  one's own without a `MapChannels` instance, must add them. The results
  of every kernel stay the same.
- **Breaking:** `MapChannels` (`Puregrain.Pixel`) has a second method,
  `zipChannels`, which combines two pixels channel by channel (`perChannel`
  uses it for Zhou–Fang's raise). An instance of one's own must add it;
  `Number`, `RGB` and `RGBA` have theirs.
- **Changes output:** levels are whole numbers under every gamma, as a
  file stores them. `evenRamp` rounds its levels (`evenRamp 3` is
  `[0, 128, 255]`, `evenRamp 1` is `[128]`), and `nearestLevel` and
  `ordered` round any levels that aren't whole numbers first, as they
  already did under a curve: before, with `gammaOff`, the error was
  measured against 127.5 while a file stored 128, so a flat gray of 120
  with 3 levels came out 0.47 too bright. Pictures with 3, 5, 7 to 15 or
  other level counts whose levels aren't whole change slightly; 2, 4, 6,
  16, 18, 52, 86 and 256 levels stay the same.

### Command-line tool

- `--kernel ostromoukhov`: Ostromoukhov's variable-coefficient error
  diffusion, with every mode, machine screens included. It always scans
  serpentine, and the report line says so; `--serpentine` with it changes
  nothing and is accepted.
- `--kernel zhou-fang`: Zhou and Fang's error diffusion with threshold
  modulation, with every mode but `--bayer` (rejected: the Bayer map sets
  the threshold already, so the noise would be ignored). With `--palette`,
  its weights alone, as a palette has no threshold to raise. It always
  scans serpentine, and the report line says so.
- `--levels N`: the levels are rounded to whole numbers before dithering
  (3 levels: 0, 128, 255), so the error is measured against what the file
  stores; pictures with 3, 5, 7 to 15 and other such counts change
  slightly, the same in puregrain lab.
- The npm page opens with a picture of what the tool does (the sample
  picture's macaw, dithered to the PC's 16 colors and to black and white,
  its eye magnified) and the two commands that make it.

## 0.3.1 - 2026-11-23

### Added

- `DitherParams`: a driver's settings in one value: the kernel, the gamma
  and the scan. Start from `defaults`, where each setting is neutral (no
  diffusion, `gammaOff`, `raster`), and change it with `withKernel`,
  `withGamma` and `withScan`, chained with `#`. Further settings will
  come as further `with…` functions, with no new drivers. In
  `Puregrain.Dither` and the `Puregrain` facade.
- Drivers that take it: `ditherImageBy`, `ditherRowsBy` and
  `initDitheringBy` (`Puregrain.Dither`, also in the facade), and
  `ditherCellsBy` and `ditherBandsBy` (`Puregrain.Cells`). The existing
  drivers and their `…With` twins stay, as shorthands for these with the
  same results.
- Serpentine scanning: `withScan serpentine` makes the rows alternate,
  the first left to right, the next right to left, and so on, with the
  kernel mirrored on the rows scanned right to left; `raster`, every row
  left to right, stays the default. Each pixel's quantizer still gets its
  position counted from the image's left edge, so ordered dithering and
  machine cells work as before. `Scan`, `raster`, `serpentine` and
  `withScan` are in `Puregrain.Dither` and the facade.

### Changed

- The minimum version of `integers` is raised to 6.0.2, that of the
  package set the library is now built and tested with, 83.3.0; its other
  dependencies stay where they were. The library is built with purs
  0.15.17. The supported compilers stay the same, 0.15.0 to 0.15.17.

### Command-line tool

- `--serpentine`: serpentine scanning, with every kernel and every mode
  that diffuses error, machine screens included; the report line names
  it. Rejected with `--kernel none`, and with `--bayer` without
  `--kernel`, where no error is passed on and it would change nothing.

## 0.3.0 - 2026-11-22

### Changed

- `Puregrain.Machine.C64.toHiresPrg`: the viewer's border takes the color
  most frequent along the picture's edge, its 1,036 outermost pixels, with
  the lowest color code on a tie (so black wins every tie it's in), so that
  it continues the picture rather than framing it; it was always black.
  Every `.prg` changes in that byte, and those after it in the viewer
  when the code has two digits; the file's size, the colors and the bitmap
  stay as they were.

### Command-line tool

- On npm, as the package `puregrain`, for the first time: `npx puregrain
  …`, or `npm install --global puregrain`; Node.js 22 or later. One
  bundled file, with pngjs as its only dependency, and the licenses of the
  PureScript packages bundled into it in `THIRD-PARTY-NOTICES.txt`.
- `--version`: prints the version, which is the library's.
- It calls itself `puregrain` in its help and its usage line.

## 0.2.2 - 2026-11-16

### Added

- `Puregrain.Gamma`: `Gamma`, how a picture's stored numbers turn into
  light, with five curves: `gammaOff`, `gamma1p2`, `gamma1p5`, `gamma1p8`
  and `gammaSrgb` (linear light), also in the `Puregrain` facade; and
  `toLight` and `fromLight`, which convert a pixel's color channels. The
  curves give the same results on every JavaScript engine, and the light
  of a whole number from 0 to 255 comes back exactly; why and how in
  [docs/exact-arithmetic.md](https://github.com/roman-mkh/puregrain/blob/master/docs/exact-arithmetic.md).
  And `toGray`, also in the facade, a color's gray by the curve: luma on
  the stored values with `gammaOff`, as the CLI has always made it, and
  with a curve the gray that gives off as much light as the color, which
  makes saturated colors lighter.
- `Puregrain.Pixel`: `ColorChannels`, a pixel type whose color channels
  can be mapped one by one, alpha excepted (`RGBA` keeps its alpha), for
  the conversion to light; with instances for `Number`, `RGB` and `RGBA`.
- `Puregrain.SelfCheck`: `checkEngine`, which checks that the JavaScript
  engine at hand computes the light curves exactly as the reference does,
  with `exactArithmetic` and `problems` to read its `EngineReport`.
- `Puregrain.Dither`: `ditherImageWith`, `ditherRowsWith` and
  `initDitheringWith`, also in the `Puregrain` facade: the drivers with a
  `Gamma` first. They keep the amount of light by that curve rather than
  the average of the stored numbers: the error and ordered dithering's
  patterns are measured in light, while the nearest level or palette
  color is still chosen on stored values. With `gammaOff` they give the
  plain drivers' results; the plain drivers convert nothing and give the
  same results as before.
- `Puregrain.Cells`: `ditherCellsWith` and `ditherBandsWith`, the same with
  a `Gamma` first for machine screens: the cells are chosen as before, and
  their rows dithered in light. `orderedInCell` measures where a pixel
  lies between its cell's two colors in light, while `nearestInCell` still
  picks the nearer color on stored values. With colors of whole numbers,
  as a machine's are, every pixel comes out as exactly one of its cell's
  colors, so `toScr`, `toHiresPrg` and the other writers take the result.
- `Puregrain.Quantize`: `quantizeInLight`, for quantizers that work in
  light, as the ready-made ones now do; and `runQuantizeWith`, which runs
  a quantizer for a stored value as the drivers do with a gamma.

### Changed

- The library now depends on `effect` directly, for `checkEngine`. It
  was already among its dependencies' own, so nothing new is installed.

## 0.2.1 - 2026-11-05

### Added

- `Puregrain.Kernel`: eight more error-diffusion kernels, also in the
  `Puregrain` facade: `stucki`, `burkes`, the Sierras `sierra3`, `sierra2`
  and `sierraLite`, `fan`, `shiauFan` and `shiauFan2`. Each one's table,
  other names and sources are in
  [docs/error-diffusion.md](https://github.com/roman-mkh/puregrain/blob/master/docs/error-diffusion.md).

### Changed

- The minimum versions of the library's dependencies are raised to those
  of the package set it's built and tested with, 81.9.0: patch and minor
  steps, such as `prelude` 6.0.3 and `strings` 6.1.0. The supported
  compilers stay the same, 0.15.0 to 0.15.16.

## 0.2.0 - 2026-10-18

### Added

- `Puregrain.Machine.ZxSpectrum`: `normalScreen` and `brightScreen`, the
  screen mode with normal brightness only, or with BRIGHT only (and
  black). `screen` stays the full palette.
- `Puregrain.Machine.C64`: the Commodore 64's hires screen for
  `Puregrain.Cells`: 8 × 8 cells, each with any two of the 16 colors, a
  foreground and a background (`HiresCell`, read with `foreground` and
  `background`; `hiresCells`, the 136 that look different; `hiresPalette`;
  `hiresScreen`, the screen mode). `toHiresPrg` writes a `.prg`, a C64
  program that shows the picture by itself; `toArtStudio` an Art Studio
  picture file, `.art`.

### Changed

- `c64` (`Puregrain.Palette.Presets`) has new values: Colodore, Pepto's
  2017 revision of his 2001 model, which `c64` used until now, at the
  display settings VICE ships (brightness 47.5, contrast 100, saturation
  70). Its colors are more saturated, so dithered pictures keep more of
  their color. This changes the output of every dithering with `c64`.

## 0.1.1 - 2026-10-16

### Added

- `Puregrain.Cells`: dithering with cells, as on 8-bit home computers. Each
  cell of `width × height` pixels may use only one or two colors, chosen
  per cell from a list of candidates. A `CellMode` holds the cell size
  and the candidates with their colors. `ditherCells` dithers an image in
  memory; `ditherBands` a lazy stream of rows, one row of cells at a time.
  Both return the chosen candidates with the dithered rows. Inside the
  cells, pixels get error diffusion (`nearestInCell`) or ordered
  dithering with any threshold map (`orderedInCell`), on its own or
  combined with a kernel.
- `Puregrain.Machine.ZxSpectrum`: the ZX Spectrum's screen for
  `Puregrain.Cells`: 8 × 8 cells, each with an ink and a paper color and
  one BRIGHT bit (`attributes`, the 71 cell palettes that look different;
  `attributePalette`; `screen`, the screen mode). `toScr` writes a
  dithered 256 × 192 screen as a `.scr` file, the Spectrum's own screen
  format, which emulators open; `toTap` as a `.tap` tape image with a
  BASIC loader, so that it loads and shows itself in an emulator or on a
  Spectrum.

### Changed

- The public API's documentation: every function now lists its
  arguments in order and says what it returns and how it fails, with
  examples; reference docs for machine screens are new.
- The library now depends on `strings` too, for the tape names.

## 0.1.0 - 2026-10-10

The first release.

### Added

- Error diffusion for gray (`Number`), `RGB` and `RGBA` pixels, in three
  ways that give the same rows: `ditherImage` (an image in memory),
  `ditherRows` (a lazy stream of rows) and a row-by-row stepper,
  `initDithering` and `ditherRow`, for rows that come from effects.
- Kernels: Floyd–Steinberg, Atkinson, Jarvis–Judice–Ninke, `noDiffusion`,
  and custom kernels checked by `fromOffsets`.
- Quantizers: `threshold`, `nearestLevel` with `evenRamp`, lifted to color
  by `perChannel`; custom ones, which may use the pixel's position,
  through `quantize` and `quantizeWith`.
- Palettes: nearest-color matching (`nearestColor`) with presets
  black-and-white, web-safe 216, CGA 16, ANSI 16 and 256, C64 and
  ZX Spectrum.
- Ordered dithering: Bayer maps of any power-of-2 side and custom threshold
  maps (blue-noise masks, for example), without diffusion or combined with
  any kernel.
- The `Puregrain` module re-exports what a typical application needs.
