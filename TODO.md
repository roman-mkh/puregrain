# TODO / Future Improvements

Open work, roughly in order. The reasons behind past decisions are in
`CLAUDE.md`; measurements in `docs/benchmarks-dithering.md`.

## Before 1.0

1.0 = the public API is stable; a breaking change then needs 2.0 (criteria agreed with the user, 2026-12-04/05).
The road:

1. ~~the `…With` twins removed~~ (0.5.0, 2026-12-05);
2. ~~MSX1, the lighter test of the cells API~~ (0.5.0: it fit unchanged);
3. ~~C64 multicolor, the cells API made general~~ (0.6.0, 2026-12-07: `CellMode` opaque, `colorSet`,
   `withNoiseWeight`, `withPixelWidth`);
4. `--fit` and `--background` in the CLI;
5. the API review, the version rules, the status note.

- **What 1.0 promises:** the library's public modules (the facade, `Dither`, `Kernel`, `Pixel`, `Quantize`,
  `Palette`, `Palette.Presets`, `Ordered`, `Gamma`, `SelfCheck`, `Cells`, `Machine.*`) and the CLI's options, exit
  codes and file formats. Not `Puregrain.Internal.*`, not the lab (its own versions), not a future JS API.
- [ ] **`--fit` and `--background` in the CLI** (the user, 2026-12-05): semver doesn't need them, but "the lab and
      the CLI give the same pixels" does: today a fitted picture or one with transparency has no CLI command. The
      fit's and the flattening's rules move from the lab into the library, a public API designed before the freeze.
      Both items under "Command-line tool".
- [ ] **A final API review:** names, the facade's contents, every public doc comment complete for Pursuit.
- [ ] **Version rules after 1.0 in CONTRIBUTING.md:** major only when the API breaks; an output change (a corrected
      palette, fixed arithmetic, a better rule, a changed default, a bug fix) is a minor version, named clearly in
      the CHANGELOG (the user's choice: who needs the same pixels pins the version, as the lab's command line does).
- [ ] **The status:** the README's "0.x" note to 1.0; the docs current (Pursuit, the READMEs, the examples).

Not needed for 1.0 (nothing breaks, no gap between the clients): the JS API, more machines, palettes chosen from the
picture, the ST-based core, the lab's v3 and its work on phones.

## Command-line tool

- [ ] **`--background RRGGBB`** (decision 27 in `web/ROADMAP.md`): the color under transparent parts, white by
      default, as in the lab; today the CLI ignores alpha and dithers the colors stored under transparent pixels.
      Flattening per channel: color × alpha + background × (1 − alpha), rounded; under a gamma in the curve's
      light, back to a byte by the half-steps, as the lab does (linear light's decision 6).
- [ ] **`--fit`** (decision 22 in `web/ROADMAP.md`; needs `--machine`): scaled down, never up, to cover the screen,
      centered, cropped where it overflows, `--background` where it doesn't reach; area averaging with
      whole-number weights, in the curve's light under a gamma. Until then: the lab, or another tool first
      (cli/README.md, "Machine screens"). A branch of its own, with `--background`.

      Sharing (the user, 2026-11-21): the lab's rules (`Puregrain.Web.Prepare`: target size, placement, weights,
      light tables) move into the library; the library gets PureScript loops for the CLI; the lab keeps its
      JavaScript loops (`Prepare.js`, 73 ms for 12.6 MP, no large picture as PureScript values), pinned to the
      library's byte for byte by a spec, as `PrepareSpec` pins them today; `check:web` compares the lab's fitted
      and flattened results with the CLI's directly. The same weights and order of adding give the same bytes.
