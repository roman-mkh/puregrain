# Zhou–Fang: error diffusion with threshold modulation

Bingfeng Zhou and Xifeng Fang, SIGGRAPH 2003. Ostromoukhov's method with
weights of its own and a threshold raised by noise, whose strength
depends on the tone: the noise breaks up the regular patterns
Ostromoukhov's method still shows in the mid-tones, for a little more
grain. What it shares with the other methods by tone (the tone, several
levels, color, palettes, cells, gamma, the scan): [README.md](README.md).

| Where | Name |
|---|---|
| The library | `withDiffusion zhouFang` (`Puregrain.Dither`, the facade) |
| The command-line tool | `--kernel zhou-fang` |
| puregrain lab | "Zhou-Fang", under "Weights by tone" in the error diffusion's menu, after "Ostromoukhov" |

## The method

Bingfeng Zhou and Xifeng Fang, "Improving Mid-tone Quality of
Variable-Coefficient Error Diffusion Using Threshold Modulation",
SIGGRAPH 2003 (ACM Transactions on Graphics 22(3), 437–444).

It builds on Ostromoukhov's variable-coefficient error diffusion
(SIGGRAPH 2001) and changes two things:

- **New weights.** The same three neighbours (right, down-left, down),
  with one set of weights per input level, found again by optimization
  in the presence of the threshold modulation below. Symmetric:
  level *i* uses the weights of level 255 − *i*.
- **A random threshold.** The fixed threshold becomes

  t(*i*) = 128 + (rand(*x*, *y*) mod 128) · *m*(*i*)

  where *i* is the pixel's input level and *m*(*i*), from 0 to 1, the
  modulation strength for that level. The threshold only rises, from 128
  upwards. The noise breaks up the regular patterns that Ostromoukhov's
  method still shows in the mid-tones.

The scan is serpentine, and the weights and the strength between the
key levels are linearly interpolated.

## Sources

