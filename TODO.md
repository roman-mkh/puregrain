# TODO / Future Improvements

Open work, roughly in order. The reasons behind past decisions are in
`CLAUDE.md`.

## Performance

Measured 2026-10-04 (`docs/benchmarks-dithering.md`): Floyd–Steinberg with a threshold takes 1.9 µs per
pixel, of which about 1.3 µs is the diffusion (without it, 0.63 µs).

- [ ] **purs-backend-es, again after a redesign:** measured 2026-10-10 (`docs/benchmarks-dithering.md`): ×0.92
      in the median over all configurations (websafe216 ×0.77, Floyd-Steinberg with a threshold ×0.99). The
      hot path is polymorphic and allocation-heavy, which leaves an optimizer little to do. The tooling stays
      (`npm run build:es`, `--builds`); the CLI keeps the purs build. Measure again once the core is
      monomorphic and ST-based; decide for the npm bundle at the npm step.
- [ ] **RGB arithmetic:** `--levels 6` takes ×2.3 of a gray threshold, and even `--palette bw` ×1.9. Look at
      how `RGB` values are added and scaled per pixel (each operation allocates a new record).
- [ ] **Palette search** (`nearestColorFast`): websafe216 takes ×2.1–2.3 of `--levels 6`, for the same output.
      And its time switches between two speeds from one process to the next (at 1024² about 7.5 s or 10.5 s),
      seen in five runs since 2026-11-15, probably V8 compiling the search two ways; on the branch
      `ostromoukhov` (2026-11-28) more runs landed on the slow one, with no work added per pixel
      (docs/benchmarks-dithering.md). A focused run would show the odds per build: `--suite modes --sizes 512
      --runs 15` with both builds; worth it before optimizing the search, whose gains the two speeds would hide.
