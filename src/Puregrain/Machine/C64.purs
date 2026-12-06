-- | The Commodore 64's two bitmap screens, for `Puregrain.Cells`: pictures
-- | the C64 could show, and files the C64 shows them from.
-- |
-- | - **Hires** (`hiresScreen`): 320 × 200 pixels in cells of 8 × 8, each
-- |   cell with two of the machine's 16 colors, a foreground and a
-- |   background, chosen freely.
-- | - **Multicolor** (`multicolorScreen`): pixels twice as wide as high,
-- |   160 × 200 of them on the same screen, in cells of 4 × 8, each cell
-- |   with up to four colors: the screen's background, which every cell
-- |   shares, and up to three of its own, chosen freely.
-- |
-- | ```purescript
-- | import Puregrain.Cells (ditherCells, nearestInCell, orderedInCell)
-- | import Puregrain.Machine.C64 as C64
-- |
-- | -- ordered dithering inside the cells, with a threshold map m
-- | { cells, image } = ditherCells noDiffusion (orderedInCell m) C64.hiresScreen picture
-- |
-- | -- error diffusion inside the cells
-- | { cells, image } = ditherCells atkinson nearestInCell C64.multicolorScreen picture
-- | ```
-- |
-- | `cells` holds each cell's colors as the machine's memory needs them
-- | (`HiresCell`, `MulticolorCell`). `toHiresPrg` and `toMulticolorPrg` turn
-- | the whole result into a C64 program that shows it; `toArtStudio` into
-- | an Art Studio picture file, and `toKoala` into a Koala Painter one. The
-- | colors are those of `Puregrain.Palette.Presets.c64`.
module Puregrain.Machine.C64
  ( HiresCell
  , foreground
  , background
  , hiresCells
  , hiresPalette
  , hiresScreen
  , toHiresPrg
  , toArtStudio
  , MulticolorCell
  , pair00
  , pair01
  , pair10
  , pair11
  , multicolorScreen
  , multicolorScreenOn
  , toMulticolorPrg
  , toKoala
  ) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Char (toCharCode)
import Data.Either (Either(..))
import Data.Foldable (foldM, foldl)
import Data.Int.Bits (shr, (.&.))
import Data.Maybe (Maybe(..), fromJust, fromMaybe)
import Data.String.CodeUnits (toCharArray)
import Data.Traversable (traverse)
import Partial.Unsafe (unsafePartial)
import Puregrain.Cells (CellMode, CellPalette, cellMode, colorPair, colorSet, singleColor, withNoiseWeight, withPixelWidth)
import Puregrain.Internal.Util (isGrid, sizeOf)
import Puregrain.Palette (distance2)
import Puregrain.Palette.Presets (c64)
import Puregrain.Pixel (RGB(..))

-- | One hires cell's colors: the foreground, the color of the cell's 1
-- | bits, and the background, the color of its 0 bits, as C64 color codes
-- | (0 black, 1 white, 2 red, 3 cyan, 4 purple, 5 green, 6 blue, 7 yellow,
-- | 8 orange, 9 brown, 10 light red, 11 dark grey, 12 grey, 13 light
-- | green, 14 light blue, 15 light grey). Only the 136 values in
-- | `hiresCells` exist.
newtype HiresCell = HiresCell { foreground :: Int, background :: Int }

derive instance Eq HiresCell
derive newtype instance Show HiresCell

-- | The foreground's color code, 0 to 15: the color of the cell's 1 bits.
foreground :: HiresCell -> Int
foreground (HiresCell c) = c.foreground

-- | The background's color code, 0 to 15: the color of the cell's 0 bits.
background :: HiresCell -> Int
background (HiresCell c) = c.background

-- | Every hires cell that looks different: the 16 single colors and the
-- | 120 pairs, 136 in all. In a pair, the foreground is the darker color
-- | and the background the lighter, as with the ZX Spectrum's black ink on
-- | white paper. Darker means a lower luma, 0.299 R + 0.587 G + 0.114 B,
-- | since the C64's color codes aren't in order of brightness. A
-- | single-color cell has foreground = background.
-- |
-- | They're listed in the order `Puregrain.Cells` tries them, where the
-- | earlier wins a tie: the single colors first, by code, then the pairs by
-- | the distance between their two colors, nearest first (at equal
-- | distances, by foreground, then by background). A cell that several
-- | palettes fit equally well thus gets the narrowest, the calmest.
hiresCells :: NonEmptyArray HiresCell
hiresCells = NEA.appendArray singles pairs
  where
  singles = map (\c -> HiresCell { foreground: c, background: c }) (NEA.range 0 15)
  pairs = Array.sortBy nearestFirst do
    a <- Array.range 0 14
    b <- Array.range (a + 1) 15
    -- On exactly equal luma, the lower code is the foreground.
    pure
      if luma (color a) <= luma (color b) then HiresCell { foreground: a, background: b }
      else HiresCell { foreground: b, background: a }
  nearestFirst x y =
    compare (spread x) (spread y) <> compare (foreground x) (foreground y)
      <> compare (background x) (background y)
  spread c = distance2 (color (foreground c)) (color (background c))

