# PureGrain — Benchmarks: dithering

The current performance of the dithering pipeline, measured through the
real CLI, for each quantizer mode and kernel. Each dated section is one
self-contained run. New runs are appended as new sections rather than
overwriting old ones, so improvements and regressions stay visible.

Module names: until 2026-10-04 the library's modules were called
`Dither.*` (e.g. `Dither.Pixel`), and the older sections use those names.
They're now `Puregrain.*`, with the queue machinery in
`Puregrain.Internal.*`.

The investigation that found and fixed the O(N³) scaling bug by choosing
the `Seq` `Fifo` backend is a finished record in
[benchmarks-fifo.md](benchmarks-fifo.md). Its numbers aren't comparable
with these: they were measured with a different CLI, on different images,
and as whole-process time.

## How to reproduce

```bash
npm run build
npm run bench -- --json samples/bench/results.json > samples/bench/results.md   # ~4 min on mains
node scripts/plot-benchmarks.mjs samples/bench/results.json docs/images/benchmarks-dithering-<date>.svg
node scripts/benchmark.mjs --report samples/bench/results.json   # the tables again, without measuring
npm run clean:bench   # delete the generated images in samples/bench/ (keeps the results)
```

Options: `--runs` (default 5), `--sizes` (default `64,128,256,512,1024`),
`--suite modes|kernels|ordered|all|gamma|scan` (default `all`, which leaves
out `gamma` and `scan`), and `--builds` (default `output`). Plug the laptop in, close other programs, and leave the machine
alone until the run ends; see [Noise](#noise-1) for why.

To compare two builds of the same code (since 2026-10-10):
`npm run build:es` builds `output/` with purs and `output-es/` with the
optimizing backend purs-backend-es, and `--builds output,output-es` runs each
configuration with both, back to back, the order alternating by round. The
report then has the tables per build and a table of the ratios between
them. The chart script takes the build to plot as a third argument (by
default the first).

To measure what a gamma costs (since 2026-11-15): `npm run bench -- --suite
gamma` runs each configuration with `--gamma off` and `--gamma srgb`, back to
back, the order alternating by round, at 256², 512² and 1024² (its default
sizes) and the ZX Spectrum's screen, 256 × 192; about 6 minutes on mains.
Its report is one table of both medians, their ratio, what sRGB adds per
pixel, and the ratio for the whole process, which also counts what the
timed part leaves out, such as `--gray`'s conversion.

To measure what serpentine scanning costs (since 2026-11-23): `npm run bench
-- --suite scan` runs each configuration without and with `--serpentine`,
back to back, the order alternating by round, at the same sizes; about 6
minutes on mains. Its report is the gamma suite's table, for the scan.

To measure an older commit, for example as the baseline for a change,
check it out in a separate git worktree, link `node_modules` from the
main checkout, build it there and run that worktree's
`scripts/benchmark.mjs`: each checkout benchmarks its own build. To compare
it with the current build in one session, interleaved, link its build into
the gitignored `samples/` instead (`ln -s <worktree>/output
samples/output-master`) and give `--builds samples/output-master,output`
(since 2026-11-23).

## Method

- **What's timed:** the CLI's `Dithered in … ms` line. That covers the
  library's `ditherImage` only: not PNG decoding or encoding, not gray
  conversion, not Node startup (see [cli/README.md](../cli/README.md#output-and-timing)).
  Since 2026-10-10 the two clock reads and the call happen inside a small
  foreign function (`Puregrain.Cli.Timing`). Timed in PureScript, an
  optimizing backend may move the pure dithering out of the measured
  section: purs-backend-es did, and reported 0.0 ms. For the purs build
  nothing changes (512², Floyd-Steinberg: 460 ms, as before).
- **A fresh process for every run,** because that's how the CLI is used.
  V8 compiles the dithering code during the timed part, which adds a
  fixed cold-start cost: about 0.06 s with the `Seq` backend, 0.02 s
  with `CatQueue` (2026-10-03). It dominates the time at 64² and 128²,
  and is a small share from 256² up.
- **5 runs per configuration; the median is reported.** Runs are
  interleaved: round 1 of every configuration, then round 2, and so on.
  Slow drift during the run (heat, background load) therefore spreads
  over all configurations instead of landing on the last ones. A burst
  of load lands on one round instead, so the report also counts, per
  round, how many configurations had their slowest run in it ("Slowest
  run by round"). One round holding most of them points to an outside
  disturbance during that round.
- **Growth per doubling** of the image side is reported over the three
  largest sizes, as a geometric mean of two steps. A single step can be
  thrown off by one noisy median. ×4 per doubling means time proportional
  to the pixel count.
- **Power source:** on a laptop, battery power management changes the
  CPU's clock speed, so compare only runs made on the same power source.
  The script records it (mains or battery) in the Environment block.
- **Inputs:** the generated composites from
  [test-images.md](test-images.md), the gray composite for the gray modes
  and the color composite for the RGB modes. The content doesn't affect
  timing: every quantizer does the same work per pixel whatever the pixel's
  value.
- **Three suites:**
  - **Modes:** five quantizer modes, all with Floyd–Steinberg. RGB uses
    `--levels 6` so it compares directly with `--palette websafe216`: the
    two produce byte-identical output.
  - **Kernels:** Floyd–Steinberg, Atkinson and JJN, and since 2026-11-28
    Ostromoukhov, and since 2026-11-29 Zhou–Fang (both always scan
    serpentine), all on the default
    `--threshold 128` with the gray composite.
  - **Ordered** (since 2026-10-04): `--bayer 8` on the gray composite,
    without diffusion (`--kernel none`) and with Floyd–Steinberg, against
    Floyd–Steinberg with `--threshold 128`.

---

## 2026-09-25 — Baseline: quantizer modes and kernels

The first measurement with the PureScript CLI and the generated test
images.

**Environment:**

- Commit `75bd5d6`, plus uncommitted changes to docs and scripts only (no
  change to the library or CLI code)
- CPU: Intel Core Ultra 9 185H (11 logical cores), inside a Hyper-V
  virtual machine; memory: 34 GiB
- Power: **battery** (the laptop was unplugged; noted afterwards, since
  the script didn't record the power source yet). Compare later runs
  with this one only if they also ran on battery.
- OS: Linux 6.8.0-1065-azure (x64)
- Node v22.14.0; purs 0.15.16; spago 1.0.4
- 5 runs per configuration, interleaved; median reported

### Results

**Quantizer modes** (Floyd–Steinberg; median ms, with growth over the
previous size):

| Side N | Pixels | threshold 128 | levels 4 (gray) | levels 6 (RGB) | websafe216 | bw |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 4,096 | 104 | 116 | 125 | 158 | 132 |
| 128 | 16,384 | 227 (×2.19) | 238 (×2.05) | 297 (×2.37) | 365 (×2.32) | 270 (×2.04) |
| 256 | 65,536 | 679 (×3.00) | 697 (×2.93) | 941 (×3.16) | 1,188 (×3.25) | 845 (×3.13) |
| 512 | 262,144 | 2,580 (×3.80) | 2,715 (×3.89) | 3,851 (×4.09) | 5,510 (×4.64) | 3,454 (×4.09) |
| 1024 | 1,048,576 | 10,780 (×4.18) | 11,379 (×4.19) | 16,569 (×4.30) | 18,640 (×3.38) | 14,794 (×4.28) |
| per doubling, 256²→1024² | | ×3.98 | ×4.04 | ×4.20 | ×3.96 | ×4.18 |

**Cost relative to threshold 128, at 1024²:** levels 4 (gray) ×1.06;
levels 6 (RGB) ×1.54; websafe216 ×1.73; bw ×1.37. websafe216 ÷ levels 6
(RGB), which give identical output: ×1.13.

**Kernels** (threshold 128, gray; median ms):

| Side N | floyd-steinberg | atkinson | jjn | atkinson ÷ FS | jjn ÷ FS |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 104 | 132 | 213 | ×1.28 | ×2.05 |
| 128 | 227 | 309 | 583 | ×1.36 | ×2.57 |
| 256 | 679 | 934 | 2,059 | ×1.37 | ×3.03 |
| 512 | 2,580 | 4,163 | 8,349 | ×1.61 | ×3.24 |
| 1024 | 10,780 | 15,859 | 35,440 | ×1.47 | ×3.29 |
| per doubling, 256²→1024² | ×3.98 | ×4.12 | ×4.15 | | |

**Run-to-run spread** ((max − min) ÷ median): median 21% for sizes 256²
to 1024² (largest 53%); median 42% over all sizes, where the smallest are
mostly cold start.

![Median dithering time against image side for five quantizer modes, log-log: all five rise in parallel with the dashed O(N²) reference from 256² up, and bend above it at the smallest sizes](images/benchmarks-dithering-2026-09-25.svg)

### Analysis

**Every mode and every kernel scales linearly with the pixel count.**
Between 256² and 1024², each doubling of the side multiplies the time by
×3.96 to ×4.20, against ×4 for time proportional to pixels. So the `Seq`
fix recorded in benchmarks-fifo.md holds for all quantizer modes and for
the kernels with two rows of look-ahead (Atkinson, JJN). That answers an
open "next step" from that doc, which asked whether the fix generalizes
beyond Floyd–Steinberg.

**The absolute rate is about 10 µs per pixel:** 10.8 s for 1.05 million
pixels with Floyd–Steinberg and a threshold, roughly 100,000 pixels per
second. That's the number future optimizations should beat.

**The diffusion machinery costs more than the quantizers.** Several
results point the same way:

- `--levels 4` on gray costs only ×1.06 of a plain threshold. A 4-level
  nearest search per pixel is nearly free next to the rest.
- RGB with `--levels 6` costs ×1.54 of gray, not ×3, even though it
  handles three channels.
- Per kernel, time tracks the number of neighbours each pixel's error is
  sent to. Each of those neighbours means one queue insertion and one
  removal per pixel. Atkinson has 6 against Floyd–Steinberg's 4, predicting
  ×1.5; measured ×1.37–1.61. JJN has 12, predicting ×3; measured ×3.03–3.29.

So the cheapest way to speed up every mode at once is probably the queue
itself: see the banker's-queue idea in [TODO.md](../TODO.md).

**Searching all 216 web-safe colors costs little more than looking up 6
levels per channel.** The two give identical output. The palette search
took ×1.13 as long at 1024², and ×1.26 and ×1.43 at 256² and 512². So it
adds roughly 10–40%, not the multiples that 216 distance computations
against 18 level comparisons might suggest, again because the diffusion
around it dominates. `--palette bw` (×1.37) is cheaper than RGB `--levels
6` (×1.54): it compares only 2 colors.

**Cold start.** The dashed O(N²) line through the 1024² threshold point
predicts 42 ms at 64²; the measured time is 104 ms. The difference, about
0.06 s, is paid once per process. That's why every curve bends above the
line on the left of the chart, and why the growth from 64² to 128² is
only about ×2.

### Noise

The spread between runs is large for a benchmark: a median of 21% from
256² up. It isn't random scatter. Most configurations form a tight cluster:
Floyd–Steinberg at 512² ran 2,546–2,706 ms, and JJN at 1024²
35,059–36,330 ms. The spread comes from occasional runs 20–40% **faster**
than the rest, never slower, such as 404 ms among runs of 665–755 ms.

Two possible explanations, neither verified. The run was on **battery**,
where the laptop's power management changes clock speeds from moment to
moment. And the machine is a Hyper-V virtual machine on a hybrid CPU with
both performance and efficiency cores, so a virtual core may sometimes run
on a faster physical core than usual. A rerun on mains power would show
how much of the spread the battery accounts for.
Medians of 5 absorb a single outlier, but a single size step can still be
off. websafe216's ×4.64 and then ×3.38 average to ×3.96 per doubling.
Differences under about 20% between two configurations need more runs, or
a quieter machine, before they mean anything.

### Next steps

- **Try the banker's-queue `Fifo`** ([TODO.md](../TODO.md)). The results
  above suggest the queue work dominates every mode, and the change would
  also remove the git-only `sequences` dependency. Benchmark it as a new
  section here.
- **Confirm linear scaling at 2048² and 4096²,** still open from
  benchmarks-fifo.md. One mode is enough.
- **Reduce the noise** before relying on differences under 20%: first a
  rerun on mains power, then if needed bare metal or a core reserved for
  the benchmark.
- **The `nearestLevel` binary search** (`TODO(benchmark)` in
  `Dither.Pixel`) looks low priority now: `--levels 4` costs only ×1.06 of
  a threshold. It could still matter at level counts far above 4.


---

## 2026-10-03 — Baseline on mains power

The 2026-09-25 baseline ran on battery, so this is the same measurement
again on mains power. It's the baseline for later runs, which should run
on mains too.

A first attempt earlier the same day was disturbed: the machine was in
use during part of the run. 19 of its 21 configurations from 256² up had
their slowest run in the same round (round 4), and its spread was a
median of 34%. That pattern is what the report's "Slowest run by round"
line now flags. Its medians differed from this run's by ×0.86 to ×1.12,
so it was discarded and the run repeated with the machine left alone.

**Environment:**

- Commit `ef91d69`, built in a separate git worktree. The script reports
  it as having uncommitted changes; the only one is that worktree's link
  to the main checkout's `node_modules`. The dithering code is the same as
  in `75bd5d6`, the commit of the 2026-09-25 run: in between, only the
  palettes moved to `Dither.Palette.Presets`, and the CLI gained the new
  palettes.
- CPU: Intel Core Ultra 9 185H (11 logical cores), inside a Hyper-V
  virtual machine; memory: 31 GiB
- Power: mains (AC)
- OS: Linux 6.8.0-1065-azure (x64)
- Node v22.14.0; purs 0.15.16; spago 1.0.4
- 5 runs per configuration, interleaved; median reported

### Results

**Quantizer modes** (Floyd–Steinberg; median ms, with growth over the
previous size):

| Side N | Pixels | threshold 128 | levels 4 (gray) | levels 6 (RGB) | websafe216 | bw |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 4,096 | 86.0 | 88.1 | 86.0 | 103 | 89.4 |
| 128 | 16,384 | 136 (×1.58) | 148 (×1.68) | 191 (×2.22) | 243 (×2.37) | 182 (×2.04) |
| 256 | 65,536 | 491 (×3.62) | 527 (×3.57) | 647 (×3.39) | 806 (×3.31) | 643 (×3.53) |
| 512 | 262,144 | 1,955 (×3.98) | 1,825 (×3.46) | 2,836 (×4.38) | 3,586 (×4.45) | 2,284 (×3.55) |
| 1024 | 1,048,576 | 7,893 (×4.04) | 8,329 (×4.56) | 12,047 (×4.25) | 15,529 (×4.33) | 10,194 (×4.46) |
| per doubling, 256²→1024² | | ×4.01 | ×3.97 | ×4.32 | ×4.39 | ×3.98 |

**Cost relative to threshold 128, at 1024²:** levels 4 (gray) ×1.06;
levels 6 (RGB) ×1.53; websafe216 ×1.97; bw ×1.29. websafe216 ÷ levels 6
(RGB), which give identical output: ×1.29.

**Kernels** (threshold 128, gray; median ms):

| Side N | floyd-steinberg | atkinson | jjn | atkinson ÷ FS | jjn ÷ FS |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 86.0 | 88.2 | 127 | ×1.03 | ×1.47 |
| 128 | 136 | 191 | 385 | ×1.41 | ×2.84 |
| 256 | 491 | 653 | 1,526 | ×1.33 | ×3.11 |
| 512 | 1,955 | 2,771 | 6,259 | ×1.42 | ×3.20 |
| 1024 | 7,893 | 11,102 | 26,106 | ×1.41 | ×3.31 |
| per doubling, 256²→1024² | ×4.01 | ×4.12 | ×4.14 | | |

**Run-to-run spread** ((max − min) ÷ median): median 12% for sizes 256²
to 1024² (largest 37%, websafe216 at 256²); median 15% over all sizes.
**Slowest run by round** (256² to 1024², rounds 1–5): 5 / 1 / 5 / 4 / 6:
no round stands out.

![Median dithering time on mains power against image side for five quantizer modes, log-log: all five rise roughly in parallel with the dashed O(N²) reference from 256² up, and bend above it at the smallest sizes](images/benchmarks-dithering-2026-10-03-mains.svg)

### Analysis

**On mains, dithering takes about a quarter less time than on battery.**
From 256² up, the medians are ×0.65 to ×0.83 of the battery baseline's,
×0.73 in the median, in all 21 configurations. Floyd–Steinberg with a
threshold now takes 7.9 s at 1024²: about 7.5 µs per pixel, or 133,000
pixels per second. That's the number future optimizations should beat.

**The other conclusions of the battery baseline still hold.**

- Each doubling of the side multiplies the time by ×3.97 to ×4.39
  between 256² and 1024²: proportional to the pixel count. Floyd–Steinberg
  with a threshold takes 7.5 µs per pixel at 256², 512² and 1024² alike.
- Time per kernel still tracks the number of neighbours: Atkinson takes
  ×1.33 to ×1.42 of Floyd–Steinberg (×1.5 predicted), JJN ×3.11 to ×3.31
  (×3 predicted).
- The quantizers are still cheap next to the diffusion: `--levels 4`
  costs ×1.06 of a threshold, and RGB `--levels 6` ×1.53, not ×3.
- Searching the 216 web-safe colors costs ×1.25 to ×1.29 of `--levels 6`,
  which gives identical output (256² to 1024²).

**websafe216's runs vary the most,** for example 791 to 1,085 ms at 256².
Its numbers at a single size are the least reliable here.

### Noise

**The battery accounts for most of the 2026-09-25 spread.** That run's
outliers were fast runs: from 256² up, 10 of the 21 configurations had a
run more than 15% faster than their median, and only 1 had a run more
than 15% slower. Those fast runs were about as fast as a typical run on
mains (×0.79 to ×1.13 of this run's medians). Here, only 1 configuration
has such a fast run and 2 have such a slow one, and the spread drops from
a median of 21% to 12%. So on battery the CPU mostly ran slower, with an
occasional run at full speed. That was the first of the two explanations
offered there.

**Within one run, the middle three of each configuration's five runs lie
within about 4% of each other** (median over the configurations; the same
on battery). So differences of about 10% or more between configurations
in one run are real, except for websafe216's. How much two separate runs
differ is measured in the next section.

### Next steps

- **Try `Data.CatQueue` as the `Fifo`:** a ready-made two-list queue
  (Okasaki's design) from the registry package `catenable-lists`
  ([TODO.md](../TODO.md)). The queue work still looks like the main
  cost, and the change would also remove the git-only `sequences`
  dependency.
- **Confirm linear scaling at 2048² and 4096²,** still open from
  benchmarks-fifo.md. One mode is enough.
- **The `nearestLevel` binary search** (`TODO(benchmark)` in
  `Dither.Pixel`) stays low priority: `--levels 4` costs ×1.06 of a
  threshold.

---

## 2026-10-03 — Quantizer with the pixel's position (`Context`)

`Quantize a` changed from `Quantize (a -> a)` to
`Quantize (Context -> a -> a)`, with `type Context = { x :: Int, y :: Int }`:
every call now gets the position of the pixel it quantizes, which Bayer
and noise dithering will need. No quantizer uses the position yet, so
this run measures what passing it costs: one small record per pixel, and
two more fields in the row state that `step` already rebuilds for every
pixel. The run is also the reference for the next change, the `Fifo`
backend. It ran right after the baseline above, with the machine left
alone; a first attempt was discarded along with the baseline's.

**Environment:**

- Commit `ce63a5d` (the `Context` change), plus uncommitted changes to
  docs only
- CPU: Intel Core Ultra 9 185H (11 logical cores), inside a Hyper-V
  virtual machine; memory: 31 GiB
- Power: mains (AC)
- OS: Linux 6.8.0-1065-azure (x64)
- Node v22.14.0; purs 0.15.16; spago 1.0.4
- 5 runs per configuration, interleaved; median reported

### Results

**Quantizer modes** (Floyd–Steinberg; median ms, with growth over the
previous size):

| Side N | Pixels | threshold 128 | levels 4 (gray) | levels 6 (RGB) | websafe216 | bw |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 4,096 | 87.6 | 81.6 | 88.3 | 93.0 | 79.9 |
| 128 | 16,384 | 144 (×1.64) | 147 (×1.81) | 195 (×2.21) | 267 (×2.87) | 183 (×2.29) |
| 256 | 65,536 | 463 (×3.23) | 499 (×3.39) | 632 (×3.24) | 961 (×3.60) | 582 (×3.18) |
| 512 | 262,144 | 1,901 (×4.10) | 1,818 (×3.64) | 2,764 (×4.37) | 3,722 (×3.87) | 2,392 (×4.11) |
| 1024 | 1,048,576 | 7,797 (×4.10) | 7,830 (×4.31) | 12,171 (×4.40) | 15,497 (×4.16) | 10,338 (×4.32) |
| per doubling, 256²→1024² | | ×4.10 | ×3.96 | ×4.39 | ×4.02 | ×4.22 |

**Cost relative to threshold 128, at 1024²:** levels 4 (gray) ×1.00;
levels 6 (RGB) ×1.56; websafe216 ×1.99; bw ×1.33. websafe216 ÷ levels 6
(RGB), which give identical output: ×1.27.

**Kernels** (threshold 128, gray; median ms):

| Side N | floyd-steinberg | atkinson | jjn | atkinson ÷ FS | jjn ÷ FS |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 87.6 | 85.3 | 130 | ×0.97 | ×1.48 |
| 128 | 144 | 205 | 400 | ×1.42 | ×2.79 |
| 256 | 463 | 672 | 1,496 | ×1.45 | ×3.23 |
| 512 | 1,901 | 2,710 | 5,997 | ×1.43 | ×3.16 |
| 1024 | 7,797 | 11,192 | 26,030 | ×1.44 | ×3.34 |
| per doubling, 256²→1024² | ×4.10 | ×4.08 | ×4.17 | | |

**Run-to-run spread** ((max − min) ÷ median): median 9% for sizes 256² to
1024² (largest 21%, websafe216 at 256²); median 11% over all sizes.
**Slowest run by round** (256² to 1024², rounds 1–5): 2 / 7 / 3 / 3 / 6:
no round stands out.

![Median dithering time with the Context change against image side for five quantizer modes, log-log: all five rise roughly in parallel with the dashed O(N²) reference from 256² up, and bend above it at the smallest sizes](images/benchmarks-dithering-2026-10-03-context.svg)

**Against the mains baseline** (this run's median ÷ the baseline's):

| Configuration | 256² | 512² | 1024² |
| --- | ---: | ---: | ---: |
| Floyd–Steinberg, threshold 128 | ×0.94 | ×0.97 | ×0.99 |
| Floyd–Steinberg, levels 4 (gray) | ×0.95 | ×1.00 | ×0.94 |
| Floyd–Steinberg, levels 6 (RGB) | ×0.98 | ×0.97 | ×1.01 |
| Floyd–Steinberg, websafe216 | ×1.19 | ×1.04 | ×1.00 |
| Floyd–Steinberg, bw | ×0.90 | ×1.05 | ×1.01 |
| Atkinson, threshold 128 | ×1.03 | ×0.98 | ×1.01 |
| JJN, threshold 128 | ×0.98 | ×0.96 | ×1.00 |

### Analysis

**Passing the position costs nothing measurable.** From 256² up, the
medians are ×0.99 of the baseline's in the median (×0.90 to ×1.19), and
×1.00 at 1024², where the cold start matters least (×0.94 to ×1.01).
14 configurations got faster and 7 slower. Comparing each configuration's
fastest run instead of its median also gives ×1.00 in the median (×0.97
to ×1.09). Whatever the record costs is lost in the noise.

**Two quiet runs of nearly the same code differ by about 2.5% per
configuration.** That's the difference between runs that the baseline's
Noise section left open. 16 of the 21 configurations are within 5% of
each other, and 20 within 10%; the exception is websafe216 at 256²
(×1.19), whose runs vary the most anyway. The discarded first attempts
differed from each other by up to 17%. So with the machine left alone, a
change compared across two runs shows when it beats about 5% consistently
over the configurations, and clearly when it beats 10%. Anything smaller
needs both versions measured in the same run.

**websafe216 again varies the most,** for example 13.6 to 15.9 s at
1024². Its cost over `--levels 6` is ×1.27 at 1024², matching the
baseline's ×1.29; at the smaller sizes it scatters (×1.52 and ×1.35).

### Next steps

- **`Data.CatQueue` as the `Fifo`** is next, compared against this run.
  If its gain is under about 5%, it would only show with both backends
  measured in the same run, interleaved: for example by letting one build
  run either backend. To be decided with that step.
- The other next steps of the mains baseline still apply.

---

## 2026-10-03 — `CatQueue` as the `Fifo` backend

The `Fifo` backend changed from `Data.Sequence.Seq`, a finger tree from
a git fork of `sequences`, to `Data.CatQueue` from the registry package
`catenable-lists`: Okasaki's strict two-list queue. Enqueue is O(1),
dequeue O(1) amortized, and `replace skip` is `skip` dequeues and
enqueues. Nothing else changed, so this run compares the two queues
against the `Context` run above, which used `Seq`.

**Environment:**

- Commit `5e110dd`, plus the uncommitted `CatQueue` change. During the
  run, the `Seq` instance was still compiled in but unused; it was
  removed right afterwards, which doesn't touch the timed code.
- CPU: Intel Core Ultra 9 185H (11 logical cores), inside a Hyper-V
  virtual machine; memory: 29 GiB
- Power: mains (AC)
- OS: Linux 6.8.0-1065-azure (x64)
- Node v22.14.0; purs 0.15.16; spago 1.0.4
- 5 runs per configuration, interleaved; median reported

### Results

**Quantizer modes** (Floyd–Steinberg; median ms, with growth over the
previous size):

| Side N | Pixels | threshold 128 | levels 4 (gray) | levels 6 (RGB) | websafe216 | bw |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 4,096 | 27.3 | 29.8 | 46.4 | 49.4 | 37.3 |
| 128 | 16,384 | 49.5 (×1.81) | 51.4 (×1.72) | 90.8 (×1.96) | 145 (×2.93) | 77.4 (×2.08) |
| 256 | 65,536 | 119 (×2.41) | 137 (×2.66) | 239 (×2.63) | 554 (×3.83) | 205 (×2.65) |
| 512 | 262,144 | 410 (×3.44) | 486 (×3.55) | 1,032 (×4.32) | 2,185 (×3.94) | 733 (×3.58) |
| 1024 | 1,048,576 | 1,995 (×4.86) | 2,269 (×4.67) | 4,602 (×4.46) | 10,428 (×4.77) | 3,834 (×5.23) |
| per doubling, 256²→1024² | | ×4.09 | ×4.07 | ×4.39 | ×4.34 | ×4.33 |

**Cost relative to threshold 128, at 1024²:** levels 4 (gray) ×1.14;
levels 6 (RGB) ×2.31; websafe216 ×5.23; bw ×1.92. websafe216 ÷ levels 6
(RGB), which give identical output: ×2.27.

**Kernels** (threshold 128, gray; median ms):

| Side N | floyd-steinberg | atkinson | jjn | atkinson ÷ FS | jjn ÷ FS |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 27.3 | 29.8 | 32.0 | ×1.09 | ×1.17 |
| 128 | 49.5 | 59.2 | 78.9 | ×1.20 | ×1.59 |
| 256 | 119 | 159 | 252 | ×1.34 | ×2.11 |
| 512 | 410 | 583 | 994 | ×1.42 | ×2.42 |
| 1024 | 1,995 | 2,917 | 4,561 | ×1.46 | ×2.29 |
| per doubling, 256²→1024² | ×4.09 | ×4.28 | ×4.26 | | |

**Run-to-run spread** ((max − min) ÷ median): median 18% for sizes 256²
to 1024² (largest 44%, websafe216 at 256²); median 23% over all sizes.
**Slowest run by round** (256² to 1024², rounds 1–5): 6 / 1 / 6 / 4 / 4:
no round stands out.

![Median dithering time with the CatQueue backend against image side for five quantizer modes, log-log: all five rise roughly in parallel with the dashed O(N²) reference from 256² up, and bend above it at the smallest sizes](images/benchmarks-dithering-2026-10-03-catqueue.svg)

**Against the `Context` run with `Seq`** (this run's median ÷ that run's):

| Configuration | 256² | 512² | 1024² |
| --- | ---: | ---: | ---: |
| Floyd–Steinberg, threshold 128 | ×0.26 | ×0.22 | ×0.26 |
| Floyd–Steinberg, levels 4 (gray) | ×0.27 | ×0.27 | ×0.29 |
| Floyd–Steinberg, levels 6 (RGB) | ×0.38 | ×0.37 | ×0.38 |
| Floyd–Steinberg, websafe216 | ×0.58 | ×0.59 | ×0.67 |
| Floyd–Steinberg, bw | ×0.35 | ×0.31 | ×0.37 |
| Atkinson, threshold 128 | ×0.24 | ×0.21 | ×0.26 |
| JJN, threshold 128 | ×0.17 | ×0.17 | ×0.18 |

### Analysis

**`CatQueue` makes dithering 3.6 times faster.** That's the median over
the 21 configurations from 256² up; the range is 1.5 times (websafe216
at 1024²) to 6.0 times (JJN at 512²). No configuration's runs overlap
with its runs on `Seq`, so this is far outside the noise. Floyd–Steinberg
with a threshold now takes 2.0 s at 1024²: 1.9 µs per pixel instead of
7.4, or about 525,000 pixels per second. That's the new number to beat.

**The queue was the main cost, as the first baseline suspected.** The
gain is largest where the rest of the work per pixel is smallest: JJN,
which sends each pixel's error to 12 neighbours, got 5.7 to 6.0 times
faster; the other gray configurations 3.5 to 4.7 times; the RGB modes
2.6 to 3.3 times; websafe216 1.5 to 1.7 times.

**Now the work outside the queue shows, mostly for color.** At 1024²,
RGB `--levels 6` takes ×2.31 of a gray threshold (×1.56 with `Seq`), and
`--palette bw`, the cheapest RGB mode, ×1.92: the arithmetic on RGB
values is now a large share. websafe216 takes ×2.27 as long as
`--levels 6`, which gives the same output (×1.27 with `Seq`), so its
palette search is now more than half its time. The search's extra time
over `--levels 6` even grew, from 3.3 s to 5.8 s at 1024²; not
investigated. For gray, `--levels 4` costs ×1.14 of a threshold.

**The cold start shrank.** At 64², Floyd–Steinberg with a threshold takes
27 ms, against 8 ms predicted from 1024² by O(N²): about 0.02 s of fixed
cost. With `Seq` it was about 0.06 s, so most of what looked like V8
compiling the dithering code was compiling the `Seq` code.

**Scaling is still close to linear,** ×4.07 to ×4.39 per doubling from
256² to 1024². But every configuration takes 12% to 31% more time per
pixel at 1024² than at 512² (3% to 10% with `Seq`). Not investigated;
larger images would show whether that keeps growing.

**Noise:** the spread is higher than in the `Seq` runs (a median of 18%,
against 9%), since the same absolute jitter weighs more on times four
times shorter. The middle three of each configuration's five runs still
lie within about 4% of each other.

### Next steps

- **RGB arithmetic:** `--levels 6` takes ×2.31 of a gray threshold, and
  even `--palette bw` ×1.92. Look at how `RGB` values are added and
  scaled per pixel.
- **The palette search** (`nearestColorFast`): websafe216 takes ×2.27 of
  `--levels 6` for the same output.
- **Confirm linear scaling at 2048² and 4096²,** still open from
  benchmarks-fifo.md, now also to see whether the rise in time per pixel
  at 1024² continues. One mode is enough.
- **The `nearestLevel` binary search** stays low priority: `--levels 4`
  costs ×1.14 of a threshold.

---

## 2026-10-04 — Ordered dithering (Bayer)

The first run with ordered dithering (`--bayer`, see
[ordered-dithering.md](ordered-dithering.md)), and with the new `ordered`
suite: the 8×8 Bayer map over 2 levels on the gray composite, without
diffusion and combined with Floyd–Steinberg. The error-diffusion code
itself didn't change since the `CatQueue` run above, so the other suites
show how much two runs of the same code differ.

**Environment:**

- Commit `7f082bb`
- CPU: Intel Core Ultra 9 185H (11 logical cores), inside a Hyper-V
  virtual machine; memory: 30 GiB
- Power: mains (AC)
- OS: Linux 6.8.0-1065-azure (x64)
- Node v22.14.0; purs 0.15.16; spago 1.0.4
- 5 runs per configuration, interleaved; median reported

### Results

**Ordered dithering** (Bayer 8×8 over 2 levels, gray; median ms):

| Side N | no diffusion | with FS | FS, threshold 128 | no diffusion ÷ FS | with FS ÷ FS |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 18.1 | 30.1 | 31.6 | ×0.57 | ×0.95 |
| 128 | 28.8 | 55.0 | 45.7 | ×0.63 | ×1.20 |
| 256 | 60.1 | 129 | 121 | ×0.50 | ×1.06 |
| 512 | 172 | 552 | 453 | ×0.38 | ×1.22 |
| 1024 | 664 | 2,193 | 2,038 | ×0.33 | ×1.08 |
| per doubling, 256²→1024² | ×3.32 | ×4.12 | ×4.10 | | |

**Quantizer modes** (Floyd–Steinberg; median ms, with growth over the
previous size):

| Side N | Pixels | threshold 128 | levels 4 (gray) | levels 6 (RGB) | websafe216 | bw |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 4,096 | 31.6 | 28.0 | 38.7 | 49.9 | 38.2 |
| 128 | 16,384 | 45.7 (×1.45) | 49.7 (×1.78) | 83.0 (×2.14) | 136 (×2.72) | 83.2 (×2.18) |
| 256 | 65,536 | 121 (×2.66) | 131 (×2.63) | 274 (×3.31) | 561 (×4.14) | 201 (×2.41) |
| 512 | 262,144 | 453 (×3.73) | 477 (×3.65) | 1,159 (×4.22) | 2,237 (×3.99) | 734 (×3.66) |
| 1024 | 1,048,576 | 2,038 (×4.50) | 2,311 (×4.85) | 4,854 (×4.19) | 10,218 (×4.57) | 3,882 (×5.29) |
| per doubling, 256²→1024² | | ×4.10 | ×4.20 | ×4.21 | ×4.27 | ×4.40 |

**Cost relative to threshold 128, at 1024²:** levels 4 (gray) ×1.13;
levels 6 (RGB) ×2.38; websafe216 ×5.01; bw ×1.90. websafe216 ÷ levels 6
(RGB), which give identical output: ×2.11.

**Kernels** (threshold 128, gray; median ms):

| Side N | floyd-steinberg | atkinson | jjn | atkinson ÷ FS | jjn ÷ FS |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 31.6 | 28.2 | 35.1 | ×0.89 | ×1.11 |
| 128 | 45.7 | 57.5 | 72.5 | ×1.26 | ×1.59 |
| 256 | 121 | 163 | 254 | ×1.34 | ×2.09 |
| 512 | 453 | 650 | 1,166 | ×1.43 | ×2.57 |
| 1024 | 2,038 | 3,060 | 4,817 | ×1.50 | ×2.36 |
| per doubling, 256²→1024² | ×4.10 | ×4.33 | ×4.36 | | |

**Run-to-run spread** ((max − min) ÷ median): median 17% for sizes 256²
to 1024² (largest 45%, levels 6 RGB at 512²); median 21% over all sizes.
**Slowest run by round** (256² to 1024², rounds 1–5): 8 / 4 / 1 / 7 / 7:
no round stands out.

![Median dithering time for five quantizer modes against image side, log-log: all five rise roughly in parallel with the dashed O(N²) reference from 256² up, and bend above it at the smallest sizes](images/benchmarks-dithering-2026-10-04.svg)

### Analysis

**Ordered dithering without diffusion takes a third of Floyd–Steinberg's
time:** 664 ms at 1024², against 2,038 ms with a threshold. That's
0.63 µs per pixel, about 1.6 million pixels per second. With no error to
pass on, it's close to the cost of everything but the diffusion: reading
the rows, the step for each pixel, and the quantizer. So diffusion to
Floyd–Steinberg's four neighbours is still about two thirds of its time
(1.3 of 1.9 µs per pixel).

**Combined with Floyd–Steinberg, ordered dithering costs about as much as
a threshold:** ×1.06 to ×1.22 of it, ×1.08 at 1024². The Bayer decision
(the map lookup and choosing between two levels) adds about 0.15 µs per
pixel; the diffusion around it dominates.

**Without diffusion, the growth per doubling is ×3.32, below ×4, but the
time per pixel isn't falling:** it's 0.92 µs at 256², then 0.65 and 0.63
at 512² and 1024². The fixed startup cost, about 15 ms (24 ms with
Floyd–Steinberg's code), is a quarter of the 60 ms at 256², and that
lowers the first step. From 512² up, time grows with the pixel count.

**The unchanged configurations agree with the `CatQueue` run:** ×1.02 in
the median from 256² up, and within ×0.98 to ×1.06 at 1024². At 512²,
several came out 10% to 17% slower, as large as the biggest differences
seen between separate runs before. The code they run didn't change.

### Next steps

- The next steps of the `CatQueue` run still apply: the RGB arithmetic,
  the palette search, and scaling at 2048² and 4096².
- **The no-diffusion time is a floor** for judging diffusion
  optimizations: at 1024², Floyd–Steinberg can't get below about 0.63 µs
  per pixel without also making the rest faster.


---

## 2026-10-10 — purs-backend-es against purs

The same code, compiled two ways: with purs as before (`output/`), and
with purs-backend-es 1.4.3 (`output-es/`), an optimizing backend that
reads purs's intermediate code (CoreFn) and generates its own JavaScript,
with more inlining and a lighter representation of data. Both builds ran
in one session (`--builds output,output-es`, new): each configuration with
both, back to back, the order alternating by round. Both give
byte-identical PNGs for the 17 saved CLI configurations, matching the
checksums from the 2026-10-04 module reshape, and both pass the test
suites (130 library and 28 CLI tests).

**The timing had to move first.** The CLI read the clock, dithered, and
read the clock again, all in PureScript. purs keeps that order, but
purs-backend-es inlined the function and moved the pure dithering after
the second clock read: "Dithered in 0.0 ms", with a correct image. The
clock reads and the call now happen inside a small foreign function
(`Puregrain.Cli.Timing`), which no optimizer can rearrange. The input is
passed to it separately, so the gray conversion stays outside the
measurement in both builds. For the purs build nothing changed:
Floyd-Steinberg with a threshold takes 2,002 ms at 1024², against
2,038 ms on 2026-10-04.

**Environment:**

- Commit `5a9e672` (branch `purs-backend-es`), 2026-10-10
- CPU: Intel(R) Core(TM) Ultra 9 185H (11 logical cores); memory: 35 GiB
- Power: mains (AC)
- OS: Linux 6.8.0-1065-azure (x64)
- Node v22.14.0; purs 0.15.16; spago 1.0.4; purs-backend-es 1.4.3
- Builds: `output`, `output-es`; each configuration runs with every build back to back, the order alternating by round
- 5 runs per configuration, interleaved; median reported

### Results

**purs-backend-es against purs** (median of `output-es` ÷ median of
`output`; below ×1.00, purs-backend-es is faster):

| Configuration | 256² | 512² | 1024² |
| ---: | ---: | ---: | ---: |
| Floyd-Steinberg, threshold 128 | ×0.89 | ×0.96 | ×1.02 |
| Floyd-Steinberg, levels 4 (gray) | ×0.95 | ×0.88 | ×0.92 |
| Floyd-Steinberg, levels 6 (RGB) | ×0.91 | ×0.88 | ×0.95 |
| Floyd-Steinberg, websafe216 | ×0.97 | ×0.74 | ×0.72 |
| Floyd-Steinberg, bw | ×1.03 | ×1.04 | ×1.09 |
| Atkinson, threshold 128 | ×0.91 | ×0.88 | ×0.92 |
| JJN, threshold 128 | ×0.79 | ×0.87 | ×0.95 |
| no diffusion, Bayer 8 | ×0.94 | ×0.84 | ×0.94 |
| Floyd-Steinberg, Bayer 8 | ×0.95 | ×0.85 | ×0.94 |

Over 256² to 1024², the median ratio is ×0.92 (×0.72 to ×1.09); at 1024²,
×0.94. The two builds of a configuration ran back to back, so each round
also gives a pair. The median of these paired ratios agrees: ×0.92, and
×0.94 at 1024².

**Build `output` (purs):**

**Quantizer modes** (Floyd-Steinberg; median ms, ×growth vs. the previous size):

| Side N | Pixels | threshold 128 | levels 4 (gray) | levels 6 (RGB) | websafe216 | bw |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 4,096 | 29.6 | 28.2 | 40.8 | 53.2 | 40.0 |
| 128 | 16,384 | 53.3 (×1.80) | 56.7 (×2.01) | 79.5 (×1.95) | 136 (×2.55) | 72.2 (×1.81) |
| 256 | 65,536 | 119 (×2.23) | 129 (×2.27) | 264 (×3.32) | 436 (×3.22) | 198 (×2.74) |
| 512 | 262,144 | 424 (×3.57) | 490 (×3.81) | 1,123 (×4.25) | 2,343 (×5.38) | 686 (×3.47) |
| 1024 | 1,048,576 | 2,002 (×4.73) | 2,394 (×4.89) | 4,979 (×4.43) | 10,680 (×4.56) | 3,361 (×4.90) |
| per doubling, 256²→1024² |  | ×4.11 | ×4.31 | ×4.34 | ×4.95 | ×4.12 |

**Cost relative to threshold 128, at 1024²:** levels 4 (gray) ×1.20; levels 6 (RGB) ×2.49; websafe216 ×5.33; bw ×1.68. websafe216 ÷ levels 6 (RGB), identical output: ×2.15.

**Kernels** (threshold 128, gray; median ms):

| Side N | floyd-steinberg | atkinson | jjn | atkinson ÷ FS | jjn ÷ FS |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 29.6 | 28.6 | 32.7 | ×0.97 | ×1.10 |
| 128 | 53.3 | 58.6 | 78.3 | ×1.10 | ×1.47 |
| 256 | 119 | 166 | 274 | ×1.40 | ×2.31 |
| 512 | 424 | 677 | 1,022 | ×1.60 | ×2.41 |
| 1024 | 2,002 | 3,090 | 4,997 | ×1.54 | ×2.50 |
| per doubling, 256²→1024² | ×4.11 | ×4.32 | ×4.27 |  |  |

**Ordered dithering** (Bayer 8×8 over 2 levels, gray; median ms):

| Side N | no diffusion | with FS | FS, threshold 128 | no diffusion ÷ FS | with FS ÷ FS |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 15.4 | 28.1 | 29.6 | ×0.52 | ×0.95 |
| 128 | 28.1 | 47.3 | 53.3 | ×0.53 | ×0.89 |
| 256 | 60.4 | 118 | 119 | ×0.51 | ×0.99 |
| 512 | 188 | 483 | 424 | ×0.44 | ×1.14 |
| 1024 | 729 | 2,231 | 2,002 | ×0.36 | ×1.11 |
| per doubling, 256²→1024² | ×3.47 | ×4.35 | ×4.11 |  |  |

**Run-to-run spread** ((max − min) ÷ median): 256²→1024²: median 17%, largest 35% (output:256-atkinson-threshold); all sizes: median 26%, largest 51% (output:64-none-bayer8).

**Slowest run by round** (256²→1024², rounds 1-5): 9 / 3 / 6 / 5 / 4. No single round stands out.

**Build `output-es` (purs-backend-es):**

**Quantizer modes** (Floyd-Steinberg; median ms, ×growth vs. the previous size):

| Side N | Pixels | threshold 128 | levels 4 (gray) | levels 6 (RGB) | websafe216 | bw |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 4,096 | 22.4 | 27.7 | 38.0 | 48.8 | 31.9 |
| 128 | 16,384 | 39.8 (×1.78) | 48.4 (×1.75) | 91.2 (×2.40) | 125 (×2.56) | 75.6 (×2.37) |
| 256 | 65,536 | 106 (×2.66) | 122 (×2.52) | 240 (×2.63) | 421 (×3.38) | 204 (×2.70) |
| 512 | 262,144 | 409 (×3.85) | 430 (×3.51) | 988 (×4.12) | 1,737 (×4.12) | 717 (×3.51) |
| 1024 | 1,048,576 | 2,049 (×5.02) | 2,200 (×5.12) | 4,738 (×4.80) | 7,736 (×4.45) | 3,674 (×5.13) |
| per doubling, 256²→1024² |  | ×4.40 | ×4.24 | ×4.44 | ×4.29 | ×4.24 |

**Cost relative to threshold 128, at 1024²:** levels 4 (gray) ×1.07; levels 6 (RGB) ×2.31; websafe216 ×3.78; bw ×1.79. websafe216 ÷ levels 6 (RGB), identical output: ×1.63.

**Kernels** (threshold 128, gray; median ms):

| Side N | floyd-steinberg | atkinson | jjn | atkinson ÷ FS | jjn ÷ FS |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 22.4 | 33.0 | 28.9 | ×1.47 | ×1.29 |
| 128 | 39.8 | 49.9 | 75.5 | ×1.25 | ×1.90 |
| 256 | 106 | 150 | 218 | ×1.42 | ×2.05 |
| 512 | 409 | 595 | 892 | ×1.46 | ×2.18 |
| 1024 | 2,049 | 2,836 | 4,753 | ×1.38 | ×2.32 |
| per doubling, 256²→1024² | ×4.40 | ×4.34 | ×4.67 |  |  |

**Ordered dithering** (Bayer 8×8 over 2 levels, gray; median ms):

| Side N | no diffusion | with FS | FS, threshold 128 | no diffusion ÷ FS | with FS ÷ FS |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 14.2 | 25.5 | 22.4 | ×0.63 | ×1.14 |
| 128 | 26.4 | 41.6 | 39.8 | ×0.66 | ×1.05 |
| 256 | 56.6 | 112 | 106 | ×0.53 | ×1.05 |
| 512 | 158 | 409 | 409 | ×0.39 | ×1.00 |
| 1024 | 685 | 2,104 | 2,049 | ×0.33 | ×1.03 |
| per doubling, 256²→1024² | ×3.48 | ×4.34 | ×4.40 |  |  |

**Run-to-run spread** ((max − min) ÷ median): 256²→1024²: median 19%, largest 40% (output-es:512-floyd-steinberg-bw); all sizes: median 24%, largest 83% (output-es:64-floyd-steinberg-levels-gray).

**Slowest run by round** (256²→1024², rounds 1-5): 4 / 3 / 5 / 7 / 8. No single round stands out.

![Median dithering time with the purs-backend-es build against image side for five quantizer modes, log-log: all five rise roughly in parallel with the dashed O(N²) reference from 256² up, and bend above it at the smallest sizes](images/benchmarks-dithering-2026-10-10-purs-backend-es.svg)

### Analysis

**purs-backend-es makes dithering about 8% faster, unevenly.** The palette
search gains most: websafe216 takes ×0.72 to ×0.74 at 512² and 1024², and
its cost over `--levels 6`, which gives the same output, drops from ×2.15
to ×1.63. It builds a list of 216 pairs for every pixel, and the inlining
makes that lighter. Atkinson, JJN, the gray levels and ordered dithering
gain 5% to 20%. Floyd-Steinberg with a threshold barely moves at 1024²
(×1.02, paired ×0.99), and `--palette bw` not at all (×1.03 to ×1.09).

**That's far less than the 25–35% its README reports for typical code.**
The generated code shows why. The backend does inline the quantizer call
and `enqueueWeighted`, calls `zipWith` uncurried, and represents `Tuple`
more cheaply. But the per-pixel step is polymorphic over the queue
(`Fifo f`) and the pixel type (`Ring a`): their dictionaries are only
known at runtime, so the arithmetic and the queue operations stay
indirect calls. And most of the time goes into allocating queue cells,
tuples and arrays for every pixel, which no backend removes.

**The design matters more than the backend.** A first check outside this
benchmark (single runs, the same day): the library's ST test reference,
the same mathematics on one mutable buffer for the whole image, compiled
with plain purs, takes 0.76 µs per pixel at 1024². That's 2.6 times
faster than `ditherImage` in the same check, and its time per pixel stays
flat up to 2048², while `ditherImage`'s rises by a third.

### Noise

The spread is as in the earlier runs: a median of 17% (purs) and 19%
(purs-backend-es) from 256² up, with no round standing out in either
build. Single configurations scatter a lot from round to round: for
`--palette bw` at 512², the paired ratios ranged from ×0.71 to ×1.27. So a
single configuration's ratio says little below about 10%. The median over
all 27 configurations is the figure to go by.

### Next steps

- **The CLI keeps the purs build:** 8% doesn't justify a second build
  step for everyone. The tooling stays (`npm run build:es`, `--builds`,
  the foreign clock), to measure again after a redesign: a monomorphic,
  ST-based core is the kind of code where inlining pays. For the npm
  bundle, decide at the npm step.
- **ST-based diffusion** ([TODO.md](../TODO.md)) is now the most promising
  step: the test reference shows what the mutable design gains.
- **Large images** get a suite of their own, up to 3072², with the test
  reference as a third series; documented in a separate file,
  `benchmarks-large.md`.

---

## 2026-11-15 — What a gamma costs (linear light)

The first run of the gamma suite: each configuration with `--gamma off`
and with `--gamma srgb`, back to back, on the paths the curve adds work
to ([gamma.md](gamma.md)): gray with
a threshold (the rows to light and back, the cut converted once), levels
per channel (the cuts converted), the web-safe palette (the comparison on
stored values, so each pixel brought back from light through the curve's
roots), Bayer 8 (ordered dithering in light), a color picture turned gray
first (`toGray`), and the ZX Spectrum's screen with Bayer 4 and with error
diffusion. `off` runs the code as before, so its times are this
doc's earlier numbers again.

Two runs before this one were set aside. In the first the laptop was in
use. The second took 15 minutes for 6.3 minutes of processes: during its
first round the screen switched off and the machine paused, and the
system log shows a jump of the clock ("Clock change detected"). Its runs
showed no trace of it (no run over 3 times its median, a spread of 7%),
but it was repeated with the laptop left alone: 6 minutes 16 seconds.

**Environment:**

- Date: 2026-11-15; commit 09a10df (branch `linear-light`), plus the uncommitted suite in `scripts/benchmark.mjs` and the measurement script; no change to the library or the CLI
- CPU: Intel(R) Core(TM) Ultra 9 185H (11 logical cores); memory: 38 GiB
- Power: mains (AC)
- OS: Linux 6.8.0-1070-azure (x64)
- Node v22.14.0; purs 0.15.16; spago 1.0.4
- Gammas: `off` and `srgb`; each configuration runs with both back to back, the order alternating by round
- 5 runs per configuration, interleaved; median reported

### Results

**What `--gamma srgb` adds** (median ms of the dithering, then the whole process):

| Configuration | Size | off, ms | srgb, ms | srgb ÷ off | srgb − off, µs per pixel | whole process, srgb ÷ off |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| Floyd-Steinberg, threshold 128 | 256² | 122 | 157 | ×1.29 | +0.54 | ×1.11 |
| Floyd-Steinberg, threshold 128 | 512² | 477 | 608 | ×1.27 | +0.50 | ×1.14 |
| Floyd-Steinberg, threshold 128 | 1024² | 2,095 | 2,573 | ×1.23 | +0.46 | ×1.18 |
| Floyd-Steinberg, levels 6 (RGB) | 256² | 280 | 316 | ×1.13 | +0.55 | ×1.07 |
| Floyd-Steinberg, levels 6 (RGB) | 512² | 1,148 | 1,219 | ×1.06 | +0.27 | ×1.07 |
| Floyd-Steinberg, levels 6 (RGB) | 1024² | 5,674 | 5,226 | ×0.92 | −0.43 | ×0.93 |
| Floyd-Steinberg, websafe216 | 256² | 594 | 820 | ×1.38 | +3.44 | ×1.26 |
| Floyd-Steinberg, websafe216 | 512² | 1,745 | 3,462 | ×1.98 | +6.55 | ×1.83 |
| Floyd-Steinberg, websafe216 | 1024² | 8,363 | 15,441 | ×1.85 | +6.75 | ×1.80 |
| no diffusion, Bayer 8 | 256² | 61.0 | 105 | ×1.72 | +0.67 | ×1.12 |
| no diffusion, Bayer 8 | 512² | 201 | 310 | ×1.54 | +0.42 | ×1.16 |
| no diffusion, Bayer 8 | 1024² | 805 | 1,241 | ×1.54 | +0.42 | ×1.36 |
| Floyd-Steinberg, threshold 128 after --gray (color picture) | 256² | 121 | 156 | ×1.29 | +0.53 | ×1.27 |
| Floyd-Steinberg, threshold 128 after --gray (color picture) | 512² | 495 | 641 | ×1.29 | +0.56 | ×1.41 |
| Floyd-Steinberg, threshold 128 after --gray (color picture) | 1024² | 2,259 | 3,032 | ×1.34 | +0.74 | ×1.57 |
| no diffusion, ZX Spectrum, Bayer 4 | 256x192 | 154 | 265 | ×1.72 | +2.26 | ×1.26 |
| Floyd-Steinberg, ZX Spectrum, error diffusion | 256x192 | 247 | 458 | ×1.86 | +4.31 | ×1.38 |

At 1024²: the dithering takes ×1.34 as long with srgb in the median over the configurations (×0.92 to ×1.85), the whole process ×1.36 (×0.93 to ×1.80).

**Run-to-run spread** ((max − min) ÷ median): 256²→1024²: median 9%, largest 45% (off:512-floyd-steinberg-websafe216); all sizes: median 9%, largest 45% (off:512-floyd-steinberg-websafe216).

**Slowest run by round** (256²→1024², rounds 1-5): 8 / 6 / 3 / 3 / 10. No single round stands out.

### Analysis

**sRGB takes about a third longer at 1024²** (×1.34 in the median over the
configurations; the whole process ×1.36), by path:

- **Gray with a threshold: ×1.20 to ×1.29, about +0.5 µs per pixel.** The
  steadiest configuration: ×1.20 and ×1.21 at 1024², paired round by
  round, in this run and in the paused one.
- **Levels per channel: about nothing,** ×0.92 to ×1.13 here and ×1.02 to
  ×1.06 in the paused run. The converted cuts are lookups, small next to
  the RGB arithmetic, and lost in the `off` runs' own variation (below).
- **The web-safe palette: the costliest, ×1.4 to ×2.0, about +4 to +7 µs
  per pixel.** For the search, every pixel goes back from light through
  the curve's formula, three channels of roots, since the nearest color
  is chosen on stored values (the spec's decision 3).
- **Bayer 8 without diffusion: ×1.54, +0.4 µs per pixel:** a large ratio
  on a small time, 0.8 s against 1.2 s at 1024².
- **A color picture turned gray: ×1.29 to ×1.34 for the dithering, ×1.57
  for the whole process at 1024².** The conversion, the luminance in
  light and its way back to a stored value, happens before the timed part;
  the whole process shows it.
- **The ZX Spectrum's screen: ×1.72 and ×1.86,** but at 256 × 192 that's
  0.11 s and 0.21 s more.

**The `off` runs of two configurations switch between two speeds,** from
one process to the next: the web-safe palette at 1024² took either 7.5 to
8.4 s or 10.6 to 11.5 s, and levels 6 either 5.1 or 5.7 s, while their
`srgb` runs stayed within 2% (15.1 to 15.5 s, and 5.2 to 5.4 s, in both
sessions). So their ratio depends on how many `off` runs hit the fast
speed: the web-safe palette came out ×1.85 here and ×1.43 in the paused
run, and its ratios paired round by round range from ×1.33 to ×2.01.
Probably V8 compiling the `off` path two ways; not investigated. Read
its cost as ×1.4 to ×2.0, and levels 6's as none to ×1.1.

**The web UI's own extra work under a curve,** preparing a picture
(fitting it to a screen and flattening transparency in light), is small:
measured once in Node with the page's compiled code, the fit of 12.6 and
48 megapixels to 256 × 192 takes ×1.07 and ×1.06 (46 → 49 ms, 170 → 181
ms), the flattening ×1.18 and ×1.01 (58 → 69 ms, 223 → 225 ms).

No chart this time: the result is a ratio per configuration, which the
table gives better than a plot of time against size.

### Next steps

- **No change needed now:** `off` stays the default and costs nothing, and
  sRGB's third more is a fair price where it's chosen.
- **If the palette's cost ever matters:** unrolling the roots' loops gives
  the same results about 1.4 times faster (164 → 117 ns per root,
  measured in the spec's step 2a, where the loops were kept); a search in
  light instead would change the results, which decision 3 rules out.
- **The bimodal `off` runs** are worth a look with the large-image suite
  ([TODO.md](../TODO.md)), since they make single comparisons of the
  palette unreliable.



---

## 2026-11-23 — Serpentine scanning, and the raster path against `master`

Two runs in one session, one after the other. The first is the new scan
suite: each configuration without and with `--serpentine`, back to back,
on the paths serpentine scanning touches (kernels reaching one row down
and two, whose queues are reversed and not; the RGB arithmetic; the
palette search; the hybrid with a Bayer map, whose positions are mirrored
on the rows scanned right to left; a machine's screen). The second runs
every suite with this branch's build and with `master`'s, back to back:
what the branch costs with serpentine off, since it changed the code
every caller runs (`DitherParams`, one more field in the per-pixel row
state, the per-row direction).

**Environment:**

- Date: 2026-11-23; commit 3c7b624 (branch `serpentine`), plus the uncommitted scan suite in `scripts/benchmark.mjs`; `master`'s build from 8728864 in a git worktree, linked as `samples/output-master`
- CPU: Intel(R) Core(TM) Ultra 9 185H (11 logical cores); memory: 31 GiB
- Power: mains (AC)
- OS: Linux 6.8.0-1073-azure (x64)
- Node v22.23.5; purs 0.15.17; spago 1.0.4: new since the 2026-11-15 run, which had Node v22.14.0 and purs 0.15.16
- First run: `raster` and `serpentine`, back to back, the order alternating by round; second run: the builds `samples/output-master` and `output`, the same way
- 5 runs per configuration, interleaved; median reported

### Results

**What `--serpentine` adds** (median ms of the dithering, then the whole process):

| Configuration | Size | raster, ms | serpentine, ms | serpentine ÷ raster | serpentine − raster, µs per pixel | whole process, serpentine ÷ raster |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| Floyd-Steinberg, threshold 128 | 256² | 142 | 118 | ×0.83 | −0.36 | ×0.84 |
| Floyd-Steinberg, threshold 128 | 512² | 421 | 423 | ×1.00 | +0.01 | ×1.01 |
| Floyd-Steinberg, threshold 128 | 1024² | 1,922 | 1,926 | ×1.00 | +0.00 | ×1.00 |
| Atkinson, threshold 128 | 256² | 170 | 171 | ×1.01 | +0.01 | ×0.99 |
| Atkinson, threshold 128 | 512² | 607 | 629 | ×1.04 | +0.08 | ×1.03 |
| Atkinson, threshold 128 | 1024² | 2,811 | 2,860 | ×1.02 | +0.05 | ×1.01 |
| JJN, threshold 128 | 256² | 242 | 273 | ×1.13 | +0.48 | ×1.06 |
| JJN, threshold 128 | 512² | 981 | 1,112 | ×1.13 | +0.50 | ×1.08 |
| JJN, threshold 128 | 1024² | 4,805 | 4,639 | ×0.97 | −0.16 | ×0.96 |
| Floyd-Steinberg, levels 6 (RGB) | 256² | 272 | 276 | ×1.02 | +0.06 | ×1.01 |
| Floyd-Steinberg, levels 6 (RGB) | 512² | 1,057 | 1,149 | ×1.09 | +0.35 | ×1.08 |
| Floyd-Steinberg, levels 6 (RGB) | 1024² | 4,848 | 5,015 | ×1.03 | +0.16 | ×1.04 |
| Floyd-Steinberg, websafe216 | 256² | 507 | 501 | ×0.99 | −0.09 | ×1.03 |
| Floyd-Steinberg, websafe216 | 512² | 2,360 | 2,287 | ×0.97 | −0.28 | ×0.98 |
| Floyd-Steinberg, websafe216 | 1024² | 7,998 | 10,019 | ×1.25 | +1.93 | ×1.23 |
| Floyd-Steinberg, Bayer 8 | 256² | 139 | 141 | ×1.01 | +0.03 | ×1.00 |
| Floyd-Steinberg, Bayer 8 | 512² | 459 | 589 | ×1.28 | +0.50 | ×1.19 |
| Floyd-Steinberg, Bayer 8 | 1024² | 2,145 | 2,131 | ×0.99 | −0.01 | ×1.00 |
| Floyd-Steinberg, ZX Spectrum, error diffusion | 256x192 | 255 | 247 | ×0.97 | −0.15 | ×1.03 |

At 1024²: the dithering takes ×1.01 as long with serpentine in the median over the configurations (×0.97 to ×1.25), the whole process ×1.00 (×0.96 to ×1.23). The median of the ratios of each round's back-to-back
pair agrees: ×1.00 at 1024², ×1.02 over 256² to 1024².

**Run-to-run spread** ((max − min) ÷ median): 256²→1024²: median 18%, largest 124% (serpentine:256-floyd-steinberg-threshold); all sizes: median 16%, largest 124% (serpentine:256-floyd-steinberg-threshold).
**Slowest run by round** (256²→1024², rounds 1-5): 3 / 9 / 12 / 6 / 6. No single round stands out.

**This branch's build against `master`'s**, every row left to right
(median ÷ median; below ×1.00, the branch is faster):

| Configuration | 256² | 512² | 1024² |
| ---: | ---: | ---: | ---: |
| Floyd-Steinberg, threshold 128 | ×1.07 | ×0.97 | ×1.06 |
| Floyd-Steinberg, levels 4 (gray) | ×1.08 | ×1.00 | ×1.04 |
| Floyd-Steinberg, levels 6 (RGB) | ×1.05 | ×1.00 | ×1.06 |
| Floyd-Steinberg, websafe216 | ×0.92 | ×0.79 | ×0.82 |
| Floyd-Steinberg, bw | ×1.04 | ×1.01 | ×0.94 |
| Atkinson, threshold 128 | ×1.00 | ×1.09 | ×0.97 |
| JJN, threshold 128 | ×1.09 | ×1.12 | ×0.97 |
| no diffusion, Bayer 8 | ×1.26 | ×0.96 | ×1.01 |
| Floyd-Steinberg, Bayer 8 | ×1.02 | ×1.11 | ×1.00 |

Over 256² to 1024²: median ×1.01 (×0.79 to ×1.26); at 1024²: median ×1.00. By the rounds' pairs: ×1.07 at 256², ×1.02 at 512² and at
1024².

- `master`: run-to-run spread ((max − min) ÷ median): 256²→1024²: median 20%, largest 51% (samples/output-master:512-none-bayer8); all sizes: median 20%, largest 51% (samples/output-master:512-none-bayer8). Slowest run by round (256²→1024², rounds 1-5): 7 / 4 / 3 / 5 / 8. No single round stands out.
- branch: run-to-run spread ((max − min) ÷ median): 256²→1024²: median 19%, largest 37% (output:256-floyd-steinberg-websafe216); all sizes: median 19%, largest 37% (output:256-floyd-steinberg-websafe216). Slowest run by round (256²→1024², rounds 1-5): 7 / 2 / 4 / 7 / 7. No single round stands out.

### Analysis

**Serpentine scanning costs nothing measurable.** ×1.01 at 1024² in the
median over the configurations, ×1.00 by the rounds' pairs; at 512² and
1024², every configuration but two is between ×0.96 and ×1.05 by its pairs.
That's the design: a row scanned right to left is the same loop from the
other end, and the queues for the rows below are reversed once per row, in
O(1) for `CatQueue`.

**The two exceptions are at one size each**, and look like the two speeds
V8 sometimes picks for the same code, not like work serpentine adds, which
would show at every size:

- websafe216 at 1024² (×1.25): its raster runs switched between two speeds
  again, as in the 2026-11-15 run, 7.5 to 8.0 s in three rounds and 10.4 to
  10.6 s in two, while all five serpentine runs took 9.7 to 11.8 s. At the
  slow speed the two are alike. Whether serpentine never gets the fast one,
  or chance kept it there, five runs can't tell.
- The Bayer 8 hybrid at 512² (×1.27 by the pairs): about 600 ms with
  serpentine in four rounds and 454 in the fifth, against 452 to 469 for
  raster. At 256² and 1024² the two are alike.

**With serpentine off, the branch is as fast as `master`:** ×1.00 at
1024² (by the pairs ×1.02), with Floyd–Steinberg and a threshold, the
steadiest configuration, at ×1.06. That's within what one build varies
by between two runs: the branch's own Floyd–Steinberg at 1024² took
1,922 ms in the first run and 2,008 ms in the second. So whatever the
extra field and the per-row direction cost is below about 5%. At 256², by
the pairs ×1.07: about 10 ms more in several configurations, a fixed
amount that the larger sizes don't show, probably the extra code to
compile at the start. websafe216 at 512² and 1024² (×0.79, ×0.82) is its
two speeds again, this time with `master`'s runs more often at the slow
one.

**The new toolchain moved nothing visible:** Floyd–Steinberg with a
threshold takes 1.9 to 2.0 s at 1024² with Node v22.23.5 and purs 0.15.17,
as with the old (2.1 s on 2026-11-15, 2.0 s on 2026-10-10).

### Next steps

- **Nothing to do about serpentine's cost.**
- **websafe216's two speeds** have now shown in three runs; still worth a
  look with the large-image suite ([TODO.md](../TODO.md)).
- **Differences below 5%** between two builds would need more runs of fewer
  configurations, for example `--suite kernels --sizes 1024 --runs 15`:
  worth it only for a change that aims at a few percent.

---

## 2026-11-28 — Weights as pixels, and Ostromoukhov's cost

Three runs, on the branch `ostromoukhov`. The first, phase 0 of that work
(weights became pixels, given by a function of the tone; the quantizer
got a tone), against `master`'s build, all three default suites. Then,
after phases 1 to 3 (Ostromoukhov's variable-coefficient error diffusion,
`--kernel ostromoukhov`; the step asks the quantizer for the tone only
when the weights need it), its cost in the kernels suite, and the quantizer
modes against `master` again, since every kernel's step now checks whether
it needs the tone.

**Environment:**

- Date: 2026-11-28; the first run at commit 1282b04 plus phase 0's
  uncommitted code (then committed as 4fe6993), the other two at 71a624e,
  plus the uncommitted kernels suite in `scripts/benchmark.mjs` and docs;
  `master`'s build from fb1fe5f in a git worktree, linked as
  `samples/output-master`
- CPU: Intel(R) Core(TM) Ultra 9 185H (11 logical cores); memory: 26 to 35 GiB
- Power: mains (AC)
- OS: Linux 6.8.0-1073-azure (the first run), 6.8.0-1074-azure (the
  others, after a restart)
- Node v22.23.5; purs 0.15.17; spago 1.0.4
- 5 runs per configuration, interleaved; median reported; against `master`,
  each configuration with both builds back to back, the order alternating
  by round

### Results

**Phase 0 against `master`** (all three suites; the median of each round's
back-to-back pair, branch ÷ master):

| Size | Median over the 9 configurations | The steadiest configurations |
| --- | ---: | --- |
| 1024² | ×0.98 | Floyd-Steinberg ×1.02, levels 4 ×1.00, Atkinson ×0.98, JJN ×1.02, the Bayer hybrid ×0.98 |
| 512² | ×1.03 | ×0.97 to ×1.06 |
| 256² | ×1.08 | Floyd-Steinberg ×1.21, JJN ×1.17 |

**Ostromoukhov's cost** (the kernels suite, this branch; median ms):

| Side N | floyd-steinberg | atkinson | jjn | ostromoukhov | atkinson ÷ FS | jjn ÷ FS | ostromoukhov ÷ FS |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 33.0 | 26.8 | 42.6 | 41.1 | ×0.81 | ×1.29 | ×1.25 |
| 128 | 53.1 | 53.1 | 70.7 | 63.3 | ×1.00 | ×1.33 | ×1.19 |
| 256 | 117 | 158 | 235 | 141 | ×1.35 | ×2.02 | ×1.21 |
| 512 | 449 | 669 | 921 | 552 | ×1.49 | ×2.05 | ×1.23 |
| 1024 | 2,041 | 2,842 | 4,806 | 2,287 | ×1.39 | ×2.35 | ×1.12 |
| per doubling, 256²→1024² | ×4.18 | ×4.24 | ×4.52 | ×4.03 |  |  |  |

Run-to-run spread from 256² up: median 18%; slowest run by round 1 / 1 /
4 / 3 / 3, no round standing out.

**The quantizer modes against `master`, after phases 1 to 3** (the median of
each round's pair, branch ÷ master):

| Configuration | 256² | 512² | 1024² |
| ---: | ---: | ---: | ---: |
| Floyd-Steinberg, threshold 128 | ×1.00 | ×1.02 | ×1.03 |
| Floyd-Steinberg, levels 4 (gray) | ×1.02 | ×0.98 | ×1.03 |
| Floyd-Steinberg, levels 6 (RGB) | ×1.08 | ×0.96 | ×0.85 |
| Floyd-Steinberg, websafe216 | ×1.33 | ×1.34 | ×1.42 |
| Floyd-Steinberg, bw | ×1.01 | ×0.98 | ×0.95 |

In `master`'s runs, round 4 was the slowest for 8 of 15 configurations
from 256² up, likely an outside disturbance; the medians and the pairs'
medians absorb one round.

### Analysis

**Weights as pixels cost nothing measurable per pixel.** At 1024² the
steady configurations are within 2% of `master` after phase 0, and within
3% after phases 1 to 3, when every kernel's step also checks whether it
needs the tone: within what one build varies by between two runs (about
5%, 2026-11-23). At 256², phase 0's run showed about 20 ms more in
several configurations, about as much at 512² and 1024² in absolute terms:
a cost per run, not per pixel, probably V8 taking longer to optimize the
step's new calls; the serpentine comparison on 2026-11-23 showed the same
at 256². The later run doesn't show it (×1.00 to ×1.08 at 256²).

**Ostromoukhov takes ×1.12 to ×1.23 of Floyd–Steinberg's time** from 256²
up, about 0.24 µs more per pixel at 1024² (2.18 against 1.95 µs). It sends
the error to three neighbours, one fewer, but looks its weights up by the
tone for each of them, through the quantizer's tone, every pixel. Cheaper
than Atkinson (×1.35 to ×1.49) and JJN (×2.0 to ×2.35). Its time grows
with the pixel count, ×4.03 per doubling.

**websafe216's two speeds again, leaning to the slow one on this branch.**
Both builds took either about 7.3 s or about 10.5 s at 1024², and 1.5 or
2.3 s at 512², from one process to the next; this branch's runs landed on
the slow speed more often (at 1024² three of five against one, at 512²
all five against two, at 256² four against two), as at 512² in phase 0's run
(four against none). The other configurations, `levels 6` (RGB) included,
which makes the same picture, don't lean that way (×0.85 to ×1.08). So it
looks like the odds of V8's two compilations of the palette search shifted
with the code around it, not like work added per pixel, which would show at
one speed too; five runs can't say more.

### Next steps

- **websafe216's two speeds** have now shown in five runs, and lean this
  way since phase 0: worth the look the large-image suite was to give them
  ([TODO.md](../TODO.md)), with more runs of fewer configurations, for
  example `--suite modes --sizes 512 --runs 15` with both builds.

---

## 2026-11-29 — Zhou–Fang's cost

The kernels suite with Zhou–Fang's error diffusion with threshold
modulation (`--kernel zhou-fang`), which joined it in this run: Ostromoukhov's
three neighbours with weights of its own by tone, and a threshold raised
per pixel by a hash of the position times a strength by tone.

**Environment:**

- Date: 2026-11-29; commit 2755cc9 (branch `ostromoukhov`), plus zhou-fang added to the kernels suite in `scripts/benchmark.mjs`
- CPU: Intel(R) Core(TM) Ultra 9 185H (11 logical cores); memory: 27 GiB
- Power: mains (AC)
- OS: Linux 6.8.0-1074-azure (x64)
- Node v22.23.5; purs 0.15.17; spago 1.0.4
- 5 runs per configuration, interleaved; median reported

### Results

**Kernels** (threshold 128, gray; median ms):

| Side N | floyd-steinberg | atkinson | jjn | ostromoukhov | zhou-fang | atkinson ÷ FS | jjn ÷ FS | ostromoukhov ÷ FS | zhou-fang ÷ FS |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 23.4 | 25.2 | 32.8 | 27.0 | 30.7 | ×1.08 | ×1.40 | ×1.15 | ×1.31 |
| 128 | 46.2 | 57.3 | 78.7 | 61.6 | 63.8 | ×1.24 | ×1.70 | ×1.33 | ×1.38 |
| 256 | 124 | 175 | 277 | 154 | 166 | ×1.41 | ×2.23 | ×1.24 | ×1.34 |
| 512 | 498 | 698 | 1,161 | 554 | 618 | ×1.40 | ×2.33 | ×1.11 | ×1.24 |
| 1024 | 2,108 | 3,148 | 5,348 | 2,499 | 2,647 | ×1.49 | ×2.54 | ×1.19 | ×1.26 |
| per doubling, 256²→1024² | ×4.13 | ×4.24 | ×4.40 | ×4.03 | ×4.00 |  |  |  |  |

**Run-to-run spread** ((max − min) ÷ median): median 20% for sizes 256²
to 1024² (largest 60%, Atkinson at 1024²). **Slowest run by round**
(256² to 1024², rounds 1–5): 1 / 2 / 4 / 4 / 4: no round stands out.

### Analysis

**Zhou–Fang takes ×1.24 to ×1.34 of Floyd–Steinberg's time** from 256²
up, and ×1.06 to ×1.12 of Ostromoukhov's, whose diffusion it shares: at
1024², about 0.14 µs more per pixel (2.52 against 2.38 µs), the hash of
the position, the strength looked up by the tone, and the raised
decision. Still cheaper than Atkinson (×1.40 to ×1.49) and JJN (×2.2 to
×2.5); its time grows with the pixel count, ×4.00 per doubling.

**The other kernels ran about 5% slower than on 2026-11-28** (Floyd–Steinberg
2,108 against 2,041 ms at 1024², Ostromoukhov 2,499 against 2,287):
within what two runs of the same build differ by. The step's code for
them is unchanged since then (the raise is a separate path, taken only
when a method has one); compare the ratios within a run.

### Next steps

- Nothing to do about Zhou–Fang's cost.
