# MSX1

The MSX1 (a standard of 1983, built by many makers, from Sony and
Panasonic to Philips) has a bitmap screen, SCREEN 2 in MSX BASIC, of
256×192 pixels in cells of **8×1**: each row of 8 pixels has two of the
machine's 15 colors, any two, a *foreground*, the color of the 1 bits,
and a *background*, the color of the 0 bits. So colors may change from
one pixel row to the next, but only every 8 pixels across: where colors
meet at a vertical edge, the 8-pixel steps show.

The same video chip, Texas Instruments' TMS9918A and its family, drives
the ColecoVision, Sega's SG-1000 and the TI-99/4A, whose bitmap screens
follow the same rules; puregrain writes only the MSX's file.

How dithering to cells works in general, and which mode suits which
picture: [README.md](README.md).

## Quick start

```bash
# ordered dithering inside the cells: the look of the time
npm run dither-cli -- picture.png screen.png --machine msx1-screen2 --bayer 2

# the same with the 4×4 map, for smoother tones
npm run dither-cli -- picture.png screen.png --machine msx1-screen2 --bayer 4

# error diffusion inside the cells, for photos with fine detail
npm run dither-cli -- picture.png screen.png --machine msx1-screen2 --kernel atkinson

# the MSX's own file, for MSX Disk BASIC's BLOAD
npm run dither-cli -- picture.png screen.sc2 --machine msx1-screen2 --bayer 2
```

