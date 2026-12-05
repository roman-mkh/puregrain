# MSX1 screens: the spec (branch `msx1`)

Step 2 of the road to 1.0 (TODO.md, "Before 1.0"): the MSX1's SCREEN 2
as a machine screen, the lighter of the two real cases for the cells
API before it's frozen (8 × 1 cells, two colors each, 15 fixed colors).
The same video chip, Texas Instruments' TMS9918A family, drives the
ColecoVision, the SG-1000, the TI-99/4A and others; their files aren't
part of this work.

This file holds the findings and decisions while the work is on the
branch; at the end they move into the user docs (a page
`docs/machine-screens/msx.md`, say), CLAUDE.md and the CHANGELOG, and
this file is deleted, kept in git history like the earlier specs.

Status: **step 0** (2026-12-04/05): the screen, the file and the colors
from the sources, a test file, checked in WebMSX; the palette decided
(D1). **Phase 1** (2026-12-05): `Puregrain.Machine.Msx` (`screen2`,
`screen2With`, `mamePalette`) and the preset `msx1`. **Phase 2**
(2026-12-05): `toSc2`. **Phase 3** (2026-12-05): the CLI, `--machine
msx1-screen2`, `--format sc2`, `--palette msx1`; the tile
`color:msx1-cells`; `check:cli`'s checks 6, 8, 13, 14 and 18 run the
MSX too, and check 21 reads an `.sc2` as RECOIL does (mutation-checked:
swapped nibbles, mirrored bits, a wrong name, a sprite at 208, a byte
short). **Phase 4** (2026-12-05): the lab, v2.12: MSX1 as a
target, its SC2 download, the `msx1` palette; `RunSpec` compares 6 MSX
settings with the CLI, `check:web` the PNG, the `.sc2` and the command
lines in all three engines (mutation-checked: the MAME palette, the
line saying 8×8).

## The screen: Graphics II mode, MSX BASIC's SCREEN 2

From TI's data manual (pages 2-16 to 2-20) and the MSX Red Book
("Graphics Mode"):

- 256 × 192 pixels, in rows of 32 **cells of 8 × 1 pixels**; each cell
  has a pattern byte (its 8 pixels, one bit each) and a color byte.