- [ ] **ST-based diffusion:** a ring buffer in mutable arrays instead of the `Fifo` queues. It needs one
      `runST` per row or per image, a different shape from the `Fifo` class (see CLAUDE.md, "`ST` doesn't fit
      the `Fifo` abstraction"). First check, 2026-10-10 (single runs): the test reference
      (`Test.Puregrain.Reference`, ST, the whole image in one mutable buffer, written for clarity) took
      0.77 µs per pixel, flat from 512² to 2048², against 1.95 → 2.63 µs for `ditherImage` (×2.6 at 1024²,
      ×3.4 at 2048²). The library's version must keep streaming and the stepper's reusable, immutable
      states: an ST loop per row over the few rows of pending error, copied out at the end of the row. The
      reference itself stays simple, since it's the test oracle; a fast version is a new implementation,
      checked against it like the queue backends.
- [ ] **Large images (step 2 of the 2026-10 measurements):** a "large" benchmark suite, documented in a new
      `docs/benchmarks-large.md`:
      - sizes 1024², 2048², 3072²; Floyd-Steinberg with a threshold (gray) and websafe216; 3 runs;
      - four series: the `output` and `output-es` builds, the test reference, and the web UI's dithering
        (`Puregrain.Web.Run.ditherPicture`, in Node; see the 2026-11-01 finding below), through a small
        runner script that prints the same "Dithered in … ms" line;
      - one more run with `node --max-semi-space-size=128` (a larger young generation);
      - the wide-against-tall check, 6000 × 700 against 700 × 6000.

      Background: time per pixel rose 12–31% from 512² to 1024² in the `CatQueue` run (the scaling question
      is still open from `docs/benchmarks-fifo.md`), and a real photo shows it keeps growing:
      6000 × 5807 (34.8 MP, gray Floyd-Steinberg, on mains, 2026-10-09) took 270 s, 7.75 µs per pixel, 4× the
      1024² rate (linear would be 68 s). Suspects, not measured yet:
      - the heap size: the CLI holds all rows twice as JS arrays (gray input and output, through
        `ditherImage`), which the garbage collector has to manage;
      - the row width: each row's error queues hold one boxed entry per pixel until the next row consumes
        them; at 6000 pixels they may outlive V8's young generation and get promoted to the old one, where
        collecting is expensive (and cache misses grow with the width too).

      Finding (2026-11-01, a one-off check, not in the benchmark docs: 5 interleaved runs each, medians): the
      web UI's time per pixel stays nearly flat where the CLI's grows. From 1024² to 2048² on the color
      composite, with 4 levels per channel and Atkinson, the page took 3.81 → 3.92 µs per pixel and the CLI
      4.97 → 8.18; with JJN, 6.42 → 6.52 against 8.68 → 13.36; in gray, with Floyd-Steinberg and a
      threshold, 2.08 → 2.36 against 1.76 → 2.68. At 2048² the page dithers color twice as fast, although its
      time includes more (starting the worker, reading and writing the pixels). Both run the same library
      code, the queues included; two things differ:
      - the engine: Firefox 157 (SpiderMonkey) against Node 22.14 (V8), each with its own garbage collector;
      - the heap: the page reads and writes the picture in byte arrays and holds one row as PureScript values
        at a time; the CLI holds the whole picture twice.

      The page has the queues without the whole picture on the heap, and stayed nearly flat (in Firefox);
      the reference has the whole picture on the heap without the queues, and stayed flat (in Node; see
      "ST-based diffusion"); only the CLI has both. So the cause may be the two together, or the engine; the
      fourth series, the page's code in Node, tells which. The results decide between streaming in the CLI
      (see "Command-line tool") and fewer allocations per pixel in the library: if the page's code stays flat
      in Node, the CLI should dither as the page does, row by row from and into byte arrays; if it grows
      there too, V8's garbage collector is part of the cause, and the larger young generation (above) or
      fewer allocations are the remedies.
- [ ] **`nearestLevel` binary search** instead of the linear scan (see its `TODO(benchmark)` note). Low
      priority: `--levels 4` costs ×1.13 of a threshold (2026-10-04).

## Command-line tool

- [ ] **Streaming rows, with a progress indicator:** use `ditherRows` or the stepper instead of
      `ditherImage`, so the JS heap holds a few rows instead of the whole image (pngjs still decodes the file
      into one buffer, but buffers live outside the JS heap), and print progress every few percent to stderr
      (the benchmark only looks for the "Dithered in … ms" line). Whether this also fixes the slowdown on
      large images depends on the scaling experiments (see "Performance").
- [ ] **A URL as the input** (an idea, the user, 2026-11-29): `npx puregrain https://…/macaw-and-toucan.png out.png`,
      the picture fetched with Node's `fetch`, so the READMEs' examples need no download first (today: a link, or
      `curl -LO`, `curl.exe` in Windows PowerShell). A new public option of the CLI's: to decide are `http:`
      only or `https:` only, redirects, a size limit, timeouts and the error messages, and the output's default
      name (`.tap` takes its tape name from the output file, which stays required). `check:cli` would need a
      local server, as the checks must run offline (`check:npm` alone uses the network).
- [ ] **Compact PNG output:** 1-bit PNGs for black and white, and indexed PNGs (color type 3, 1–8 bits)
      for palettes; today every output has 8 bits per channel. Measured 2026-10-09: the same black-and-white
      image as a 1-bit PNG is half the size (2.66 → 1.33 MB for a 6000 × 5807 photo, 46% for the 512² gray
      composite). pngjs can write neither (only 8- or 16-bit samples, no color type 3), so it needs a small
      writer of our own on Node's `zlib`: about 40 lines for 1-bit, tried in a scratch script.
- [ ] **A background color for transparent parts** (decided 2026-10-25, decision 27 in `web/ROADMAP.md`):
      `--background RRGGBB`, white by default, as in the web UI. Today the CLI ignores alpha and dithers the
      colors stored under transparent parts, so the two clients differ on such pictures. The flattening, color
      × alpha + background × (1 − alpha) per channel, rounded, becomes a library helper both clients use. Under
      a gamma, in the curve's light, back to a byte by the half-steps, as the web UI flattens (linear light's
      decision 6, CLAUDE.md); before the web UI's v3.