The `.sc2` file needs a picture of exactly 256×192 (see
[Size](README.md#size)). In the library, the module is
`Puregrain.Machine.Msx`, imported as `Msx`: `Msx.screen2` is the screen
mode for `Puregrain.Cells`, and `Msx.toSc2` writes the file.

```purescript
case bayer 2 of
  Just m -> Msx.toSc2 (ditherCells noDiffusion (orderedInCell m) Msx.screen2 picture)
  Nothing -> Left "no 2 × 2 Bayer map"   -- not reached: 2 is a power of 2
```

## Which mode

As on the other machines (see [which mode for which
picture](README.md#which-mode-for-which-picture)): `--bayer 2` for the
look of the time, `--bayer 4` for smooth shading, `--kernel atkinson`
for photos with fine detail. Measured on the test composite and the
sample picture at 256×192, after blurring as the eye blends at a
distance (2026-12-05):

- **The three Bayer maps keep the tones equally well** (within 0.5 ΔE
  of each other on both). On the Spectrum, the 2×2 map keeps them less
  well than the 4×4 (13.9 against 11.9 on the composite); here each row
  of 8 pixels has its own two colors, which makes up for the 2×2 map's
  fewer tones. So `--bayer 2` costs nothing on the MSX, and `--bayer 4`
  only changes the pattern.
- **Atkinson keeps them about as well,** a little better in light.
- **Floyd–Steinberg streaks much more than on the other machines:** 31.7
  against 25.8 for the Bayer maps on the composite, with long
  horizontal streaks of extreme pixels. A cell of one row can use up
  even less of an error that points away from its two colors, so the
  error runs on along the row. Avoid it here, the hybrid with a Bayer
  map included (31.8).

Keep `--gamma off`, the default, as on the other machines.

## Colors

| Code | Color | Value |
|---:|---|---|
| 1 | black | `#000000` |
| 2 | medium green | `#40B74A` |
| 3 | light green | `#75CF7E` |
| 4 | dark blue | `#5956D7` |
| 5 | light blue | `#8077EF` |
| 6 | dark red | `#B85F51` |
| 7 | cyan | `#66DBEE` |
| 8 | medium red | `#D9665A` |
| 9 | light red | `#FD8A7E` |
| 10 | dark yellow | `#CCC360` |
| 11 | light yellow | `#DED088` |
| 12 | dark green | `#3BA142` |
| 13 | magenta | `#B667B4` |
| 14 | gray | `#CCCCCC` |
| 15 | white | `#FFFFFF` |

Code 0 is transparent: there the backdrop shows, the color that also
fills the border. A picture uses codes 1 to 15 only.

The MSX1 has no official RGB values. The video chip puts out analog
signals (the Japanese machines' TMS9918A a composite video signal, the
European TMS9929A color differences for an encoder of the maker's
choice), and Texas Instruments' manual gives only their voltages. So the
emulators and viewers differ, in two families:

- **about half saturation:** WebMSX and RECOIL by default, openMSX for
  most machines (European ones, with an encoder);
- **full saturation:** openMSX for the Japanese machines with a
  TMS9918A. MAME lies between, computed from the manual's voltages.

These are WebMSX's default, its palette "V9928", which it credits to
Fabio R. Schmidlin: of the half-saturation family, what the common
viewers show, and with neutral black, gray and white, so gray pictures
dither among true grays. Chosen by eye (2026-12-05) on the sample
picture dithered with three sets: V9928 neutral, MAME vivid, openMSX's
full saturation turning greens dirty and the grays tinted.

They're also a palette of their own, for colors without the cells:
`msx1` in the library, `--palette msx1` on the command line. In the
library, `Msx.screen2With` builds the screen mode from 15 colors of your
choice, such as MAME's, `Msx.mamePalette`:

```purescript
mode = Msx.screen2With Msx.mamePalette   -- Right, for 15 colors
```

The `.sc2` file holds color codes, not colors, so it's the same with
either; each emulator shows it in its own palette.

## The cells

Every pair of two colors and every single color: 105 pairs and 15 single
colors, **120 cells**, the candidates for each cell (`Msx.screen2Cells`).

- **Foreground and background:** the foreground is the darker color, the
  background the lighter, by luma, 0.299 R + 0.587 G + 0.114 B, since the
  MSX's color codes aren't in order of brightness; on equal luma, the
  lower code. A single-color cell has foreground = background.
- **Order:** the 15 single colors first, by code, then the pairs by the
  distance between their two colors, nearest first; at equal distances,
  by foreground, then by background. On a tie the earlier wins, so a cell
  that several candidates fit equally well gets the narrowest, the
  calmest. A picture made only of valid cells comes back unchanged.
- **With ordered dithering,** the foreground is the pattern's base: a cell
  is foreground, with background dots added as a pixel nears the
  background.

## The screen file: .sc2

An `.sc2` file is the video memory as MSX Disk BASIC's `BSAVE` saves it,
with `BSAVE "PIC.SC2",&H0,&H37FF,S`: a 7-byte header, then the video
memory from 0 to `37FF`, **14,343 bytes** in all.

| Offset | Bytes | Content |
|---:|---:|---|
| 0 | 1 | `FE`, a binary file |
| 1 | 2 | the start address, 0, low byte first |
| 3 | 2 | the end address, `37FF`, included |
| 5 | 2 | the run address, 0 |
| 7 | 14,336 | the video memory, `0000` to `37FF` |

The video memory, as MSX BASIC's SCREEN 2 sets it up:

| Address | Bytes | Content |
|---|---:|---|
| `0000`–`17FF` | 6144 | the patterns: each cell's 8 pixels, one bit each, 1 for the foreground |
| `1800`–`1AFF` | 768 | the names: 0 to 255, three times |
| `1B00`–`1B7F` | 128 | the sprites' attributes: 209, 0, 0, 0 for each of the 32 |
| `1B80`–`1FFF` | | zeros |
| `2000`–`37FF` | 6144 | the colors, one byte per cell: foreground × 16 + background |

- **The patterns and the colors** are laid out alike, the screen in three
  thirds of 64 rows. With integer division, the byte of the cell holding
  the pixel at (x, y) is

  ```
  2048 × (y / 64) + 256 × ((y mod 64) / 8) + 8 × (x / 8) + y mod 8
  ```

  from `0000` for its pattern and from `2000` for its colors; the pixel's
  bit is 7 − x mod 8, the leftmost pixel in the highest bit. A
  single-color cell has all its bits 0.
- **The names** say which of its third's 256 patterns each block of 8×8
  pixels shows. SCREEN 2 numbers them 0 to 255 in each third, which makes
  the patterns a plain bitmap, third by third; the file keeps that.
- **The sprites** are off the screen, at the height SCREEN 2 gives them
  (209), so a program can still put sprites over the picture. Not 208,
  which would switch off every sprite after it.
- **`1B80` to `1FFF`** stay zero: an MSX2 keeps a palette there, which
  some viewers read when it's there.

### Loading it

On an MSX1 with a disk drive, or in an emulator with the file on its
disk, type

```
10 COLOR 15,1,1:SCREEN 2:BLOAD "PIC.SC2",S
20 GOTO 20
RUN
```

`,S` loads the file into the video memory; `COLOR 15,1,1` makes the
border black, and `GOTO 20` keeps the picture on the screen (CTRL+STOP
ends it). **Keep the space after `BLOAD`:** without it, the file wasn't
loaded. `BLOAD …,S` works only from a disk, not from a tape.

- **In the browser,** [WebMSX](https://webmsx.org/): choose an MSX1
  (`https://webmsx.org/?MACHINE=MSX1E`, or `MSX1J` for a Japanese one),
  drop the file onto it, which puts it on drive A, and type the program
  above. Its default palette is the one above, so it shows the PNG's
  colors.
- **Viewers:** RECOIL's open `.sc2` files ([in the
  browser](https://recoil.sourceforge.net/web.html), as apps, and as
  plugins for image viewers), in RECOIL's own MSX1 palette, also of the
  half-saturation family.

## Sources

The values and layouts here were checked against these sources, not
recalled, and the file by loading a test file and a dithered picture in
WebMSX (2026-12-05), whose colors, sampled from the screen, were the ones
above exactly.

- **The screen and the colors' voltages:** Texas Instruments,
  *TMS9918A/TMS9928A/TMS9929A Video Display Processors Data Manual*
  (November 1982), from
  [applefritter](https://git.applefritter.com/Apple-1-Tools/apple1-videocard-lib/raw/branch/main/docs/TMS9918A_TMS9928A_TMS9929A_Video_Display_Processors_Data_Manual_Nov82.pdf):
  Graphics II mode (pages 2-17 to 2-20), the backdrop (2-16), Table 2-3
  (2-17).
- **SCREEN 2's video memory, the sprites' height:** *The MSX Red Book*
  (Avalon Software, 1985), the
  [transcription by gseidler](https://github.com/gseidler/The-MSX-Red-Book):
  "Graphics Mode", `GRPNAM` to `GRPPAT`, `INIGRP`, `CLRSPR`.
- **The file:** RECOIL's decoder (7.0.0, `DecodeSc2`, `DecodeSc2Sc4`,
  `GetMsxHeader`, `IsMsxPalette`, on
  [GitHub](https://github.com/pfusik/recoil)); `file`'s magic database,
  [Magdir/msx](https://github.com/file/file/blob/master/magic/Magdir/msx);
  msx.org's [BLOAD](https://www.msx.org/wiki/BLOAD) and
  [BSAVE](https://www.msx.org/wiki/BSAVE); the [MSX2 Technical
  Handbook](https://konamiman.github.io/MSX2-Technical-Handbook/md/Chapter2.html),
  section 2.5 (`,S` only with disks).
- **Colors:** WebMSX's
  [ColorCache.js](https://github.com/ppeccin/WebMSX/blob/master/src/main/msx/video/ColorCache.js)
  (stored as `0xAABBGGRR`); MAME's
  [tms9928a.cpp](https://github.com/mamedev/mame/blob/master/src/devices/video/tms9928a.cpp)
  ("New palette (R. Nabet)"); openMSX's
  [VDP.cc](https://github.com/openMSX/openMSX/blob/master/src/video/VDP.cc)
  (`getMSX1Palette`); RECOIL's `SetMsx1Palette`.
