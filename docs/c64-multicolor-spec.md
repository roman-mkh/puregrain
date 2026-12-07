# C64 multicolor: the spec (branch `c64-multicolor`)

Step 3 of the road to 1.0 (TODO.md, "Before 1.0"): the C64's multicolor
bitmap mode as a machine screen, and with it the cells API made general
before it's frozen. Multicolor is the real case for what `Puregrain.Cells`
lacks: up to 4 colors per cell, one of them shared by the whole screen,
and pixels twice as wide as high. MSX1 (step 2) fit the API unchanged.

This file holds the findings and decisions while the work is on the
branch; at the end they move into the user docs
(`docs/machine-screens/c64.md`), CLAUDE.md and the CHANGELOG, and this
file is deleted, kept in git history like the earlier specs.

Status: **step 0** (2026-12-06): the mode and the files from the
sources, test files for an emulator (checked by the user), the cost of
choosing cells measured in a prototype. **Decided** (the user,
2026-12-06): Q1 as proposed (up to 4 colors, the hull, a second score on
exact ties; to analyze later whether the hull is the right measure); Q2
(a), black by default, the background a setting, no search (start
closed); Q3 (a), the pixel width in the mode, the cells chosen from the
averaged wide pixels; Q4 (a), along the nearest pair; Q6 (b), `CellMode` opaque, so
0.6.0; the viewer swaps the color RAM in machine code; the `.prg`'s
border is the background; `.kla` as well as `.koa`; Q5, the own colors
in pairs `01`, `10`, `11` darker first, unused pairs the background's
code; Q1's score noise-aware, λ = 0.4. **Phase 1** (2026-12-06): the
cells API as decided, findings below. **Phase 2** (2026-12-06): the
machine module, `multicolorScreen`, `toKoala`, `toMulticolorPrg`, below.
Then (2026-12-06, the user's idea): `Puregrain.Machine.C64` split into
`Puregrain.Internal.Machine.C64` (shared), `.Hires` and `.Multicolor`,
which it re-exports, unchanged for users; `at`, `word`, `luma`,
`isGrid` and `sizeOf` shared by the three machines
(`Puregrain.Internal.Machine`); `C64Spec` split likewise. Every output
byte-identical. **Phase 3** (2026-12-06): the CLI, `--machine c64-multicolor`,
`--machine-background` (a C64 color's name or code, the user's choice;
named in the report line when not black), `--format koa` (`.koa` and
`.kla`), `prg` for both C64 screens; the tile `color:c64-multicolor-cells`
in check-cli's checks 6, 14 and 18, check 22 reading the `.koa` and the
`.prg` back, a Koala configuration in `check:npm`. **Phase 4**
(2026-12-07): the lab, v2.13: the targets "Commodore 64, hires" and
"Commodore 64, multicolor" (the user's names), the PRG and KOA
downloads, the screen background under the colors' menu (decision 41 in
`web/ROADMAP.md`: a button with the swatch and the name, opening the 16
as swatches over the page, chosen by the user from four mocked
designs), `--machine-background` in the command line, `on-<name>` in the
downloads' names. **Next:** phase 5, the docs.

## The mode

From C64-Wiki's "Multicolor Bitmap Mode" and RECOIL's decoder
(`GetC64Multicolor`):

- **160 × 200 pixels, each twice as wide as high** ("a Pixel Aspect
  Ratio of 2:1"), shown on the hires mode's 320 × 200: a cell is still 8
  × 8 screen pixels, 4 × 8 multicolor pixels, 40 × 25 cells.
- **Each pixel is a pair of bits,** the leftmost pixel in bits 7–6
  (RECOIL: `content[…] >> (~x & 6) & 3` for the screen pixel x):
  - `00`: the background, register 53281 (`$D021`), one color for the
    whole screen;
  - `01`: the screen memory's high nibble, per cell;
  - `10`: its low nibble, per cell;
  - `11`: the color RAM's low nibble, per cell.

  So a cell has the background and up to 3 colors of its own, all 16
  colors allowed in each ("All 16 colors can be used"; in multicolor
  *character* mode the color RAM's bit 3 switches multicolor on, which
  bitmap mode doesn't do).
- **The bitmap** is laid out as in hires: cell by cell, each cell's 8
  bytes in a row, its top row first.
- **Turned on** by bit 5 of 53265 (`$D011`, BMM) and bit 4 of 53270
  (`$D016`, MCM), with bit 6 of 53265 (ECM) off.
- **The color RAM** is fixed at 55296–56295 (`$D800`–`$DBE7`), 4 bits per
  byte ("The upper nibbles are undefined and are purely random
  values"). Unlike the screen memory, the video chip can't be pointed
  elsewhere: a program must copy the colors there, and the text screen's
  colors live there too.

## The picture file: Koala Painter

Koala Painter's files are the multicolor format most viewers and
converters open. RECOIL (`DecodeKoa`) takes three sizes:

| Size | What |
|---:|---|
| 10,003 | the load address (2 bytes), then the bitmap, the screen memory, the color RAM, the background |
| 10,001 | the same without the load address |
| other | compressed ("GG", an RLE with escape `$FE`) |

The 10,003-byte form (RECOIL's `DecodeIpt`: offsets 2, `0x1F42`, `0x232A`,
`0x2712`):

| Offset | Bytes | What |
|---:|---:|---|
| 0 | 2 | the load address, `$6000`, low byte first: `00 60` |
| 2 | 8000 | the bitmap |
| 8002 | 1000 | the screen memory: pair `01` × 16 + pair `10` |
| 9002 | 1000 | the color RAM: pair `11` |
| 10002 | 1 | the background |

RECOIL doesn't check the load address. FreeImage's Koala plugin, read
separately, has it as its signature (`koala_signature[] = { 0x00, 0x60 }`,
skipped when present) and the same layout after it: the bitmap, the
screen memory (pair 1 `>> 4`, pair 2 `& 0xf`), the color RAM (pair 3),
the background. We'd write the 10,003-byte form, as `.koa`.

## A program that shows the picture: .prg

As the hires `.prg` (`docs/machine-screens/c64.md`): loaded at 2049, a
BASIC viewer, the screen memory at 3072 (`$0C00`), the bitmap at 8192
(`$2000`), 53272 = 56, 14,145 bytes. New: the colors for the color RAM,
at 4096 (`$1000`, RAM for the processor; the video chip sees the
character ROM there, which doesn't matter for data), and the viewer must
put them into the color RAM and the text screen's colors back.

- **The KERNAL can't restore the text screen's colors:** in ROM revision
  3 (901227-03, the common one), clearing a screen line fills the color
  RAM with the background register's color (`$E4DA: LDA $D021 / STA
  ($F3),Y`, called from the line clearer at `$E9FF`), not with the text
  color in 646. So the viewer **swaps** the color RAM with the colors in
  the file, and swaps again at the end: the text screen comes back
  exactly, as the hires viewer leaves it untouched.
- **Two ways to swap,** both in the test files:
  - **BASIC** (`TESTB.PRG`): `FOR I=0 TO 999:T=PEEK(55296+I):POKE
    55296+I,PEEK(4096+I):POKE 4096+I,T:NEXT`, readable, but a few seconds
    each way with the screen blanked (the reason the hires viewer doesn't
    copy anything).
  - **Machine code** (`TESTM.PRG`): a 58-byte routine at 5120 (`$1400`),
    `SYS 5120`, swapping 4 pages of 256 (`$D800`–`$DBFF` with
    `$1000`–`$13FF`; the 24 color RAM bytes past the screen are unused):

    ```
    1400  A2 00     LDX #$00
    1402  BD 00 D8  LDA $D800,X     ; four times, for the pages
    1405  BC 00 10  LDY $1000,X     ; $D8/$10 to $DB/$13
    1408  9D 00 10  STA $1000,X
    140B  98        TYA
    140C  9D 00 D8  STA $D800,X
          …
    1436  E8        INX
    1437  D0 C9     BNE $1402
    1439  60        RTS
    ```

    Checked in a small model of its eight instructions: the first call
    gives the color RAM the picture's colors and the buffer the text
    colors, the second puts them back.
- **The viewer** (`TESTM.PRG`'s; `TESTB.PRG` has the BASIC loop in lines
  20 and 60):

  ```
  10 B=PEEK(53280):C=PEEK(53281):D=PEEK(53265):E=PEEK(53270):M=PEEK(53272)
  20 POKE 53265,D AND 239:SYS 5120
  30 POKE 53280,9:POKE 53281,11:POKE 53272,56:POKE 53270,E OR 16:POKE 53265,D OR 32
  40 POKE 198,0
  50 GET K$:IF K$="" THEN 50
  60 POKE 53265,D AND 239:SYS 5120
  70 POKE 53272,M:POKE 53270,E:POKE 53281,C:POKE 53280,B:POKE 53265,D
  ```

  Line 10 notes the five registers, line 20 blanks the screen and swaps
  the colors in, line 30 sets the border, the background, the memory,
  multicolor and bitmap mode and shows the screen, lines 40 and 50 wait
  for a key, lines 60 and 70 swap the colors back and restore the
  registers. The background is in the BASIC text, as the hires viewer's
  border is.

## The emulator check

`samples/c64mc/` (gitignored; made by a scratch script, not committed):
`TEST.KOA`, `TESTB.PRG`, `TESTM.PRG` and `TEST-expected.png`, what all
three should show (the Koala file decoded as RECOIL decodes it, in
Colodore's colors; the programs hold the same bitmap and colors):

- **background dark grey, border brown** (the power-on colors are blue
  and light blue, so a register not set shows);
- **the first cell cyan, the last purple:** the file's first and last
  bytes of the bitmap and colors;
- **three rows of the 16 colors** in code order, through pair `01`, `10`
  and `11` (each cell's other colors are white, so a pair read from the
  wrong nibble shows white bars);
- **a row of stripes** grey, red, green, blue in every cell: the pairs
  `00` to `11` left to right (reversed if the bit order were);
- **a white "R"** over cell borders, which mirrored bits would break;
- **a white diagonal and light red steps,** one multicolor pixel further
  each row (every bit position), and **a red and green checkerboard** of
  pixels two screen pixels wide;
- **after a key, the text screen as before,** its colors included.

To run: drop `TESTM.PRG` (and `TESTB.PRG`) on [ty64](https://ty64.krissz.hu/)
or [VICE's online version](https://vice.janicek.co/c64), which start
them; on a C64, `LOAD "TESTM.PRG",8` and `RUN`. `TEST.KOA` in RECOIL's
viewer, or any Koala viewer.

**Results (the user, 2026-12-06):**

- **`TESTM.PRG`, the machine-code swap: as expected** on
  [c64online.com](https://c64online.com/) and on ty64, every part: the
  border and the background set, the corners, the three rows of colors
  in code order, the stripes grey, red, green, blue, the "R" whole, the
  diagonal, the steps and the checkerboard. So the pairs, the nibbles,
  the bit order, the layout and the swap routine are right.
- **`TEST.KOA`: as expected** in
  [badcode64's Koala viewer](https://www.badcode64.com/c64tools/kla-viewer.html).
- **`TESTB.PRG`, the BASIC swap: as expected, but slow:** a plain
  screen (blanked, in the border's color, not yet set) for about 40
  seconds on c64online and about 3 minutes on ty64, then the picture. C64
  BASIC reads each number in the text again on every pass. Too slow for
  a viewer: the machine-code swap it is.

## What the cells API lacks

`CellPalette` holds one or two colors; a cell's score is each pixel's
squared distance to the segment between them; `orderedInCell` measures
along that segment; every pixel is one screen pixel; the candidates are a
fixed list. Multicolor needs each of these to change.

### Q1. Up to 4 colors per cell

A cell palette of 1 to 4 colors, scored by each pixel's squared distance
to the **convex hull** of its colors: the point, the segment, the
triangle, the tetrahedron, since dithering can mix any share of them.
For two colors that's today's score exactly. Degenerate sets (three
colors on a line, four in a plane) by the triangles' edges; only `+ − ×
÷` and comparisons, so the same on every engine; with byte colors the
orientation tests are exact.

- **Cost,** measured in a JavaScript prototype (plain loops, the macaw at
  160 × 200): one background, 576 candidates per cell (the background and
  up to 3 of the other 15), **0.6 s**, 1.4 million hull distances (the
  early stops cut 13× of the 18 million possible). PureScript's records
  and closures cost several times that, about the C64 hires cells'
  cost per cell, times four; to measure in phase 1.
- **More than 4** (start closed): rejected for now; no machine needs it,
  and the hull of 5 or more needs another algorithm.
- **Exact ties,** "a picture of valid cells comes back unchanged": for
  pairs the order did it (nearest first). With 3 or 4 colors it can't:
  grey lies on the black–white line, so a cell of black, grey and white
  scores 0 with black and white alone, which, listed first as narrower,
  would dither the grey away. A second score on a tie, each pixel's
  distance to its nearest color (not the hull), keeps it; to decide
  whether it applies to every cell mode or only to sets of 3 and more
  (for pairs it could change today's outputs on exact ties).

**The macaw rendered by these rules** (2026-12-06, a JavaScript
prototype; `samples/c64mc/`): with the hull alone, 996 of 1000 cells
took four colors, and muted areas became confetti (a soft green mixed
from white, yellow, green and grey); blurred, no closer than hires.
**A noise-aware score** fixes it: each pixel's best mix w of the cell's
colors C minimizing |p − Cw|² + λ Σ wᵢ |cᵢ − Cw|², the distance to the
mix plus λ times its noise (for two colors at share s, the noise is
s(1 − s)·|a − b|²); λ = 0 is the hull. Blurred CIELAB ΔE against the
original, as stored / in light (hires for comparison: Bayer 2 11.5 /
20.6, Atkinson 11.9 / 18.2):

| λ | 4-color cells | Bayer 2 | Bayer 4 | Atkinson | Floyd–Steinberg |
|---:|---:|---:|---:|---:|---:|
| 0 | 996 | 15.1 / 21.3 | 14.9 / 21.1 | 15.3 / 16.8 | 12.3 / 18.4 |
| 0.25 | 882 | 13.5 / 14.5 | 13.4 / 14.3 | **11.8 / 12.3** | 13.3 / 16.1 |
| 0.5 | 639 | 17.1 / 17.5 | 16.9 / 17.4 | 14.2 / 15.0 | 17.8 / 19.7 |
| 0.75 | 385 | 20.1 / 20.2 | 20.2 / 20.3 | 18.3 / 18.8 | 22.6 / 23.3 |

0.25 is best for every method but Floyd–Steinberg; larger λ turns the
picture grey, and Floyd–Steinberg blocky (error a narrow cell can't use
builds up, as on the ZX Spectrum). The prototype's search took about 60
s (a small linear system per pixel, candidate and subset of colors),
against 1 s for the hull: an implementation needs a faster way. On the test composite too (2026-12-06), Atkinson: λ 0 19.3 / 19.5, 0.25
18.4 / 18.5, 0.35 18.7 / 18.7, 0.4 18.9 / 18.9, 0.5 19.1 / 19.0; every λ
above 0 calms its pastels and greys. **Decided (the user, 2026-12-06):
λ = 0.4**, nearly as close as 0.25 by the measure (+0.9 on the macaw,
+0.5 on the composite) and nearly as calm as 0.5, the user's pick by
eye.

### Q2. A color shared by the whole screen

Choosing it needs the whole picture before the first band, which
`ditherBands` (one band in memory) can't do. So:

- **In the mode, not in the engine:** the screen mode is built for a
  background (`C64.multicolorScreen 0`, say), so `Puregrain.Cells` needs
  nothing new for it, and streaming still works for a given background.
- **Choosing it:** trying all 16 and keeping the lowest total is
  principled, but took **8.7 s** in the prototype (20 million hull
  distances), likely half a minute in PureScript, on every run. On the
  macaw the best was black, barely ahead of yellow (4.50 against 4.51
  million); the most frequent nearest color, grey, wasn't among the best
  four, so that cheap guess is poor. Options: (a) black by default, the
  background a setting (the library's argument; an option in the CLI and
  the lab); (b) the exhaustive search, slow, as an "auto" choice next to
  (a); (c) a faster search (scoring a sample of the pixels first). A
  proposal: (a) now, (b) or (c) later if pictures show the need.
- **The CLI's name:** not `--background`, which is planned for the color
  under transparent parts (TODO.md); `--machine-background`, or a
  `--machine-palette`-like option.

### Q3. Pixels twice as wide

- **(a) In the mode:** a pixel width (1 by default, 2 here). Each pair of screen pixels is
  averaged into one (in the curve's light under a gamma, as the lab's fit
  mixes), dithered as one, with the kernel's offsets and the threshold
  map's positions in wide pixels (so `--bayer 2` gives patterns of 4 × 2
  screen pixels, as multicolor art has them), and written back twice.
    The CLI, the lab and the files keep 320 × 200, like every other
  screen. The cells are chosen from the averaged wide pixels, the ones
  dithered (decided with (a)).
- **(b) At the caller:** the machine module halves the picture to 160 ×
  200 and doubles the result; the CLI and the lab would each need to do
  it, and a PNG would come out 160 wide unless they double it.

**Decided (the user, 2026-12-06): (a).** It changes `CellMode`, so with Q6.

### Q4. The rules inside a cell of more than two colors

- **`nearestInCell`:** the nearest of the cell's colors (the first on a
  tie). Clear.
- **`orderedInCell`:** a threshold decides between two colors along
  their line; four have no order. Options: (a) **along the nearest pair:**
  the pair of the cell's colors whose segment is nearest to the pixel,
  then today's rule on it; with two colors exactly today's rule, patterns
  of two colors as the period's art has them, but a pixel deep inside a
  3-color mix is moved to the nearest edge (a tone error that pure
  ordered dithering doesn't pass on). (b) **by the mix:** the pixel's
  nearest point in the hull as shares of the cell's colors, the threshold
  picking one by the shares in a fixed order (Yliluoma's idea, a
  "mixing plan"); exact in the mean, patterns of up to four colors, a
  rule needed for degenerate sets. A proposal: (a) in phase 1, measured
  against the blurred original on the test images; (b) if it falls short.
- **The methods by tone** (Ostromoukhov, Zhou–Fang): the tone along the
  same nearest pair, the raise likewise.

### Q5. The cells and the files

- **`MulticolorCell`** (opaque, as `HiresCell`): its own colors as codes,
  for pair `01`, `10` and `11`, and their RGB, as MSX's cells carry
  theirs. Which own color gets which pair changes only the file's bits,
    not the picture: a fixed rule (by luma, darker first, as hires' and
  MSX's foregrounds), unused pairs given the background's code.
  **Decided (the user, 2026-12-06).**
- **The candidates' order** (on a tie the earlier wins): fewer colors
  first, then the narrower (by the colors' spread), as for pairs.

### Q6. `CellMode`, a record or opaque

Q3 adds a field to the public record `CellMode`, which breaks every
record written by hand (`{ size, palette, candidates }`) now, and would
again for any later field. Options: (a) keep the record, add the field;
(b) make it opaque, built by a function and changed by setters, as
`DitherParams` (`Zx.screen # withCandidates fewer` in place of `Zx.screen
{ candidates = fewer }`): breaking once, now, and later fields add
compatibly. Before the freeze, (b) is the safer one; either way it's
breaking, so the release is 0.6.0.

### Q7. Names, the CLI and the lab

- **Library** (TODO.md's plan): `C64.multicolorScreen`, `MulticolorCell`,
  `toMulticolorPrg`, `toKoala`.
- **CLI:** `--machine c64-multicolor`; `--format koa` and `.koa` (`.kla`
  too?); `prg` and `art` today name `c64-hires` only, so `fileOf` becomes
  a list per format: `prg` for both C64 modes, `art` hires only, `koa`
  multicolor only. The border: the hires rule (the edge's most frequent
  color), or the background, as Koala viewers commonly set it.
- **The lab:** a target "C64, multicolor", its downloads PRG and KOA,
  the background as a setting if Q2's (a).

## Phase 1: the cells API, as built

`Puregrain.Cells`: `CellMode` opaque (`cellMode { size, palette,
candidates }`; `withCandidates`, `withNoiseWeight`, `withPixelWidth`;
`modeSize`, `modeCandidates`, `modePalette`, `modePixelWidth`);
`colorSet` for 1 to 4 colors (`Nothing` for more), `cellColors`;
`singleColor` and `colorPair` unchanged. The machine modules build their
modes with `cellMode` (`Zx.normalScreen = screen # withCandidates …`).
The score is computed by faces: each face of 3 or 4 colors has its
shares as coefficient · u + offset, worked out once per candidate; flat
faces are skipped by exact tests; a stationary point strictly inside the
whole face is the least, so the smaller faces are skipped then. Checked
against an independent reference (every subset's Lagrange system, by
Gauss–Jordan) to 1e-6.

Found on the way:

- **The second score only for ties with 3 or 4 colors.** Applied to
  every tie, it changed the C64 hires output: one cell of the color
  composite (12, 8), grey 77–82. The narrower pair dark grey–grey
  scored a rounding error above 0 there, so the old search stopped at
  black–grey's exact 0; the second score went on to a later candidate.
  So among 1 and 2 colors the order alone decides, as before, and the
  search stops at 0 at once when no candidate has 3 or more colors.
- **A palette's own colors score exactly 0,** checked first: at a
  corner, a face's shares can round to just inside it, its value then
  about 1e-27 (at weight 0, 0.35% of the own colors of random palettes).
- **Inside a cell, the pair a pixel is mixed from** (`orderedInCell`,
  the tone, the raise): on an exact tie, the pair with the nearer color,
  then the earlier. At weight 0, a grey between black and white lies on
  black–white and on black–grey; only the latter keeps it grey.
- **At a weight above 0, a pair's best mix at an end is scored as that
  color alone,** to the last bit, so a pair and a single color tie
  exactly.
- **Wide pixels** as decided in Q3 (a): each run averaged in light under
  a gamma, the cells chosen from the averages as stored; a cell holds
  its width divided by the pixel width wide pixels, rounded up; the rows'
  lengths are checked in the image's pixels (rows of 7 and 8 both make 4
  wide pixels).

**Checked:** every machine screen the CLI makes (ZX, C64 hires, MSX1; 17
settings on 3 pictures each, PNGs and screen files, 164 files)
byte-identical to `master`; the macaw with the prototype's rules (λ 0.4,
black background, Bayer 2) equal to the prototype's, cell for cell and
pixel for pixel; 21 mutations, each caught by a test.

**Speed:** the multicolor macaw (576 candidates, λ 0.4, Bayer 2) took
18 s at first, now 1.9 s: each candidate's score is made once as a
function of the pixel, with nothing built per pixel (`RGB`'s derived
`Eq`, curried calls and vector records were the rest). The hand-written
JavaScript prototype takes about 1 s. The other machines got faster too,
×0.55 to ×0.80 in the CLI (informal: 7 runs each, medians).

## Phase 2: the machine module, as built

`Puregrain.Machine.C64`, next to hires:

- **`multicolorScreen`**, on a black background, and **`multicolorScreenOn
  :: Int -> Maybe (CellMode MulticolorCell)`**, on any of the 16 colors
  (`Nothing` outside 0 to 15; one reason, so `Maybe`, as `bayer`): 8 × 8
  cells, `withPixelWidth 2`, `withNoiseWeight 0.4`, 576 candidates.
  The common case a value, as `hiresScreen`; another background a
  function, as the MSX's `screen2` and `screen2With`.
- **`MulticolorCell`**, opaque, its codes and their colors (as Q5
  decided), read by **`pair00`** (the background), **`pair01`**,
  **`pair10`**, **`pair11`**: named by the bit pairs, since
  `foreground` and `background` are hires' readers.
- **The orders:** the own colors in 01, 10, 11 darker first by luma (equal
  luma: the lower code), the unused pairs the background's code; a
  cell's colors for `Puregrain.Cells` darker first, the background at
  its place, so `orderedInCell`'s base is always the darker of the two,
  as in hires; the candidates fewer colors first, then the largest
  squared distance between two of their colors (the background
  included), then the codes of 01, 10, 11.
- **Not exported** (start closed): the candidates' list and the palette
  function; `modeCandidates` and `modePalette` give them, and a variant
  is `withCandidates` away.
- **`toKoala`** (10,003 bytes) and **`toMulticolorPrg`** (14,145 bytes)
  take only `{ cells, image }`, as the other writers. `Left` for an
  image not 320 × 200, cells not 40 × 25 or not on one background, a
  wide pixel whose halves differ, a pixel not one of its cell's colors.
  The background is tried first for each pixel, so a pair that holds the
  background's code is never written. The viewer is `TESTM.PRG`'s,
  with the border = the background in line 30; the swap routine is
  written from its four pages, its addresses from the constants.

**Checked:**

- `TEST.KOA` decoded and dithered on its background (dark grey), with
  `nearestInCell` and with Bayer 2: unchanged; `toKoala` and
  `toMulticolorPrg` read back (as RECOIL reads them) as the same
  picture; the `.prg`'s listing `TESTM.PRG`'s but for line 30's
  border, and its bytes from 5120 to 8191, the routine and the zeros
  after it, `TESTM.PRG`'s.
- The module equal to the prototype, cell for cell and pixel for pixel
  (λ 0.4, black, Bayer 2), on the macaw and on the test composite.
- The 164 machine outputs of phase 1 byte-identical to `master`'s (the
  hires viewer's tokens moved to the top level, shared).
- `C64Spec`: 20 tests for multicolor (the candidates on every
  background, the orders, the weight, valid pictures unchanged under
  every curve, both files read back independently, the layouts, the
  rejections); 18 mutations, each caught (one, no candidate of the
  background alone, by a crash while the spec is built: a test's
  `mcCell` finds no such cell).

**Speed:** the macaw's multicolor screen in about 2.2 s, Bayer 2 or
Atkinson. Building one background's 576 candidates takes a few
milliseconds, about 10 ms in the module's load (the launcher pays it
on every run); the npm bundle leaves `multicolorScreen` out while
nothing uses it (purs marks top-level values pure), so in phase 3 the
CLI should call only `multicolorScreenOn`, which builds the candidates
when a multicolor screen is asked for. A numeric sort key took 3 ms off
the load; not kept, for clarity. `C64Spec` takes 17 s instead of 7.

## Sources

Read for this step on 2026-12-06, not recalled:

- **C64-Wiki,** [Multicolor Bitmap Mode](https://www.c64-wiki.com/wiki/Multicolor_Bitmap_Mode)
  (the pairs, 160 × 200, 2:1, the register bits),
  [Color RAM](https://www.c64-wiki.com/wiki/Color_RAM) (55296–56295, the
  undefined upper nibbles), [Page 208–211](https://www.c64-wiki.com/wiki/Page_208-211)
  (the video chip's registers: MCM bit 4 of 53270, BMM bit 5 of 53265),
  [646](https://www.c64-wiki.com/wiki/646) (the text color).
- **RECOIL** 7.0.0, `recoil.fu` on [GitHub](https://github.com/pfusik/recoil)
  (master, read 2026-12-06): `GetC64Multicolor`, `DecodeC64Multicolor`,
  `DecodeKoa`, `DecodeIpt`, `DecodeGg`.
- **The C64's KERNAL,** the commented disassembly in
  [mist64/c64ref](https://github.com/mist64/c64ref)
  (`src/c64disasm/c64disasm_en.txt`, ROM 901227-03): `$E544`, `$E9FF`,
  `$E4DA`.
- **Koala, a second decoder:** FreeImage 3.10.0's
  [PluginKOALA.cpp](https://sources.debian.org/src/freeimage/3.10.0-1/Source/FreeImage/PluginKOALA.cpp)
  (`koala_signature`, the `koala_t` layout, the four pairs).
- **BASIC tokens:** C64-Wiki, [BASIC token](https://www.c64-wiki.com/wiki/token).
