-- | The MSX1's bitmap screen, SCREEN 2 in MSX BASIC (the video chip's
-- | Graphics II mode): 256 × 192 pixels in cells of 8 × 1, each cell with
-- | two of the machine's 15 colors, a foreground and a background, chosen
-- | freely. So every row of 8 pixels has two colors of its own. With
-- | `Puregrain.Cells`, that gives pictures an MSX1 could show:
-- |
-- | ```purescript
-- | import Puregrain.Cells (ditherCells, nearestInCell, orderedInCell)
-- | import Puregrain.Machine.Msx as Msx
-- |
-- | -- ordered dithering inside the cells, with a threshold map m
-- | { cells, image } = ditherCells noDiffusion (orderedInCell m) Msx.screen2 picture
-- |
-- | -- error diffusion inside the cells
-- | { cells, image } = ditherCells atkinson nearestInCell Msx.screen2 picture
-- | ```
-- |
-- | `cells` holds each cell's `Screen2Cell`: its foreground and background,
-- | as the video memory needs them; `toSc2` turns the whole result into an
-- | `.sc2` file, which MSX Disk BASIC loads onto the screen. The colors are
-- | those of `Puregrain.Palette.Presets.msx1`. The machine gives no RGB
-- | values, and emulators show its colors differently, so `screen2With`
-- | builds the screen mode from 15 colors of your choice, such as
-- | `mamePalette`.
-- |
-- | The names come from MSX BASIC, which numbers the video chip's four
-- | modes: `SCREEN 0` and `SCREEN 1` switch to its text modes, of 40 and 32
-- | columns, `SCREEN 2` to this bitmap mode, and `SCREEN 3` to the
-- | multicolour mode, blocks of 4 × 4 pixels. MSX users, programs and
-- | files know the mode by that number, as in the extension `.sc2`; Texas
-- | Instruments' manual calls it Graphics II, the MSX Red Book Graphics
-- | Mode. The MSX2's later modes continue the numbering, up to `SCREEN 8`,
-- | so the name leaves room for them.
-- |
-- | The same video chip (Texas Instruments' TMS9918A and its family)
-- | drives the ColecoVision, Sega's SG-1000 and the TI-99/4A, whose bitmap
-- | screens follow the same rules.
module Puregrain.Machine.Msx
  ( Screen2Cell
  , foreground
  , background
  , screen2Cells
  , screen2Palette
  , screen2
  , screen2With
  , mamePalette
  , toSc2
  ) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Either (Either(..))
import Data.Foldable (foldM)
import Data.Int (toNumber)
import Data.Traversable (traverse)
import Partial.Unsafe (unsafePartial)
import Puregrain.Cells (CellMode, CellPalette, cellMode, colorPair, modeCandidates, singleColor)
import Puregrain.Internal.Util (isGrid, sizeOf)
import Puregrain.Palette (distance2)
import Puregrain.Palette.Presets (msx1)
import Puregrain.Pixel (RGB(..))

-- | One cell's colors: the foreground, the color of the cell's 1 bits, and
-- | the background, the color of its 0 bits, as MSX color codes (1 black,
-- | 2 medium green, 3 light green, 4 dark blue, 5 light blue, 6 dark red,
-- | 7 cyan, 8 medium red, 9 light red, 10 dark yellow, 11 light yellow,
-- | 12 dark green, 13 magenta, 14 gray, 15 white). Code 0, transparent,
-- | isn't used. A cell also holds the two colors its codes stand for in
-- | the palette it comes from: the `msx1` preset's for `screen2`'s cells,
-- | the given ones for those of `screen2With`. So two cells with the same
-- | codes from different palettes aren't equal, and `toSc2` needs no
-- | palette. Only the cells in `screen2Cells`, and in the screen modes of
-- | `screen2With`, exist.
newtype Screen2Cell = Screen2Cell
  { foreground :: Int, background :: Int, foregroundColor :: RGB, backgroundColor :: RGB }

derive instance Eq Screen2Cell
derive newtype instance Show Screen2Cell

-- | The foreground's color code, 1 to 15: the color of the cell's 1 bits.
foreground :: Screen2Cell -> Int
foreground (Screen2Cell c) = c.foreground

-- | The background's color code, 1 to 15: the color of the cell's 0 bits.
background :: Screen2Cell -> Int
background (Screen2Cell c) = c.background

-- | Every cell that looks different: the 15 single colors and the 105
-- | pairs, 120 in all. In a pair, the foreground is the darker color and
-- | the background the lighter, as with the ZX Spectrum's black ink on
-- | white paper. Darker means a lower luma, 0.299 R + 0.587 G + 0.114 B,
-- | since the MSX's color codes aren't in order of brightness; on equal
-- | luma, the lower code is the foreground. A single-color cell has
-- | foreground = background.
-- |
-- | They're listed in the order `Puregrain.Cells` tries them, where the
-- | earlier wins a tie: the single colors first, by code, then the pairs by
-- | the distance between their two colors, nearest first (at equal
-- | distances, by foreground, then by background). A cell that several
-- | palettes fit equally well thus gets the narrowest, the calmest.
-- |
-- | Darker, lighter and nearer are measured on the `msx1` preset's colors;
-- | `screen2With` measures them on the colors it's given.
screen2Cells :: NonEmptyArray Screen2Cell
screen2Cells = modeCandidates screen2

-- | The cell's colors, for `Puregrain.Cells`: the foreground, then the
-- | background, or the one color of a single-color cell, in the palette the
-- | cell comes from. With `orderedInCell`, the order means that a cell is
-- | foreground, with background dots added as a pixel nears the
-- | background.
screen2Palette :: Screen2Cell -> CellPalette
screen2Palette (Screen2Cell c) =
  if c.foreground == c.background then singleColor c.foregroundColor
  else colorPair c.foregroundColor c.backgroundColor

-- | The MSX1's SCREEN 2, for `Puregrain.Cells`: cells of 8 × 1 pixels,
-- | each using one of the `screen2Cells`, tried in their order, with
-- | `screen2Palette`'s colors, here the `msx1` preset's.
screen2 :: CellMode Screen2Cell
screen2 = modeFor msx1

-- | SCREEN 2 with other colors than the `msx1` preset's.
-- |
-- | - `NonEmptyArray RGB`: the 15 colors, for the codes 1 to 15 in order,
-- |   as in `msx1`.
-- |
-- | The result is like `screen2`, with each pair's foreground and the
-- | order of the cells worked out on the colors given, by the rules of
-- | `screen2Cells`; `screen2With msx1` gives `screen2`. `Left`, with a
-- | message, for a number of colors other than 15.
-- |
-- | ```purescript
-- | -- SCREEN 2 with MAME's colors
-- | mode = Msx.screen2With Msx.mamePalette
-- | ```
screen2With :: NonEmptyArray RGB -> Either String (CellMode Screen2Cell)
screen2With colors =
  if NEA.length colors == 15 then Right (modeFor colors)
  else Left ("screen2With: 15 colors are needed, for the codes 1 to 15; there are " <> show (NEA.length colors))

-- | The MSX1's 15 colors as MAME shows them, in color-code order from 1 to
-- | 15, for `screen2With`: more saturated than the `msx1` preset's, less
-- | than the full saturation some emulators show. MAME computes them from
-- | the voltages in Texas Instruments' manual for the video chip.
-- | Source: MAME's src/devices/video/tms9928a.cpp ("New palette
-- | (R. Nabet)").
mamePalette :: NonEmptyArray RGB
mamePalette = NEA.cons' (rgb 0x00 0x00 0x00)
  [ rgb 0x21 0xC8 0x42, rgb 0x5E 0xDC 0x78, rgb 0x54 0x55 0xED, rgb 0x7D 0x76 0xFC
  , rgb 0xD4 0x52 0x4D, rgb 0x42 0xEB 0xF5, rgb 0xFC 0x55 0x54, rgb 0xFF 0x79 0x78
  , rgb 0xD4 0xC1 0x54, rgb 0xE6 0xCE 0x80, rgb 0x21 0xB0 0x3B, rgb 0xC9 0x5B 0xBA
  , rgb 0xCC 0xCC 0xCC, rgb 0xFF 0xFF 0xFF
  ]

-- | A dithered SCREEN 2 as an `.sc2` file (the extension is short for
-- | SCREEN 2, as MSX programs name such files): the video memory as MSX
-- | Disk BASIC's `BSAVE` saves it, which `BLOAD` puts back on the screen.
-- | On an MSX1 with a disk drive, or in an emulator with the file on its
-- | disk:
-- |
-- | ```
-- | 10 COLOR 15,1,1:SCREEN 2:BLOAD "PIC.SC2",S
-- | 20 GOTO 20
-- | ```
-- |
-- | Keep the space after `BLOAD`: without it, the file wasn't loaded (seen
-- | in WebMSX). `COLOR 15,1,1` makes the border black, `GOTO 20` keeps the
-- | picture on the screen, and CTRL+STOP ends the program. `BLOAD …,S`
-- | loads into the video memory only from a disk, not from a tape.
-- |
-- | - `{ cells, image }`: what `Puregrain.Cells.ditherCells` returns with
-- |   `screen2`, or a mode from `screen2With`, for a 256 × 192 picture.
-- |
-- | ```purescript
-- | bytes = toSc2 (ditherCells noDiffusion (orderedInCell m) screen2 picture)
-- | ```
-- |
-- | The file is 14,343 bytes: a header of 7, the byte 254 ($FE) and three
-- | addresses, each low byte first: the first byte saved, 0, the last,
-- | 14,335 ($37FF), and where to run, 0. Then the video memory from 0 to
-- | 14,335:
-- |
-- | - at 0, the pattern table: each cell's 8 pixels as a byte, one bit per
-- |   pixel, 1 for the foreground and 0 for the background, the leftmost
-- |   pixel in the highest bit; a single-color cell has all its bits 0;
-- | - at 6144 ($1800), the name table, the numbers 0 to 255 three times,
-- |   as SCREEN 2 leaves it: through it the chip reads the pattern and
-- |   color tables in order;
-- | - at 6912 ($1B00), the 32 sprites, each as SCREEN 2 places it, at the
-- |   vertical position 209, above the screen, so none shows; their other
-- |   bytes 0;
-- | - zeros up to 8192 ($2000), where the color table starts: each cell's
-- |   colors as a byte, foreground × 16 + background.
-- |
-- | Both tables hold the screen in thirds of 64 rows, each third in blocks
-- | of 8 × 8 pixels, row by row, a block's 8 rows one after the other. The
-- | file holds color codes, not colors, so a viewer shows it in its own
-- | colors, whichever palette the cells come from.
-- |
-- | `Left`, with a message, for an image that isn't 256 × 192, for cells
-- | that don't form the matching 32 × 192 grid, or for a pixel that isn't
-- | one of its cell's colors: then the cells weren't chosen for this image.
toSc2 :: { cells :: Array (Array Screen2Cell), image :: Array (Array RGB) } -> Either String (Array Int)
toSc2 { cells, image } =
  -- The sizes are checked before anything reads the arrays by index.
  if not (isGrid 256 192 image) then
    Left ("toSc2: the image must be 256x192, an MSX1 screen; it's " <> sizeOf image)
  else if not (isGrid 32 192 cells) then
    Left ("toSc2: the cells must form a 32x192 grid, one per 8x1 cell of the image; they're " <> sizeOf cells)
  else do
    patterns <- traverse patternByte tableOffsets
    pure
      ( [ 0xFE ] <> word 0 <> word 0x37FF <> word 0
          <> patterns
          <> Array.concat (Array.replicate 3 (Array.range 0 255))
          <> Array.concat (Array.replicate 32 [ 209, 0, 0, 0 ])
          <> Array.replicate (0x2000 - 0x1B80) 0
          <> map colorByte tableOffsets
      )
  where
  tableOffsets = Array.range 0 6143
  -- `at` is safe from here on: both grids were checked above.
  cellAt o = let { column, y } = placeOf o in at cells y column
  colorByte o = let c = cellAt o in foreground c * 16 + background c
  patternByte o =
    let
      { column, y } = placeOf o
      Screen2Cell c = at cells y column
      -- 1 for the cell's foreground, 0 for its background. The background
      -- is tried first, so a single-color cell gets 0 everywhere.
      pixelBit x =
        let
          pixel = at image y x
        in
          if pixel == c.backgroundColor then Right 0
          else if pixel == c.foregroundColor then Right 1
          else Left ("toSc2: pixel (" <> show x <> ", " <> show y <> ") isn't one of its cell's colors; were the cells chosen for this image?")
    in
      foldM (\byte i -> (\b -> byte * 2 + b) <$> pixelBit (column * 8 + i)) 0 (Array.range 0 7)