- [ ] **Fitting a picture to a machine's screen, `--fit`,** as puregrain lab does (decision 22 in `web/ROADMAP.md`;
      announced in web/README.md, "Not yet for a picture with transparent parts, or a fitted one"; noted 2026-11-20):
      scaled down, never up, to cover the screen, centered, cropped where it overflows, the background where it
      doesn't reach. Area averaging with whole-number weights, so an implementation that keeps the weights and the
      order of adding gives the lab's bytes; in the curve's light under a gamma (linear light's decision 6,
      CLAUDE.md). The rules move from `Puregrain.Web.Prepare` into the library, shared by both clients; the CLI's
      option needs `--machine` and comes with `--background` (above), whose color fills where the picture doesn't
      reach. `check:web` then compares the lab's fitted results with the CLI's directly. Until then: the lab, or
      another tool first (cli/README.md, "Machine screens"). Medium-sized, a branch of its own.

      How the code would be shared (the user, 2026-11-21): the lab's fit is two parts, its rules in PureScript
      (`Puregrain.Web.Prepare`: the target size, the placement, the weights, the light tables) and its loops over
      the pixels in JavaScript (`Prepare.js`, on the browser's byte arrays: 73 ms for 12.6 megapixels). The library
      must stay free of JavaScript, so the rules move into it and the lab imports them; the library gets a
      PureScript version of the loops, for the CLI, which holds the picture as arrays anyway; the lab keeps its
      JavaScript loops, for speed and memory (it never holds a large picture as PureScript values), pinned to the
      library's version byte for byte by a spec, as `PrepareSpec` pins them to the lab's own rules today, and
      `check:web` confirms it against the CLI. The same for the flattening, with `--background`.

## Algorithms

- [ ] **White-noise (random) dithering:** thresholds from a seeded hash of the pixel's position, a `Quantize`
      over `Context` with no state, combinable with any kernel like `Puregrain.Ordered`. Needs a seed (closed
      over by the quantizer, or in `Context`) and a deterministic hash. Blue noise is already covered: a
      blue-noise mask is a custom threshold map (`Puregrain.Ordered.compileThresholdMap`). The hash exists
      since 2026-11-28, for Zhou–Fang's threshold (`Puregrain.Internal.Noise`, 0 to 127 with a fixed seed; a
      seed of the user's would be new).
- [ ] **Riemersma dithering** (an idea): the error travels along a Hilbert curve, a path that fills the image
      in nested U-shapes, and each pixel gets the last ~16 visited pixels' errors with exponentially falling
      weights. Not a kernel, but a different traversal: the whole image in memory (no streaming or stepper),
      so a separate function next to `ditherImage`. The quantizers carry over (`Context` has the position).
      Avoids scan-line "worm" artifacts, but looks grainier; ImageMagick offers it.
- [ ] **Ordered dithering along a color ramp** (an idea, 2026-10-26): a palette of colors in
      a row, two or more (red to green, say, or four greens like the Game Boy Camera's pictures). The pixel's
      gray value picks a point on the row, and a Bayer map chooses between the two colors on either side, as
      `Puregrain.Ordered` chooses between two levels. That's ordered dithering with a palette where it's well
      defined: a ramp has the order a general palette lacks (see "Ordered dithering against a palette" in
      Future directions). For retro looks, the project's niche, and for logos and banners: the logo is made
      this way, in two steps, since the CLI can't use a Bayer map with a palette (`logo/make-logo.mjs`: a gray
      gradient dithered to black and white, then the dots painted in the two colors). The library can do it in
      a few lines today (`ordered` on gray, then a `map` to the colors); the value would be in the CLI and the
      web UI, as an option, perhaps with a preset or two.

      **First step: two colors** (the user, 2026-11-16: "black and white", with each color chosen in a color
      picker that also takes a hex value). Built as black and white painted in two colors: the picture turned
      gray and dithered to 2 levels, exactly as today, then black painted in the first color and white in the
      second. Not as a palette of two colors (`nearestColor`): with colors that aren't a dark and a light of
      one hue, error pointing away from the line between them can't be used up, and builds up into streaks
      with Floyd–Steinberg, as in the machine screens' cells; and no Bayer map, since ordered dithering against
      a palette isn't supported. Painted, every kernel, Bayer map and gamma works, and the result is exact by
      construction: the black-and-white result with its two values swapped for the colors. N colors later
      are `--gray --levels N`, painted level by level, so the name should allow more than two. The parts:
      - library: nothing (painting is a `map` after dithering; start closed, no helper until a second user);
      - CLI, small: an option (`--ramp 1b1d22,f0e0c0`, say), hex parsing, `resolve`'s rules (it implies
        gray and 2 levels, and rejects `--palette`, `--threshold` and `--machine`), specs, and an exact
        check in `check-cli.sh`: the output equals `--gray --levels 2`'s with its two values swapped for the
        colors, under every kernel, Bayer map and gamma;
      - web UI, medium: "Two colors" in the colors menu with two color pickers (the Background step's picker,
        reused), the settings' type, the worker's message, the download name
        (`photo-ramp-1b1d22-f0e0c0-atkinson.png`, say), Bayer allowed, the gamma's note, `RunSpec` against the
        CLI, a `check:web` check, and the README's table of options and checklist;
      - docs: a section in `docs/palettes.md` or `docs/ordered-dithering.md`.

      One branch for the CLI and the web UI, since `check:web` compares them; about the size of 0.2.1's eight
      kernels with lab v2.2. Open questions:
      - the CLI option's name: `--ramp`, ready for more colors, or `--colors`;
      - the colors when "Two colors" is first chosen: black and white, so nothing changes until a color is
        picked, or a pleasant preset pair;
      - the order: dark first and light second, or free, where swapped colors give an inverted picture;
      - the colors' place in the gray: today black and white are 0 and 255; a dark blue and a cream would
        then stand for 0 and 255 too, so the tones keep their spread (a duotone, as the logo is made), rather
        than being placed by the colors' own lightness, which would compress the tones between them;
      - the presets, if any (a Game Boy pair, sepia), and whether they come with the N-color ramp instead.
