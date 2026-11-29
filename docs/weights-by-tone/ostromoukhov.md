# Ostromoukhov: variable-coefficient error diffusion

Victor Ostromoukhov, "A Simple and Efficient Error-Diffusion Algorithm",
SIGGRAPH 2001. Error diffusion with three neighbours whose weights depend
on the pixel's tone, from a table tuned so that flat areas of every gray
come out as even patterns, without the lines and lattices Floyd–Steinberg
draws at some grays. What it shares with the other methods by tone (the
tone, several levels, color, palettes, cells, gamma, the scan):
[README.md](README.md).

| Where | Name |
|---|---|
| The library | `withDiffusion ostromoukhov` (`Puregrain.Dither`, the facade) |
| The command-line tool | `--kernel ostromoukhov` |
| puregrain lab | "Ostromoukhov", under "Weights by tone" in the error diffusion's menu |

## The method

- **Three neighbours instead of Floyd–Steinberg's four:** right, down-left
  and down (the paper's d10, d−11 and d01). "Two coefficients would be
  even better; unfortunately, we did not find satisfactory solutions."
- **One set of weights per input level,** 256 sets, symmetric: level *i*
  uses the weights of level 255 − *i*, so the table lists levels 0 to 127.
  The sets were optimized on large uniform patches for a spectrum close to
  blue noise, at a few key levels, with the levels between them linearly
  interpolated.
- **A serpentine path:** "we use a serpentine processing path". puregrain
  always scans so with it.
- **The threshold stays fixed,** in the middle; the error goes on as with
  any kernel, the three parts summing to it.

## The table: the author's code, not the paper's

Two versions are published, and they differ:

| | Key levels | Where they differ |
|---|---|---|
| The paper's Appendix I | 0, 1, 2, 3, 4, 10, 22, **32**, 64, 72, 77, 85, 95, 107, 127 | 32 = 20/10/19, 64 = 11/10/0 |
| The author's C code, `varcoeffED.c`, "version 1 (August 2001), as described in the article" | the same, with **36** in place of 32 | 36 = 5/3/3, 64 = 1/1/0 |

So rows 23 to 71 differ, by up to 0.145 in one weight. Both are each an
exact linear interpolation of their 15 key levels, and both are symmetric.
libdither uses the code's table, dithr the paper's.

**puregrain uses the author's code's table** (decided 2026-11-27): where
the two differ visibly, around grays 26 to 34, the paper's puts its dots
in horizontal rows (at 34, a V-shaped artifact), and the code's scatters
them; elsewhere they look alike. Measured on flat patches (as below), the
direction measure at 34 drops from 8.3 to 1.6 dB, at 28 from 4.2 to 1.4;
no gray goes the other way.

The library holds the table as the code prints it, four integers per
level: right, down-left, down, and their sum, which divides them
(`Puregrain.Internal.Ostromoukhov`, generated from `varcoeffED.c`). Its
tests check the sums, the 15 key levels, every row on the line between
them, and the mirror to 256 rows. The 256 rows of weights are built once
per run, and dropped with it.

Left out of the author's code: it writes black wherever the input is 0,
even where the threshold chose white, after passing on the error of white.
That isn't in the paper, and has no counterpart at 255; puregrain treats
0 like every other value.

## Measured

`scripts/measure-weights-by-tone.mjs` (2026-11-28) dithers a flat patch of
every gray from 1 to 254 through the command-line tool, 320 × 320, and
judges its inner 256 × 256 by its Fourier spectrum, as the paper judged
its table:

- *low*: the share of the pattern's power below half its principal
  frequency: clumps, worms and lines; lower is better;
- *direction*: how much the pattern prefers some directions, in dB; a
  random pattern gives about 0, lines and lattices more. It can't tell a
  fine, even lattice from a flaw, so it's read with the pictures.

| Method | low, median | low, 90% of grays below | direction, median |
|---|---:|---:|---:|
| Floyd–Steinberg, serpentine, 2 levels | 1.20% | 3.51% | 2.3 dB |
| Ostromoukhov, 2 levels | 1.04% | 2.65% | 2.0 dB |
| Ostromoukhov, 5 levels | 1.06% | 2.65% | 2.0 dB |

At the paper's key levels, where Floyd–Steinberg is worst, its direction
measure is 8.5 dB at gray 1, 6.5 at 4 and 8.9 at 64; Ostromoukhov's 2.2,
1.2 and 2.1. At 85, a third, both make a lattice (15.6 and 16.2 dB). With 5
levels, Ostromoukhov measures as in black and white: between two levels,
its patterns are the black-and-white ones, scaled down.

*Seen here,* on the [gray test composite](../test-images.md) at 512 ×
512, against Floyd–Steinberg with serpentine scanning:

- **Flat dark grays** (the sphere's background): Floyd–Steinberg lays a
  regular lattice of dots in rows; Ostromoukhov's texture is even and
  irregular. It's the paper's own example, gray 64.
- **Near white and near black** (where a ramp or the sphere's highlight
  begins): Floyd–Steinberg's first dots line up in rows and diagonals;
  Ostromoukhov's are scattered.
- **Mid-tones** on [`gray:vramp`](../test-images.md#grayvramp):
  Ostromoukhov shows short vertical bars where Floyd–Steinberg makes a
  checkerboard. These are the "visual anomalies" in the mid-tones that
  Zhou and Fang's threshold modulation was made for
  ([zhou-fang.md](zhou-fang.md)).
- **Photos:** with 5 levels, the differences are hard to see: a photo's
  tones change every few pixels, so no pattern has room to form.

## Cost

×1.12 to ×1.23 of Floyd–Steinberg's time from 256² up, about 0.24 µs
more per pixel at 1024²: three neighbours, one fewer, but each looks its
weight up by the pixel's tone. Cheaper than Atkinson (×1.35 to ×1.49) and
JJN (×2.0 to ×2.35); its time grows with the pixel count. Measured
2026-11-28 ([benchmarks](../benchmarks-dithering.md)). The kernels pay
nothing for it: at 1024², within 3% of the code before methods by tone.

## Sources

- V. Ostromoukhov, "A Simple and Efficient Error-Diffusion Algorithm",
  SIGGRAPH 2001: https://perso.liris.cnrs.fr/ostrom/publications/pdf/SIGGRAPH01_varcoeffED.pdf
- The author's C code and sample images:
  http://www.iro.umontreal.ca/~ostrom/varcoeffED/varcoeffED.tar
- libdither, which uses the code's table: https://github.com/robertkist/libdither
- dithr, which uses the paper's: https://docs.rs/crate/dithr/0.3.0