-- | Where the byte at offset `o` of the pattern or color table belongs: the
-- | column of its cell, 0 to 31, and its pixel row, 0 to 191. The tables
-- | hold the screen in thirds of 2048 bytes, each third 256 blocks of 8 × 8
-- | pixels, 32 to a row of blocks, and each block 8 bytes, one per pixel
-- | row; the name table, 0 to 255 in each third, keeps them in this order.
placeOf :: Int -> { column :: Int, y :: Int }
placeOf o = { column: block `mod` 32, y: third * 64 + (block / 32) * 8 + o `mod` 8 }
  where
  third = o / 2048
  block = (o `mod` 2048) / 8

-- | The element at row `r` and column `c`; only for indices a check has
-- | made safe.
at :: forall a. Array (Array a) -> Int -> Int -> a
at rows r c = unsafePartial (Array.unsafeIndex (Array.unsafeIndex rows r) c)

-- | A two-byte number as the Z80 stores it, less significant byte first.
word :: Int -> Array Int
word n = [ n `mod` 256, n / 256 ]

-- The screen mode for 15 colors, the codes 1 to 15 in order; the caller
-- has checked the count.
modeFor :: NonEmptyArray RGB -> CellMode Screen2Cell
modeFor colors = cellMode { size: { width: 8, height: 1 }, palette: screen2Palette, candidates }
  where
  color code = unsafePartial (NEA.unsafeIndex colors (code - 1))
  cell fg bg = Screen2Cell { foreground: fg, background: bg, foregroundColor: color fg, backgroundColor: color bg }
  singles = map (\c -> cell c c) (NEA.range 1 15)
  pairs = Array.sortBy nearestFirst do
    a <- Array.range 1 14
    b <- Array.range (a + 1) 15
    -- On exactly equal luma, the lower code is the foreground.
    pure if luma (color a) <= luma (color b) then cell a b else cell b a
  candidates = NEA.appendArray singles pairs
  nearestFirst (Screen2Cell x) (Screen2Cell y) =
    compare (spread x) (spread y) <> compare x.foreground y.foreground
      <> compare x.background y.background
  spread c = distance2 c.foregroundColor c.backgroundColor

-- A color's brightness as luma: 0.299 R + 0.587 G + 0.114 B.
luma :: RGB -> Number
luma (RGB p) = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b

rgb :: Int -> Int -> Int -> RGB
rgb r g b = RGB { r: toNumber r, g: toNumber g, b: toNumber b }