- [ ] **Halftone maps: round dots, lines, crosses, honeycomb** (an idea, 2026-11-03, from the user's question
      about "honeycomb"): ready-made threshold maps for `Puregrain.Ordered`, each with a size. Bayer's maps
      scatter the dots (dispersed dots, the computer look); these gather them into dots that grow (clustered
      dots, the print look). Honeycomb is such dots on a hexagonal grid, each with six neighbours, as in
      Ulichney's *Digital Halftoning*; on square pixels, a rectangular tile with every other row of dots shifted
      by half a dot. The mechanism exists: `compileThresholdMap` takes any rectangular map of ranks, so what's
      missing is the maps themselves. They'd work pure, as the hybrid with a kernel, and inside machine cells;
      in the web UI, next to the Bayer sizes. Dots need room: a period of 6 to 12 pixels looks coarse on a
      256×192 screen, and on square pixels the hexagon's 60° angles are only approximate.

## Application

- [ ] **Browser demo:** compare all the dithering variants visually, with the Canvas API through FFI
      (purescript-canvas). A sibling package in the workspace, after the public API; built on the row-by-row
      stepper, in a Web Worker so the page stays responsive.
- [ ] **The lab and large pictures on phones** (the user's report, 2026-11-30): a 3072 × 4096 photo, `cga16`
      with JJN under sRGB, stopped at 2560 of 4096 rows in Brave on a Xiaomi 12. Lab v2.10 made a run whose worker
      throws end with a message, which then named the cause: not memory but the stack, the row loop's `for_` in
      `Effect`, fixed with `forE` in v2.10. Memory may still run out on larger pictures; two later steps:
      - **measure** the lab's memory per megapixel: the worker's `ditherPicture` in Node (the heap after a
        collection every few hundred rows, as for the band loop, web/CLAUDE.md), and the page's copies of the
        picture (decoded, prepared, the two canvases, the copy sent to the worker), to know where a phone gets into
        trouble and whether the lab can keep fewer copies; a note before a run on pictures that size, if any;
      - **a watchdog:** an engine at its hard memory limit may end a worker without an event; when no progress has
        come for much longer than the pace predicts (several times as long, and 30 s at least), the bar says the
        dithering has stopped answering and the picture may be too large for this device, × still there. Phrased
        "may": a run slowed down by the garbage collector looks the same at first.
- [ ] **The npm package's JavaScript API:** a monomorphic JS layer (JavaScript can't call class-polymorphic
      functions), with `.d.ts` types, in the npm package `puregrain`, which holds the command-line tool
      since 2026-11-18 (`npm/`, first published with the next release). Its `"exports"` allows only
      `./package.json` so far, so the API's entry only adds. Most of the layer exists in the lab's worker
      (`Puregrain.Web.Settings`, `.Dither`, `.Run`: settings to library values to rows of RGBA bytes); moved
      to a shared place, the lab and the API stay alike by construction.

      After it (ideas, the user, 2026-11-29):
      - **A JavaScript and TypeScript example** of the API in an online playground (CodePen, JSFiddle or
        another that loads npm packages), linked from the README: a picture in, dithered out, a setting or
        two to change.
      - **A web component** (`<puregrain-dither>`, say) on top of the API: a picture dithered in the page by
        a tag and its attributes, with a very well-thought-out interface (which attributes, events, how a
        picture gets in, the work in a worker), documentation and examples in a playground.
      - **An Elm example on Ellie:** Elm calls JavaScript only through ports or custom elements, so the web
        component is probably its way in.