- [ ] **Streaming rows, with progress:** `ditherRowsBy`/the stepper instead of `ditherImageBy` (`Main` holds the
      whole image twice as JS arrays), progress every few percent on stderr (the benchmark reads only "Dithered
      in … ms"). Whether it fixes the large-image slowdown: see "Large images".
- [ ] **Compact PNG output:** 1-bit for black and white, indexed (color type 3, 1–8 bits) for palettes; today 8 bits
      per channel. 1-bit halves the size (2.66 → 1.33 MB for a 6000 × 5807 photo, 2026-10-09). pngjs can't write
      either: a small writer on Node's `zlib` (~40 lines for 1-bit, tried in a scratch script).
- [ ] **A URL as the input** (the user, 2026-11-29): `npx puregrain https://… out.png` through `fetch`, so the
      READMEs' examples need no download. To decide: schemes, redirects, size limit, timeouts, messages; the output
      stays required (`.tap` names itself after it). `check:cli` would need a local server (it runs offline).
- [ ] **`--tape-name NAME`** (the user, 2026-12-04): a `.tap`'s name, today the output file's; the lab's command line
      could then write the download's own name instead of `photo.tap` (only once a release with it is on npm).

## Performance

Floyd–Steinberg with a threshold: ~1.9 µs per pixel at 1024², ~1.3 of it the diffusion (0.63 µs without, 2026-10-04).

- [ ] **ST-based diffusion:** a ring buffer in mutable arrays in place of the `Fifo` queues, one `runST` per row
      (CLAUDE.md, "`ST` doesn't fit the `Fifo` abstraction"), keeping streaming and the stepper's reusable
      states: an ST loop per row over the few rows of pending error, copied out at the row's end. The ST test
      reference took 0.77 µs per pixel, flat from 512² to 2048², against 1.95 → 2.63 for `ditherImage`
      (2026-10-10, single runs). A new implementation, checked against the reference like the queue backends;
      the reference stays simple.
- [ ] **Large images:** time per pixel grows with size in the CLI (6000 × 5807 gray FS: 270 s, 7.75 µs per pixel,
      4× the 1024² rate, 2026-10-09). The lab stays nearly flat (2026-11-01, 1024² → 2048²: color 4 levels Atkinson
      3.81 → 3.92 µs against the CLI's 4.97 → 8.18; JJN 6.42 → 6.52 against 8.68 → 13.36), as does the ST
      reference. Suspects: the CLI's heap (the whole picture twice) with the queues' boxed entries promoted out
      of V8's young generation, or the engine (Firefox against Node). A "large" suite (`docs/benchmarks-large.md`):
      1024², 2048², 3072²; gray FS and websafe216; 3 runs; series `output`, `output-es`, the ST reference and
      the lab's `ditherPicture` in Node; plus `--max-semi-space-size=128` and 6000 × 700 against 700 × 6000. If
      the lab's code stays flat in Node, the CLI should stream as the lab does (above); if not, fewer allocations
      or a larger young generation.
- [ ] **Palette search** (`nearestColorFast`): websafe216 takes ×2.1–2.3 of `--levels 6`, the same output. Its time
      switches between two speeds per process (1024²: ~7.5 or ~10.5 s, seen in five runs since 2026-11-15,
      probably two V8 compilations). Measure the odds first (`--suite modes --sizes 512 --runs 15`, both builds),
      or the two speeds hide any gain.
- [ ] **RGB arithmetic:** `--levels 6` ×2.3 of a gray threshold, `--palette bw` ×1.9: each `RGB` operation
      allocates a record.
- [ ] **purs-backend-es, again after the ST redesign:** ×0.92 in the median now (2026-10-10), as the hot path is
      polymorphic and allocation-heavy. Tooling kept (`npm run build:es`, `--builds`).
- [ ] **`nearestLevel` binary search** (its `TODO(benchmark)`): low priority, `--levels 4` costs ×1.13 of a threshold.

## Algorithms

- [ ] **Ordered dithering along a color ramp** (2026-10-26): the gray picks a point on a row of colors, a Bayer map
      chooses between the two around it; ordered dithering with a palette where it's defined (a ramp has an
      order). The logo is made so, in two steps (`logo/make-logo.mjs`). **First step, two colors** (the user,
      2026-11-16): `--gray --levels 2` exactly as today, then black and white painted in two chosen colors; exact
      by construction, every kernel, map and gamma works (not a 2-color palette: error off the line between them
      streaks). Library: nothing (a `map`). CLI: an option (`--ramp 1b1d22,f0e0c0`?), implying gray and 2
      levels, rejecting `--palette`, `--threshold`, `--machine`; an exact check (= `--gray --levels 2` with the
      values swapped). Lab: "Two colors" in the colors menu with two pickers, the download name, `RunSpec`,
      `check:web`. One branch for both. Open: the name (`--ramp`/`--colors`), the initial colors, the order
      (dark first, or free), 0 and 255 standing for the colors (a duotone, the logo's way), presets (Game Boy,
      sepia).
- [ ] **White-noise dithering:** thresholds from a seeded hash of the position, a stateless `Quantize` combinable
      with any kernel. The hash exists (`Puregrain.Internal.Noise`, Zhou–Fang's, fixed seed); a user's seed is
      new. Blue noise is already possible: a mask is a threshold map (`compileThresholdMap`).
- [ ] **Halftone maps** (2026-11-03): round dots, lines, crosses, honeycomb (dots on a hexagonal grid, every other
      row shifted by half a dot; Ulichney's *Digital Halftoning*): clustered-dot threshold maps for
      `compileThresholdMap`, which takes any rectangular map; pure, hybrid and in cells; in the lab next to the
      Bayer sizes. A period of 6–12 pixels is coarse on a 256 × 192 screen.
- [ ] **Riemersma dithering:** the error along a Hilbert curve, each pixel getting the last ~16 errors with
      exponentially falling weights; no worms, grainier (ImageMagick has it). A separate driver over the whole
      image (no streaming or stepper); the quantizers carry over.

## Machine screens

- [ ] **The C64 multicolor background chosen from the picture** (set aside 2026-12-06): all 16 tried took 8.7 s
      in the JS prototype; the most frequent nearest color is a poor guess. Six backgrounds kept the test images
      within ~1 ΔE (2026-12-07). An "auto" value for `--machine-background` and the lab, if pictures need it;
      faster by scoring a sample of the pixels first.
- [ ] **The multicolor cells' score, analyzed** (the user, 2026-12-06): is the distance to the hull of a cell's
      colors, with the noise weight 0.4 chosen by eye, the right measure, or does another (a pixel's distance to
      its best mix's dots, say) keep the tones and the calm better?
- [ ] **The C64 hires `.prg`'s border chosen** (the user, 2026-11-20): automatic (today: the edge's most frequent
      color), black, or a color; a CLI option and a lab picker; in the library next to `toHiresPrg`, nothing
      broken. (Multicolor's border is the screen's background.)
- [ ] **Calmer error diffusion in cells** (set aside 2026-10-14): Floyd–Steinberg streaks in cells (error off the
      line of a cell's colors can't be used up and erupts later). Clamp the corrected value, pass on part of the
      error, or stop it at cell borders (each cell its own small image; a flat area then repeats one tile).
      Measure on `output-zx-*`; keep the `color:zx-cells` check passing. Serpentine doesn't help.
- [ ] **Pseudo-graphics:** ANSI/Unicode block characters, PETSCII, teletext mosaics: a character plus foreground
      and background per cell.

## Application

- [ ] **The npm package's JavaScript API:** a monomorphic JS layer with `.d.ts` types in the npm package
      `puregrain` (its `"exports"` allows only `./package.json`, so the API only adds). Most of it exists in the
      lab's worker (`Puregrain.Web.Settings`, `.Dither`, `.Run`); shared, the lab and the API stay alike. After
      it (the user, 2026-11-29): a JS/TS example in an online playground, a web component (`<puregrain-dither>`),
      and an Elm example on Ellie through it.
- [ ] **The lab and large pictures on phones** (2026-11-30: a 3072 × 4096 photo stopped at row 2560; the cause, the
      stack in `for_`, fixed in v2.10). Memory may still run out: measure the lab's memory per megapixel (the
      worker in Node, the page's copies of the picture) and keep fewer copies; a watchdog when no progress comes
      for several times the pace (≥ 30 s), saying the picture "may" be too large for the device.
- [ ] **The eight kernels of 0.2.1 measured** (2026-11-05): their times (the kernels suite has FS, Atkinson, JJN,
      Ostromoukhov and Zhou–Fang) and their looks, as *seen here* notes in `docs/error-diffusion.md`.
- [ ] **Quality metrics:** the blurred CIELAB ΔE of the measurement scripts, as a tool; PSNR/SSIM besides.

## Future directions (not in scope now)

- [ ] **CI on the newest Node too** (2026-11-24): a parallel job on Node 26 for the build, the suites, `check:cli`
      and `check:npm` (not `check:web`, already on 26 in Playwright's image). Before Node 22's end of life
      (April 2027): the dev machine, CI and `engines` to 24 together, with a CHANGELOG line.
- [ ] **Transparency in real Safari** (2026-11-15): the lab reads such pictures through WebGL, exact in Chromium,
      Firefox and Playwright's WebKit; a Mac's Safari is unchecked. If it differs, decode PNGs ourselves.
- [ ] **Keeping transparency in the output** (icons, sprites): on or off per pixel; palettes are RGB only and the CLI
      ignores alpha; the machines have none.
- [ ] **Palettes chosen from the picture** (the user, 2026-11-05): median cut, k-means and the like, a pure
      function before dithering returning a `NonEmptyArray RGB` like the presets (never inside `quantize`);
      shared by the CLI and the lab. Clustering in OKLab (`Puregrain.Internal.Oklab`, exact on every engine).
- [ ] **Ordered dithering against a palette:** needs another method (Yliluoma's positional dithering); grids of
      levels work through `--levels` meanwhile (docs/ordered-dithering.md, "Not supported").
- [ ] **Other color spaces** (the user, 2026-11-09): Display P3 first (sRGB's curve, a 3×3 matrix in light), then
      Adobe RGB (curve 563/256, from square roots and halving) and Apple RGB (1.8), each exact and in the
      self-check; a rule for out-of-gamut colors. Most useful once a client reads color profiles.
- [ ] **CMY/CMYK:** the pixel type is cheap (RGB's shape); the work is GCR/UCR before dithering, and screen
      angles. Needs a real print target.
- [ ] **Effectful row sources:** a generic `MonadRec` driver over the stepper (read rows with an action, results to
      a callback); quantizers stay pure. Only for a real use case.
- [ ] **An MCP server:** a learning project; agents with a shell already have `npx puregrain`. Needs the JS API.
