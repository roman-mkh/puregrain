# puregrain — project memory

A PureScript library for dithering (Floyd–Steinberg, Atkinson, JJN, ...),
targeting eventual publication on Pursuit + an npm wrapper. This file
captures architectural decisions and rationale from the design
conversation that built this codebase, since a lot of it isn't visible
from the code alone.

@docs/benchmarks-dithering.md
@TODO.md

## Workspace layout (spago monorepo)

- **`puregrain`** (root `spago.yaml`, `src/`, `test/`) — the library.
  Its dependencies are what every Pursuit user inherits, so they must
  stay exact: keep `spago build --pedantic-packages` clean, keep
  test-only packages under `test.dependencies`, and never add
  Node-only or app packages here. MIT-licensed (`LICENSE` at the root
  covers the library and the CLI; the logo in `logo/` has terms of its
  own, see below); `package.publish` in `spago.yaml`
  holds the license and the current version (0.7.0), and
  `package.json` says `"license": "MIT"` too.
- **`puregrain-cli`** (`cli/spago.yaml`, `cli/src/`, modules
  `Puregrain.Cli.*`) — the command-line tool, a separate package that
  depends on the library. The only JS in it is the pngjs wrapper
  (`Puregrain.Cli.Png`) and the clock (`Puregrain.Cli.Timing`): `timed f x`
  reads `performance.now` around `f x` inside JS, on purpose. Timed in
  PureScript (clock, `let result = f unit`, clock), purs-backend-es
  inlined it and moved the pure dithering after the second clock read
  (0.0 ms, 2026-10-10); code inside a foreign function can't be moved, and
  `x` is evaluated before the call, so the gray conversion stays outside
  the measurement in every build. Run through `npm run dither-cli -- ...`:
  the launcher `cli/bin/puregrain-cli.mjs` runs the compiled output
  directly, with no rebuild per run (benchmark timings rely on this).
  `PUREGRAIN_OUTPUT=output-es` makes it run the purs-backend-es build
  (`npm run build:es`) instead of `output/`.
  `npm run check:cli` runs its end-to-end exact checks. User docs:
  `cli/README.md` (quick start, options, modes, examples). Keep
  `Puregrain.Cli.Main` I/O-only: decisions go in `Puregrain.Cli.Pipeline`
  (pure, tested in `cli/test/`). Kernel/palette CLI names are defined
  once (`kernelName`/`paletteName`); tables and help text derive from
  them, and `check-cli.sh` reads the kernels' names from the compiled
  `allKernels`/`kernelName`, so its checks 2 and 6 run every kernel, a
  new one included (2026-11-05; check 2 on the palette tile at 128×128,
  the same patches in a sixteenth of the time: every kernel at 512×512
  would have added 68 s). `--kernel none` is the empty kernel. `--bayer N` (2–16) is its own
  option; how it combines with the quantizer options (only with
  `--levels`; `--palette` is rejected) is checked after optparse, in
  `Options.resolve`, whose rejections `parseOptions` turns into ordinary
  optparse failures (same usage text, exit code 1) — optparse's
  alternatives commit to the first matching option, so the rule can't be
  an alternative without defining `--levels` twice. Without `--kernel`,
  `--bayer` means no diffusion, pure ordered dithering, and every other
  mode Floyd–Steinberg (decided 2026-10-14): the kernel option has no
  optparse default, `resolve` fills it in. It's the one per-mode default,
  because with `--bayer` the kernel decides the method (pure or the
  hybrid), not just the texture; a global default of none was rejected,
  since every other mode would then stop dithering by default. Floyd–
  Steinberg stays the general default: it passes on all the error (true
  tones), with few neighbours (of the kernels that do, only Sierra Lite,
  since 0.2.1, has fewer: 3 to its 4), and it's the classic. `--machine NAME`
  (2026-10-11; names from `machineName`, now `zx-spectrum`, since
  2026-10-17 `c64-hires`, since 2026-12-05 `msx1-screen2`, and since
  2026-12-06 `c64-multicolor`; constructors `ZxSpectrumScreen`,
  `C64HiresScreen`, `C64MulticolorScreen` and `Msx1Screen2`, since `ZxSpectrum` and `C64` are the palettes'; that palette's
  CLI name was renamed from `zx-spectrum` to `zx15` on 2026-10-11, named by
  its color count like `cga16`, so `zx-spectrum` means only the real
  look; the CLI wasn't published then, so nobody outside broke) is a quantizer
  choice of its own, `Machine { name, palette, background, bayer }`: `resolve` rejects it with
  `--threshold`, `--levels`, `--palette` (the machine defines the colors);
  `--bayer N` is allowed since 2026-10-15, ordered dithering inside the
  cells (pure by the `--bayer` kernel default, the hybrid with
  `--kernel`); `--kernel` and `--gray` work. `Pipeline` routes it to a
  third pipeline, `Screen m rule` (RGB), the rule being `nearestInCell`
  or `orderedInCell` with the Bayer map; the PipelineSpec compares rules
  by dithering a 16 × 12 probe without diffusion, as it compares
  quantizers by probes. `ditherScreen` calls `ditherCells` with the
  machine's mode and returns a `DitheredScreen`, one constructor per
  machine (`ZxDithered`, `C64HiresDithered`, `C64MulticolorDithered`,
  `Msx1Dithered`), since each holds its own
  machine's cells, which its files need; `screenImage` reads the picture.
  The output
  format, `png`, `scr`, `tap`, `prg`, `art`, `koa` or `sc2` (names from `formatName`;
  `koa` takes `.kla` too, `extensionsOf`), comes from the
  output file's extension, in any case (since 2026-10-16; the user's
  suggestion), or from `--format NAME`, which always wins: `--format png`
  writes a PNG under any name, on purpose. An extension that names no
  format, without `--format`, is rejected with advice (`out.jpg` used to
  get PNG bytes silently; a typo like `out.pgn` is now caught). Only the
  format is inferred, never the machine: `.scr` is the Amstrad CPC's
  screen extension too. `splitFileName` (in `Options`) splits the name,
  for the format and for the tape name alike. Only the chosen file is
  written (decided 2026-10-12: one option for the format, no second file
  next to the PNG). `resolve` rejects `scr` and `tap` output without
  `--machine zx-spectrum`, `prg` without a C64 screen, `art` without
  `--machine c64-hires`, `koa` without `--machine c64-multicolor`, and
  `sc2` without `--machine msx1-screen2` (one table, `fileOf`, lists each
  format's machines), matching the machine without a wildcard, so a
  new machine must decide its formats. `--machine-palette NAME`
  (2026-10-17, the user's design) picks which of the machine's colors
  the cells may use: `full` (the default), `normal` and `bright`, the
  Spectrum's own terms (preferred wherever there are some; `no-bright`
  was rejected for `normal`). It needs `--machine`; `machinePalettesOf`
  lists each machine's palettes, the default first (no wildcard, so a new
  machine must list its own): both C64 screens and `msx1-screen2` offer only `full`, and
  `resolve` rejects the others, naming the machine's. Kept narrow on purpose: it chooses a
  set of colors and nothing else. A machine's screen modes with other
  cell sizes, or variants of its color values, would be another option
  or machine name, and `--machine-*` options must not multiply without
  control (the user's caution). Reusing `--palette` was rejected: it
  means per-pixel colors without cells. `--machine-background COLOR`
  (2026-12-06, phase 3 of C64 multicolor; the user chose a C64 color's
  name or its code, `blue` or `6`, names from `backgroundNames`, which
  the lab shows too) sets the multicolor screen's background, black by default;
  `resolve` rejects it for a machine without one, and the report line
  names it when it isn't black (`c64-multicolor on blue`). Not
  `--background`, which is the color under transparent parts.
  `ditherScreen` calls `C64.multicolorScreenOn`, never
  `multicolorScreen`, so the 576 candidates are built only when asked
  for (a top-level value costs the module's load about 10 ms on every
  run). `--background RRGGBB` and `--fit` (2026-12-08/09, step 4 of the
  road to 1.0, branch `fit-background`; the spec, with every phase:
  `git show d74cd8f:docs/fit-background-spec.md`): the PNG reader keeps the
  alpha (`Png.readRgbaRows`), and `Pipeline.prepare` (pure) puts a
  picture with any alpha below 255 onto the background, then fits it when
  `--fit` is given and its size isn't the screen's, both by the library's
  `Puregrain.Preprocess` under the run's gamma, before `--gray` and the
  dithering; `Main` prints its notes after "Read …" ("Transparent parts
  put onto the background, 2a5ac8"; "Fitted to a ZX Spectrum screen,
  256x192: scaled down from 512x512 to 256x256, cropped to the screen", or
  "not scaled, the background, 2a5ac8, around it"). The screens' sizes and
  names in one place, `screenOf`. Decided with the user (2026-12-08):
  `--background` takes `RRGGBB` only, any case, white by default; a
  value with `#` (quoted in a shell) is rejected with "write the
  background without its #: --background 2a5ac8"; accepted silently where
  it doesn't show (the CLI knows only after reading the picture); `--fit`
  is a switch that needs `--machine` (`resolve`). An output change: a
  picture with transparency no longer gives the colors stored under its
  transparent parts (hence 0.7.0). `check:cli`'s check 23 (every value at
  every alpha onto white and 2a5ac8: under off against the mix in whole
  numbers, under srgb against the compiled `flatten`; an opaque picture
  unchanged by any background) and check 24 (`--fit` against the run
  without it on a picture fitted in Node by the library's `fit`, every
  machine's every file, smaller and wider pictures too) add about 35 s;
  both read the picture back through `--levels 256 --kernel none`, which
  writes a picture of bytes as it is under every gamma. `check:npm` has
  two more configurations. `screenSizeCheck`
  runs before dithering, on the prepared size: for an image other than the
  machine's screen (256×192, or 320×200 for the C64's), a note with a
  PNG (any size works, e.g. a poster), an error with any machine's file (exit
  1, no file), each naming `--fit`. `screenFile` maps a dithered screen to its encoder (`Zx.toScr`),
  `tapeFile` to its tape writer (`Zx.toTap`, 2026-10-16, `--format tap`),
  with the name from `tapeNameOf`: `--tape-name NAME` (2026-12-10, for
  0.7.0: 1 to 10 printable ASCII characters, checked by optparse; `resolve`
  rejects it without a `tap` output), or else `tapeName`, the output
  file's name without directory and extension, printable ASCII only, cut
  to 10, `defaultTapeName` (`puregrain`, the lab's choice) when nothing
  is left (10 spaces until then: `фото.tap`). The lab's command line
  passes the page's name with it, so the CLI writes the download's tape
  under any file name; `check:cli`'s check 25. For a C64 screen both
  are `Left` (the options never ask for them). `programFile`
  (2026-10-17, `--format prg`) maps a C64 hires screen to
  `C64.toHiresPrg`, a `.prg` with a BASIC viewer, and a multicolor screen
  to `C64.toMulticolorPrg` (their layouts and viewers:
  `docs/machine-screens/c64.md`); `koalaFile` (2026-12-06, `--format
  koa`) a multicolor screen to `C64.toKoala`; and
  `artStudioFile` (2026-10-18, `--format art`) to `C64.toArtStudio`, an
  Art Studio picture; for a ZX screen both are `Left`. `sc2File`
  (2026-12-05) maps an MSX1 screen (`Msx1Dithered`) to `Msx.toSc2`.
  `check:cli`'s check 22 reads a `.koa` (and its `.kla`) as RECOIL does
  and the multicolor `.prg`'s parts; the tile
  `color:c64-multicolor-cells` joins checks 6, 14 and 18. `Main` writes the bytes
  with `node-fs`/`node-buffer`, no JS of our own.
  `--gamma NAME` (2026-11-14; "Linear light" under Key design decisions):
  `off` (the default; `1.0` and `1` are accepted too, the help shows
  "off (the default, also 1.0)"), `1.2`, `1.5`, `1.8` or `srgb`
  (`gammaChoice`); it combines with every mode. `Main` always calls the
  library's `…By` drivers (`paramsOf`), and the report line names the
  gamma only when it isn't `off`, so with `off` it reads as before.
  `--gray` and the gray pipeline use the library's `toGray` (`toNeutral`
  takes the gamma; the CLI's own `luma` is gone). `--check-engine` is a
  mode of its own, like `--help`: optparse has two alternatives, so
  `parseOptions` returns `Command = CheckEngine | Dither Options`, and the
  usage line shows both; it prints "Engine check passed: …" and exits 0,
  or "Engine check failed:" with the problems on standard error and exits
  1. `check:cli`'s checks 13 to 16 cover the gamma (70 s instead of 39).
  `--serpentine` (2026-11-23, phase 2 of serpentine scanning): a switch,
  `Options.serpentine`, listed after `--kernel`; `paramsOf` adds
  `withScan`; the report line names it after the kernel. `resolve`
  rejects it when nothing is diffused, `--kernel none` or `--bayer`
  without `--kernel` (whose default is none), with a message for each:
  it would silently change nothing (the user's decision; the library
  accepts it, as a no-op). `check:cli`'s check 18 (each pipeline passes
  it on and the report names it, a row alone unchanged, the zero-error
  images unchanged) and one of `check:npm`'s configurations cover it.
  The methods by tone (2026-11-28/29; "Weights by tone" under Key design
  decisions) are kernel names, `--kernel ostromoukhov` and `--kernel
  zhou-fang` (`Pipeline.diffusionOf` maps every name to a `Diffusion`):
  both always scan serpentine, `--serpentine` with them is accepted and
  changes nothing, and the report line names the scan
  (`scansSerpentine`); `resolve` rejects `zhou-fang` with `--bayer` (the
  map sets the threshold its noise would raise), pointing to
  `ostromoukhov` for the hybrid. `check:cli`'s checks 19 and 20.
  `--version` (2026-11-17, the user's request) prints `puregrain X.Y.Z`
  with the library's version: the CLI isn't released on its own, so the
  two are coupled (the user: the lab numbers its versions on its own, the
  CLI follows the library). A constant, `version` in `Options`, since a
  bundled CLI on npm won't have `spago.yaml` to read; `OptionsSpec` reads
  the root `spago.yaml` and fails while the two differ, so the release
  commit sets both (CONTRIBUTING.md, step 1), and `check:cli`'s check 17
  runs it through the launcher. optparse's `infoOption`: exit 0, like
  `--help`. The CLI calls itself `puregrain` (2026-11-18, for the npm
  package, see `npm/` below): the
  name users type, `programName` in `Options`, in the help's header, the
  usage line and `--version`; the workspace package stays `puregrain-cli`.
  `Main.answered` is optparse's `handleParseResult` with that name fixed:
  optparse's own takes the script's file name (split at "/" only), which
  an npm link or Windows' wrapper would make `cli.mjs`. It sets the exit
  code and returns instead of exiting at once, so a long help is written
  out in full through a pipe; completion keeps optparse's handling.
  `exitcodes` and `enums` became the CLI's own dependencies for it.
  Check 17 also runs `--help` and a rejected command line through the
  launcher (mutation-checked: optparse's handler shows `puregrain-cli.mjs`).
  `spago test` runs both packages' suites (library, then CLI).
- **`npm/`** (2026-11-17/18, branch `npm-package`) — the npm package
  `puregrain`: the command-line tool, bundled; the JavaScript API later
  joins the same package (TODO.md). The spec, with every measurement:
  `git show 872b3f3:docs/npm-package-spec.md`. `npm/package.json` is the
  manifest without a version (the build adds the library's, so an
  `npm publish` in `npm/` itself fails); `npm/README.md` the npm page
  (its heading the C64 lockup since 2026-11-23, the user's choice: on a
  light page its blue has the most contrast; the root README keeps ZX),
  its links to `master` moved to the release's tag by the build (the
  logo's included: a later change can't alter a published version's
  page); `npm/build.mjs` (`npm run npm:build`) writes `npm/dist/`
  (gitignored), the folder published: `cli.mjs`, `package.json`,
  `README.md`, `LICENSE` (npm takes nothing from a parent folder),
  `THIRD-PARTY-NOTICES.txt`. The bundle is `spago bundle`'s, like the
  lab's, with **one `--bundler-args` per esbuild option**
  (`--external:pngjs`, `--minify-whitespace`, `--minify-syntax`): spago
  hands each value to esbuild as one argument, so options joined in one
  value were silently ignored (pngjs bundled, nothing minified); the
  build checks spago's `#!/usr/bin/env node` line and that pngjs is
  imported, not bundled (mutation-checked). Decided with the user:
  - the package and the command `puregrain`, for good (renaming the
    command would break scripts); the CLI calls itself so (above);
  - the version the library's; the first npm version was the next
    release's, 0.3.0, published with its tag (not 0.2.2: its tag lacks the
    CLI's changes since, and the shared version must identify the
    release); from then on the CLI's options are a public contract;
  - pngjs a dependency, `~7.0.0`, not bundled: patch fixes reach users,
    `npm audit` sees it, the bundle stays small;
  - `"exports"` allows only `./package.json`, so the API's entry later
    only adds (`bin` doesn't depend on it);
  - minified except for names: 406 → 273 KB (60 KB packed), names kept
    for readable stack traces; bundling took the startup from 199 ms
    (the launcher's ~190 files) to 60 ms, minifying added nothing; tree
    shaking is esbuild's anyway; not purs-backend-es (the checks test
    the purs build); the engine check passes in the bundle;
  - Node 22 or later; `"author": "roman-mkh (https://github.com/roman-mkh)"`.

  **Third-party notices** (`scripts/third-party-notices.mjs`, for the npm
  bundle and the lab's scripts): a bundle is a binary form, and most of
  the bundled packages' BSD-style licenses ask for their notices with it.
  It follows the compiled modules' imports from the entry modules (a
  superset of what esbuild keeps, by design), maps modules to packages by
  their sources in `.spago/p/<name>-<version>/` (versions from
  `spago.lock`), and writes plain text (a `.md` might be downloaded by a
  browser), each license in full. It fails on an npm import not allowed
  for the bundle (`pngjs` for the CLI). `exitcodes` (the CLI's, through
  optparse) and `freeap` (the lab's, through Halogen) have no license
  text anywhere, only "MIT" in their manifests: the notices say so.
  `npm run check:npm` (`scripts/check-npm.mjs`, after `npm:build`):
  packs `npm/dist/`, installs the tarball into an empty temporary folder
  (pngjs from the registry: it needs the network), runs the command
  through npm's link, compares nine configurations with the launcher
  byte for byte (a `.tap` carries its file's name, so both outputs are
  named alike), checks that imports are refused, and compares the
  notices with what esbuild bundles, for both bundles; a package without
  a license text beyond the two known fails it. Publishing:
  CONTRIBUTING.md, release step 6, by the user (`npm login`, two-factor
  authentication); the npm account's email is public in every package's
  metadata (`npm view <package> maintainers` shows it).
- **`puregrain-examples`** (`examples/spago.yaml`, `examples/src/`,
  modules `Puregrain.Examples.*`, added 2026-10-08) — small programs for
  users, no tests: `QuickStart` (a gray gradient made in code, and the
  same gradient dithered with Floyd–Steinberg, printed as text art) and
  `Compare` (no diffusion, Floyd–Steinberg, Bayer). They import only the
  `Puregrain` facade and print text, so they need no image files and no
  JS. Run with `npx spago run -p puregrain-examples -m <module>`, or play
  in `npx spago repl -p puregrain-examples` (`examples/README.md`). The
  build compiles them, so an API change that breaks them fails CI. Text
  art: `shades` in `QuickStart` (one editable list, █ = white for dark
  terminals; reverse it for light backgrounds), 2 characters per pixel
  for square pixels, every line within 80 columns. `examples/try/
  TryQuickStart.purs` (2026-11-16) is QuickStart for Try PureScript,
  which has puregrain in its package list (`staging/spago.yaml` in
  purescript/trypurescript, a package set's packages); the README links
  it with `?github=roman-mkh/puregrain/master/examples/try/
  TryQuickStart.purs`. Module `Main` (what Try PureScript runs), output
  through Try PureScript's own `TryPureScript` (`render =<< withConsole`,
  imported qualified, since it has a `render` of its own), the shades
  reversed for its light page, a comment inviting other kernels. Outside
  `examples/src/`, so spago never compiles it (`TryPureScript` exists
  only there), and CI doesn't check it: keep it in step with QuickStart
  by hand. Checked by the user on try.purescript.org, 2026-11-16. No
  badge for it: PureScript projects use none, and the style guide asks
  for a clear link to an example.
- **`puregrain-web`** (`web/spago.yaml`, `web/src/`, modules
  `Puregrain.Web.*`; developed from 2026-10-20 on the long-lived branch
  `web-ui`, merged into `master` at the end of v2)
  — the web UI, the library's second real client, in Halogen. Its
  name for users is **puregrain lab** (decided 2026-11-17): the user docs
  say "puregrain lab", or "the lab" after the first mention; the developer
  material (the code, `web/spago.yaml`, CLAUDE.md files, the roadmap,
  CONTRIBUTING.md) keeps "puregrain-web" and "the web UI". The lab has
  its own version numbers (v2.13, the C64's multicolor screen; v2.12, the MSX1; v2.11, the command line
  with Copy; v2.10, a
  failed run ends; v2.9, the tagline
  from the one-liner; v2.7 and v2.8 added the methods by tone, decisions
  38 and 39), apart from the library's. Its plan,
  decisions and open questions are in `web/ROADMAP.md`; its architecture
  and gotchas in `web/CLAUDE.md`, which Claude Code reads when working
  in `web/`; its user docs, with a manual checklist, in `web/README.md`.
  `npm run web:build` bundles it into `web/dist/` (gitignored),
  `npm run web:serve` serves that on localhost:8000. The workspace's
  strict build compiles it, so a library change that breaks it fails
  `npm run check` and CI. Version 1 (functional, not styled) was done on
  2026-10-21: loading, the settings, dithering in a worker with progress
  and cancelling, the split view, the PNG download. `npm run check:web`
  (2026-11-01; decision 25 in `web/ROADMAP.md`, with its reasons) checks
  the page end to end in Chromium, Firefox and WebKit against the CLI's
  results and files: Playwright drives the browsers, which run in its
  Docker image, and only they do; the rest stays on the host (details
  and gotchas in `web/CLAUDE.md`).
- **`logo/`** (2026-10-26; decision 28 in `web/ROADMAP.md`)
  — the project's logo, made by puregrain: `make-logo.mjs` draws the
  shapes, dithers gray gradients through the CLI, and writes SVG and PNG
  per color set (`zx/` and `c64/`, equal, chosen by what fits around
  them; `logo/README.md` recommends the ZX set on dark backgrounds, from
  the colors' contrast), and the favicons and the social preview in the
  ZX set, since they must work on any background; the web build copies
  the three icons into the page. `npm run logo`, after `npm run build`. Every CLI setting is given
  (`--levels 2 --bayer N --kernel none --gray --gamma off`), so a change
  of the CLI's defaults can't change the logo (`--gamma off` since
  2026-11-14: off is the default, but `--gray` depends on the gamma); after
  a change to the CLI, `npm run logo` must report every file unchanged. It writes a file only
  when its pixels changed, since zlib may compress the same pixels to
  other bytes on another Node. **Not MIT:** the whole folder, the script
  included (it holds the design), is under `logo/LICENSE.md` (decided
  with the user 2026-10-26: unchanged, to refer to puregrain or show
  it's used, and in copies of the repository for working on it; not as
  the logo of a modified version or of anything else). The root
  `LICENSE` stays plain MIT, so GitHub keeps showing "MIT" (its license
  detection, Licensee, reads only the root and a top-level `LICENSES/`);
  the README's License section names the exception. User docs:
  `logo/README.md`.
- **`pictures/`** (2026-11-21) — the sample picture,
  `macaw-and-toucan.png`, to try puregrain on, from a checkout and in
  puregrain lab (v2.4, decision 35 in `web/ROADMAP.md`): "try the sample
  picture" before the first picture, in the drop zone and in step 1's
  hint; the web build copies the file into `web/dist/pictures/`, fetched
  only on a click; `check:web` loads it both ways, and blocked, and
  compares a run (`cga16`, Floyd–Steinberg, gamma 1.8) with the CLI's.
  AI-generated: Lumo (Proton) made a 1280 × 720 JPEG (16:9, it offers no
  16:10), cut to 1152 × 720 (16:10, 64 columns off each side) and
  stored losslessly as a PNG, since browsers may decode
  one JPEG to different pixels and a PNG decodes alike everywhere; the
  JPEG's compression stays in it. Chosen by the user over a second try
  with whole tails: bigger birds. MIT like the repository (Lumo's terms
  give the output to the user; the README says an AI picture may have no
  copyright at all). Its `README.md` has the prompt word for word and the
  examples, from a checkout and with `npx` after a `curl` of the file
  (not in the npm package, which stays small). Committed once: a
  replaced version would stay in git's history for good. Not in
  `samples/`, which is gitignored scratch.
  `showcase.png` (2026-11-29, the user's idea and choices) is the
  picture under the intro of the root README and of the npm README: the
  macaw's head (a 256 × 256 crop) as it is, with `--palette cga16` and
  with `--palette bw` (Floyd–Steinberg both), each with a ring on the
  eye and the eye magnified 7× in a disc below, an arrow between; 844 px
  wide, so GitHub shows it 1:1 (side layouts were tried: wider, shrunk,
  the dots blurred). `cga16`, not `c64` or `zx15`: per-pixel colors
  are no real C64 or Spectrum screen, which a retro fan could take the
  README's first picture for; the PC's 16 could be shown per pixel (EGA).
  `make-showcase.mjs` (`npm run showcase`, after `npm run build`)
  dithers the whole picture through the CLI, then crops, so the READMEs'
  commands (`npx puregrain … --palette cga16` / `bw`, the picture saved
  by a link or `curl -LO` first; on the npm page in "Run it") give the
  pixels shown; it runs them as printed and
  with every setting given, and stops if they differ (a default changed).
  Written only when its pixels changed, like the logo; after a change to
  the CLI, it must report the picture unchanged.
- **`.purs-repl`** (the REPL's startup file, at the workspace root) is
  committed, through an exception in `.gitignore` (since 2026-10-08;
  spago's own template ignores `.purs*` and treats it as personal, and
  `spago repl` creates it with `import Prelude` when it's missing). It
  imports `Prelude`, `Effect.Console (log)` and `Puregrain as P`. Keep it
  to modules every package's REPL has: the library's REPL works too,
  because spago always adds `psci-support`, which brings `console` and
  `effect`. Never `Puregrain.Examples.*`: only the examples' REPL has
  them, and every other REPL would start with an error.
- Module names must be unique across all packages in the workspace
  (shared `output/`) — hence no `Main` modules; entry points get
  qualified names like `Puregrain.Cli.Main`.
- Splitting packages into separate repos is possible later; the
  package boundary is what matters.

## Documentation map

- `CONTRIBUTING.md` — the workflow rules (setup, branches, CI,
  versions, release checklist).
- `CHANGELOG.md` — the changes per version of the library and, under
  `### Command-line tool`, of the CLI, the npm package (decided
  2026-11-18: one file, since they share their versions); new entries go
  under `## Unreleased` (rules in `CONTRIBUTING.md`).
- `README.md` — lean entry point by decision: what it is, status,
  the one-liner under the logo (settled 2026-11-29, also GitHub's
  "About": "Exact dithering, from library to browser: a library, a
  command-line tool and a web app that give the same pixels, for classic
  error diffusion and authentic 8-bit screens alike"; "exact" first, since
  only puregrain has it (docs/similar-tools.md); "PureScript" left out,
  the user's question: it narrows more than it marks quality, and the
  intro says it; no kernel count, which would date; the lab has a tagline
  of its own, v2.9),
  "Ways to use it" (2026-11-29, the user's design: ready to use, the lab
  and the CLI from npm, each linking its own README; as a library,
  PureScript with `spago install` and a three-line example, the JS API
  and a web component "later"), the status, features (each linking to its
  doc), "When to use the library, and when not", "Getting started with the
  library", working on the repository, layout, doc index. The root README
  is the hub and the library's page alike: Pursuit shows it (the registry
  takes the package root's README), and its API reference is what
  PureScript users come for, so the library stays complete here, not on a
  page of its own. "When to use it" (2026-10-08) is
  2 + 2 situations, not a repeat of the features: use it for dithering
  inside a PureScript program, and for large or streamed images; look
  elsewhere when speed matters or for the best photo quality. No timings
  there, only a link to the benchmarks: the numbers depend on the
  machine, and the benchmarks doc describes ours. Its "Getting started with the library"
  (for PureScript developers) shows an
  excerpt of `examples/src/Puregrain/Examples/QuickStart.purs` (the
  import, `gradient`, `main`), copied by hand: **when `QuickStart.purs`
  changes, refresh the excerpt, and `examples/try/TryQuickStart.purs`**. A script checking the copy was
  considered and dropped (2026-10-08): more machinery than a 15-line
  excerpt needs. The program's printed output isn't shown (dropped
  2026-10-08): text art made for a dark terminal looks inverted on light
  pages (Pursuit, GitHub's default), and Pursuit's code font (Roboto
  Mono) probably lacks the block characters, so a fallback font could
  misalign them. The README says in words what the terminal shows.
  Its heading is the logo (2026-11-01): the ZX lockup, one picture for
  GitHub's light and dark pages and for Pursuit, which rewrites the
  relative path (decision 28 in `web/ROADMAP.md`).
- `examples/README.md` — the example programs: what each shows, how to
  run them, a REPL session with variations to try.
- Reference docs live in `docs/` and are the single source of truth:
  `error-diffusion.md` (2026-11-05: the 11 kernels, each with its table,
  other names, sources, and what it's good for as the sources say it;
  the project's own observations marked *seen here*; its tables were
  checked against the compiled presets by a script when written; a
  "Serpentine scanning" section since 2026-11-23),
  `ordered-dithering.md`, `palettes.md`, `test-images.md`,
  `machine-screens/` (decided 2026-10-16, the user's idea: one folder,
  its `README.md` for what all cell screens share, which mode for which
  picture included, and one page per machine, `zx-spectrum.md` first,
  with the colors, attributes, file layouts and sources; mirrors
  `Puregrain.Cells` and `Puregrain.Machine.<Name>`; `c64.md` since
  2026-10-18, with the multicolor screen since 2026-12-07, `msx.md` since
  2026-12-05),
  `weights-by-tone/` (2026-11-28/29: the methods by tone, a page per
  method, `ostromoukhov.md` and `zhou-fang.md`, with their tables, the
  values chosen between paper and code, sources, measurements, *seen
  here* and cost, and a `README.md` for what they share: the tone,
  several levels, color, palettes, cells, gamma, the scan),
  `gamma.md` (linear light for users: what `--gamma` does, which value for which
  view, measured, dark tones, gray first, machine screens, each client,
  the engine check, the cost; linked from the READMEs, and later from
  the web UI's (i)), `exact-arithmetic.md` (why the curves
  use roots of our own, how they're computed, neighbouring numbers, the
  light curves, the engine self-check),
  `benchmarks-dithering.md` (current),
  `benchmarks-fifo.md` (finished record). READMEs summarize and link
  rather than copy, so tables don't drift apart. The CLI README's
  "Machine screens" keeps only the CLI's part: options, the size rule
  (the CLI's size error points there for the resize hint), the files in
  a sentence each, and links.
- `scripts/benchmark.mjs`'s scan suite (2026-11-23): each configuration
  without and with `--serpentine`, back to back, as the gamma suite pairs
  its gammas (the two now share `pairTables`, the gamma report unchanged,
  checked on saved runs). Another checkout's build can join a run through
  a link under the gitignored `samples/` (`--builds
  samples/output-master,output`), so a branch is compared with `master`
  interleaved, in one session.
- `scripts/measure-weights-by-tone.mjs` (2026-11-28, renamed from
  `measure-ostromoukhov.mjs` when Zhou–Fang joined) — flat patches of
  every gray through the real CLI, judged by their Fourier spectra (*low*,
  the share of low-frequency power; *direction*, in dB), for
  Floyd–Steinberg (serpentine), Ostromoukhov and Zhou–Fang, at 2 and 5
  levels; the source of the weights-by-tone pages' tables; about 15
  minutes. Its header says why it exists.
- `scripts/measure-gamma.mjs` (2026-11-15) — dithers the test images
  through the real CLI under each gamma and measures the results in two
  views (blurred in light, as the eye at 1:1; blurred as stored, as a
  smoothing scaler), as CIE L* or CIELAB ΔE, plus the flat grays that
  come out black; the source of `docs/gamma.md`'s tables. Run after
  `npm run build`; pictures go to `samples/gamma/`.
- `cli/README.md` — the CLI's user docs, installing from npm first; its
  examples run it from a checkout (`npm run dither-cli -- …`).
- `npm/README.md` — the npm package's page (see `npm/` above), frozen
  per version (a fix shows with the next release).
- `web/README.md` — the web UI's user docs: running it, using it, its
  settings as CLI options, and the manual checklist.
- `web/ROADMAP.md` — the web UI's plan and its decisions with their
  reasons; it stays after the merge (decided 2026-11-01), since v3
  builds on them.
- `logo/README.md` — the logo's files, their use, and how it's made and
  made again; `logo/LICENSE.md`, its terms.
- `pictures/README.md` — the sample picture: what it shows, trying it
  (checkout, npm, the lab), the showcase picture and its script, where it
  comes from (the prompt), its license.
- `docs/similar-tools.md` — an internal working document, not linked
  from the README (the user, 2026-11-04): a survey of similar tools, the
  facts behind the positioning. Part 1, converters for retro machines
  (2026-11-03): puregrain is the narrowest, but alone in exactness
  across library, CLI and web, in an MIT library (Dithertron's is
  GPL-3.0) and in evidence for its recommendations. Part 2, general
  dithering tools and libraries, later.

## Core architecture

- **Module structure (reshape of 2026-10-04, `Dither.*` → `Puregrain.*`).**
  Guiding rule: *start closed, open later* — exporting more later is
  compatible, removing an export breaks users, so anything still an open
  API decision stays internal. Every module has an explicit export list.
  - Public: `Puregrain.Dither` (`DitherParams` with `defaults`,
    `withKernel`, `withDiffusion` (`Diffusion`: `fixedKernel`,
    `ostromoukhov`, `zhouFang`), `withGamma`, `withScan` (`Scan`: `raster`,
    `serpentine`); `ditherImageBy`, `ditherRowsBy` and the
    stepper `Dithering`/`initDitheringBy`/`ditherRow`; the shorthands
    `ditherImage`, `ditherRows`, `initDithering`, which take a kernel
    alone; their `…With` twins, which took a gamma too, were removed
    before 1.0, 2026-12-04), `.Kernel`, `.Pixel`, `.Quantize`,
    `.Palette`, `.Palette.Presets`, `.Ordered`, `.Gamma`, `.SelfCheck`,
    `.Preprocess` (not in the facade, like `.Cells`).
  - `Puregrain` — a facade, re-exports only: what a typical application
    needs plus the types for signatures; building blocks for
    customization (`compilePalette`, `distance2`, `nearestColorFast`,
    `paletteColors`, `compileThresholdMap`, `bayerMatrix`, `thresholdAt`)
    stay in their modules. Docs recommend `import Puregrain as P`. The
    CLI imports the typical features only through `Puregrain`, so its
    build checks the facade covers a real application; the specialty
    modules, which stay out of the facade (`Puregrain.Cells`,
    `Puregrain.Machine.*`), it imports directly, as an application would
    (decided 2026-10-11).
  - `Puregrain.Internal.*` (`Fifo`, `Kernel` (compiled), `Params`,
    `State`, `Step`, `Row`, `Image` (`ditherImageVia`, `ditherRowsVia`,
    taking the compiled settings), `Quantize`,
    `Gamma`, `Exact`, `SelfCheck`, `Util`, `Cells`, `WeightsByTone`,
    `Ostromoukhov`, `ZhouFang`, `Noise`, `Oklab`, `Machine`,
    `Machine.C64`, `.Hires`, `.Multicolor`) — exported
    (PureScript has no package-private modules; the tests need them) but
    documented as unstable. `Fifo` and the backend-choosing drivers stay
    internal (decided 2026-10-05).
  - Public doc comments are self-contained (Pursuit shows them): no
    `CLAUDE.md`/test references, absolute GitHub links to `docs/`;
    dev notes go in plain `--` comments. Internal modules may point at
    repo docs. Convention for public functions (agreed 2026-10-15; pilot:
    `Puregrain.Cells`): a summary line; the arguments in signature order,
    one line each, type variables included (Pursuit shows types without
    parameter names, so prose names like `kernel` match nothing), except
    for a one-argument function whose summary names its argument; the
    result and how it fails; keep the code examples (users want them),
    and add one where it helps; rationale and background in `docs/` or
    plain comments. Applied to every public module on 2026-10-16; written
    down in CONTRIBUTING.md ("Doc comments").
  - The reshape was verified byte-identical: 17 CLI configurations
    produced the same PNGs before and after.
- `Puregrain.Kernel` — `Kernel` is an opaque, checked `Array Offset`
  (`{dx, dy, weight}`), the same pattern as `ThresholdMap`:
  `fromOffsets :: Array Offset -> Either String Kernel` checks that every
  offset points forward in scan order (`dy > 0`, or `dy == 0 && dx > 0`;
  unchecked, a backward/self offset crashed at the first pixel and
  `dy < 0` was silently dropped), every weight is finite, and no
  neighbour appears twice (rules 2–3 by "start closed": relaxing later
  is compatible). Weight sign and sum aren't checked (Atkinson's 3/4 is
  deliberate). `offsets` reads them back; presets `floydSteinberg`,
  `atkinson`, `jarvisJudiceNinke`, since 0.2.1 (2026-11-05) `stucki`,
  `burkes`, `sierra3`, `sierra2`, `sierraLite`, `fan`, `shiauFan` and
  `shiauFan2` (each table checked against at least two sources, listed in
  `docs/error-diffusion.md`; `KernelSpec` writes each table out as
  published, independently of the library), and `noDiffusion` (the empty
  kernel; `[]` is no longer a `Kernel`). Names (decided 2026-11-04):
  family first, the Sierras numbered by the rows they span, as FFmpeg and
  DitherPunk.jl number them (`sierra3`, CLI `sierra-3`, label "Sierra
  3"). Left out on purpose: Simple 2D (a teaching example), Stevenson–Arce
  (made for hexagonal grids) and False Floyd–Steinberg (worse, and its
  name confuses); the page's "Not included". The test generator draws distinct
  offsets per row, so its kernels always pass. `Puregrain.Internal.Kernel`:
  `CompiledKernel a` (record: `currentOffsets`, `futureLayers`, `maxDepth`,
  `needsTone`, `thresholdRaise`; typed by the pixel since 2026-11-28,
  each offset's weight a function of the tone, `weightFor :: a -> a`, one
  weight per channel: "Weights by tone" below)
  is a precomputed cache built once via `compileKernel`, threaded through
  the hot path instead of recomputing `Array.filter`s per pixel
  (PureScript does NOT auto-memoize like GHC sometimes does — this bit us
  once as a real, measured regression).
- `Puregrain.Internal.Fifo` — `class Fifo (f :: Type -> Type)` with 5 methods:
  `replicate`, `enqueue`, `dequeue`, `replace` (shift-left-by-n +
  zero-fill, its own method rather than `drop`+`<>` because that
  composition is O(n) even when n is small — see below; for an input
  shorter than n it gives n zeros, which its doc said wrongly until
  2026-11-23), and `reverse` (since 2026-11-23, for serpentine
  scanning: once per row per queue, O(1) on `CatQueue`, which swaps its
  two lists). `Test.Puregrain.FifoSpec` checks every instance against a
  plain array model, through any mix of the five. Instances:
  `List.Lazy`, `Data.List` (strict), `Array`, `Data.CatQueue` (registry
  package `catenable-lists`: Okasaki's strict two-list queue).
  **`CatQueue` is the production default** (see Performance below). Its
  O(1) amortized `dequeue` assumes each queue version is used once
  (an old version used again redoes the list reversal) — which is how
  `step`/`stepRow` use them. At the row level, reuse costs nothing
  extra: stepping from an old state redoes that row's work, the
  reversal included, so public `Dithering` states are freely reusable
  (an earlier "use each state once" worry, corrected 2026-10-07).
- `Puregrain.Pixel` — `Gray = Number`; `RGB`/`RGBA` are `newtype`s (not
  `type` aliases — aliases sharing record shape would collide on
  instance resolution) with hand-written `Semiring`/`Ring` (honest
  `mul`/`one`; diffusion uses `mul` since 2026-11-28: a weight per
  channel times the error) and a
  custom `class Ring a <= Scalable a where scale :: Number -> a -> a`
  (kernel weights are always `Number` regardless of channel count), plus
  `class MapChannels` (+ `Number`/`RGB`/`RGBA` instances; `mapChannels`, and
  since 2026-11-28 `zipChannels`, two pixels channel by channel, for
  Zhou–Fang's raise per channel: the user's choice over a class of its
  own, breaking for instances of one's own, in 0.4.0).
- `Puregrain.Quantize` — `Quantize a` is opaque: a newtype (in
  `Puregrain.Internal.Quantize` since 2026-11-14) over
  `Conversion a -> CompiledQuantize a`, the driver's conversion to light
  first (linear light's decision 1); `CompiledQuantize` (since
  2026-11-28) is `{ quantize, quantizeRaised, tone }`: the decision, the
  decision with its cut raised (Zhou–Fang), and the pixel's tone ("Weights
  by tone" below). Its constructor isn't exported
  (decided 2026-10-05, "start closed"), with `type Context = { x :: Int, y :: Int }`
  (the pixel's position). Built by `quantize :: (a -> a) -> Quantize a`
  (position-blind) or `quantizeWith :: (Context -> a -> a) -> Quantize a`
  (uses the position; e.g. `Puregrain.Ordered`), run by `runQuantize`.
  Same power as the constructor, but users can't take one apart, so the
  representation may change (a position-blind flag to skip the
  per-pixel `Context`, a per-row setup) without breaking them. Helpers needing only some
  context fields take `forall r. { x :: Int | r }` (row polymorphism —
  PureScript's answer to Haskell's `HasX` classes), so `Context` can
  grow without breaking them. No Reader monad: a plain function of a
  record, by decision. The scalarED toolkit lives
  here too: `perChannel`, `nearestLevel`, `evenRamp`, `threshold` (see
  scalarED/vectorED below).
- `Puregrain.Palette` — vectorED: `CompiledPalette` (a `NonEmptyArray RGB`
  packed with a swappable distance metric, currently only `distance2`),
  `nearestColorFast`/`nearestColor`. `CompiledPalette` is opaque (read
  the colors with `paletteColors`): the palette search is the next
  performance target and may change its representation. Note `distance2` is plain RGB
  distance, not perceptual: pure green is nearer to black than to white
  (pinned by a test).
- `Puregrain.Palette.Presets` — fixed palettes as plain `NonEmptyArray RGB`
  (the caller picks the metric): `blackWhite`, `websafe216`, `cga16`
  (= EGA/VGA default; the Linux console's values, in ANSI order —
  verified in the kernel's vt.c; Wikipedia's terminal table has a
  display-adjusted "CGA/EGA/VGA" column, not these digital values),
  `ansi16`/`ansi256` (xterm's values — plain presets, deliberately no
  terminal-scheme parameter: the console/VGA colors are already
  `cga16`), `c64` (Colodore, see below), `zxSpectrum`
  (normal = 0xD8). Historical/terminal palettes have no official RGB, so
  every preset cites its source in a comment — values were checked
  against those sources, not recalled. Per-pixel; the ZX attribute cells
  and the C64's and MSX1's cells are `Puregrain.Machine.ZxSpectrum`,
  `Puregrain.Machine.C64` and `Puregrain.Machine.Msx` with
  `Puregrain.Cells`, and pseudo-graphics are a TODO.md item.
  User-facing reference: `docs/palettes.md` — keep it in step with the
  module (a new preset means a new row there and in cli/README.md's
  short table). `c64` switched from Pepto's 2001 values to Colodore on
  2026-10-17 (the user's decision): with the 2001 colors a test photo came
  out almost gray. Measured on it, even the best possible mixes of the
  2001 colors keep only 42% of its color (Colodore at VICE's settings
  77%, at the model's defaults 63%), and Atkinson's color error after
  blurring fell from 37.9 to 21.2 (29.3 with the defaults). The values
  are VICE's `colodore.vpl`, which is Pepto's model at brightness 47.5,
  contrast 100, saturation 70: verified by re-implementing the model from
  pepto.de/projects/colorvic (its defaults are 50/100/50) and searching
  the settings. Chosen over the defaults for the closer colors, a
  legitimate setting of the same model. VICE's *default* palette file is
  still Pepto 2001 (`pepto-pal`), so "what VICE shows" favors neither.
  Output with `c64` changed, hence 0.2.0.
- `Puregrain.Ordered` — ordered (Bayer) dithering as an ordinary
  `Quantize Number`, over levels; color via `perChannel`. Pure ordered
  dithering = `noDiffusion`; with any other kernel it's the
  hybrid ("threshold modulation"): the error stays `corrected − q`,
  measured against the value, so diffusion keeps the tones and the map
  only places the dots. `ThresholdMap` is opaque, so every map is
  checked: built by `bayer n` (side, any power
  of 2 incl. 1; `Maybe`, one failure reason, like
  `compilePaletteFromArray`) or `compileThresholdMap` (ranks;
  `Either String`, several failure reasons the caller must tell apart).
  Thresholds `(rank + 0.5) / (maxRank + 1)`; `thresholdAt` takes any
  `{ x, y | r }` (row polymorphism, as planned for `Context` helpers).
  `ordered` sorts the levels once, decides `v − lo > t·(hi − lo)`
  (division-free), is total (clamps; a NaN can't loop), and
  `ordered (bayer 1)` ≡ `nearestLevel` on sorted levels. Against a
  palette (vectorED) it's not supported: TODO.md, and
  docs/ordered-dithering.md "Not supported".
- `Puregrain.Cells` (2026-10-11) — dithering with
  cells, like the attribute cells of 8-bit machines. Processed in
  *bands*, one row of cells at a time: per band, each cell gets the
  candidate (any type `c`; the mode's `palette` maps it to an opaque
  `CellPalette` of 1 to 4 colors, built by `singleColor`/`colorPair`/
  `colorSet`) with the lowest score. A `CellMode c` bundles what defines
  a screen mode: `size`, `palette`, `candidates` (decided 2026-10-15, in
  place of three separate arguments), and since 2026-12-06 a noise weight
  and a pixel width. A machine module exports one value per screen mode
  (`Zx.screen`); a variant is a setter away (`Zx.screen # withCandidates
  fewer`). `CellMode` was a public record until 2026-12-06 (C64
  multicolor's Q6, the user: opaque before the freeze, so later fields
  add compatibly; breaking once, hence 0.6.0): built by `cellMode
  { size, palette, candidates }`, changed by `withCandidates`,
  `withNoiseWeight`, `withPixelWidth`, read by `modeSize`,
  `modeCandidates`, `modePalette`, `modePixelWidth`. A marker typeclass for `c` was
  considered and rejected (2026-10-15): without methods it checks
  nothing, and a class with the palette method would allow only one
  mapping per type, where a function allows any (as `compilePalette`
  takes its distance as a function). After the choice, the band's rows are dithered (internal
  `stepRow`, with a quantizer built for that band, which reads the
  pixel's cell palette by index `x / cellWidth`). Inside the cells, an
  opaque `CellQuantizer` decides (2026-10-15): `nearestInCell`, the nearer
  color (with a kernel, error diffusion), or `orderedInCell map`, the
  second color where the pixel's fraction of the way from the first,
  along the line between them, is above the map's threshold at its
  position; division-free like `Puregrain.Ordered`, `>` (at a threshold
  stays the first, pinned). With `noDiffusion` that's pure ordered
  dithering, else the hybrid. The position counts from the image's
  corner, not the cell's, so any map size works (8 repeats in every 8 × 8
  cell, 16 spreads 257 tone steps over 2 × 2 cells); no restriction to
  sizes that divide the cell. An argument of `ditherCells`/`ditherBands`
  rather than a second pair of functions (decided 2026-10-15; changing
  the signature was free, `Puregrain.Cells` being unreleased). One engine
  (`stepBand`), two drivers, like `ditherImage`/`ditherRows`:
  `ditherCells` (in memory, returns `{ cells, image }`) and
  `ditherBands` (lazy: a band's rows are read only when the band is
  forced, so one band is in memory; returns `{ cells, rows }` per band,
  which a `.scr` writer needs). Choosing and dithering were first two
  public functions (`chooseCells`, `cellQuantize`; phase B); fused in
  phase B2 (decided 2026-10-11): one implementation, and a cell grid
  that doesn't match the image can no longer be passed. Exporting a
  "choose only" function later is compatible (e.g. for hand-fixed
  attributes). Cells are chosen from the *original* pixels, not a
  pre-dithered image (no information lost, no dot noise in the choice,
  independent of the kernel); in-memory and streaming results are
  identical, pinned by a property. The score: the sum of each pixel's
  squared RGB distance to the *segment* between the two colors (for 3
  or 4, their hull; below), since dithering can produce any mix of them. (Scoring by the nearer color
  fails: a gray scores the same with black–white and blue–white, as the
  user pointed out.) Candidates are tried in the given order and the
  earlier wins a tie (`<`): the order is the caller's policy (ZX: single
  colors first, nearest pairs first, so the narrowest palette wins). Two
  early stops, at a score of 0 and when a sum reaches the best so far,
  give the same result: `CellsSpec` pins that against a plain full-score
  search, with exact ties (a duplicate candidate, images made of the
  candidates' own colors). The tie example alone doesn't catch a `<=`;
  the property does (mutation checked). `CellPalette` is a plain
  container: its colors are symmetric for the choice and for
  `nearestInCell`; only `orderedInCell` uses their order (the pattern's
  direction: the first is the base, the second's dots come in as a pixel
  nears it). What they mean (ink, paper, BRIGHT) belongs to
  `Puregrain.Machine.<Name>`. Cell sizes below
  1 count as 1 (no positive-integer type: `naturals` includes 0 and
  clamps too); partial cells at the edges. Not in the facade (start
  closed). Laziness tests wrap *every* read in `errorOf`: a read that
  happens too early otherwise crashes the whole test run instead of
  failing that test (seen with a mutation, 2026-10-11).

  **Made general for C64 multicolor** (2026-12-06, phase 1; the spec, with
  every measurement: `git show 8507141:docs/c64-multicolor-spec.md`):
  - **Up to 4 colors,** scored by each pixel's squared distance to the
    *hull* of the cell's colors (point, segment, triangle, tetrahedron);
    for two colors exactly the old score. Computed by faces: each face of
    3 or 4 colors has its shares as coefficient · u + offset, worked out
    once per candidate; flat faces skipped by exact tests; a stationary
    point strictly inside the whole face is the least. Checked against an
    independent reference (every subset's Lagrange system, by
    Gauss–Jordan) to 1e-6. More than 4: `colorSet` gives `Nothing` (no
    machine needs it; the hull of 5 needs another algorithm).
  - **The noise weight** (`withNoiseWeight`, 0 to 1, default 0, as
    before): each pixel's best mix w of the colors C minimizing |p − Cw|²
    + λ Σ wᵢ |cᵢ − Cw|², the distance to the mix plus λ times its noise.
    With λ = 0, 996 of the macaw's 1000 multicolor cells took four colors,
    confetti; the C64 uses 0.4 (the user's pick by eye, between 0.25,
    closest after blurring, and 0.5, calmer).
  - **Ties:** among 1 and 2 colors the order alone decides, as before; a
    palette of 3 or 4 colors in an exact tie brings a second score, the
    distance to the nearest of its colors (a grey between black and white
    fits black–white alone at 0, and only the second score keeps a cell of
    black, grey and white). Applied to every tie, it changed one C64 hires
    cell of the composite (a rounding error above 0 for a narrower pair),
    so it's limited to 3 and 4. A palette's own colors score exactly 0,
    checked first; at a weight above 0, a pair's best mix at an end is
    scored as that color alone, to the last bit.
  - **Inside a cell of more than two colors** (Q4, (a)): `nearestInCell`
    the nearest color; `orderedInCell`, the tone and Zhou–Fang's raise
    along the pair the pixel is best mixed from, on an exact tie the pair
    with the nearer color, then the earlier. Yliluoma's mixing plans (patterns of
    up to four colors) were the alternative, kept for if (a) fell short.
  - **Wide pixels** (`withPixelWidth`, Q3 (a)): each run averaged (in
    light under a gamma), the cells chosen from the averages as stored,
    the rows dithered in wide pixels (a kernel's offsets and a map's
    positions in wide pixels: `--bayer 2` makes 4 × 2 screen pixels), and
    written back that many times; the image keeps its size. Rows' lengths
    are checked in the image's pixels.
  - **Speed:** the multicolor macaw (576 candidates) took 18 s at first,
    1.9 s after each candidate's score became a function of the pixel
    with nothing built per pixel (`RGB`'s derived `Eq`, curried calls and
    vector records were the rest); the other machines got faster too,
    ×0.55 to ×0.80. Every other machine screen byte-identical (164 files).
- `Puregrain.Machine.ZxSpectrum` (2026-10-11) — the first module of the
  `Puregrain.Machine.<Name>` namespace (decided 2026-10-11: one module per
  machine, with its display rules; `C64` and `Msx` sit next to it).
  Imported `as Zx`, with ZX names: `Attribute` (opaque, so only the 71
  valid values exist; read with `ink`, `paper` as color codes 0–7, and
  `bright`), `attributes`, `attributePalette`, `normalScreen` and
  `brightScreen` (2026-10-17: the 36 attributes without BRIGHT, or black
  and the 35 with BRIGHT, filtered from `attributes` so their order and
  tie rule hold), and `screen`, the
  `CellMode` with 8 × 8 cells (it replaced a separate `cellSize`,
  2026-10-15). The 71:
  per brightness 8 single colors and 28 pairs, minus the duplicate
  all-black cell (kept without BRIGHT). Convention as on the Spectrum
  (black ink on white paper): ink = the darker color (lower code), paper
  = the lighter; a single-color cell has ink = paper. Order (the tie
  policy for `Puregrain.Cells`): the 15 single colors first, then the
  pairs by the distance between their colors, nearest first (equal
  distances: normal before bright, then ink, then paper). The order is
  what makes "a picture made only of valid cells dithers to itself"
  hold: normal white lies on the black–bright white segment, so a cell of
  black and normal white scores 0 with both pairs, and the nearer must
  win (mutation checked: farthest-first breaks the property). Colors
  come from the `zxSpectrum` preset by index (it's in color-code order);
  `ZxSpectrumSpec` checks them against the code's bits (1 blue, 2 red,
  4 green), written independently. Not in the facade. `toScr`
  (2026-10-12) turns `ditherCells`' result, the record of cells and
  image, into a `.scr` file's 6912 bytes, `Either String (Array Int)`
  (the record, because that's what `ditherCells` returns; decided
  2026-10-12). `Left` for an image not 256×192, cells not 32×24, or a
  pixel not one of its cell's colors. The bitmap is built offset by
  offset, inverting the Spectrum's address formula; paper is tested
  first, so a single-color cell gets only 0 bits (only an example test
  catches ink-first: reading the file back can't see those bits). The
  spec's reader `readScr` uses the forward formula, with arithmetic, on
  random full screens (`quickCheck' 10`: each has 49,152 pixels).
  `toTap name` (2026-10-16) writes a `.tap`: a BASIC loader that starts by
  itself, `10 LOAD "" SCREEN$: PAUSE 0` (decided: emulators opening a
  tape type only `LOAD ""`, which skips a CODE file, and typing `SCREEN$`
  on a 48K is awkward), then the screen as a CODE file, 6980 bytes in
  all. Each file a header block and a data block: two-byte length, flag,
  bytes, XOR checksum. The BASIC line and its tokens follow the ZX
  Spectrum manual's chapter 24 and its character set (line number high
  byte first, the number 0 as its digit, 0x0E and five zero bytes); the
  sources are cited in the code. The name: up to 10 printable ASCII
  characters, else `Left`; it needs `Data.Char`/`Data.String`, so the
  library depends on `strings` since then. The spec's `readTape` walks
  the blocks independently, and check-cli's JavaScript reader compares
  the tape's screen with the same run's `.scr`.
- `Puregrain.Machine.C64` (2026-10-17/18, branch `c64-hires`) — the C64's
  hires bitmap mode, the second machine module, imported `as C64`. One
  module per machine, so the multicolor mode (2026-12-06, below) joined
  it; the names left room for it (no type called just `Cell`).
  Since 2026-12-06 (the user's idea, when multicolor joined it) the
  public module only re-exports: the code is in
  `Puregrain.Internal.Machine.C64` (what both modes share: the colors,
  the memory addresses, the size check, the bitmap's layout, BASIC
  lines), `.Hires` and `.Multicolor`, each exporting its cell type
  without its constructor, so the cells stay opaque even through
  `Internal`; the doc comments stay on the definitions, which Pursuit
  shows on the public page, as for the facade. The specs likewise:
  `C64HiresSpec`, `C64MulticolorSpec` and their helpers, `C64Util`.
  `HiresCell` is opaque, so only the 136 valid values exist (read with
  `foreground` and `background`, color codes 0–15); `hiresCells`,
  `hiresPalette`, `hiresScreen` (the `CellMode`, 8 × 8). The 136: 16
  single colors and 120 pairs. The foreground (the 1 bits) is the darker
  color by luma, 0.299 R + 0.587 G + 0.114 B of the preset's values,
  since the C64's codes aren't in order of brightness; on an exact tie,
  the lower code. Seven pairs are nearly equal by the C64's design (green
  and light red); there the tiny difference decides, which only sets an
  ordered pattern's direction. Order as on the Spectrum: single colors
  first, by code, then pairs nearest first (spread, then foreground, then
  background). It keeps a picture of valid cells unchanged (grey lies on
  the black–white line); single colors first can't be guarded by that
  property (a single color is always an endpoint of a narrower pair), only
  by the ordering test (mutation checked). Colors come from the `c64`
  preset by index; `C64HiresSpec` writes them out independently. Its name
  needed digits in test discovery. `toHiresPrg` (phase 3) writes a
  14,145-byte `.prg`: load address 2049; a five-line BASIC viewer there;
  the colors at 3072 ($0C00), foreground × 16 + background; the bitmap at
  8192 ($2000), cell by cell (byte (y/8)·320 + (x/8)·8 + y mod 8, bit 7 −
  x mod 8; the background is tested first, so a single-color cell gets 0
  bits); zeros between. The video chip reads the colors in place (53272 =
  3 × 16 + 8 = 56), decided 2026-10-17 over phase 0's plan, colors after
  the bitmap copied to 1024 by a BASIC loop (a few seconds of black
  screen, and the text screen overwritten). The viewer is BASIC, not 6502
  code, so it's readable and checkable: it notes 53280/53265/53272,
  blanks the screen, sets the border, turns
  bitmap mode on, empties the keyboard buffer (198), waits for a key, and
  puts everything back; the text screen is never touched. The border
  (2026-11-20, the user's idea; black from 2026-10-17 on, simple and the
  usual frame) takes the color most frequent along the picture's edge,
  its 1,036 outermost pixels, with the lowest color code on a tie, so
  black wins every tie it's in: it continues the picture rather than
  framing it. Not a C64 standard: the border is a register of its own,
  which picture files don't record, so each viewer chooses; this is our
  rule (`edgeColor`, from the cells, as the bitmap's bits are). A code of
  two digits lengthens line 20 by a byte, which shifts only the viewer's
  later lines: the colors and the bitmap stay at 3072 and 8192.
  `C64HiresSpec` checks it against an independent count on random screens,
  with the ties and a two-digit code; check 11 against the PNG's edge
  (each mutation-checked). `C64Util`'s
  `listing` walks the BASIC lines through their links with its own token
  table and rejects a keyword stored as plain letters (the C64 wouldn't
  run it); check-cli's check 11 does the same in JavaScript.
  `toArtStudio` (phase 4) writes Art Studio's 9009 bytes: load address
  8192, the bitmap, the colors, 7 zeros. Its layout was verified against
  RECOIL 6.4.5's own decoder (`DecodeIph` calls `DecodeC64Hires(content,
  2, 0x1f42)`), not just the docs.rs crate's "community knowledge";
  `readArt` and check 12 read it as RECOIL does. Both writers share
  `screenMemory` (the size checks, the bitmap, the colors; a `Left` names
  the caller), and `isGrid`/`sizeOf` are shared with the other machines
  (`Puregrain.Internal.Machine`, since 2026-12-06 with `at`, `word` and
  `luma`, whose copies in the ZX and MSX modules went). Checked by the user: the `.prg` in VICE's
  online version and in ty64 (ty64 defaults to Colodore, VICE to Pepto
  2001), the `.art` in RECOIL's web viewer (RECOIL's own C64 palette is
  Pepto 2001). User docs: `docs/machine-screens/c64.md`.

  **The multicolor screen** (2026-12-06/07, branch `c64-multicolor`; step 3
  of the road to 1.0, with the cells API made general, above; the spec:
  `git show 8507141:docs/c64-multicolor-spec.md`):
  - **The mode:** 160 × 200 wide pixels in 8 × 8 cells (4 × 8 wide), each
    pixel two bits: `00` the background (53281, one for the screen), `01`
    and `10` the screen memory's upper and lower half, `11` the color
    RAM (fixed at 55296, 4 bits a byte). So a cell has the background and
    up to 3 of its own, any of the 16.
  - **The API** (phase 2): `multicolorScreen` (on black) and
    `multicolorScreenOn :: Int -> Maybe (CellMode MulticolorCell)` (any
    of the 16; one reason to fail, so `Maybe`): `withPixelWidth 2`,
    `withNoiseWeight 0.4`, 576 candidates (the background alone, with 1,
    2 or 3 of the other 15). `MulticolorCell` opaque, its codes and
    their RGB, read by `pair00` … `pair11` (named by the bits: hires
    has `foreground`/`background`). Not exported: the candidates' list
    and the palette function (`modeCandidates`, `modePalette` give them).
  - **The background** (Q2, the user): a setting, black by default, not
    searched (all 16 took 8.7 s in the prototype; the cheap guess, the
    most frequent color, was poor): in the mode, so the engine needs
    nothing for a shared color and streaming still works. An "auto" is a
    TODO.md item. Measured 2026-12-07: six backgrounds within about one
    ΔE of each other on the test images.
  - **The orders:** own colors in `01`, `10`, `11` darker first by
    luma (equal: the lower code), unused pairs the background's code
    (only the files' bits change); a cell's colors for `Puregrain.Cells`
    darker first, so `orderedInCell`'s base is the darker, as in hires;
    candidates fewer colors first, then the largest squared distance
    between two of their colors (the background included), then the codes.
  - **`toKoala`** (10,003 bytes: load address $6000, bitmap, screen
    memory, color RAM, background; RECOIL's `DecodeIpt` offsets and
    FreeImage's plugin; `.kla` the same, the user) and
    **`toMulticolorPrg`** (14,145 bytes, as hires: the viewer at 2049, the
    screen memory at 3072, the color RAM's bytes at 4096, a 58-byte swap
    routine at 5120, the bitmap at 8192). The color RAM also holds the
    text screen's colors, which the KERNAL can't restore (ROM 901227-03
    fills it with 53281 when clearing a line, `$E4DA`), so the routine
    *swaps* it with the file's bytes, before and after: machine code,
    since the BASIC loop took 40 s to 3 min each way (the user's test).
    The border is the background (Koala viewers show it there). `Left`
    for cells on different backgrounds or a wide pixel whose halves
    differ, besides the hires checks. Checked by the user in step 0: test
    files by the same rules (`TESTM.PRG` on c64online.com and ty64,
    `TEST.KOA` in badcode64's viewer); the writers reproduce them (the
    viewer's listing but for line 30's border and background, the routine
    byte for byte).
  - **The module split** (2026-12-06, above): `.Multicolor` beside
    `.Hires` under `Puregrain.Internal.Machine.C64`; `C64MulticolorSpec`.
  - **Measured** (2026-12-07, blurred ΔE on the composite and the macaw
    at 320 × 200, `docs/machine-screens/c64.md` "Which mode"): the Bayer
    maps alike (within 0.4), Atkinson the closest (12.7 against 15.2 on
    the macaw), Floyd–Steinberg and the hybrid streaky (27.9 against 19.4
    on the composite); against hires, multicolor closer in light, hires
    closer smoothed on the macaw (its narrower pixels).
  - **Clients:** the CLI's `--machine c64-multicolor`,
    `--machine-background`, `--format koa` (above); the lab's v2.13
    (decision 41 in `web/ROADMAP.md`: "Commodore 64, hires" and
    "Commodore 64, multicolor", the background as a swatch picker).
- `Puregrain.Machine.Msx` (2026-12-04/05, branch `msx1`; step 2 of the
  road to 1.0) — the MSX1's SCREEN 2 (TMS9918A Graphics II), imported
  `as Msx`: 256 × 192 in cells of 8 × 1, any two of 15 colors. It fit
  `Puregrain.Cells` unchanged, the lighter of the two real cases before
  the cells API is frozen. The spec, with every source and the
  candidates' colors: `git show 2d6221d:docs/msx1-spec.md`.
  - **Names** (the user): the CLI's `msx1-screen2`, `--format sc2`, the
    preset `msx1`; `screen2`, `screen2Cells`, `screen2Palette`,
    `Screen2Cell` (opaque, `foreground`/`background` as codes 1–15; 0 is
    transparent, unused), after MSX BASIC's mode numbers, which leave room
    for MSX2 modes. `toSc2` after the file, as `toScr`.
  - **The colors** (D1, the user, 2026-12-05): no official RGB, the chip
    is analog; emulators split into about half saturation (WebMSX,
    RECOIL, openMSX for most machines) and full (openMSX's Japanese
    TMS9918A machines), MAME between. Default WebMSX's "V9928" (neutral
    black, gray, white; what WebMSX shows), chosen by eye on the sample
    picture over MAME (vivid) and openMSX at 100% (dirty greens).
    `mamePalette` public in the module, with `screen2With` (any 15
    colors, `Left` otherwise); only `msx1` joins the facade: every
    machine-specific value is public in its machine module, none
    re-exported. The CLI and the lab offer only the default.
  - **The cells carry their colors** (the user, over a mode as
    `toSc2`'s argument): `Screen2Cell` holds its codes and its two RGB
    colors, so `toSc2` takes only the dithered result, a mode from
    `screen2With` works, and another mode's colors can't be passed. Cells
    with the same codes from different palettes aren't equal. The 120
    cells: 15 single colors, 105 pairs, the darker by luma the
    foreground (equal luma: the lower code); order as the C64's.
  - **`.sc2`:** `BSAVE`'s header `FE 0000 37FF 0000`, then VRAM to
    `37FF` (end inclusive), 14,343 bytes; names 0–255 three times; each
    sprite 209, 0, 0, 0 (`CLRSPR`'s height; not 208, which hides every
    later sprite, nor zeros, 32 sprites on the top rows); `1B80`–`1FFF`
    zeros (RECOIL reads an MSX2 palette there). Checked by the user in
    WebMSX (MSX1E): a test file, every part as expected, and the macaw;
    loaded by `10 COLOR 15,1,1:SCREEN 2:BLOAD "PIC.SC2",S` / `20 GOTO
    20`, the space after `BLOAD` needed, from a disk only (`,S` doesn't
    reach VRAM from a tape). A self-showing file (a disk image with an
    `AUTOEXEC.BAS`) and the border: later, if at all. `MsxSpec` and
    check 21 read `.sc2` as RECOIL does.
  - **The modes, measured** (2026-12-05, blurred ΔE, the composite and
    the macaw at 256 × 192): Bayer 2, 4 and 8 alike (within 0.5; on the
    ZX Bayer 2 is worse, 13.9 against 11.9), Atkinson alike;
    Floyd–Steinberg streaks badly (31.7 against 25.8), long horizontal
    streaks. So the same recommendation, `--bayer 2` costing nothing,
    and Floyd–Steinberg to avoid. User docs: `docs/machine-screens/msx.md`.

- `Puregrain.Preprocess` (2026-12-08, step 4 of the road to 1.0; the
  spec: `git show d74cd8f:docs/fit-background-spec.md`) — preparing a
  picture, the lab's rules (decisions 22 and 27 in `web/ROADMAP.md`) moved
  into the library so the CLI and the lab give the same pixels. Decided
  with the user (2026-12-08): the name (over `Puregrain.Prepare`, the
  lab's word); not in the facade (start closed); `flatten :: Gamma -> RGB
  -> RGBA -> RGB` per pixel, its tables built once per `flatten g bg`,
  so it streams; `placement` (scaled down, never up, to cover the
  screen, one side exact, the other rounded halves up, centered, `left`
  and `top` rounded down, negative where cropped); `fit :: Gamma ->
  { width, height } -> RGB -> Array (Array RGB) -> Array (Array RGB)` on
  the whole picture (the averaging reads several rows per screen row; a
  streaming one can come later); channels that aren't bytes rounded and
  clamped first. The arithmetic is the lab's, in its order: area
  averaging with whole-number overlap weights (units of 1/m pixel), exact
  with `gammaOff` (sums below 2^53, the mean rounded halves up); under a
  curve the light's sums row by row, each row's columns in order, back to
  a byte by the half-steps' cuts (linear light's decision 6). The lab
  keeps its JavaScript loops (`Prepare.js`) for speed and memory,
  pinned to the library byte for byte by `PrepareSpec` on random
  pictures, sizes, backgrounds and every gamma; summing a column's light
  in reverse changed the last bits of 17% of the means but no byte (no
  mean lies within 2e-6 of a cut), so the loops keep the order by
  reading, not by a test. `PreprocessSpec` checks `fit` against an
  independent reference (each overlap a plain fraction), `flatten`
  against the mix in whole numbers and by the curves, `placement` by
  properties. Mutation-checked in every phase (library 15, lab 14, CLI
  15, the lab's command line 5); two survivors, the lab's column order
  (above) and the library's cut compared with `<` for `<=`, which only a
  mix exactly at a half-step's light could show.
- `Puregrain.Gamma` (2026-11-14) — `Gamma` (opaque; defined in
  `Puregrain.Internal.Gamma`, with `Conversion`, `conversionFor`,
  `noConversion` and each curve's lazy table), the presets `gammaOff`,
  `gamma1p2`, `gamma1p5`, `gamma1p8` and `gammaSrgb`, `toLight` and
  `fromLight` (a pixel's color channels, through `Puregrain.Pixel`'s
  `ColorChannels`, alpha kept), and `toGray`. `Puregrain.SelfCheck`:
  `checkEngine :: Effect EngineReport`, `exactArithmetic` and `problems`
  (the digests in `Puregrain.Internal.SelfCheck`).
  `Puregrain.Internal.Exact`: the fifth and cube roots from exact
  operations. Specs: `ExactSpec`, `GammaSpec`, `InLightSpec` (the
  drivers and presets under every curve) and `SelfCheckSpec`. The
  decisions: "Linear light" under Key design decisions.
- No JS-facing layer exists right now (the npm package holds only the
  CLI), by decision: the old
  `Dither.Ffi` (a monomorphic `ditherImageArray` wrapper) was deleted
  once the JS CLI, its only user, was replaced by `puregrain-cli`. The
  JavaScript API gets designed fresh (TODO.md) — JS can't call
  typeclass-polymorphic functions (they need instance dictionaries), so
  it will again be a monomorphic layer.
- `Puregrain.Internal.State` / `.Step` / `.Row` / `.Image` — diffusion
  core, polymorphic over `Fifo f` and `Ring a, Scalable a`. Public image
  type (decided 2026-10-06): `Puregrain.Dither.ditherImage` takes and
  returns `Array (Array a)` (in memory, strict) and `ditherRows` a lazy
  `List (Array a)` (streaming): the internal `ditherImageVia`/`ditherRowsVia`,
  two thin drivers (a strict `mapAccumL`, a lazy unfold) over
  one `stepRow`, pinned equal by a property in `DitherSpec`. No type
  aliases for rows or images (no safety, hides laziness, `Row` clashes).
  The stepper (decided 2026-10-07): `initDithering kernel quantize`
  builds an opaque `Dithering a` (compiled kernel, quantizer and a
  `DitherState CatQueue a` inside — the old `DitherAlgo` idea, settled
  without a public config record), and `ditherRow :: Dithering a ->
  Array a -> Either String { row, next }` dithers one row. A pure state
  machine: the caller runs the loop, so effectful sources (network
  streams, files) work; it caches nothing; states are reusable (undo).
  The generic `MonadRec` driver stays a TODO.md "future direction".
  `RowLayer f a = Array (f a)`, `DelayLine f a = Array (RowLayer f a)`.
  `current`/`matured`/`building` are row-local (`RowState`); only
  `delayLines`, the row counter `nextRow` and the image `width` (from
  the first row) cross row boundaries (`DitherState`). `stepRow`
  (internal, formerly `ditherRow`) checks each row's length against
  `width` first: a different length is a caller's bug, a `Left` with a
  message naming the row. The public stepper `ditherRow` returns it;
  `ditherImage`/`ditherRows` (and `Puregrain.Cells`' `ditherCells`/
  `ditherBands`) turn it into a runtime error with `orStop`, which lives
  next to `stepRow` in `Internal.Row` as the other half of its contract
  (moved from `Internal.Image` 2026-10-11), since their result types have
  no error channel. `ditherRowsVia`
  does all its work inside `defer`, so each row is read and dithered
  only when its cell is forced (until 2026-10-04 a strict `let` outside
  the `defer` dithered each row one cell early); `DitherSpec` pins it
  (an endless input; an input whose third row crashes when read). Positions: `y` is `DitherState.nextRow` (a caller
  stepping rows can't pass a wrong one); `x`/`y` ride in `RowState`, which `step` rebuilds per pixel
  anyway. Not `mapAccumLWithIndex`: on Array it's a generic default
  (`sequence <<< mapWithIndex`, an extra pass per row), while
  `mapAccumL` uses the native `traverse`.

## Key design decisions (with rationale)

- **Multi-channel model: scalarED vs. vectorED.** Two ways to dither a
  multi-channel pixel, distinguished *only* by how the quantizer is
  built — both are an ordinary `Quantize a` fed to the same, unmodified
  `ditherImage`; there is no separate pipeline per mode.
  - **scalarED** — each channel is an independent copy of the same
    scalar algorithm. Write a `Quantize Number` (e.g. `nearestLevel
    (evenRamp 4)`) and lift it with `perChannel` (via `class
    MapChannels`). The `Number -> Number` type is the guarantee: it
    only ever sees one channel's value, so it *cannot* couple channels
    — by construction, not by convention. Because `RGB`/`RGBA`'s
    `Ring`/`Scalable` instances are component-wise, one pass over an
    RGB image gives exactly what three separate grayscale passes over
    the channel planes would (property-tested in
    `Test.Puregrain.QuantizeSpec`).
  - **vectorED** — the quantizer sees the whole pixel at once, e.g.
    `Puregrain.Palette.nearestColor` (nearest palette color by a distance
    metric). Write the `Quantize a` directly on the composite type.
  - Channel *count* never changes mid-pipeline — reconsidered and kept
    (2026-09-23): a `Quantize a b` was rejected because `outErr =
    corrected - quantized` must stay in `a`'s `Ring` (the error has to
    live in the space future pixels are added in). Output-format
    reduction (e.g. RGB→Gray) is a plain post-hoc `map` over
    `ditherImage`'s result; image-dependent palette generation (e.g.
    median-cut) never happens inside `quantize`, which sees one pixel at
    a time: it's a step before dithering, whose palette the quantizer
    takes like a preset. First placed outside this library (FFI/caller
    side); reformulated with the user on 2026-11-05: an auxiliary part of
    the library, shared by the CLI and the web UI (TODO.md, "Palettes
    chosen from the picture"). Fixed preset palettes (e.g. `websafe216`)
    live inside it.
- **`DelayLine` is pre-padded to length `dy`, not grown from empty**:
  `initState` builds each `DelayLine` as `Array.replicate dy []` —
  already at its full, constant length `dy`, from the very first row
  (it has to be: `extractMatured`'s `Array.uncons` would crash on a
  truly empty `DelayLine`). What ramps up over the first `dy` rows is
  *content*, not length: each row pops one slot off the front
  (placeholder or real) and pushes one freshly-computed real layer
  onto the back, so it takes exactly `dy` rows for all `dy` original
  placeholders to be flushed out — the array's length never changes.
  An *empty* `RowLayer` (`[]`, a placeholder slot with zero fifos)
  contributes zero error for free, since `sumErrors [] = 0.0` — no
  placeholder/sentinel type needed. (We tried a `Constant | Real`
  sum-type wrapper for this first — real, measured per-pixel overhead
  from the extra allocation/unwrap; abandoned in favor of this.)
- **`replace` is a first-class `Fifo` method**, not `drop` + `<>`,
  because that composition is O(n) regardless of how small the drop
  count is (the `<>` walks the whole kept prefix). `CatQueue` does it
  as `skip` dequeues + `skip` enqueues: O(skip), and `skip` is at most
  the kernel's reach. (The former default, the finger tree `Seq`, used
  its O(log n) concatenation.)
- **`ST` doesn't fit the `Fifo` abstraction**: `enqueue`/`dequeue` are
  called from separate call sites across a value's lifetime (not one
  `runST` block), so real `O(1)` mutation there would require either
  unsafe linear-use assumptions or a hand-rolled consumed-flag +
  defensive-copy scheme — both rejected as not worth it given
  `CatQueue` already achieves the target asymptotic complexity. A genuinely
  mutation-based backend would need a different algorithm shape (one
  `runST` block per row/image), not a `Fifo` instance.
- **`DitherParams`, the drivers' settings in one value** (2026-11-22,
  branch `serpentine`, phase 0 of serpentine scanning; released in
  0.3.1; the user's idea,
  designed together). Why: the gamma twins had doubled every driver, and
  each later setting (serpentine, a noise seed, Ostromoukhov) would have
  doubled them again; a kernel modifier (`serpentine :: Kernel -> Kernel`)
  was rejected, since a scan isn't a property of the kernel (the user).
  - Opaque (`Puregrain.Internal.Params`, re-exported from
    `Puregrain.Dither` and the facade), built from `defaults` with
    `with…` setters chained with `#`, PureScript's form of a builder. A
    public record was rejected: a new field would break literal records,
    and an opaque value can hold rules between settings.
  - `defaults` is all neutral: `noDiffusion`, `gammaOff`, `raster` (the user's
    choice over Floyd–Steinberg and over a required kernel): `defaults`
    alone only quantizes, no kernel slips into pure Bayer, the lab starts
    the same way, and a method that isn't a `Kernel` fits as another
    value of the same setting (`withDiffusion ostromoukhov`, 2026-11-28). The CLI keeps its own default kernel.
  - Each setter sets one field only, so the setters commute and the last
    of a kind wins (`ParamsSpec`, mutation-checked). Rules between fields
    go where the drivers read them (`compileParams`), e.g. "a method by
    tone always scans serpentine", with a sum type for the method inside; a
    checking builder returning `Either` only if a conflict ever has no
    sensible winning rule.
  - The quantizer stays out: it's what differs between the branches
    (`Quantize Number`, `Quantize RGB`, `CellQuantizer` with a
    `CellMode`), so as its own argument the compiler keeps them apart;
    inside, it would need a type parameter and a second params type, or a
    check at run time. One `DitherParams` serves all five drivers.
  - One driver per shape, `…By` (the user's choice over `…Using`):
    `ditherImageBy`, `ditherRowsBy`, `initDitheringBy`,
    `ditherCellsBy`, `ditherBandsBy`. The old drivers stay as shorthands
    (compatible); they need no `ColorChannels`, so they call the internal
    drivers with `noConversion` (`conversionFor gammaOff` is
    `noConversion`). The `…With` twins stayed too, until their removal
    before 1.0 (2026-12-04, the user: fully replaceable by `…By`, so gone
    before anyone starts using them; breaking, in 0.5.0). The CLI
    and the lab build their params in one pure `paramsOf` each
    (`Pipeline`, `Web.Dither`), tested against the `…With` drivers then; 23
    CLI configurations came out byte-identical to `master`.
- **Serpentine scanning, `withScan serpentine`** (2026-11-22/23, branch
  `serpentine`, phase 1: the library; released in 0.3.1). The rows alternate, row 0 left to
  right, odd rows right to left, with the kernel mirrored there; counted
  from the image's top, so the cells' bands alternate on across their
  borders.
  - **API:** `withScan` with an opaque `Scan`, `raster` (the default) or
    `serpentine` (the user's choice over an argument-less
    `withSerpentine`): every `with…` takes a value, a scan can be set
    back, and another order would be one more value, compatible since
    `Scan` is opaque, as `Gamma` is; no Boolean. No instances yet (start
    closed). In the facade, as a typical setting.
  - **The queues stay in scan order.** `step` never knows the
    direction: a row scanned right to left is the same loop over the
    pixels from the right (`mapAccumR`, results in the row's order), so
    an offset's `dx` counts leftwards there: the kernel mirrored without
    being touched. Only the quantizer sees columns: `RowState.x` starts
    at `w − 1` and moves by `xStep` (−1), a per-row constant riding in
    `RowState` next to `y`, for the same reason `y` does.
  - **The direction isn't stored:** `rightToLeft scan y` (`Internal.Params`)
    from `DitherState.nextRow`, the `y` the quantizer sees: one source
    of truth, no flag to keep in step, and the stepper's reused states
    (an undo) and the cells' bands get it for free. The scan mode is an
    input, `CompiledParams = { kernel :: CompiledKernel, scan :: Scan }`
    (`compileParams`, once per image); `CompiledKernel` stays the
    kernel's alone (the user's point: a scan isn't part of the kernel),
    and `step` takes only it. A method that forces a scan sets it in
    `compileParams` (the methods by tone, since 2026-11-28).
  - **The handover** (`Internal.Row.handOver`): a finished queue holds
    its errors in its producer's scan order (entry k = scan position k
    after `replace`, plus `dx` unread entries at the back for `dx > 0`).
    For a row running the other way (`turns dy`: the two directions
    differ, with alternation every odd `dy`), it's reversed and the
    `paddingFor o` entries then at the front dropped (`dropFront`, which
    crashes on running out: a broken invariant). The reasoning is in
    `handOver`'s comment; `RowSpec` pins the resulting lengths (`max w (−dx)` for `dx < 0`,
    `w` turned, `w + dx` not).
  - **Checked:** every backend against the reference's `Alternating`
    order, for three quantizers; positions; image = rows = stepper; one
    row, one column and `noDiffusion` give the raster result; an undo;
    the cells (each pixel one of its own cell's colors, the same cells,
    in memory = streamed, the naive ordered rule); per curve in light;
    the params' rules; `FifoSpec`. Ten mutations, each caught (x as the
    scan position, no reversal, no drop, row 0 from the right, a wrong
    `CatQueue.reverse` twice, always from the left, the turn decided by
    the target alone, `withScan` touching the kernel, a serpentine
    default). 23 CLI configurations byte-identical to `master`.
  - **Measured (phase 3, `docs/benchmarks-dithering.md`, 2026-11-23):** no
    measurable cost, ×1.00 at 1024² by each round's back-to-back pair; two
    configurations slower at one size each (websafe216 at 1024², the Bayer
    8 hybrid at 512²), both looking like V8's two speeds, not added work.
    The raster path against `master`'s build, in the same session: ×1.00
    at 1024², within one build's own run-to-run variation (4.5%).
  - **Seen here** (`docs/error-diffusion.md`, "Serpentine scanning"): on
    `gray:shadows-highlights` at 256², Floyd–Steinberg's worms go; counted,
    the dot pairs one row and 1–3 columns apart leaning left: 74% and 82%
    raster, 46% and 51% serpentine, with the same number of dots. What
    stays: the dot-free onset strip, `gray:vramp`'s first row of dots, and
    the streaks in machine cells (error a cell can't use, still passed on);
    `test-images.md` said serpentine remedied vramp's horizontal
    structures, and now says what was seen. The sources found say little:
    Wikipedia's "Floyd–Steinberg dithering" (the definition) and "Error
    diffusion" ("to reduce more artifacts"); DitherPunk.jl has no
    serpentine; the libcaca study (TLS error) and Helland (HTTP 403)
    couldn't be read on 2026-11-23; no source read attributes it to
    Ulichney, so the docs don't. The comparison crops are in
    `samples/serpentine/`, not committed.
  - **The lab** (v2.5, phase 4; decision 36 in `web/ROADMAP.md`): a
    switch under the kernel's menu, "Serpentine: every other row right
    to left", on only where it acts, with a kernel and colors to dither
    with (the user extended "a kernel" to "and colors"); it turns off when
    either goes back to "none" and doesn't come back (the user's choice),
    so the settings never hold it out of effect, and the worker rejects
    such a message. "serpentine" follows the kernel in the result's name
    and the download's. `check:web` finds its two switches by name now
    (`getByRole('switch', { name })`): the one `input[role=switch]`
    became ambiguous.
- **Weights by tone: Ostromoukhov and Zhou–Fang** (2026-11-26 to 29,
  branch `ostromoukhov`; for 0.4.0). The spec, with every measurement and
  rejected alternative: `git show 1642784:docs/ostromoukhov-spec.md`.
  For users: `docs/weights-by-tone/`. Its decisions (P1–P7 in the spec):
  - **The table and the row:** Ostromoukhov's author's C table, not the
    paper's Appendix I (they differ on rows 23–71; the user preferred the
    C table's patches); Zhou–Fang's authors' code `tmed.cpp`
    (github.com/cczbf/TMED, = libdither's), not the paper's tables (alike
    measured; the code is what ran). Stored as printed (128 rows of
    integers, strengths in percent), divided and mirrored to 256 once per
    run in `compileParams`. The row is chosen by the *original* pixel,
    not the corrected one (the C code's way, and only it is constant in a
    flat area), rounded and clamped to 0–255 (a ramp showed no seams). No
    exact error sum (each part `weight * err`, correctly rounded, the same
    on every engine); no special case for input 0 (the C code's black
    where the input is 0).
  - **Weights as pixels** (P1, P3): `CompiledOffset a = { dx, dy,
    weightFor :: a -> a }`, the tone in, one weight per channel out; a
    kernel's is `const (scale w one)` (bit-identical: w × 1 × e = w × e).
    The shape is fixed by construction (one list of offsets; rejected: a
    kernel per tone, a sum type `Const | ByTone`). `step` computes the tone
    only when `needsTone`. Under a gamma nothing extra (P2): the tone is
    light, as the dots are.
  - **The API** (P4): `Diffusion` (opaque: `FixedKernel Kernel | ByTone
    (Unit -> WeightsByTone)`), `fixedKernel`, `ostromoukhov`, `zhouFang`,
    `withDiffusion`; `withKernel k = withDiffusion (fixedKernel k)`.
    Breaking, hence 0.4.0: the `…By` drivers need `MapChannels a`, the
    stepper's constructors `Ring` and `Scalable` (the state holds the
    kernel compiled for its pixel type). Rejected: `withVariableWeights`
    beside `withKernel`, drivers of their own, `DitherParams a`.
  - **The tone comes from the quantizer** (P5; `CompiledQuantize.tone`):
    a row is tuned for a pattern with i / 255 of the upper level's dots,
    so with several levels the tone is the position between the two
    levels around the value, (v − lo) × 255 / (hi − lo): then between two
    levels the method is its black-and-white self scaled down, dot for dot
    (specs and `check:cli` check 4 levels at v = 2 levels at 3v; 3 at v
    = 2 at 2v until 3 levels' middle became 128, 2026-11-29). Per
    channel each channel's own; quantizers of one's own the value; cells
    the share along the cell's two colors, in every channel; **palettes
    the pixel's mean, in every channel** (revised 2026-11-29, the user's
    find: per-channel tones gave each channel its own weights, and with
    `bw`, whose grays never use up the error's growing color part, that
    part leaked into the gray part that decides, long black and white
    runs; the mean is also what `bw` decides by). Rejected: type classes
    or phantom types for the capability (a class chooses by type, every
    quantizer is one type), a parameter choosing value or position.
  - **`WeightsByTone`** (P6, the user's idea): a general internal type,
    one column of 256 weights per neighbour (the shape fixed by
    construction), and a strength column; Ostromoukhov and Zhou–Fang are
    data, and the engine is checked on *random* tables against the
    reference (`DiffusionMechanicsSpec`). Internal (start closed). Every
    table by tone forces serpentine in `compileParams`.
  - **Zhou–Fang's threshold raise** (P7): t = 128 + (noise mod 128) ×
    m(tone) becomes a raise of the cut by noise × m / 255 *of the interval*
    between the two levels around the value (`quantizeRaised`): exact for
    black and white, scaled between levels, per channel (`zipChannels`;
    the noise shared, the strength per channel), along a cell's line;
    palettes, ordered dithering and quantizers of one's own ignore it.
    `thresholdRaise` is `Nothing` without a strength, so kernels and
    Ostromoukhov take the old path, bit for bit. The noise
    (`Internal.Noise`): a hash of the position (MurmurHash3's finalizer,
    `imul` from 16-bit halves, since PureScript's `Int` `*` is `a*b|0`,
    lossy above 2^53), a fixed seed, pinned by `NoiseSpec`. Not with a
    Bayer map (the map sets the threshold): rejected by the CLI and kept
    apart by the lab, as a map from a palette; allowed with a palette,
    where there's no other threshold asked for (the user kept this,
    2026-11-29).
  - **Measured:** Ostromoukhov ×1.12–1.23 of Floyd–Steinberg, Zhou–Fang
    ×1.24–1.34; the kernels within 3% at 1024² (`docs/benchmarks-dithering.md`,
    2026-11-28 and 29). websafe216's two speeds leaned slow on the branch
    (TODO.md, the palette search).
  - **Clients:** the CLI's `--kernel ostromoukhov` and `zhou-fang`; the
    lab's "Weights by tone" group (v2.7, v2.8; decisions 38 and 39 in
    `web/ROADMAP.md`), the serpentine switch on and disabled with them.
- **A perceptual color distance, OKLab: measured, not adopted**
  (2026-12-01/02, branch `oklab`). The spec, with every measurement:
  `git show 9791021:docs/oklab-spec.md`. For users: docs/palettes.md,
  "Why RGB distance".
  - **Kept:** `Puregrain.Internal.Oklab` (the user's choice, for palettes
    chosen from the picture): stored sRGB to OKLab by CSS Color 4's way and
    16-digit matrices (compared number for number with the W3C's
    `conversions.js`), exact on every engine through the existing sRGB
    curve and `Exact.cubeRoot`; `OklabSpec` checks Ottosson's table and
    code, grays, oddness, and pins six colors to every digit, which agree
    with color.js 0.7.1 to the last bit (100,000 random colors within
    7e-14). Not yet in the engine check (no use).
  - **Not adopted,** measured (blurred CIELAB ΔE and OKLab ΔE, and the
    user's eye): OKLab choosing each pixel's color with the error in RGB
    is worse with diffusion (the error stops cancelling); without
    diffusion the measures disagree; diffusing the error in OKLab is the
    wrong concept (the user: where the error is diffused is a gamma's
    question, where dots mix; a distance only measures), giving a green
    dot net with sparse palettes; machine cells chosen along OKLab's curve
    of mixes gave no consistent gain (six comparisons judged by the user,
    even). No `--color-distance`, no lab setting; CIELAB not pursued.
- **Linear light, `--gamma`** (2026-11-06 to 15, branch `linear-light`;
  released in 0.2.2). The spec, with every measurement, is in git
  history: `git show 861e67e:docs/linear-light-spec.md`. For users:
  `docs/gamma.md`; the arithmetic: `docs/exact-arithmetic.md`. Its
  decisions, numbered as in the spec (comments cite "linear light's
  decision N"):
  - **The choice and the default** (the user, 2026-11-12, replacing "on
    by default" of 2026-10-21): five curves, the same in the library, the
    CLI and the web UI: `off` (the default; the identity, not computed,
    so the results are the old ones bit for bit), `1.2`, `1.5`, `1.8`
    (light = (byte / 255)^γ) and `srgb`. Off by default, because linear
    light is right only where the dots reach the eye unsmoothed (1:1,
    from a distance), while scaling viewers (HiDPI, phones, pages)
    average stored values, where `off` is exact; and because dark tones
    turn black in the file as the gamma rises (Bayer 2 under `srgb`:
    every gray up to 99). In two views (`scripts/measure-gamma.mjs`),
    1.5 keeps the larger error smallest for every method, and the user's
    own view behaved like 1.0 to 1.5. The default may be revisited,
    perhaps per target. Every picture counts as sRGB: no profiles read.
  - **A wrapper around the whole dithering, not around the quantizer:**
    rows to light on the way in and back on the way out, the error in
    light and never converted, the targets converted once before the
    first pixel. Measured on a flat 128, Floyd–Steinberg to black and
    white: a wrapper around `quantize`, the error in stored values, gives
    50.0% white, as without it; the error in light 21.5%. An error can't
    be converted on its own (stored 20 → 30 adds 0.006 of light, 200 → 210
    0.067), and `imap` would decide on stored values, wrong for pure
    Bayer (50.0% against 21.9%).
  - **1, the API:** the plain drivers convert nothing and keep their
    types; the twins took the `Gamma` first (`ditherImageWith`,
    `ditherRowsWith`, `initDitheringWith`, `ditherCellsWith`,
    `ditherBandsWith`; removed before 1.0, since `withGamma` on the `…By`
    drivers does the same; `ditherRow` needs none, the state holds it), and
    the internal drivers became `ditherImageVia`/`ditherRowsVia`.
    `Quantize` gets a `Conversion` (both directions and the curve) from
    the driver once per run, through `quantizerFor`: passed per pixel,
    the targets would be converted per pixel. `quantizeInLight` hands the
    author the curve, to convert coefficients in the outer `let`;
    `quantize`/`quantizeWith` keep stored values in and out, at two
    conversions per pixel; `runQuantizeWith` runs one for a stored
    value. No tag on `Quantize` for a quantizer that ignores its curve
    (a mismatch could only crash: no error channel). Only the drivers taking a gamma need
    `ColorChannels`, a class of its own, since `MapChannels` maps alpha.
    No constructor for other curves (start closed: the self-check
    couldn't vouch for them; one would check its two functions as
    inverses, rising, keeping 0 and 255). Compatible: 0.2.2, not 0.3.0.
  - **2, exact on every engine** ("the same results everywhere" can't be
    traded off, the user, 2026-11-08): `Math.pow` in Node 22 and in the
    browsers differed on about a tenth of the conversions. Roots of our
    own from exact operations, in PureScript, not FFI (the library stays
    free of JavaScript; `Puregrain.Internal.Exact`); one table of 256
    values per curve, built lazily on first use (at module load, even
    `--help` would pay); every target goes back through the table, so
    every byte comes back exactly; negative values mirrored, as CSS Color
    4's sample code does. The self-check, `checkEngine`, in `Effect` (a
    pure value could be shared or moved by an optimizer): eight stored
    digests, one per curve and direction, and every byte back from its
    light. A digest changes only on purpose, in the same commit, with a
    CHANGELOG line. No native path even where `Math.pow` would match.
  - **3, choices on stored values, amounts of light in light:** the
    nearest level and palette color are chosen on stored values (closer to
    OKLab for 6 of 7 palettes, and for 2 levels on 228 of 256 grays
    against 168; and `websafe216` = `--levels 6` needs both measured
    alike); the error and ordered dithering's share are light.
    `nearestLevel` compares with the sRGB midpoints converted to light (no
    cost per pixel); a palette brings each pixel back, table first.
    Levels and thresholds stay bytes: a threshold is converted, so
    `--threshold 100` cuts at gray 100 under every gamma (a cut at half
    the light was measured and rejected, 2026-11-12); levels even in
    light were rejected (L* error 1.79 against 0.88, uneven-looking
    steps; 2026-11-13). Levels that aren't whole numbers are rounded to
    bytes, and of equal levels only the first is kept: under a curve
    since 0.2.2, under every gamma since 0.4.0 (2026-11-29, the user's
    choice of both: `evenRamp` rounds its own levels, so it shows what
    is written, `evenRamp 3 == [0, 128, 255]`, and `nearestLevel` and
    `ordered` round any levels, so the error is measured against the
    stored byte; with 3 levels a flat 120 came out 0.47 too bright).
    Fractional levels as output are gone with it; none was in use.
  - **4, gray:** `toGray`, luma on stored values with `off` (the classic,
    the old bytes), luminance (0.2126, 0.7152, 0.0722) on the curve's
    light otherwise: saturated colors lighter (blue 29 → 76), skin and
    sky barely changed, neutral pixels exact. It returns a stored value,
    which costs color pictures turned gray under a curve about a quarter
    more.
  - **5, machine screens:** the cells chosen on stored values;
    `orderedInCell` measures in light, `nearestInCell` decides on stored
    values; the error in light; exact for byte colors. Recommended `off`
    (a curve: up to 31% closer at 1:1 on the ZX Spectrum, 4–6% on the
    C64, 17–96% worse when scaled).
  - **6, the web UI's fit and flattening** mix in the curve's light (with
    `off`, the integer loops unchanged), back to a byte by the half-steps
    `toLight(b + 0.5)` (the user's choice over `fromLight` and
    rounding): one setting for every step that mixes colors. The CLI's
    `--background` and `--fit` follow the same rule, through
    `Puregrain.Preprocess` (2026-12-08).
  - **7, names:** `--gamma` with `off` (`1.0` alone could read as
    "already linear", as in color management); `gamma1p2`… ("p" for the
    point: a name can't hold a dot, no underscores, no Unicode
    look-alikes); `toLight`/`fromLight`; `checkEngine` (the JavaScript
    engine) in `Puregrain.SelfCheck`, a module of its own since OKLab's
    arithmetic would join its report; not `Puregrain.Engine…`, the
    project's word for its dithering core. The facade has `Gamma`, the
    presets and `toGray`; `toLight`, `quantizeInLight` and
    the self-check stay in their modules.
  - **Cost:** `srgb` about ×1.34 at 1024² in the median, the palette ×1.4
    to ×2.0 (`docs/benchmarks-dithering.md`, 2026-11-15). **Later, on
    top:** OKLab or CIELAB distances, color profiles (TODO.md).

## Performance (history + charts: `docs/benchmarks-fifo.md`; current baseline: `docs/benchmarks-dithering.md`)

Root cause found and fixed: `Data.List.Lazy`'s `snoc` is O(n), so
accumulating a row's worth of diffused error (`building`, up to
`width` `enqueue` calls) cost O(width²) per row → O(width³) total for
square images — confirmed empirically (growth ratio → 8× per side-
doubling) before the fix, → 4× (i.e. `O(width×height)`, optimal) after
switching the default `Fifo` backend to `Seq`. ~38× speedup at
1024×1024. `Array` was benchmarked too (native memcpy-speed constants
beat asymptotics at tested sizes, ≤1024) — worth re-testing at larger
N since its growth-ratio trend was climbing back toward cubic.

2026-10-03: `Seq` (from a git fork of `sequences`, which blocked
publishing) was replaced by `Data.CatQueue`: ~3.6× faster again
(median over configurations; JJN ~6×), and the library now depends
only on registry packages. With the queue no longer dominant, the RGB
arithmetic and the palette search are the next costs
(`docs/benchmarks-dithering.md`).

2026-10-10: purs-backend-es (an optimizing backend, `output-es/`) gave
only ×0.92 in the median (websafe216 ×0.77, Floyd–Steinberg with a
threshold ×0.99): the hot path is polymorphic over `Fifo f`/`Ring a`
(dictionaries known only at runtime) and allocation-heavy, which no
backend fixes. The CLI keeps the purs build; the tooling stays
(`npm run build:es`, `--builds`). The ST test reference, compiled with
plain purs, is 2.6× faster than `ditherImage` at 1024² and flat up to
2048²: the design, not the backend, is the lever (TODO.md, "ST-based
diffusion").

## Testing

`Test.Puregrain.Reference` — an independent, deliberately naive
`ST`-based two-loop reference implementation (no `Fifo`/padding
machinery), used as a QuickCheck oracle. `Test.Puregrain.Arbitrary`
generates random `Kernel`s and images. `Test.Puregrain.DiffusionMechanicsSpec`
checks every `Fifo` backend against the reference on random inputs —
this is what actually caught real bugs (see Gotchas below), where
hand-picked example kernels (Floyd–Steinberg, Atkinson, JJN — all
`maxDepth ≥ 1`) did not. Since 2026-11-23 the reference has two row
orders (`RowOrder`): `AllLeftToRight`, and `Alternating`, serpentine
written out as the textbooks define it (odd rows from the right, error
to `x − dx`), independently of the library's queue reversal; the
backends are checked in both. Since 2026-11-28 its core takes each
pixel's offsets as a function of the original pixel and a weight per
neighbour that is a pixel (`referenceDitherPixelWeighted`), for the
methods by tone: `referenceDitherByTone` (gray), `referenceDitherByToneRaised`
(Zhou–Fang's raise, with the library's `noise`) and
`referenceDitherByToneChannels` (a weight per channel, for color with a
palette, whose channels can't be split into gray planes; 2026-11-29: it
found the palette tone's flaw on the sample picture).

Coverage was measured once (2026-11-17, the user's idea), outside the
repository, and is deliberately not tooling: the property tests and the
mutation checks say more about the tests' strength. What works: `c8`
(12.0.0) running the compiled `Test.Main` in Node, read per compiled
module (`output/<Module>/index.js`). What doesn't: mapping back to
`.purs` through the compiler's source maps (`purs compile -g
js,sourcemaps`, called directly, since spago refuses `--codegen`):
every file came out at 100%, the dependencies too. Most uncovered code
is noise: newtype constructors (the code uses `coerce`), superclass
accessors, the compiler's "Failed pattern match" throws, and our own
defensive crashes. Its real findings got tests the same day, each
mutation-checked: `RGBA` was never dithered (a four-planes property in
`QuantizeSpec`), `mul` of `RGB` and `RGBA` never ran (`PixelSpec`),
and `Internal.Gamma`'s formulas and table were never called with
`gammaOff` (`GammaSpec`). Left alone: the self-check's digest branches
for NaN and infinity, which its finite reference inputs never reach.

Library specs are flat `Test.Puregrain.<Name>Spec` modules, one per
module tested (e.g. `PixelSpec`, `QuantizeSpec`, `RowSpec`). `Test.Main`
discovers them with `^Test\.Puregrain\.[A-Za-z0-9]+Spec$` (digits since
2026-10-17: with letters only, a `C64Spec` would silently never run): spec-discovery
runs an unanchored `RegExp.test` over the shared `output/`, and the
anchors plus the single name segment keep out the CLI's
`Test.Puregrain.Cli.*` specs, which the CLI lists explicitly.

The documented exact checks (docs/test-images.md → "Exact checks") are
deliberately tested twice, at two levels: as Spec properties over
arbitrary kernels/palettes/images ("whole images" blocks in
`PaletteSpec`/`PixelSpec`/`OrderedSpec`/`ZxSpectrumSpec`/`C64HiresSpec`), and end to end through the real CLI on the
generated images (`npm run check:cli`). Not redundant: Spec can't
reach the CLI's plumbing (PNG I/O, gray/RGB routing, launcher);
check:cli can't cover arbitrary inputs.

Visual checks and benchmarks share one set of generated images:
`scripts/generate-images.mjs` (drawing code only in
`scripts/lib/test-patterns.mjs`), documented tile by tile in
`docs/test-images.md`. Generated images go to gitignored `samples/`;
the two doc previews in `docs/images/test-images/` are the only ones
committed (refresh: `npm run docs:images`). `npm run generate-images`
writes both composites at 512², and the color one at 256×192 (the ZX
Spectrum's screen) for `npm run dither:zx`: Bayer 2 inside the cells as
a PNG, a `.scr` and a `.tap`, and Bayer 4 and Atkinson as PNGs, to
compare. Likewise at 320×200 (the C64's hires screen) for
`npm run dither:c64`: Bayer 2 as a PNG, a `.prg` and an `.art`, and
Bayer 4 and Atkinson as PNGs, and for `npm run dither:c64mc` (the
multicolor screen, 2026-12-07): Atkinson, its closest mode, as a PNG, a
`.prg` and a `.koa`, Bayer 2 and 4 as PNGs; at 256×192 for `npm run dither:msx1`:
Bayer 2 as a PNG and an `.sc2`, Bayer 4 and Atkinson as PNGs. The
recommendation since 2026-11-03 (the
user found 2×2 more authentic): Bayer 2 for the look of the time, Bayer
4 for smooth tones, Atkinson for photos with fine detail; 8 and 16 stay.
Measured: in 300 real ZX loading screens (ZXDB's 150 most voted games of
1982–1989 and 150 more at random, through the ZXInfo API; the method in
a short note in docs/machine-screens/README.md), 2×2 patterns fill areas
in 22 screens, 4×4-only ones in 4, 8×8-only ones in none, and 95% of
the two-color cells are drawn by hand; after blurring, Bayer 4 keeps the
tones as well as Bayer 8, Bayer 2 like Atkinson. The C64 follows by
analogy, uncounted, and the docs say so. Before, Bayer 8 had been
chosen by eye on the test composite (2026-10-15 over Bayer 4 and
Atkinson; for the C64 on 2026-10-18, when after blurring Bayer 8,
Bayer 4 and Atkinson kept the tones equally well, 25.7/25.7/26.0, while
Floyd–Steinberg and the Bayer 8 hybrid streaked, about 35). Two steps, `--palette zx15 --kernel atkinson` and then
`--machine zx-spectrum --kernel none`, are mentioned briefly as an
alternative worth trying for photos (2026-10-17, the user's find), not
as a recommendation: measured after blurring, they keep the tones least
faithfully of the valid variants. Atkinson crushes dark and light tones (the sphere's shadow
turns black); with Floyd–Steinberg the ZX output shows streaks (error a
cell can't use builds up; calmer diffusion in cells is a TODO.md
item). One script per machine, with its best mode; the CLI's default kernel stays Floyd–Steinberg for
every mode (no per-mode defaults, decided 2026-10-12), except `--bayer`,
where the kernel picks the method (none, since 2026-10-14). A tile may be left out of every composite and only
rendered alone: `color:zx-cells` (valid ZX cells, which line up with the
8×8 grid only from the image's corner; its 71 attributes written out in
JS independently of the library) is the exact-check input for
`--machine zx-spectrum`, and `color:c64-cells` (all 136 hires cells,
Colodore's colors written out in JS; 2026-10-17) for `--machine c64-hires`,
at 320×200, and `color:c64-multicolor-cells` (all 576 multicolor cells on
black, in wide pixels; 2026-12-06) for `--machine c64-multicolor`;
`--list` marks such tiles "(alone only)". The two share their
drawing; since 136 is a multiple of the 4 cell patterns, each hires cell
always gets the same pattern (the ZX's 71 cycle through all four), which
the exact check doesn't depend on.
pngjs gotcha: the output
PNG color type must be passed to `PNG.sync.write(png, { colorType })`
— the `new PNG({ colorType })` constructor option is ignored by the
sync writer, which silently wrote every "grayscale" image as RGBA.

## PureScript gotchas hit during development (worth remembering)

- **`where`/`let` bindings are strict**, evaluated before the body: a
  check in the body runs after them (`stepRow`'s row-length check
  first ran after the row had already crashed), and a lazy-list cell
  built after a `let` doesn't delay that `let`. Put the work in the
  branch or the `defer` that should guard it.
- **In an `Effect` do-block, a leading `let` is evaluated when the
  effect is built, not when it runs** (`do let x = e; …` is just
  `let x = e in …`), so `try` can't catch an error it throws. Delay it
  behind a bind: `pure unit >>= \_ -> pure (f unit)` (`whenRun` in
  `Test.Puregrain.Util`, with `errorOf` and `mentions`).

- **A `where` after guards belongs to the last guard only** — unlike
  Haskell, where it scopes over all of them. `f n | c = g n | otherwise
  = h where g = …` fails with "Unknown value g" in the first guard.
  Use `if`/`case` instead, or put the shared bindings in a `where` of an
  unguarded equation (as in `Puregrain.Ordered.bayerMatrix`).
- **A pattern binding in a `where` or `let` sees only the bindings above
  it**: `{ width, height } = … roundedRatio …` with `roundedRatio`
  defined further down fails with "Unknown value roundedRatio" (seen in
  `Puregrain.Web.Prepare`, 2026-10-25). Define the helper first, or at
  the top level.

- **`(..)` is NOT empty when reversed**: `1 .. 0` evaluates to `[1, 0]`
  (descending), NOT `[]` like Haskell's `[1..0]`. This caused a real,
  QuickCheck-caught bug whenever `maxDepth == 0` (a legitimately valid
  kernel with no cross-row diffusion). Fixed via `Puregrain.Internal.Util.safeRange`
  — use it, not raw `(..)`, anywhere the upper bound can legitimately
  be less than the lower bound.
- **spago 1.0.4 calls a successful publish an error:** "Registry did not
  like this and answered with status 201" (it accepts only 200; the
  registry now answers 201 Created with a `jobId`). Fixed in spago PR
  #1417 (merged 2026-08-17), not released as of 2026-10-10. Never publish
  again on that message: check `https://registry.purescript.org/api/v1/jobs/<jobId>`
  (`"disposition": "published"`, `"success": true`). Hit at the 0.1.0
  release. And `spago registry info <pkg>` reads a cached index: add
  `--refresh` right after a publish.
- **spago rewrites `spago.yaml` in its own format** whenever it changes
  the file (`--ensure-ranges`, `spago install`): e.g. it wraps a long
  `description` over several lines (same YAML value). Commit its
  formatting, or release check E (`--ensure-ranges` changes nothing)
  fails although no range is missing. Hit 2026-10-09, after the
  one-line `description` was added; spago's wrapped form is stable.
  `--ensure-ranges` also *raises every existing lower bound* to the
  package set's version whenever the set moves, not only adding missing
  ranges (seen 2026-10-20, set 81.4.0 → 81.9.0: `prelude >=6.0.2` became
  `>=6.0.3`). Decided then (the user agreed): commit the raised bounds,
  with a CHANGELOG line, so the minimum versions are the ones we build
  and test with, as spago intends; the alternative, keeping lower
  bounds and checking for missing ranges some other way, would claim
  versions no longer tested. Before raising them, check the new
  versions' compilers (`spago registry info <pkg>`); for 81.9.0 they
  were unchanged, 0.15.0–0.15.16. A package-set update is its own
  change on `master`, checked by `check:clean` and byte-identical CLI
  outputs. Done so again on 2026-11-23, in between serpentine's phases:
  81.9.0 → 83.3.0, which needs purs 0.15.17 (82.0.1 was the last for
  0.15.16). Only 3 of our 97 locked packages changed, alike in 82.0.1
  and 83.3.0 (`integers` and `spec-discovery` patches, `free` a minor,
  the lab's): the two major set bumps touched none of ours (compared in
  `~/.cache/spago-nodejs/registry/package-sets/<version>.json`, offline).
  `--ensure-ranges` raised only `integers` to 6.0.2, with the same
  compilers, 0.15.0–0.15.17.
- **purs 0.15.17's npm installer needs a newer Node** (2026-11-23):
  `purescript-installer` 0.4.0 (with `undici` 8) wants Node `^22.22.2 ||
  ^24.15.0 || >=26.0.0`, and on 22.14.0 its postinstall crashed
  (`createZstdDecompress` is missing); npm rolled the install back. The
  user's machine moved from Node 22.14.0 to 22.23.5 (nvm; the globals
  `pnpm` and `purescript-language-server` reinstalled with it, npm pinned
  to the same 11.21.0, since `allowScripts` needs npm 11, while Node
  22.23.5 brings npm 10.9.9); 22.14.0 stays installed. Node alone changed
  none of the 23 compared CLI outputs. CI's `node-version: 22` takes the
  latest 22.x anyway. A shell started before the switch (an editor, a
  Claude Code session) keeps the old PATH: `nvm use default` there.
  Benchmarks from then on run on 22.23.5 (each section records its Node).
- **npm install scripts (`allowScripts` in `package.json`, 2026-10-09):**
  npm 11 warns about dependency install scripts not listed there, and its
  docs say they're blocked by default (npm 11.21 still ran them, checked
  2026-10-09). `purescript` must stay approved, by name without a version
  pin: its postinstall downloads the compiler, and the published package
  holds only a 348-byte placeholder `purs.bin` that prints "installation
  failed". `ssh2` and `cpu-features` (spago's, for SSH keys in
  `spago auth`) are denied: their scripts only build optional native code.
  Change with `npm install-scripts approve/deny <pkg>`.
- **`spago build --strict` only reports warnings for modules it compiles.**
  A module compiled earlier by a non-strict command (e.g. `spago test`)
  isn't recompiled, so its warning goes unreported: a strict build
  failed, `spago test` passed, and the next strict build passed too, with
  the same unused import still there (2026-10-11). Only a build from
  scratch is reliable: `npm run check:clean`, like CI.
- **`for_` and `traverse_` in `Effect` aren't stack-safe**: `Effect`'s
  bind nests each step's call in the one before, so the stack grows with
  the count. The lab's row loop, `for_` over the rows, overflowed after
  2560 of 4096 rows in a phone's worker (2026-11-30, the user's report;
  Node's full stack lasts to about 200,000). Long loops in `Effect` use
  `forE`, `foreachE`, `untilE` or `whileE` (native loops), or
  `tailRecM`; a loop over a `Maybe` or a few items is fine. Pure
  code isn't affected: the library's drivers loop with `mapAccumL` and
  lazy unfolds, checked to 200,000 rows.
- **No automatic memoization**: unlike GHC, PureScript never shares
  repeated pure computations for you. If something is computed inside
  a per-pixel hot path but doesn't depend on the pixel, hoist it out
  explicitly (see `CompiledKernel`).
- Several library API guesses were WRONG during development
  (`Data.List.replicate`, `chooseFloat` vs `choose`, etc.) — when
  unsure of an exact current signature, check rather than assume;
  this project's history has repeated real mismatches between assumed
  and actual APIs.

## Working style established in this project

- The workflow rules — branches (`master`, short-lived branches only for
  risky work, a long-lived one only as an exception decided with its own
  rules), CI, versions, releases — are in `CONTRIBUTING.md`; follow
  them. `npm run check` runs what CI (`.github/workflows/ci.yml`) runs:
  build with `--pedantic-packages --strict`, the test suites,
  `check:cli`, the npm package's build and `check:npm` (which needs the
  network), then the web UI's bundle and `check:web` (which needs
  Docker). Keep the two in step.
- **0.1.0 was published on 2026-10-10:** tag `v0.1.0`, registry job
  `65ff05b2-b62c-477c-b1f6-282a92ff9c21` (log: https://registry.purescript.org/api/v1/jobs/65ff05b2-b62c-477c-b1f6-282a92ff9c21),
  docs on Pursuit within a minute, GitHub Release created by CI. Pursuit
  shows the `Puregrain.Internal.*` modules too (they're exported; their
  docs say they're unstable).
- **0.1.1 was published on 2026-10-16** (22:00 UTC): tag `v0.1.1`,
  registry job `4b94254f-18a1-42d9-b095-55aab76afdaf` (log:
  https://registry.purescript.org/api/v1/jobs/4b94254f-18a1-42d9-b095-55aab76afdaf),
  docs on Pursuit within a minute, GitHub Release created by CI. Contents:
  `Puregrain.Cells` and `Puregrain.Machine.ZxSpectrum` (see CHANGELOG.md).
  The job finished about a minute after the upload: the docs and the
  compiler matrix come after "Successfully uploaded package to the
  registry", so check `finishedAt` and `success` before calling it done.
- **0.2.0 was published on 2026-10-18** (22:55 UTC on 2026-10-17): tag
  `v0.2.0`, registry job `2b741211-8c04-4a35-a2d8-72ca1dbf5ed4` (log:
  https://registry.purescript.org/api/v1/jobs/2b741211-8c04-4a35-a2d8-72ca1dbf5ed4;
  finished after 34 s, `success: true`), CI green on `master` and on the
  tag, GitHub Release created by CI, docs on Pursuit (the
  `Puregrain.Machine.C64` page included). Without a job ID, `spago
  registry info puregrain --refresh` also confirms a finished publish:
  the version is listed with its `publishedTime` and a filled compiler
  matrix (0.15.0–0.15.16), which the job adds only at its end. Contents: `Puregrain.Machine.C64`,
  `Zx.normalScreen`/`brightScreen`, and the `c64` palette switched to
  Colodore, which changes output and so made it 0.2.0, not 0.1.2 (see
  CHANGELOG.md).
- **0.2.1 was published on 2026-11-05** (17:42 UTC): tag `v0.2.1` on
  `e24c0a4`, registry job `ea92db01-a13f-4e45-8179-3e6bc7c15837` (log:
  https://registry.purescript.org/api/v1/jobs/ea92db01-a13f-4e45-8179-3e6bc7c15837;
  finished after 33 s, `success: true`; its log says "Successfully
  uploaded package docs to Pursuit"), CI green on `master` and on the
  tag, GitHub Release created by CI. Contents: the eight kernels of
  `docs/error-diffusion.md`, the raised minimum versions (package set
  81.9.0), and a new registry description (the 11 kernels and the
  machine screens), committed after the merge, so the published commit
  is `e24c0a4`, not the merge's `c9cf2f0`. New since 0.2.0: the registry
  runs the compiler matrix as separate jobs, queued at the publish job's
  end, so right after the publish the metadata listed only 0.15.0,
  0.15.2–0.15.5 and 0.15.16 (a partial matrix no longer means an
  unfinished publish: check the job); and Pursuit sits behind Anubis bot
  protection, which refuses automated fetches ("Access Denied"), so the
  docs were confirmed from the job's log, and a browser shows them.
- **0.2.2 was published on 2026-11-16** (20:32 UTC): tag `v0.2.2` on
  `ec1d2ee` ("Release 0.2.2", after the merge commit `bddd468` of PR #9,
  the branch `linear-light`), registry job
  `d97d4752-ccba-4421-8cc3-021ddfd8edab` (log:
  https://registry.purescript.org/api/v1/jobs/d97d4752-ccba-4421-8cc3-021ddfd8edab;
  finished after 44 s, `success: true`, "Successfully uploaded package
  docs to Pursuit"), CI green on `master` and on the tag, GitHub Release
  created by CI, the lab v2.3 on Pages with 0.2.2. Contents: linear light
  (`Puregrain.Gamma`, `Puregrain.SelfCheck`, the `…With` drivers,
  `quantizeInLight`, `runQuantizeWith`, `ColorChannels`), compatible, so
  a patch version. The matrix jobs were queued for 0.15.0 and 0.15.2 to
  0.15.17, the last a compiler newer than the 0.15.16 we build with.
  GitHub's merge button offered only squash: "Allow merge commits" was
  off in the repository's settings, and was turned on for PR #9.
- **0.3.0 was published on 2026-11-21** (23:19 UTC), the first release
  with the npm package: tag `v0.3.0` on `5ed8f0c` ("Release 0.3.0"),
  registry job `5e001467-599a-4726-adf0-3741e79bb8a8` (log:
  https://registry.purescript.org/api/v1/jobs/5e001467-599a-4726-adf0-3741e79bb8a8;
  finished after 32 s, `success: true`, docs on Pursuit), GitHub Release
  created by CI. A minor version because the C64 `.prg` border changes
  output; also the CLI on npm, `--version`, the name `puregrain`. npm:
  `puregrain@0.3.0` published by the user at 23:53 UTC (67.1 kB packed,
  shasum `99a5fd59…`), confirmed with `npx puregrain@0.3.0 --version`
  from an empty folder. Learned on the way: `npm publish npm/dist` reads
  the path as the GitHub repository `npm/dist` (`./npm/dist` is right);
  npm refuses to publish without two-factor authentication, and its
  settings offered only a security key (a passkey, on a phone or in a
  password manager), with the publish then confirmed in the browser; and
  npm first showed a placeholder version, `0.0.0-stage`, as `latest`,
  with 0.3.0 there about a minute later (the placeholder stays in the
  version list).
- **0.3.1 was published on 2026-11-23** (22:21 UTC): tag `v0.3.1` on
  `1fe0566` ("Release 0.3.1", after the merge commit `1b26d51` of the
  branch `serpentine`), registry job
  `c852fc73-1c90-46a0-b8f9-69199747e840` (log:
  https://registry.purescript.org/api/v1/jobs/c852fc73-1c90-46a0-b8f9-69199747e840;
  finished after 37 s, `success: true`, built with purs 0.15.17, docs on
  Pursuit), CI green on `master` and on the tag, GitHub Release created
  by CI, lab v2.5 on Pages. Contents: `DitherParams` and the `…By`
  drivers, serpentine scanning (`--serpentine`), `integers` raised to
  6.0.2; compatible, so a patch version. npm: `puregrain@0.3.1`
  published by the user at 22:32 UTC (68.3 kB packed, shasum
  `692ca35b…`), confirmed with `npx puregrain@0.3.1 --version` from an
  empty folder. Learned on the way: my shell (Claude Code's) has no
  GitHub credentials, so the pushes and `spago publish`, which pushes the
  tag, run in the user's terminal; the editor's Sync had pushed a
  local merge into `master` before its pull request was opened, so that
  merge stayed, with green CI; and `npm publish` without `npm login`
  answers 404 Not Found, not 401 (`npm whoami` shows it).
- **0.4.0 was published on 2026-11-29** (22:15 UTC): tag `v0.4.0` on
  `fa521ca` ("Release 0.4.0", on `master` after the merge of the branch
  `ostromoukhov`), registry job `fbe2b14c-f50e-46f3-a52f-d3599220b175`
  (log: https://registry.purescript.org/api/v1/jobs/fbe2b14c-f50e-46f3-a52f-d3599220b175;
  finished after 53 s, `success: true`, docs on Pursuit), CI green on
  `master` and on the tag, GitHub Release created by CI at 22:22 UTC, lab
  v2.9 on Pages. Contents: Ostromoukhov's and Zhou–Fang's error diffusion
  (`withDiffusion`, `--kernel ostromoukhov`/`zhou-fang`), levels rounded
  under every gamma; breaking (`MapChannels` for the `…By` drivers,
  `zipChannels`) and output-changing, so a minor version. The package set
  stayed 83.3.0: 85.2.0 changed none of our 98 locked packages. npm:
  `puregrain@0.4.0` published by the user (shasum `482e97d5…`), confirmed
  with `npx puregrain@0.4.0 --version` from an empty folder, about a minute
  after the publish, as at 0.3.0.
- **0.5.0 was published on 2026-12-05** (23:46 UTC): tag `v0.5.0` on
  `0eac4a6`, the merge commit of PR #13 (the branch `msx1`), after
  `c05f7ae` ("Release 0.5.0"); registry job
  `3575c404-7fcf-418f-a954-dcaa0ccfa3fb` (log:
  https://registry.purescript.org/api/v1/jobs/3575c404-7fcf-418f-a954-dcaa0ccfa3fb;
  finished after 33 s, `success: true`, docs on Pursuit), `publishedTime`
  2026-12-05T23:46:13Z, the compiler matrix to 0.15.17; CI green on the
  pull request, on `master` and on the tag, GitHub Release created by CI
  at 23:55 UTC, lab v2.12 on Pages with library 0.5.0. Contents: the
  `…With` twins removed (breaking, hence a minor version),
  `Puregrain.Machine.Msx` and the `msx1` preset, `--machine
  msx1-screen2`, `.sc2`. npm: `puregrain@0.5.0` published by the user at
  23:49 UTC
  (shasum `114350fe…`), confirmed with `npx puregrain@0.5.0 --version`
  from an empty folder. The first release since the lab's command line
  (v2.11), which pins the published CLI: the lab deploys with every push
  to `master`, so from the merge until `npm publish` its lines named a
  version not yet on npm; accepted once, kept short by going straight
  through the steps (deploying the lab from tags instead: deferred with
  independent releases, 2026-12-10, below).
- **0.6.0 was published on 2026-12-07** (19:10 UTC): tag `v0.6.0` on
  `efa1850`, the merge commit of PR #14 (the branch `c64-multicolor`),
  after `a553d5d` ("Release 0.6.0"); registry job
  `9791ccac-77c7-4e44-8a9e-895cd9742eab` (log:
  https://registry.purescript.org/api/v1/jobs/9791ccac-77c7-4e44-8a9e-895cd9742eab;
  finished after 37 s, `success: true`, docs on Pursuit), the compiler
  matrix queued; CI on the tag creates the GitHub Release; lab v2.13 on
  Pages. Contents: the cells API made general (`CellMode` opaque, breaking,
  hence a minor version; `colorSet`, `withNoiseWeight`, `withPixelWidth`),
  the C64's multicolor screen (`multicolorScreen`, `toKoala`,
  `toMulticolorPrg`), `--machine c64-multicolor`,
  `--machine-background`, `.koa`; the registry description now names
  the MSX1 and multicolor (297 characters, the registry allows 300). The
  package set stayed 83.3.0: 85.5.0 changed none of our 98 locked
  packages. npm: `puregrain@0.6.0` published by the user at 19:15 UTC
  (shasum `4f60a15e…`), confirmed with `npx puregrain@0.6.0 --version`
  from an empty folder, a minute or two after the publish. The user
  loaded the multicolor `.prg` and `.koa` of a real picture in an
  emulator and a viewer before the release.
- **0.7.0 was published on 2026-12-10** (22:14 UTC): tag `v0.7.0` on
  `af8d17a`, the merge commit of PR #15 (the branch `fit-background`),
  after `39c79a4` (the release commit; its message came out as the
  command typed, `git commit -am "Release 0.7.0`, kept since it's
  published); registry job `500d97ec-42e4-48cf-9e3d-63712053c3d0` (log:
  https://registry.purescript.org/api/v1/jobs/500d97ec-42e4-48cf-9e3d-63712053c3d0;
  finished after 36 s, `success: true`, docs on Pursuit). Contents:
  `Puregrain.Preprocess`, `--fit`, `--background`, `--tape-name`;
  output-changing (transparent pictures, a tape name with nothing
  printable), so a minor version; the first under the patch rule; lab
  v2.14, its lines pinned to `@0.7`. The package set stayed 83.3.0:
  85.6.0 changed none of our 98 locked packages. npm: `puregrain@0.7.0`
  published by the user at 22:19 UTC (shasum `11b33bf5…`), confirmed with
  `npx puregrain@0.7.0 --version` from an empty folder. Learned on the
  way: the editor's Sync had pushed a commit before its amend, so the
  amended branch needed `git push --force-with-lease`.
- Releases (decided 2026-10-07): `spago publish` checks a clean tree,
  the tag against `publish.version` and the version ranges, then
  **pushes the tag itself** right before calling the registry (verified
  in spago 1.0.4's code; it warns against pushing the tag earlier). So
  CI on a `v*` tag can't stop a publish: the checks A–F run locally
  first (`npm run release:check -- X.Y.Z`), and CI on the tag repeats
  them (`--skip-check` for A, which the job has just run) and creates
  the GitHub Release (`--notes`). Hence no separate `release.yml`. No
  registry/Pursuit account is needed: publishing is unauthenticated;
  SSH-key `owners` only matter for unpublish/transfer. Version ranges:
  keep them, `release:check` fails if a dependency lacks one.
  Once a package is in the registry, **a pushed version tag publishes
  itself**: the registry's daily importer (07:00 UTC, `DailyImporter.purs`
  in registry-dev, verified 2026-10-08) publishes every unpublished
  version tag of its GitHub packages that points to a commit from the
  last 24 hours. The same daily jobs add new versions to the package
  set if they compile with it, so `spago install puregrain` works in
  package-set projects from the day after a release.
- **A patch never changes output or options** (decided 2026-12-10,
  before 1.0 as after it; CONTRIBUTING.md, "Versions"): an output change,
  even a bug fix's, is a minor version. So the lab's command line pins
  major.minor (`npx puregrain@0.7`, since v2.14), and every patch serves
  it. **Independent releases** of the library, the npm package and the
  lab (tags `npm-vX.Y.Z`, `lab-v2.N`, the lab deployed from its tags)
  were designed and deferred the same day (the user: independent
  versions need independent projects): one version for the library and
  npm, the lab deployed from `master`, a branch merged with its release;
  the design in TODO.md, "Future directions".
- **Dashes (decided 2026-10-08):** code — string literals, test names,
  messages, config values such as `spago.yaml`'s `description` — uses
  only the ASCII hyphen `-`: in ranges (`0-255`), name pairs
  (`Floyd-Steinberg`), and ` - ` where a sentence would take a dash.
  Comments (doc comments included) and `.md` files may keep typographic
  dashes: `–` for ranges and name pairs, `—` as punctuation. Why: an en
  dash looks like a hyphen, so searches and copied names silently
  mismatch, and code is what people type, search and copy. (Other
  symbols such as `×`, `²`, `→` and the block characters of the
  examples' text art are fine anywhere.)
- Go slow, one architectural change at a time; confirm before moving
  to the next step on anything non-trivial.
- Don't add generality/abstraction ahead of a concrete, current need
  (YAGNI was invoked repeatedly and correctly) — e.g. `Pixel`
  generalization was deliberately deferred until color dithering was
  the actual next task, not done speculatively earlier.
- Benchmark before optimizing, and document benchmark results with a
  reproducible method + chart, including negative/regression results,
  not just wins. New runs go in `docs/benchmarks-dithering.md` as a
  new dated section (`npm run bench`, chart via
  `scripts/plot-benchmarks.mjs`); `docs/benchmarks-fifo.md` is the
  finished record of the `Fifo` investigation and isn't extended.