- [ ] **Quality metrics** (PSNR/SSIM) to compare the algorithms.
- [ ] **The eight kernels of 0.2.1, measured and compared** (2026-11-05): their times, so far only expected from
      their neighbour counts (the benchmark's kernels suite has Floyd–Steinberg, Atkinson and JJN), and their
      looks on the test images. `docs/error-diffusion.md` and cli/README.md describe them by their sources only,
      and say so; observations would go in the page's *seen here* notes.

## Before 1.0

1.0 says the public API is stable: a breaking change then needs 2.0. The criteria, agreed with the user on
2026-12-04 and 05. The road, in this order:

1. remove the `…With` twins (small and breaking, one minor version);
2. MSX1: step 0, then the machine, the lighter test of the cells API (done 2026-12-05: it fit unchanged);
3. C64 multicolor: the cells API made general, on a branch of its own (done 2026-12-07);
4. `--fit` and `--background` in the CLI;
5. the API review, the version rules, the status note.

- **What 1.0 promises:** the library's public modules (the facade, `Dither`, `Kernel`, `Pixel`, `Quantize`,
  `Palette`, `Palette.Presets`, `Ordered`, `Gamma`, `SelfCheck`), `Puregrain.Cells` and `Puregrain.Machine.*`
  included, and the CLI's options, exit codes and file formats (public since 0.3.0). Not `Puregrain.Internal.*`
  (each says so), not the lab (its own versions), not a future JavaScript API (an addition when it comes).
