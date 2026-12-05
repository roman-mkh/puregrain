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
-- | as the video memory needs them. The colors are those of
-- | `Puregrain.Palette.Presets.msx1`. The machine gives no RGB values, and
-- | emulators show its colors differently, so `screen2With` builds the
-- | screen mode from 15 colors of your choice, such as `mamePalette`.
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
  ) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Either (Either(..))
import Data.Int (toNumber)
import Partial.Unsafe (unsafePartial)
import Puregrain.Cells (CellMode, CellPalette, colorPair, singleColor)
import Puregrain.Palette (distance2)
import Puregrain.Palette.Presets (msx1)
import Puregrain.Pixel (RGB(..))

-- | One cell's colors: the foreground, the color of the cell's 1 bits, and
-- | the background, the color of its 0 bits, as MSX color codes (1 black,
-- | 2 medium green, 3 light green, 4 dark blue, 5 light blue, 6 dark red,
-- | 7 cyan, 8 medium red, 9 light red, 10 dark yellow, 11 light yellow,
-- | 12 dark green, 13 magenta, 14 gray, 15 white). Code 0, transparent,
-- | isn't used. Only the cells in `screen2Cells`, and in the screen modes
-- | of `screen2With`, exist.
newtype Screen2Cell = Screen2Cell { foreground :: Int, background :: Int }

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
screen2Cells = screen2.candidates

-- | The cell's colors, for `Puregrain.Cells`: the foreground, then the
-- | background, or the one color of a single-color cell, from the `msx1`
-- | preset. With `orderedInCell`, the order means that a cell is
-- | foreground, with background dots added as a pixel nears the
-- | background.
screen2Palette :: Screen2Cell -> CellPalette
screen2Palette = screen2.palette

-- | The MSX1's SCREEN 2, for `Puregrain.Cells`: cells of 8 × 1 pixels,
-- | each using one of the `screen2Cells`, tried in their order, with
-- | `screen2Palette`'s colors, the `msx1` preset's.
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

-- The screen mode for 15 colors, the codes 1 to 15 in order; the caller
-- has checked the count.
modeFor :: NonEmptyArray RGB -> CellMode Screen2Cell
modeFor colors = { size: { width: 8, height: 1 }, palette, candidates }
  where
  color code = unsafePartial (NEA.unsafeIndex colors (code - 1))
  singles = map (\c -> Screen2Cell { foreground: c, background: c }) (NEA.range 1 15)
  pairs = Array.sortBy nearestFirst do
    a <- Array.range 1 14
    b <- Array.range (a + 1) 15
    -- On exactly equal luma, the lower code is the foreground.
    pure
      if luma (color a) <= luma (color b) then Screen2Cell { foreground: a, background: b }
      else Screen2Cell { foreground: b, background: a }
  candidates = NEA.appendArray singles pairs
  nearestFirst x y =
    compare (spread x) (spread y) <> compare (foreground x) (foreground y)
      <> compare (background x) (background y)
  spread c = distance2 (color (foreground c)) (color (background c))
  palette (Screen2Cell c) =
    if c.foreground == c.background then singleColor (color c.foreground)
    else colorPair (color c.foreground) (color c.background)

-- A color's brightness as luma: 0.299 R + 0.587 G + 0.114 B.
luma :: RGB -> Number
luma (RGB p) = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b

rgb :: Int -> Int -> Int -> RGB
rgb r g b = RGB { r: toNumber r, g: toNumber g, b: toNumber b }
