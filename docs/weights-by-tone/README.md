# Weights by tone

A kernel spreads each pixel's error with the same weights everywhere. The
methods on these pages spread it with weights that depend on the pixel's
**tone**, one set of weights per gray, tuned so that flat areas of every
gray come out as even patterns, without the lines, lattices and worms
that a fixed kernel draws at some grays.

This page describes what these methods share. Each has a page of its own:

| Method | Neighbours | On the command line | In puregrain lab | Page |
|---|---|---|---|---|
| Ostromoukhov (2001) | 3: right, down-left, down | `--kernel ostromoukhov` | "Ostromoukhov", under "Weights by tone" | [ostromoukhov.md](ostromoukhov.md) |
| Zhou–Fang (2003) | the same 3, with weights of its own and a threshold raised by noise | `--kernel zhou-fang` | "Zhou-Fang", under "Weights by tone" | [zhou-fang.md](zhou-fang.md) |

In the library, a method by tone is a `Diffusion`, set with
`withDiffusion` (`Puregrain.Dither`, also in the `Puregrain` facade); a
kernel becomes one with `fixedKernel`, and `withKernel k` is
`withDiffusion (fixedKernel k)`.

## The tone

A method's table gives one row of weights for each tone from 0 to 255. Row
*i* was tuned for one pattern: a flat area where a share of *i* / 255 of
the dots are the upper color.

- **The tone comes from the pixel's original value,** before any error is
  added to it: in a flat area only that value stays the same from pixel to
  pixel, and it's what the tables were tuned by (the authors' code does
  the same).
- **With black and white, the tone is the value itself.**
- **With more levels, the tone is where the value lies between the two
  levels around it,** scaled to 0..255: (v − lo) × 255 / (hi − lo). With
  4 levels (0, 85, 170, 255), a flat 43 lies about halfway between 0 and
  85 and comes out as about half dots of 85 on 0: a 50% pattern, so it
  takes the 50% row, 129, not row 43, tuned for 17%. Between two levels,
  error diffusion is then its black-and-white self scaled down, dot for
  dot: puregrain's tests check that 4 levels at *v* give black and white
  at 3*v*, in the library and through the command-line tool. Chosen by the value instead, the
  rows are untuned for the pattern: the tones survive, but at some grays
  the patterns turn into stripes.
- **Each channel has its own tone,** from its own value: a color is
  dithered as its three channels would be, each on its own, and the same
  table serves them all.
- **With a palette, the tone is the mean of the pixel's three
  channels,** the same in every channel: a palette's colors have no order
  for a value to lie between, and it decides on the whole pixel, so the
  whole pixel gets one set of weights. That's puregrain's own extension:
  the sources treat gray only. Per channel, the value itself was tried
  first and failed (2026-11-29): with `bw`, whose grays can't use up the
  error's color part, different weights per channel let that growing
  color part leak into the gray part that decides, and the sample picture
  broke into long runs of black and white.
- **In a machine's cells, the tone is the pixel's share of the way from
  the cell's first color to its second,** the same in every channel: the
  cell mixes the two colors as a whole.
- **Under a gamma, the tone is measured in light,** as the error is:
  light *L* gives *L* / 255 of the upper color's dots, the pattern that
  row was tuned for.
- **A tone that isn't a whole number is rounded to the nearest row.** A
  slow ramp shows no seam where the row changes (measured with the row
  rounded and with the weights interpolated between rows).

## The scan

The methods by tone always scan serpentine, as they're defined: their
tables were tuned so. The library forces it whatever `withScan` says; the
command-line tool accepts `--serpentine` with them, which changes nothing,
and its report line names the scan; puregrain lab shows its serpentine
switch on and disabled.