- [x] **The cells API made general before the freeze** (the user's choice over leaving `Cells` and `Machine.*`
      experimental in 1.x): designed with the C64's multicolor mode as the real case (up to 4 colors per cell, one
      shared by the whole screen, double-wide pixels), which comes with it, a new machine screen (done 2026-12-07:
      `CellMode` opaque, `colorSet`, `withNoiseWeight`, `withPixelWidth`; breaking, so 0.6.0). And MSX1 (the TMS9918's Screen 2, as on the ColecoVision and SG-1000: 256 × 192, 15
      fixed colors, 2 per cell of 8 × 1 pixels, `.sc2` files) as a second real case (the user, 2026-12-05): it
      should fit today's API, but going deeper may show otherwise, which must show before the freeze. Step 0
      first: the file format from two sources and checked against an emulator, and the palette's RGB values,
      which differ between sources (the chip gives analog signals, as the C64's does). The largest item.
- [x] **The `…With` twins removed** (the user: they're fully replaceable, so remove them before anyone starts
      using them): `ditherImageWith`, `ditherRowsWith`, `initDitheringWith`, `ditherCellsWith`,
      `ditherBandsWith`; each is its `…By` with `defaults # withKernel k # withGamma g`. Breaking, so a minor version
      before 1.0, the replacement shown in the CHANGELOG. The plain `ditherImage`, `ditherRows`, `initDithering`
      stay, the simplest entry. Only difference: `…By` needs `MapChannels a`, which `Number`, `RGB` and `RGBA`
      have.
- [ ] **`--fit` and `--background` in the CLI** (the user, 2026-12-05): not needed by semantic versioning (new
      options only add), but the lab and the CLI giving the same pixels for every setting is puregrain's claim,
      and a fitted picture or one with transparent parts breaks it (the lab's command line says it has no command
      for them). The fit's and the flattening's rules move from the lab into the library, a public API best
      designed before the freeze. The two items under "Command-line tool" above.
- [ ] **A final API review:** names, the facade's contents, every public doc comment complete for Pursuit.
- [ ] **The version rules after 1.0 in CONTRIBUTING.md:** a major version only when the API breaks; a change of
      output (a corrected palette, fixed arithmetic, a better rule, a changed default, a bug fix) comes in a minor
      version, named clearly in the CHANGELOG (the user's choice over "an output change needs a major version":
      whoever needs the same pixels pins the version, `npx puregrain@1.2.0`, an exact npm version, `spago.lock`,
      as the lab's command line does).
- [ ] **The status:** the README's note from "0.x" to 1.0; the docs current (Pursuit, the READMEs, the examples).

Not needed for 1.0, as none breaks the API and none leaves a gap between the clients: the JavaScript API, more
machines beyond multicolor and MSX1, palettes chosen from the picture, the ST-based core, the lab's v3 and its work
on phones (its own versions).

## Future directions (not in scope now)

- [ ] **CI on the newest Node too** (discussed 2026-11-24): a second CI job on the newest Node (26), next to 22, to
      catch problems early while users are promised 22 (`engines`, `>=22`). Run in parallel, so CI's time stays
      about the same; only the build, the suites, `check:cli` and `check:npm` (where Node can differ: the CLI, the
      npm install, the compiler's installer), not `check:web`, whose browsers run in Playwright's image, already on
      Node 26. Locally nothing changes (one Node; `nvm install 26` only to reproduce a failure);
      CONTRIBUTING.md's "`npm run check` runs what CI runs" would mention it. Related, before Node 22's end of
      life (April 2027; check nodejs.org's schedule): the dev machine, CI and `engines` to 24 together, with a
      CHANGELOG line. The library itself has no Node requirement.

- [ ] Check the web UI's reading of transparency in real Safari (2026-11-15): the page reads a picture with
      transparency as an `<img>` through WebGL, exact in Chromium, Firefox and Playwright's WebKit (Linux),
      while WebKit's `ImageBitmap` lost up to 254 there (web/CLAUDE.md, "Transparency"). Safari on a Mac is
      unchecked. If it differs, decode PNGs with transparency ourselves in the page (inflate and the PNG
      filters), exact by construction in every browser; WebP and AVIF would still go through the browser.

- [ ] Keeping transparency in the output, for icons and sprites (moved here from `web/ROADMAP.md`'s later
      ideas, 2026-10-25): the library has `RGBA` and dithers it per channel already, but palettes are RGB
      only, and the CLI ignores alpha. Transparency could be kept as on or off per pixel; the machines have
      none.

- [ ] Calmer error diffusion in cells (an idea, set aside 2026-10-14: ordered dithering inside cells, which
      passes no error on, becomes the main mode for machine screens). With Floyd–Steinberg, `--machine
      zx-spectrum` shows thin streaks of extreme pixels, mostly vertical (seen 2026-10-12). A cell can only mix
      along the line between its two colors, so error pointing elsewhere (green error in a red-and-black cell)
      isn't used up there; Floyd–Steinberg passes all of it on, it builds up right and down, and erupts where a
      cell can express it. Atkinson (3/4 of the error) is clearly calmer. Variants: clamp the corrected value
      to 0–255 per channel; pass on only part of the error; or stop error at cell borders, which is simple:
      dither each cell as its own small image, with the existing engine unchanged. The open question is the
      look, not the code: each cell then restarts its pattern, so a flat area repeats one 8 × 8 tile. Measure
      on `output-zx-*`, and keep the `color:zx-cells` exact check passing. Serpentine scanning (2026-11-23)
      leaves the streaks as they are (docs/error-diffusion.md, "Serpentine scanning").

- [ ] CMY/CMYK pixel types + GCR/UCR (gray component replacement / under
      color removal). Algebraically CMY(K) is identical to RGB(A) — same
      independent-`Ring`-channel shape, same `Scalable` — so the type
      itself is cheap to add later (a straightforward newtype + instances,
      same as RGB/RGBA, no new abstraction needed). The real work is GCR/
      UCR: deriving K from C/M/Y is a color-management step that has to
      happen *before* dithering, not something plain independent-channel
      error diffusion gives you — naive 4-independent-channel diffusion is
      representable in this architecture today but isn't real print-
      quality CMYK output on its own (no per-channel screen angles, no
      moiré avoidance). Needs a concrete print/halftone target to justify.
- [ ] **A ZX Spectrum tape's name as the CLI's option, `--tape-name NAME`** (the user, 2026-12-04): today the CLI
      names a tape after its output file, the lab after the picture, so the lab's command line (v2.11) writes a
      `.tap` under the picture's name (`photo.tap`) to give the download's bytes. With the option, the line could
      write the download's own name. A new public option, for a minor release; the lab's line could use it only
      once a release with it is on npm, since the line pins the version.
- [ ] The C64 hires `.prg` viewer's border as the user's choice (the user, 2026-11-20; the multicolor viewer's is the
      screen's background): automatic (today's rule, the edge's most frequent color), black, or a color, with a color picker in the lab and an option in the CLI; in the
      library a function or field next to `toHiresPrg`, so nothing breaks. Why: blending is a matter of taste. On a
      tiger photo the rule chose black, which looked right; grey and dark grey looked bad; green was not bad, but the
      picture's edge ran into the border.
- [ ] More block-constrained output, after the ZX Spectrum's, the C64's and the MSX1's screens
      (docs/machine-screens/): pseudo-graphics (ANSI/Unicode block characters, PETSCII, teletext mosaics), a
      character plus foreground/background per cell.
- [ ] **The C64 multicolor screen's background chosen from the picture** (2026-12-06, set aside: start closed): today a
      setting, black by default. Trying all 16 and keeping the lowest total score took 8.7 s in the JavaScript
      prototype (on the macaw, black won, barely ahead of yellow; the most frequent nearest color, grey, wasn't
      among the best four, so that cheap guess is poor); a faster search would score a sample of the pixels first.
      An "auto" value of `--machine-background` and the lab's setting, if pictures show the need; measured
      2026-12-07, six backgrounds kept the test images' tones within about one ΔE of each other
      (docs/machine-screens/c64.md, "Which mode").
- [ ] **The multicolor cells' score, analyzed** (the user, 2026-12-06): whether the distance to the mixes of a cell's
      colors (the hull), with the noise weight 0.4 chosen by eye, is the right measure for cells of four colors, or
      another (each pixel's distance to its best mix's dots, say) keeps the tones and the calm better.
- [ ] Ordered dithering against a palette (vectorED) — not supported: `Puregrain.Ordered` decides between two
      neighbouring levels per channel, and a palette's colors have no such order. Needs a different method,
      e.g. Joel Yliluoma's positional dithering algorithms. Until then, palettes that are a grid of per-channel
      levels work through `--levels` (`--levels 6` = web-safe). See docs/ordered-dithering.md, "Not supported".
- [ ] **Palettes chosen from the picture** (the user, 2026-11-05): median cut, k-means and similar methods pick
      the N colors that suit a picture, as ditherit.com does (its "Color selection method"); presets like
      `ansi16` it doesn't have. Colors a preset lacks then get entries of their own: dithered to `ansi16`, about
      1% of the test image's red sphere comes out green (docs/error-diffusion.md). An auxiliary part of the
      library (the decision of 2026-09-23, reformulated with the user on 2026-11-05; CLAUDE.md, "Multi-channel
      model"): a pure function computes the palette from the picture, before dithering, and returns it as the
      presets are, a `NonEmptyArray RGB` that `nearestColor` takes like any preset. Never computed on the fly
      inside `quantize`, which sees one pixel at a time, so the dithering core stays as it is. The CLI (an option)
      and the web UI (an entry in the colors menu) share it. Clustering is where a perceptual space is the
      established choice: `Puregrain.Internal.Oklab` (2026-12-01) converts to OKLab exactly on every engine. As the
      dithering's own distance, OKLab was measured and not adopted (docs/palettes.md, "Why RGB distance").
- [ ] **Other color spaces** (the user, 2026-11-09): pictures in Display P3, Adobe
      RGB or Apple RGB, converted to sRGB's light before dithering, in a module of the library's own that users
      import separately. Display P3 first: the most common today (iPhones, Macs), and it uses sRGB's curve, so it
      only needs its colors converted, a 3×3 matrix in linear light. Adobe RGB (a curve of 563/256) and Apple RGB
      (1.8) need their curves too, and the matrix: a curve alone fixes only the brightness, and an Adobe RGB
      picture would still look dull, since its green is more saturated than sRGB's (at 0.21, 0.71 against 0.30,
      0.60 in the standard's coordinates). The curves from exact operations, as sRGB's: Apple RGB's from the same
      fifth and cube roots, Adobe RGB's from square roots, with its way back found by halving an interval, since
      563 is prime. Each verified as sRGB's was, and the self-check extended to it. Colors outside sRGB's range
      need a rule, clamping say. Most useful once a client reads the file's color profile: few users know a
      picture's color space.
- [ ] Effectful quantizers and row sources (pipes/coroutines): postponed until someone needs them. Quantizers
      stay pure; if ever, as an extension package. For row sources, a generic driver on top of the stepper
      would do, e.g. `ditherWith :: forall m a. MonadRec m => … -> m (Maybe (Array a)) -> (Array a -> m Unit)
      -> m Unit` (read rows with an action, pass results to a callback, in `Effect`, `Aff` or any monad that
      supports long loops). Start closed: only for a real use case.
- [ ] MCP server (dithering as a tool for AI assistants): a learning project, not expected to find many
      users. Agents with a shell can already run the CLI (`npx puregrain …` once it's on npm), so for them
      a good CLI matters more (clear `--help`, precise errors, meaningful exit codes). It would serve chat
      apps without a shell. Needs the npm package first: an MCP server is TypeScript/JS on top of its JS layer.