-- | The cell's colors, for `Puregrain.Cells`: the foreground, then the
-- | background, or the one color of a single-color cell. With
-- | `orderedInCell`, the order means that a cell is foreground, with
-- | background dots added as a pixel nears the background.
hiresPalette :: HiresCell -> CellPalette
hiresPalette (HiresCell c) =
  if c.foreground == c.background then singleColor (color c.foreground)
  else colorPair (color c.foreground) (color c.background)

-- | The C64's hires screen mode, for `Puregrain.Cells`: cells of 8 × 8
-- | pixels, each using one of the `hiresCells`, tried in their order, with
-- | `hiresPalette`'s colors.
hiresScreen :: CellMode HiresCell
hiresScreen = cellMode { size: { width: 8, height: 8 }, palette: hiresPalette, candidates: hiresCells }

-- | A dithered hires screen as a `.prg` file: a C64 program that shows the
-- | picture by itself. Open it in an emulator, which starts it, or load
-- | and run it on a C64 (`LOAD "name",8` and `RUN`). The picture stays
-- | until a key is pressed; then the screen is as it was.
-- |
-- | - `{ cells, image }`: what `Puregrain.Cells.ditherCells` returns with
-- |   this module's `hiresScreen`, for a 320 × 200 picture.
-- |
-- | ```purescript
-- | bytes = toHiresPrg (ditherCells noDiffusion (orderedInCell m) hiresScreen picture)
-- | ```
-- |
-- | The file is 14,145 bytes: the address it loads at, 2049 ($0801), where
-- | BASIC programs start, and from there a short BASIC program, the
-- | viewer; the cells' colors at 3072 ($0C00), one byte per cell, row by
-- | row: foreground × 16 + background; and the bitmap at 8192 ($2000), one
-- | bit per pixel (1 for the foreground, 0 for the background, the
-- | leftmost pixel in the highest bit), each cell's 8 bytes in a row, the
-- | cells row by row. Zeros fill the gaps. A single-color cell has all its
-- | bits 0. The viewer points the video chip at the colors and the bitmap
-- | where they are, and puts everything back after a key. Its border takes
-- | the color most frequent along the picture's edge, the 1,036 outermost
-- | pixels, so that it continues the picture rather than framing it; on a
-- | tie, the lowest color code, so black wins every tie it's in.
-- |
-- | `Left`, with a message, for an image that isn't 320 × 200, for cells
-- | that don't form the matching 40 × 25 grid, or for a pixel that isn't
-- | one of its cell's colors: then the cells weren't chosen for this image.
toHiresPrg :: { cells :: Array (Array HiresCell), image :: Array (Array RGB) } -> Either String (Array Int)
toHiresPrg dithered = do
  { bitmap, colors } <- screenMemory "toHiresPrg" dithered
  -- Each part at its address, zeros up to the next. The border is worked
  -- out only here, after `screenMemory` has checked the grids and the
  -- pixels.
  pure
    ( word basicStart
        <> padTo (colorsStart - basicStart) (viewer (edgeColor dithered.cells dithered.image))
        <> padTo (bitmapStart - colorsStart) colors
        <> bitmap
    )

-- | A dithered hires screen as an Art Studio file, `.art`: the format of
-- | the C64's best-known hires paint program, which many viewers and
-- | converters open.
-- |
-- | - `{ cells, image }`: what `Puregrain.Cells.ditherCells` returns with
-- |   this module's `hiresScreen`, for a 320 × 200 picture.
-- |
-- | ```purescript
-- | bytes = toArtStudio (ditherCells noDiffusion (orderedInCell m) hiresScreen picture)
-- | ```
-- |
-- | The file is 9009 bytes: the address it loads at, 8192 ($2000); the
-- | bitmap, 8000 bytes; the cells' colors, 1000 bytes, both as in
-- | `toHiresPrg`; and 7 filler bytes, zeros, as long as Art Studio's own
-- | files.
-- |
-- | `Left`, with a message, as for `toHiresPrg`.
toArtStudio :: { cells :: Array (Array HiresCell), image :: Array (Array RGB) } -> Either String (Array Int)
toArtStudio dithered = do
  { bitmap, colors } <- screenMemory "toArtStudio" dithered
  pure (word bitmapStart <> bitmap <> colors <> Array.replicate 7 0)