- **The color byte:** the high nibble is the color of the 1 bits, the
  low nibble the color of the 0 bits (manual: "A 1 bit selects the color
  code (color 1) contained in the most significant 4 bits"; Red Book:
  "The lower four bits … define the colour of all the 0 pixels … The
  upper four bits define the colour of the 1 pixels").
- **The bit order:** the leftmost pixel is the most significant bit. The
  manual says "the first bit … defines the first column", and TI numbers
  bits from the most significant end ("address 0 (AD0) and data 0 (D0)
  are the MSBs", section 4.2.4); RECOIL reads the pixel at x as bit
  `7 − x mod 8`.
- **Codes 1 to 15 are colors, 0 is transparent:** where the picture is
  transparent, the backdrop shows, the color in register 7, which also
  colors the border; with the backdrop transparent too, black. So a
  picture uses codes 1–15 only, and the border isn't part of the picture
  (as on the C64, the viewer chooses it).
- **The screen in thirds:** the name table (768 bytes) holds, per third,
  which of that third's 256 patterns each 8 × 8 block shows. MSX BASIC's
  SCREEN 2 fills it with 0 to 255 three times and leaves it so, which
  makes the pattern and color tables a linear bitmap, third by third.

### The VRAM layout

MSX BASIC's SCREEN 2, from the Red Book (the BIOS's defaults, `GRPCGP`,
`GRPNAM`, `GRPATR`, `GRPCOL`, `GRPPAT`), the same in RECOIL's decoder:

| VRAM | Size | What |
|---|---:|---|
| `0000`–`17FF` | 6144 | pattern table: third × 2048 + block × 8 + row |
| `1800`–`1AFF` | 768 | name table: 0–255, three times |
| `1B00`–`1B7F` | 128 | sprite attributes, 4 bytes × 32 sprites |
| `1B80`–`1FFF` | | unused on the MSX1 |
| `2000`–`37FF` | 6144 | color table, laid out as the pattern table |
| `3800`–`3FFF` | 2048 | sprite patterns |

The byte of the pixel row y, block column bx (bx = x / 8): third
t = y / 64, block = ((y mod 64) / 8) × 32 + bx, offset t × 2048 +
block × 8 + y mod 8, in both tables.

## The file: `.sc2`

A Disk BASIC `BSAVE` file of VRAM, `BSAVE "PIC.SC2",&H0,&H37FF,S`,
loaded with `BLOAD "PIC.SC2",S`. Its layout, from RECOIL's decoder and
`file`'s magic database:

| Offset | Bytes | What |
|---:|---:|---|
| 0 | 1 | `FE`, a binary file |
| 1 | 2 | start address, `0000`, least significant byte first |
| 3 | 2 | end address, `37FF`, inclusive |
| 5 | 2 | run address, `0000` |
| 7 | 14,336 | VRAM `0000`–`37FF` |

**14,343 bytes.** Saved to `3FFF` instead, with the sprite patterns, it's
16,391 bytes; RECOIL takes both, the magic database names only `37FF`
"MSX SC2/GRP raw image". The end is inclusive: RECOIL's minimum size is
7 + `3800`. The Red Book's cassette `BSAVE` writes the three addresses
"LSB first, MSB second", the same words without the `FE`; `,S` (VRAM)
works only with disk files (msx.org's BLOAD and BSAVE pages, the MSX2
Technical Handbook, section 2.5: "No cassette tapes can be used").

What `toSc2` writes outside the picture (phase 2, as the step 0 test
file had it):

- the name table, 0–255 three times, as BASIC leaves it (RECOIL reads
  the pixels through it);
- each sprite's 4 attribute bytes as 209, 0, 0, 0: the vertical position
  as BASIC's SCREEN 2 sets it through `CLRSPR`, "-47 (D1H) to place the
  sprite above the top of the screen" (the Red Book). `CLRSPR` also
  numbers the patterns 0 to 31 and colors the sprites white
  (`FORCLR`), and leaves the horizontal position as it was; with the
  sprites off the screen those don't show, so they're 0. Not 208
  (`D0`), which would hide every sprite after it (the Red Book: "cause
  the VDP to ignore all subsequent blocks"), and so break a program that
  puts sprites over the picture; not zeros, which would put 32
  transparent sprites over the top rows, where the chip shows only 4
  sprites per line.
  RECOIL draws sprites only from 16,391-byte files, which have their
  patterns (`DecodeSc2`), so it shows ours without;
- `1B80`–`1FFF` as zeros: RECOIL reads an MSX2 palette at `1B80` when
  one is there (`IsMsxPalette`) and uses its own MSX1 palette only when
  it isn't.

**The cells carry their colors** (the user, 2026-12-05, over a mode as
`toSc2`'s first argument): the writer tells each pixel's bit by comparing
it with its cell's two colors, and a mode from `screen2With` has colors of
its own. Held in the opaque `Screen2Cell`, next to the codes, they make
`toSc2` take only the dithered result, as `toScr` and `toHiresPrg` do,
and a writer given another mode's colors impossible; `screen2Palette`
reads them, so one function serves every mode. Cells with the same codes
from different palettes aren't equal. The file holds codes, so they give
the same bytes. The name stays `toSc2`, after the file, as `toScr` and
`toTap` are (`toScreen2` was considered: it reads as making the screen,
which `ditherCells … screen2` does); its doc says what `.sc2` stands for.

**Whether MSX1 Disk BASIC (1.0) has `BLOAD …,S`:** msx.org says
"MSX-BASIC 1.0 or higher"; the MSX2 Technical Handbook marks BLOAD and
BSAVE "modified after version 1.0", with `[, S]` in the entry. The
emulator check settled it: it has (below).

## The colors

TI gives the TMS9928A/9929A's colors as voltages, Y, R−Y and B−Y
(Table 2-3, page 2-17, read from the scan; for the TMS9918A only
luminance and a chroma amplitude, without the hue). Black, gray and
white have R−Y = B−Y = .47, so .47 is "no color":

| Code | Color | Y | R−Y | B−Y |
|---:|---|---:|---:|---:|
| 1 | black | 0.00 | .47 | .47 |
| 2 | medium green | .53 | .07 | .20 |
| 3 | light green | .67 | .17 | .27 |
| 4 | dark blue | .40 | .40 | 1.00 |
| 5 | light blue | .53 | .43 | .93 |
| 6 | dark red | .47 | .83 | .30 |
| 7 | cyan | .73 | 0.00 | .70 |
| 8 | medium red | .53 | .93 | .27 |
| 9 | light red | .67 | .93 | .27 |
| 10 | dark yellow | .73 | .57 | .07 |
| 11 | light yellow | .80 | .57 | .17 |
| 12 | dark green | .47 | .13 | .23 |
| 13 | magenta | .53 | .73 | .67 |
| 14 | gray | .80 | .47 | .47 |
| 15 | white | 1.00 | .47 | .47 |

There are no official RGB values: the colors depend on the chip (the
Japanese MSX1s' TMS9918A gives composite video itself; the European
TMS9929A gives Y, R−Y, B−Y to an encoder of the machine's maker), on
the encoder and on the display. The candidates, from the emulators and
viewers (RGB as `#RRGGBB`):

| Code | Color | MAME | openMSX 100% | openMSX 54% | WebMSX V9928 | WebMSX V9918 | RECOIL | Toshiba |
|---:|---|---|---|---|---|---|---|---|
| 1 | black | `#000000` | `#000800` | `#000400` | `#000000` | `#000000` | `#000400` | `#000000` |
| 2 | medium green | `#21C842` | `#00F003` | `#34C040` | `#40B74A` | `#00EB0D` | `#3ABB43` | `#66CC66` |
| 3 | light green | `#5EDC78` | `#35FB46` | `#6BD674` | `#75CF7E` | `#40F350` | `#70D377` | `#88EE88` |
| 4 | dark blue | `#5455ED` | `#424CFF` | `#5358DD` | `#5956D7` | `#4D47FF` | `#5459D7` | `#4444DD` |
| 5 | light blue | `#7D76FC` | `#6E6EFF` | `#7A7AED` | `#8077EF` | `#7966FF` | `#7B7BE8` | `#7777FF` |
| 6 | dark red | `#D4524D` | `#EE4D20` | `#B86148` | `#B85F51` | `#F9452B` | `#B3634B` | `#BB5555` |
| 7 | cyan | `#42EBF5` | `#07FFFF` | `#5AE2EA` | `#66DBEE` | `#12FFFF` | `#61DFE7` | `#77DDDD` |
| 8 | medium red | `#FC5554` | `#FF4D22` | `#DA6851` | `#D9665A` | `#FF452D` | `#D46A53` | `#DD6666` |
| 9 | light red | `#FF7978` | `#FF7146` | `#FE8B74` | `#FD8A7E` | `#FF6950` | `#F88E77` | `#FF7777` |
| 10 | dark yellow | `#D4C154` | `#D3D300` | `#C8C854` | `#CCC360` | `#DECB05` | `#C7C759` | `#CCCC55` |
| 11 | light yellow | `#E6CE80` | `#E5DC3B` | `#DAD57E` | `#DED088` | `#F0D444` | `#D9D481` | `#EEEE88` |
| 12 | dark green | `#21B03B` | `#00D301` | `#30A938` | `#3BA142` | `#00CB0B` | `#36A53B` | `#55AA55` |
| 13 | magenta | `#C95BBA` | `#D94ED2` | `#B468AF` | `#B667B4` | `#E446E2` | `#B06BAE` | `#BB55BB` |
| 14 | gray | `#CCCCCC` | `#C1D4BF` | `#C6D0C5` | `#CCCCCC` | `#CCCCCC` | `#C7D0C5` | `#CCCCCC` |
| 15 | white | `#FFFFFF` | `#F4FFF2` | `#F9FFF8` | `#FFFFFF` | `#FFFFFF` | `#FAFFF8` | `#EEEEEE` |

- **MAME** (`tms9928a.cpp`, "New palette (R. Nabet)"): the manual's
  voltages, .47 as zero, R−Y and B−Y taken as R − Y and B − Y unscaled,
  G from NTSC's luma; light red's R comes out 1.13 and is clipped.
- **openMSX** (`VDP.cc`, `getMSX1Palette`): the same voltages computed at
  run time, with **0.5** as zero, as Pr and Pb (R = Y + 1.402 Pr,
  B = Y + 1.722 Pb), times a saturation: 100% for machines with a
  TMS9918A or TMS9118, 54% for the others ("until someone reports a
  better value"). Computed here with its float32 arithmetic. The 0.5 gives
  black, gray and white a faint green; at 100% several channels clip.
- **WebMSX** (`ColorCache.js`): six palettes "kindly provided" by FRS
  (Fabio R. Schmidlin); the default, "V9928", and "V9918" shown. Stored
  as `0xAABBGGRR` (its `hexValue(b, g, r)`), so medium green `0xff4ab740`
  is `#40B74A`.
- **RECOIL** 7.0.0 (`SetMsx1Palette`, by FRS too): "TMS9928/9929 Palette
  calculated with the standard video convertion formulas, but with the
  saturation set to 50%, to match the output of many European models and
  the Sharp HB-8000".
- **Toshiba:** openMSX's values measured on a Toshiba T7937A, a
  different chip (RGB output), for those machines only.

Compared in CIELAB (mean ΔE over the 15 colors, the largest in
parentheses): openMSX 54%, RECOIL and WebMSX V9928 within 2.8 to 6.3 of
each other (largest 10); MAME 9 to 11 from them; the two at 100%, 6.8
from each other and 21 to 29 from the rest. Mean chroma C\*ab over the 12
colored codes: about 55 to 59 for the 50% group and Toshiba, 66 for
MAME, 87 for the two at 100%.

**Two families, then:** about half saturation, what WebMSX and RECOIL
show by default and openMSX for most machines (European ones, with an
encoder); and full saturation, openMSX's Japanese TMS9918A machines.
MAME lies between.

**Decided (D1, the user, 2026-12-05): WebMSX's "V9928" is the default.**
The sample picture dithered with three sets (`samples/msx1/compare-palettes.png`,
Bayer 4 and Atkinson in cells): V9928 neutral ("reminiscent of Nikon's
neutral colors"), MAME vivid, openMSX at 100% turning greens dirty and
gray; the original's red lies between V9928's and MAME's. MAME's set
stays public in the machine module, not in the facade, with a function
that builds the screen mode from any 15 colors (`screen2With`): every
machine-specific value is public in its machine module and none is
re-exported (the user confirmed the rule, as for the ZX's `screen`,
`normalScreen`, `brightScreen`); only the default, as a per-pixel
preset, joins the facade, like `zxSpectrum` and `c64`.

The reasoning before the decision: **WebMSX's default
"V9928"** — the half-saturation family that the common viewers show
(it's within 5.5 of RECOIL's and 6.3 of openMSX's default), with neutral
black, gray and white (`#000000`, `#CCCCCC`, `#FFFFFF`), so gray pictures
dither among true grays, while RECOIL's and openMSX's carry the 0.5's
tint; and it's what the emulator check shows. Against it: its method
isn't documented (only "the correct RGBs"). Alternatives: MAME's (the
manual's numbers, one documented formula, more saturated); or our own
from the manual (.47 as zero, a stated saturation), as a model with
settings, like Colodore. A comparison of the sample picture dithered
with three of them could help decide, as the C64's test photo did.

## The emulator check

`samples/msx1/TEST.SC2` (gitignored; made by a scratch script, not
committed): 14,343 bytes, each part checks one assumption.
`samples/msx1/TEST-expected.png` is what it should show, with WebMSX's
default colors:

- **the top third:** the 15 colors as bars, codes 1 to 15 from the left;
- **the middle third:** a white "R" on dark blue, which mirrored bits
  (the wrong bit order) would break into 8-pixel pieces, and swapped
  nibbles would turn blue on white;
- **the bottom third:** light red steps, a pixel further right each row;
- **a white diagonal** through all three thirds, unbroken if the thirds
  and the name table are right;
- **a cyan square at the top left** (the file's first cells) and **a
  magenta one at the bottom right** (its last bytes: complete only if the
  end address is inclusive and the file whole).

In WebMSX, an MSX1 (`https://webmsx.org/?MACHINE=MSX1E`, or `MSX1J`):
drop the file on it, so it goes onto drive A, then

```
10 COLOR 15,1,1:SCREEN 2:BLOAD "TEST.SC2",S
20 GOTO 20
RUN
```

(CTRL+STOP ends it; the space after `BLOAD` was needed, without it the
file didn't load.)

**Results (the user, 2026-12-05):**

- **WebMSX, MSX1 (`MSX1E`): the picture as expected,** every part: the
  bars in code order, the "R" whole and white on blue, the diagonal
  unbroken through the thirds, the steps, both corner squares whole. So
  the header, the inclusive end, the layout, the bit order and the
  nibbles are right, and **MSX1 Disk BASIC has `BLOAD …,S`**. The
  screenshot's colors, sampled at the bars and squares, are WebMSX's
  "V9928" values exactly (all 14 and black), so `0xAABBGGRR` was read
  right.
- **RECOIL's web viewer didn't start:** the site's `recoil.js` was
  served as `text/html`, so the browser blocked the module, before any
  file was opened. Its decoder stays a source (above), and the test
  file was decoded as `DecodeSc2Sc4` reads it, 0 pixels different, in
  the script that made it.

## Later decisions (not step 0)

- **Names:** the CLI's machine (`msx1`, or `msx1-screen2` as `c64-hires`
  names its mode), the per-pixel palette preset (`msx15`, like `zx15`,
  or `msx1`), the module (`Puregrain.Machine.Msx`, imported `as Msx`,
  with room for MSX2 modes).
- **The cells' order and their two colors:** as for the other machines,
  single colors first, then pairs nearest first; which color takes the
  1 bits (the darker by luma, as on the C64) only sets an ordered
  pattern's direction and the file's bits.
- **Files:** `.sc2` first. A file that shows itself (a disk image with an
  `AUTOEXEC.BAS`, or a tape, whose `BLOAD` can't reach VRAM) and the
  border (register 7, the viewer's) later, if at all.
- **The recommendation per mode:** measured as for the ZX Spectrum and
  the C64, or by analogy, said so.

## Sources

Read for this step on 2026-12-04, not recalled:

- **TI, TMS9918A/TMS9928A/TMS9929A Video Display Processors Data Manual**
  (November 1982), scan with a text layer, from
  [applefritter](https://git.applefritter.com/Apple-1-Tools/apple1-videocard-lib/raw/branch/main/docs/TMS9918A_TMS9928A_TMS9929A_Video_Display_Processors_Data_Manual_Nov82.pdf):
  Table 2-3 (page 2-17, its doubtful digits checked on the page image),
  Graphics I and II modes (pages 2-17 to 2-20), the backdrop (page 2-16).
- **The MSX Red Book** (Avalon Software, 1985), the
  [transcription by gseidler](https://github.com/gseidler/The-MSX-Red-Book):
  "Graphics Mode", the Workspace Area's `GRPNAM` … `GRPPAT`, `INIGRP`,
  `CLRSPR`, the cassette `BSAVE`/`BLOAD` handlers.
- **RECOIL 7.0.0**, `recoil.fu` on
  [GitHub](https://github.com/pfusik/recoil) (commit `00f742b`,
  2026-11-29): `DecodeSc2`, `DecodeSc2Sc4`, `GetMsxHeader`,
  `IsMsxPalette`, `SetMsx1Palette`.
- **`file`'s magic database,**
  [Magdir/msx](https://github.com/file/file/blob/master/magic/Magdir/msx):
  "MSX raw VRAM dump".
- **msx.org's wiki,** [BLOAD](https://www.msx.org/wiki/BLOAD) and
  [BSAVE](https://www.msx.org/wiki/BSAVE); the
  [MSX2 Technical Handbook](https://konamiman.github.io/MSX2-Technical-Handbook/md/Chapter2.html),
  section 2.5.
- **MAME,** [`src/devices/video/tms9928a.cpp`](https://github.com/mamedev/mame/blob/master/src/devices/video/tms9928a.cpp),
  `set_palette`.
- **openMSX,** [`src/video/VDP.cc`](https://github.com/openMSX/openMSX/blob/master/src/video/VDP.cc)
  (commit `6a5bc49`, 2026-12-04): `TMS9XXXA_ANALOG_OUTPUT`,
  `getMSX1Palette`, the saturation defaults, `TOSHIBA_PALETTE`.
- **WebMSX,** [`src/main/msx/video/ColorCache.js`](https://github.com/ppeccin/WebMSX/blob/master/src/main/msx/video/ColorCache.js)
  (commit `4f4009e`, 2026-03-10), and its
  [README](https://github.com/ppeccin/WebMSX) (machines, `VDP_PALETTE`,
  loading files).
