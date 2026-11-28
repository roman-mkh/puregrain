# Zhou–Fang: error diffusion with threshold modulation

**Status:** planned for puregrain 0.4.0, in the "Weights by tone" family,
next to Ostromoukhov's method. This page records the method, its sources,
and which of its published values puregrain uses and why. How puregrain
implements it is added once it exists.

Its names (decided 2026-11-28): `zhouFang` in the library, a value of
`Diffusion` like `ostromoukhov`; `--kernel zhou-fang` in the command-line
tool; "Zhou-Fang" in puregrain lab, in the kernel menu's "Weights by
tone" group, after "Ostromoukhov".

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

## What the method trades

Measured against Ostromoukhov's method (the same flat patches, black and
white): the noise removes the regular patterns completely (direction
0.1 dB in the median against 2.0 dB), but adds grain, more power at low
frequencies (1.7% in the median against 1.0%, and 8% against 2.7% at the
level below which 90% of the levels lie). The paper makes this trade on
purpose: structure the eye picks out is replaced by fine noise.