-- | The screen as the video chip reads it: the bitmap, 8000 bytes, and the
-- | cells' colors, 1000 bytes. `name` is the caller's, for the messages.
-- | `Left` for an image that isn't 320 × 200, cells that don't form the
-- | matching 40 × 25 grid, or a pixel that isn't one of its cell's colors.
screenMemory
  :: String
  -> { cells :: Array (Array HiresCell), image :: Array (Array RGB) }
  -> Either String { bitmap :: Array Int, colors :: Array Int }
screenMemory name { cells, image } =
  -- The sizes are checked before anything reads the arrays by index.
  if not (isGrid 320 200 image) then
    Left (name <> ": the image must be 320x200, a C64 hires screen; it's " <> sizeOf image)
  else if not (isGrid 40 25 cells) then
    Left (name <> ": the cells must form a 40x25 grid, one per 8x8 cell of the image; they're " <> sizeOf cells)
  else do
    bitmap <- traverse (bitmapByte name cells image) (Array.range 0 7999)
    pure { bitmap, colors: map colorByte (Array.concat cells) }

-- | One multicolor cell's colors, as C64 color codes (listed at
-- | `HiresCell`), by the pair of bits that shows each in the bitmap:
-- |
-- | - `00`: the screen's background, the same in every cell (`pair00`);
-- | - `01`, `10` and `11`: the cell's own colors, up to three, darker first
-- |   (`pair01`, `pair10`, `pair11`). Darker means a lower luma, 0.299 R +
-- |   0.587 G + 0.114 B, as for hires cells; on equal luma, the lower code
-- |   first. A pair the cell doesn't use holds the background's code.
-- |
-- | Which own color gets which pair changes only a file's bits, not the
-- | picture. Only the candidates of `multicolorScreen` and
-- | `multicolorScreenOn` exist.
newtype MulticolorCell = MulticolorCell
  -- The colors the codes stand for, held next to them, as the MSX's cells
  -- hold theirs: the files then need no palette.
  { pair00 :: Int
  , pair01 :: Int
  , pair10 :: Int
  , pair11 :: Int
  , color00 :: RGB
  , color01 :: RGB
  , color10 :: RGB
  , color11 :: RGB
  }

derive instance Eq MulticolorCell
derive newtype instance Show MulticolorCell

-- | The color code of the cell's `00` pixels, 0 to 15: the screen's
-- | background, the same in every cell of a screen.
pair00 :: MulticolorCell -> Int
pair00 (MulticolorCell c) = c.pair00

-- | The color code of the cell's `01` pixels, 0 to 15: its darkest own
-- | color, or the background's code if it has none. On the C64, the upper
-- | half of the cell's byte in the screen memory.
pair01 :: MulticolorCell -> Int
pair01 (MulticolorCell c) = c.pair01

-- | The color code of the cell's `10` pixels, 0 to 15: its next own color
-- | by luma, or the background's code if it has fewer than two. On the C64,
-- | the lower half of the cell's byte in the screen memory.
pair10 :: MulticolorCell -> Int
pair10 (MulticolorCell c) = c.pair10

-- | The color code of the cell's `11` pixels, 0 to 15: its third own color,
-- | the lightest, or the background's code if it has fewer than three. On
-- | the C64, the cell's byte in the color RAM.
pair11 :: MulticolorCell -> Int
pair11 (MulticolorCell c) = c.pair11

