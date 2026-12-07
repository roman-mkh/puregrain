-- | The C64's multicolor screen. Internal: may change without notice;
-- | the public module is `Puregrain.Machine.C64`, which documents it.
module Puregrain.Internal.Machine.C64.Multicolor
  ( MulticolorCell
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
import Data.Either (Either(..))
import Data.Foldable (foldM, foldl)
import Data.Maybe (Maybe(..), fromJust, fromMaybe)
import Data.Traversable (traverse)
import Partial.Unsafe (unsafePartial)
import Puregrain.Cells (CellMode, CellPalette, cellMode, colorSet, withNoiseWeight, withPixelWidth)
import Puregrain.Internal.Machine (at, luma, word)
import Puregrain.Internal.Machine.C64 (and_, basicStart, bitmapPlace, bitmapStart, chars, checkScreen, color, colorRamStart, colorsStart, equals, get, if_, or_, padTo, peek, poke, program, swapStart, sys, then_)
import Puregrain.Palette (distance2)
import Puregrain.Pixel (RGB)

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
multicolorMemory name dithered@{ cells, image } = do
  checkScreen name "multicolor" dithered
  let
    flat = Array.concat cells
    -- `at` is safe from here on: `checkScreen` checked both grids.
    backdrop = pair00 (at cells 0 0)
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
-- | each as its pair of bits, the leftmost in the highest two, at
-- | `bitmapPlace`.
multicolorByte :: String -> Array (Array MulticolorCell) -> Array (Array RGB) -> Int -> Either String Int
multicolorByte name cells image o = foldM (\byte i -> (\pair -> byte * 4 + pair) <$> pairAt (column * 8 + i * 2)) 0 (Array.range 0 3)
  where
  { column, y } = bitmapPlace o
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

-- | Where a Koala Painter file loads: its own address, which viewers read
-- | the parts from by their offsets.
koalaStart :: Int
koalaStart = 0x6000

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