- The paper: [SIGGRAPH history entry](https://history.siggraph.org/?p=115885).
  The authors posted a later revision ("Revision 44-finalized-7",
  June 2003) on their page, preserved by the Wayback Machine:
  [TMErrorD.pdf](https://web.archive.org/web/20031202082001/http://pccms.pku.edu.cn:80/~cczbf/TMErrorD/TMErrorD.pdf).
  Its tables are the same as in the April revision.
- The authors' page, from 2003, with the paper, the talk's slides and
  "its algorithm implementation" (`tmed.zip`, never archived):
  [pccms.pku.edu.cn/~cczbf/TMErrorD/](https://web.archive.org/web/20030618053525/http://pccms.pku.edu.cn:80/~cczbf/TMErrorD/).
- **The authors' code:** [github.com/cczbf/TMED](https://github.com/cczbf/TMED),
  file `tmed.cpp`, uploaded in 2017 by the account `cczbf`, Bingfeng
  Zhou's handle (his address was cczbf@pku.edu.cn). The source is dated
  2003-04-25 and names both authors.
- [libdither](https://github.com/robertkist/libdither), a C library
  with "Zhou Fang variable error diffusion": its weights and strengths
  are the authors' code's, all 128 of each.

## Which values puregrain uses: the authors' code

The paper prints its weights at 18 key levels (Table 1) and its
strengths at 9 (Table 2), to be interpolated in between. The authors'
code differs from its own paper in three places:

| | The paper | The authors' code |
| --- | --- | --- |
| Key levels of the weights | 0–4, 10, 22, 32, 44, 64, 72, 77, 85, 95, 102, 107, 112, 127 | the same, and **40** (45959/24089/29950) |
| Weights at 102 | 35464/35049/29485 | **35132/36059/28807** (the same sum) |
| Strength from 64 to 85 | rises evenly from 0.50 to 1.00 | reaches **1.00 at 80** and stays there |

Measured, the two give results that can't be told apart: flat gray
patches in black and white, every level, judged by their Fourier
spectra (low-frequency power and direction) and by eye. On the 84 levels
where the values differ, only one, 80, differs noticeably in
low-frequency power (4.4% for the paper, 4.9% for the code).

**puregrain uses the authors' code's values** (decided 2026-11-28):

- the code is what the authors ran, all 128 rows as used, where the
  paper prints only the key levels;
- libdither uses the same values, so puregrain's Zhou–Fang can be
  compared with the implementation people already use;
- Ostromoukhov's method in puregrain uses its author's code's table too
  (there because it looks better; here the two look alike).

## In puregrain

**The threshold.** The paper raises a black-and-white threshold, 128,
by (noise mod 128) × m(tone). puregrain raises the cut between two levels
by the same amount as a share of their interval: noise × m(tone) / 255 of
it, so below one half.

- **Black and white** (a threshold of 128): 128 + noise × m(tone), the
  paper's Eq. 1 exactly. With `--threshold T`, from T.
- **Several levels:** the cut between the two levels around the value,
  their midpoint, raised by that share of their interval. Between two
  levels, Zhou–Fang is then its black-and-white self scaled down, dot for
  dot, as the tone makes Ostromoukhov's (puregrain's tests check that 3
  levels at *v* give black and white at 2*v*, in the library and through
  the command-line tool).
- **Color, per channel** (`--levels` on color): each channel's cut is
  raised by its own strength, from its own tone; the noise is the same in
  the three channels, so it shows as brightness rather than hue.
- **A machine's cells:** the cut between the cell's two colors, halfway
  along the line from one to the other, moved toward the second.
- **A palette** has no threshold to raise: the nearest color in three
  dimensions isn't decided by a cut. Zhou–Fang with a palette diffuses
  with its weights alone, without its noise.
- **Not with a Bayer map:** the map sets the threshold already, so the
  noise would be ignored, and the result would be Zhou–Fang's weights
  without its noise under Zhou–Fang's name. The command-line tool rejects
  `--kernel zhou-fang` with `--bayer`, pointing to `--kernel
  ostromoukhov` for ordered dithering with weights by tone; puregrain lab
  turns the Bayer map off when Zhou-Fang is chosen and doesn't offer it
  while it is. The library ignores the raise in `ordered`,
  `orderedInCell`, palettes and quantizers of one's own.
- **Under a gamma,** the raise is added in light, as the cut lies there.

**The noise** is a hash of the pixel's position in the image (x, y), from
0 to 127 like the paper's rand() mod 128, with a fixed seed: the same
picture dithers alike every time, on every engine, streamed or in
memory, and in an animation's frames the noise stands still. The paper
lets any generator make it (its footnote 3); the authors' code uses C's
`rand()` after `srand(0)`, in scan order, so no implementation's exact
output can be matched anyway, libdither's included. The hash is
MurmurHash3's 32-bit finalizer over the position and the seed, its
multiplications built from 16-bit halves, since PureScript's integer
product loses bits above 2^53; its low 7 bits are the noise. A changed
hash would change every Zhou–Fang picture, so puregrain's tests pin it.

**What puregrain doesn't copy from the authors' code:** its integer
arithmetic (the remainder of the error given to the pixel below), and
its threshold of 127 where the strength is 0, which only decides exact
ties. puregrain computes with the same numbers as for every other method.

## Measured

`scripts/measure-weights-by-tone.mjs` (2026-11-29) dithers a flat patch of
every gray from 1 to 254 through the command-line tool and judges it by
its Fourier spectrum, as for Ostromoukhov's method
([ostromoukhov.md](ostromoukhov.md#measured), where the two measures are
explained): *low*, the share of the power at low frequencies (clumps,
worms, grain; lower is better), and *direction*, how much the pattern
prefers some directions (lines and lattices; about 0 dB for a random
pattern).

| Method | low, median | low, 90% of grays below | direction, median | direction, 90% of grays below |
|---|---:|---:|---:|---:|
| Floyd–Steinberg, serpentine, 2 levels | 1.20% | 3.51% | 2.3 dB | 6.2 dB |
| Ostromoukhov, 2 levels | 1.04% | 2.65% | 2.0 dB | 6.7 dB |
| Zhou–Fang, 2 levels | 1.68% | 8.02% | 0.2 dB | 0.3 dB |
| Zhou–Fang, 5 levels | 1.95% | 8.18% | 0.1 dB | 0.3 dB |

**The trade the paper makes on purpose:** the noise removes every
regular pattern (direction 0.2 dB in the median, and no gray above
0.3 dB for 90% of them, where Ostromoukhov's reach 6.7 dB), and adds
grain, power at low frequencies, most where the strength is highest: at
gray 85, 5.0% against Ostromoukhov's 0.07%, and at 127, 12.2% against
0.29%. With 5 levels, Zhou–Fang measures as in black and white: between
two levels, its patterns are the black-and-white ones, scaled down.

*Seen here,* on the [gray test composite](../test-images.md) at 512 ×
512 and on flat patches, against Ostromoukhov's method and
Floyd–Steinberg with serpentine scanning:

- **Mid-tones** (gray 85 to 170, on
  [`gray:vramp`](../test-images.md#grayvramp) and in flat patches):
  Floyd–Steinberg lays a checkerboard and Ostromoukhov short vertical
  bars; at a third (gray 85) both lay a regular lattice. Zhou–Fang lays
  an irregular maze, without a direction, and coarser.
- **Flat dark grays** (the sphere's background): Floyd–Steinberg's
  lattice, Ostromoukhov's dots in short diagonal runs, Zhou–Fang's the
  most irregular.
- **Near black and near white:** Zhou–Fang looks like Ostromoukhov's
  method; its strength is low there.
- **Photos:** in black and white, Zhou–Fang looks like Ostromoukhov's
  method, a little grainier in flat areas.

Which to choose: Ostromoukhov's method for the finest patterns,
Zhou–Fang's where regular patterns would show, in large flat mid-gray
areas.

## Cost

×1.24 to ×1.34 of Floyd–Steinberg's time from 256² up, and ×1.06 to
×1.12 of Ostromoukhov's: at 1024², about 0.14 µs more per pixel than
Ostromoukhov's, for the hash, the strength and the raised decision.
Cheaper than Atkinson (×1.40 to ×1.49) and JJN (×2.2 to ×2.5); its time
grows with the pixel count. Measured 2026-11-29
([benchmarks](../benchmarks-dithering.md)).