-- | The C64's multicolor screen mode on a black background, for
-- | `Puregrain.Cells`: cells of 8 × 8 of the image's pixels, which are 4 ×
-- | 8 wide pixels, each two of the image's pixels wide (`withPixelWidth
-- | 2`). Each cell uses the background and up to three of the other 15
-- | colors, 576 candidates, tried in this order (the earlier wins a tie):
-- | fewer colors first, then the narrower, by the largest squared distance
-- | between two of the cell's colors, the background included, then by the
-- | codes of `pair01`, `pair10` and `pair11`. A cell's colors
-- | (`Puregrain.Cells.modePalette`) are listed darker first, the background
-- | at its place, so with `orderedInCell` the darker of the two colors a
-- | pixel is mixed from is the base, with dots of the lighter added as the
-- | pixel nears it.
-- |
-- | Its noise weight is 0.4 (`Puregrain.Cells.withNoiseWeight`): with 0,
-- | nearly every cell would take four colors and mix even far-apart ones,
-- | confetti; with 0.4 cells keep fewer colors where they fit well enough.
-- | For another weight:
-- |
-- | ```purescript
-- | C64.multicolorScreen # withNoiseWeight 0.25
-- | ```
multicolorScreen :: CellMode MulticolorCell
multicolorScreen = multicolorOn 0

-- | The C64's multicolor screen mode on another background.
-- |
-- | - `Int`: the background's color code, 0 to 15.
-- |
-- | The result is like `multicolorScreen`, with the candidates for that
-- | background, in the same order; `multicolorScreenOn 0` gives
-- | `multicolorScreen`. `Nothing` for a code outside 0 to 15.
-- |
-- | ```purescript
-- | -- on a blue background
-- | mode = C64.multicolorScreenOn 6
-- | ```
multicolorScreenOn :: Int -> Maybe (CellMode MulticolorCell)
multicolorScreenOn code = if code >= 0 && code <= 15 then Just (multicolorOn code) else Nothing

-- The multicolor screen mode on the background `backdrop`, a color code
-- from 0 to 15, which the caller has checked.
multicolorOn :: Int -> CellMode MulticolorCell
multicolorOn backdrop =
  cellMode { size: { width: 8, height: 8 }, palette: multicolorPalette, candidates: multicolorCells backdrop }
    # withPixelWidth 2
    # withNoiseWeight 0.4

-- | The candidates on the background `backdrop`, in the order that
-- | `multicolorScreen` describes: the background alone, then with one, two
-- | and three of the other 15 colors, 576 in all.
multicolorCells :: Int -> NonEmptyArray MulticolorCell
multicolorCells backdrop = NEA.cons' (cellOf []) (map _.cell (Array.sortBy order (map measured owns)))
  where
  others = Array.filter (_ /= backdrop) (Array.range 0 15)
  owns = subsets 1 others <> subsets 2 others <> subsets 3 others
  cellOf own =
    let
      pairs = Array.sortBy darkerFirst own <> Array.replicate (3 - Array.length own) backdrop
      code i = fromMaybe backdrop (Array.index pairs i)
    in
      MulticolorCell
        { pair00: backdrop
        , pair01: code 0
        , pair10: code 1
        , pair11: code 2
        , color00: color backdrop
        , color01: color (code 0)
        , color10: color (code 1)
        , color11: color (code 2)
        }
  measured own =
    let
      codes = Array.cons backdrop own
    in
      { cell: cellOf own
      , count: Array.length codes
      , spread: foldl max 0.0 do
          a <- codes
          b <- codes
          pure (distance2 (color a) (color b))
      }
  order a b =
    compare a.count b.count <> compare a.spread b.spread
      <> compare (pair01 a.cell) (pair01 b.cell)
      <> compare (pair10 a.cell) (pair10 b.cell)
      <> compare (pair11 a.cell) (pair11 b.cell)
  darkerFirst a b = compare (luma (color a)) (luma (color b)) <> compare a b

-- | The sets of `k` elements of `xs`, each in the order of `xs`.
subsets :: forall a. Int -> Array a -> Array (Array a)
subsets k xs =
  if k <= 0 then [ [] ]
  else case Array.uncons xs of
    Nothing -> []
    Just { head, tail } -> map (Array.cons head) (subsets (k - 1) tail) <> subsets k tail

-- | A multicolor cell's colors, for `Puregrain.Cells`: the background and
-- | the cell's own colors, each once, darker first, by the colors the cell
-- | holds.
multicolorPalette :: MulticolorCell -> CellPalette
multicolorPalette (MulticolorCell c) =
  -- Can't fail: one to four colors.
  unsafePartial (fromJust (NEA.fromArray (map _.color (Array.sortBy darkerFirst distinct)) >>= colorSet))
  where
  distinct = Array.nubByEq (\a b -> a.code == b.code)
    [ { code: c.pair00, color: c.color00 }
    , { code: c.pair01, color: c.color01 }
    , { code: c.pair10, color: c.color10 }
    , { code: c.pair11, color: c.color11 }
    ]
  darkerFirst a b = compare (luma a.color) (luma b.color) <> compare a.code b.code

-- | A dithered multicolor screen as a `.prg` file: a C64 program that shows
-- | the picture by itself, as `toHiresPrg`'s does. Open it in an emulator,
-- | which starts it, or load and run it on a C64 (`LOAD "name",8` and
-- | `RUN`). The picture stays until a key is pressed; then the screen is as
-- | it was, its colors included.
-- |
-- | - `{ cells, image }`: what `Puregrain.Cells.ditherCells` returns with
-- |   this module's `multicolorScreen` or `multicolorScreenOn`, for a 320 ×
-- |   200 picture.
-- |
-- | ```purescript
-- | bytes = toMulticolorPrg (ditherCells noDiffusion (orderedInCell m) multicolorScreen picture)
-- | ```
-- |
-- | The file is 14,145 bytes: the address it loads at, 2049 ($0801), and
-- | from there a short BASIC program, the viewer; the screen memory at
-- | 3072 ($0C00) and the color RAM's bytes at 4096 ($1000), both as in
-- | `toKoala`; a routine in machine code at 5120 ($1400); and the bitmap at
-- | 8192 ($2000), as in `toKoala`. Zeros fill the gaps. The video chip
-- | reads each cell's `11` color from the color RAM, which is fixed at
-- | 55296 ($D800) and holds the text screen's colors too, so the routine
-- | swaps it with the bytes at 4096: once before the picture shows, and
-- | once after, which puts the text screen's colors back. The border takes
-- | the background's color.
-- |
-- | `Left`, with a message, as for `toKoala`.
toMulticolorPrg :: { cells :: Array (Array MulticolorCell), image :: Array (Array RGB) } -> Either String (Array Int)
toMulticolorPrg dithered = do
  m <- multicolorMemory "toMulticolorPrg" dithered
  pure
    ( word basicStart
        <> padTo (colorsStart - basicStart) (multicolorViewer m.background)
        <> padTo (colorRamStart - colorsStart) m.screen
        <> padTo (swapStart - colorRamStart) m.colorRam
        <> padTo (bitmapStart - swapStart) swapRoutine
        <> m.bitmap
    )

-- | A dithered multicolor screen as a Koala Painter file, `.koa` (also
-- | named `.kla`): the C64's best-known multicolor format, which most
-- | viewers and converters open.
-- |
-- | - `{ cells, image }`: what `Puregrain.Cells.ditherCells` returns with
-- |   this module's `multicolorScreen` or `multicolorScreenOn`, for a 320 ×
-- |   200 picture.
-- |
-- | ```purescript
-- | bytes = toKoala (ditherCells atkinson nearestInCell multicolorScreen picture)
-- | ```
-- |
-- | The file is 10,003 bytes: the address it loads at, 24576 ($6000); the
-- | bitmap, 8000 bytes, two bits per wide pixel (the pair that shows its
-- | color, the leftmost pixel in the highest two bits), each cell's 8 bytes
-- | in a row, its top pixel row first, the cells row by row; the screen
-- | memory, 1000 bytes, one per cell, row by row: `pair01` × 16 +
-- | `pair10`; the color RAM's bytes, 1000, `pair11`; and the background,
-- | one byte. A pixel of the background's color gets the pair `00`.
-- |
-- | `Left`, with a message, for an image that isn't 320 × 200, for cells
-- | that don't form the matching 40 × 25 grid, or that don't share one
-- | background, for the two halves of a wide pixel that differ, or for a
-- | pixel that isn't one of its cell's colors: then the cells weren't
-- | chosen for this image.
toKoala :: { cells :: Array (Array MulticolorCell), image :: Array (Array RGB) } -> Either String (Array Int)
toKoala dithered = do
  m <- multicolorMemory "toKoala" dithered
  pure (word koalaStart <> m.bitmap <> m.screen <> m.colorRam <> [ m.background ])

-- | The multicolor screen as the video chip reads it: the bitmap, 8000
-- | bytes; the screen memory and the color RAM's bytes, 1000 each; and the
-- | background's code. `name` is the caller's, for the messages. `Left` for
-- | an image that isn't 320 × 200, cells that don't form the matching 40 ×
-- | 25 grid or don't share one background, a wide pixel whose halves
-- | differ, or a pixel that isn't one of its cell's colors.
multicolorMemory
  :: String
  -> { cells :: Array (Array MulticolorCell), image :: Array (Array RGB) }
  -> Either String { bitmap :: Array Int, screen :: Array Int, colorRam :: Array Int, background :: Int }
multicolorMemory name { cells, image } =
  -- The sizes are checked before anything reads the arrays by index.
  if not (isGrid 320 200 image) then
    Left (name <> ": the image must be 320x200, a C64 multicolor screen; it's " <> sizeOf image)
  else if not (isGrid 40 25 cells) then
    Left (name <> ": the cells must form a 40x25 grid, one per 8x8 cell of the image; they're " <> sizeOf cells)
  else
    let
      flat = Array.concat cells
      -- `at` is safe from here on: both grids were checked above.
      backdrop = pair00 (at cells 0 0)
    in
      case Array.findIndex (\c -> pair00 c /= backdrop) flat of
        Just i ->
          Left
            ( name <> ": the cells must share one background, the screen's; cell (" <> show (i `mod` 40) <> ", "
                <> show (i / 40)
                <> ") has "
                <> show (pair00 (at cells (i / 40) (i `mod` 40)))
                <> ", cell (0, 0) "
                <> show backdrop
            )
        Nothing -> do
          bitmap <- traverse (multicolorByte name cells image) (Array.range 0 7999)
          pure
            { bitmap
            , screen: map (\c -> pair01 c * 16 + pair10 c) flat
            , colorRam: map pair11 flat
            , background: backdrop
            }

-- | The bitmap byte at offset `o`: 4 wide pixels of one row of one cell,
-- | each as its pair of bits, the leftmost in the highest two. The cells
-- | come as in `bitmapByte`.
multicolorByte :: String -> Array (Array MulticolorCell) -> Array (Array RGB) -> Int -> Either String Int
multicolorByte name cells image o = foldM (\byte i -> (\pair -> byte * 4 + pair) <$> pairAt (column * 8 + i * 2)) 0 (Array.range 0 3)
  where
  column = (o / 8) `mod` 40
  y = (o / 320) * 8 + o `mod` 8
  -- `at` is safe here: `multicolorMemory` checked both grids before
  -- calling this.
  pairAt x = pixelPair name (at cells (y / 8) column) x y (at image y x) (at image y (x + 1))

-- | The pair of bits for the wide pixel at `x` and `x + 1` in row `y`,
-- | from its two halves, `left` and `right`: `00` for the background, `01`,
-- | `10` or `11` for the cell's own colors. The background is tried first,
-- | so a pair the cell doesn't use, which holds the background's code, is
-- | never written.
pixelPair :: String -> MulticolorCell -> Int -> Int -> RGB -> RGB -> Either String Int
pixelPair name (MulticolorCell c) x y left right =
  if left /= right then
    Left
      ( name <> ": pixels (" <> show x <> ", " <> show y <> ") and (" <> show (x + 1) <> ", " <> show y
          <> ") differ, but they're one wide pixel; were the cells chosen for this image?"
      )
  else if left == c.color00 then Right 0
  else if left == c.color01 then Right 1
  else if left == c.color10 then Right 2
  else if left == c.color11 then Right 3
  else Left (name <> ": pixel (" <> show x <> ", " <> show y <> ") isn't one of its cell's colors; were the cells chosen for this image?")

-- | Where the file's parts go in the C64's memory: BASIC programs start at
-- | 2049. The video chip finds the colors and the bitmap where 53272 says,
-- | in steps of 1024 and 8192 (C64-Wiki: 53272); the viewer sets it to
-- | 3 × 16 + 8 = 56 for these two. Both lie outside 4096 to 8191, where
-- | the video chip sees the character ROM instead of RAM (C64-Wiki: VIC
-- | bank). That doesn't matter for what only the processor reads: the
-- | multicolor viewer's color RAM bytes, at 4096, and its routine, at 5120.
basicStart :: Int
basicStart = 0x0801

colorsStart :: Int
colorsStart = 0x0C00

colorRamStart :: Int
colorRamStart = 0x1000

swapStart :: Int
swapStart = 0x1400

bitmapStart :: Int
bitmapStart = 0x2000

-- | Where a Koala Painter file loads: its own address, which viewers read
-- | the parts from by their offsets.
koalaStart :: Int
koalaStart = 0x6000

-- | The color code most frequent along the picture's edge: the top and the
-- | bottom rows and, between them, the left and the right columns, 1,036
-- | pixels in all; on a tie, the lowest code. Each pixel's code comes from
-- | its cell, as its bit in the bitmap does (`pixelBit`'s rule: the
-- | background first). Only for grids and pixels `screenMemory` has
-- | checked.
edgeColor :: Array (Array HiresCell) -> Array (Array RGB) -> Int
edgeColor cells image = fromMaybe 0 (Array.findIndex (_ == most) counts)
  where
  edge =
    map (\x -> { x, y: 0 }) (Array.range 0 319)
      <> map (\x -> { x, y: 199 }) (Array.range 0 319)
      <> map (\y -> { x: 0, y }) (Array.range 1 198)
      <> map (\y -> { x: 319, y }) (Array.range 1 198)
  codeAt { x, y } =
    let
      HiresCell c = at cells (y / 8) (x / 8)
    in
      if at image y x == color c.background then c.background else c.foreground
  codes = map codeAt edge
  counts = map (\code -> Array.length (Array.filter (_ == code) codes)) (Array.range 0 15)
  most = foldl max 0 counts

-- | The element at row `r` and column `c`; only for indices a check has
-- | made safe.
at :: forall a. Array (Array a) -> Int -> Int -> a
at rows r c = unsafePartial (Array.unsafeIndex (Array.unsafeIndex rows r) c)

-- | The bitmap byte at offset `o`: 8 pixels of one row of one cell. The
-- | cells come row by row, 40 to a row of cells, each as 8 bytes, its top
-- | pixel row first.
bitmapByte :: String -> Array (Array HiresCell) -> Array (Array RGB) -> Int -> Either String Int
bitmapByte name cells image o = foldM (\byte i -> (\b -> byte * 2 + b) <$> foregroundBit (column * 8 + i)) 0 (Array.range 0 7)
  where
  column = (o / 8) `mod` 40
  y = (o / 320) * 8 + o `mod` 8
  -- `at` is safe here: `screenMemory` checked both grids before calling this.
  foregroundBit x = pixelBit name (at cells (y / 8) column) x y (at image y x)

-- | 1 for the cell's foreground, 0 for its background. The background is
-- | tried first, so a single-color cell gets 0 everywhere.
pixelBit :: String -> HiresCell -> Int -> Int -> RGB -> Either String Int
pixelBit name (HiresCell c) x y pixel =
  if pixel == color c.background then Right 0
  else if pixel == color c.foreground then Right 1
  else Left (name <> ": pixel (" <> show x <> ", " <> show y <> ") isn't one of its cell's colors; were the cells chosen for this image?")

-- | A cell's byte for the video chip: the foreground, the color of the 1
-- | bits, in the upper half; the background in the lower.
colorByte :: HiresCell -> Int
colorByte (HiresCell c) = c.foreground * 16 + c.background

-- | A two-byte number as the 6502 stores it, less significant byte first.
word :: Int -> Array Int
word n = [ n .&. 255, shr n 8 .&. 255 ]

-- | The bytes, then zeros up to `n` bytes in all: a part of a file and the
-- | gap after it, up to the next part's address.
padTo :: Int -> Array Int -> Array Int
padTo n bytes = bytes <> Array.replicate (n - Array.length bytes) 0

-- | The hires viewer, a BASIC program, as the C64 stores it:
-- |
-- | ```
-- | 10 B=PEEK(53280):D=PEEK(53265):M=PEEK(53272)
-- | 20 POKE 53265,D AND 239:POKE 53280,C:POKE 53272,56:POKE 53265,D OR 32
-- | 30 POKE 198,0
-- | 40 GET K$:IF K$="" THEN 40
-- | 50 POKE 53265,D AND 239:POKE 53272,M:POKE 53280,B:POKE 53265,D
-- | ```
-- |
-- | Line 10 notes the border color (53280) and the video chip's two
-- | registers (53265, 53272), to put them back at the end. Line 20 blanks
-- | the screen (bit 4 of 53265 off), so nothing half-set shows; sets the
-- | border to `border`'s color code (C above, written as its number);
-- | points the video chip at the colors and the bitmap
-- | (53272); then turns bitmap mode on (bit 5) and the screen back on.
-- | Line 30 empties the keyboard buffer (198 counts the keys in it), so a
-- | key pressed while loading doesn't end the picture at once; line 40
-- | waits for a key. Line 50 blanks the screen again, puts the registers
-- | and the border back, and shows the text screen, which the viewer never
-- | changed.
viewer :: Int -> Array Int
viewer border = program basicStart
  [ { number: 10, text: t "B" <> equals <> peek <> t "(53280):D" <> equals <> peek <> t "(53265):M" <> equals <> peek <> t "(53272)" }
  , { number: 20, text: poke <> t " 53265,D " <> and_ <> t " 239:" <> poke <> t (" 53280," <> show border <> ":") <> poke <> t " 53272,56:" <> poke <> t " 53265,D " <> or_ <> t " 32" }
  , { number: 30, text: poke <> t " 198,0" }
  , { number: 40, text: get <> t " K$:" <> if_ <> t " K$" <> equals <> t "\"\" " <> then_ <> t " 40" }
  , { number: 50, text: poke <> t " 53265,D " <> and_ <> t " 239:" <> poke <> t " 53272,M:" <> poke <> t " 53280,B:" <> poke <> t " 53265,D" }
  ]
  where
  t = chars

-- | The multicolor viewer, a BASIC program, as the C64 stores it:
-- |
-- | ```
-- | 10 B=PEEK(53280):C=PEEK(53281):D=PEEK(53265):E=PEEK(53270):M=PEEK(53272)
-- | 20 POKE 53265,D AND 239:SYS 5120
-- | 30 POKE 53280,G:POKE 53281,G:POKE 53272,56:POKE 53270,E OR 16:POKE 53265,D OR 32
-- | 40 POKE 198,0
-- | 50 GET K$:IF K$="" THEN 50
-- | 60 POKE 53265,D AND 239:SYS 5120
-- | 70 POKE 53272,M:POKE 53270,E:POKE 53281,C:POKE 53280,B:POKE 53265,D
-- | ```
-- |
-- | Line 10 notes the border and background colors (53280, 53281) and the
-- | video chip's three registers (53265, 53270, 53272), to put them back at
-- | the end. Line 20 blanks the screen, as the hires viewer does, and
-- | swaps the picture's colors into the color RAM (`swapRoutine`). Line 30
-- | sets the border and the background to `backdrop`'s color code (G
-- | above, written as its number), points the video chip at the colors and
-- | the bitmap (53272), turns multicolor (bit 4 of 53270) and bitmap mode
-- | (bit 5 of 53265) on, and the screen back on. Lines 40 and 50 wait for a
-- | key, as the hires viewer's 30 and 40 do. Line 60 blanks the screen
-- | again and swaps the text screen's colors back; line 70 puts the
-- | registers back and shows the text screen.
multicolorViewer :: Int -> Array Int
multicolorViewer backdrop = program basicStart
  [ { number: 10, text: t "B" <> equals <> peek <> t "(53280):C" <> equals <> peek <> t "(53281):D" <> equals <> peek <> t "(53265):E" <> equals <> peek <> t "(53270):M" <> equals <> peek <> t "(53272)" }
  , { number: 20, text: poke <> t " 53265,D " <> and_ <> t " 239:" <> sys <> t (" " <> show swapStart) }
  , { number: 30, text: poke <> t (" 53280," <> show backdrop <> ":") <> poke <> t (" 53281," <> show backdrop <> ":") <> poke <> t " 53272,56:" <> poke <> t " 53270,E " <> or_ <> t " 16:" <> poke <> t " 53265,D " <> or_ <> t " 32" }
  , { number: 40, text: poke <> t " 198,0" }
  , { number: 50, text: get <> t " K$:" <> if_ <> t " K$" <> equals <> t "\"\" " <> then_ <> t " 50" }
  , { number: 60, text: poke <> t " 53265,D " <> and_ <> t " 239:" <> sys <> t (" " <> show swapStart) }
  , { number: 70, text: poke <> t " 53272,M:" <> poke <> t " 53270,E:" <> poke <> t " 53281,C:" <> poke <> t " 53280,B:" <> poke <> t " 53265,D" }
  ]
  where
  t = chars

-- | The routine that swaps the color RAM (55296, $D800) with the bytes at
-- | `colorRamStart` (4096, $1000), at `swapStart` (5120, $1400), in the
-- | 6502's machine code: 1024 bytes, the color RAM's four pages of 256,
-- | the 24 bytes past the screen's 1000 included, which the screen
-- | doesn't show:
-- |
-- | ```
-- | 1400  A2 00     LDX #$00
-- | 1402  BD 00 D8  LDA $D800,X     ; four times, for the pages
-- | 1405  BC 00 10  LDY $1000,X     ; $D8/$10 to $DB/$13
-- | 1408  9D 00 10  STA $1000,X
-- | 140B  98        TYA
-- | 140C  9D 00 D8  STA $D800,X
-- |       …
-- | 1436  E8        INX
-- | 1437  D0 C9     BNE $1402       ; 55 bytes back
-- | 1439  60        RTS
-- | ```
-- |
-- | Run twice, it puts everything back. Machine code, since a BASIC loop
-- | takes from 40 seconds to minutes each way on the C64; run in C64
-- | emulators in a test file, before it was written here.
swapRoutine :: Array Int
swapRoutine = [ 0xA2, 0x00 ] <> Array.concatMap page [ 0, 1, 2, 3 ] <> [ 0xE8, 0xD0, 0xC9, 0x60 ]
  where
  colorRam = 0xD8
  buffer = colorRamStart / 256
  page p = [ 0xBD, 0x00, colorRam + p, 0xBC, 0x00, buffer + p, 0x9D, 0x00, buffer + p, 0x98, 0x9D, 0x00, colorRam + p ]

-- | Text in a BASIC line: each character as its code, the same as ASCII for
-- | the characters the viewers use.
chars :: String -> Array Int
chars = map toCharCode <<< toCharArray

-- | The keywords the viewers use, each stored as one byte, its token
-- | (C64-Wiki: BASIC token).
peek :: Array Int
peek = [ 0xC2 ]

poke :: Array Int
poke = [ 0x97 ]

and_ :: Array Int
and_ = [ 0xAF ]

or_ :: Array Int
or_ = [ 0xB0 ]

get :: Array Int
get = [ 0xA1 ]

if_ :: Array Int
if_ = [ 0x8B ]

then_ :: Array Int
then_ = [ 0xA7 ]

equals :: Array Int
equals = [ 0xB2 ]

sys :: Array Int
sys = [ 0x9E ]

-- | BASIC lines as the C64 stores them from the address `start` on
-- | (C64-Wiki: BASIC token): each line the address of the next line and
-- | its number, both low byte first, then its text and a 0; two zero
-- | bytes end the program.
program :: Int -> Array { number :: Int, text :: Array Int } -> Array Int
program start lines = case Array.uncons lines of
  Nothing -> [ 0, 0 ]
  Just { head, tail } ->
    let
      next = start + 4 + Array.length head.text + 1
    in
      word next <> word head.number <> head.text <> [ 0 ] <> program next tail

-- | A color code's color, from the `c64` preset, which lists the colors in
-- | code order.
color :: Int -> RGB
color code = unsafePartial (NEA.unsafeIndex c64 code)

-- | A color's brightness as luma: 0.299 R + 0.587 G + 0.114 B.
luma :: RGB -> Number
luma (RGB p) = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b
