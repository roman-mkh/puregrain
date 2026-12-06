-- | What the C64's two screen modes share: the colors by code, where a
-- | file's parts go in memory, and BASIC programs as the C64 stores them.
-- | Internal: may change without notice; the public module is
-- | `Puregrain.Machine.C64`.
module Puregrain.Internal.Machine.C64
  ( color
  , basicStart
  , colorsStart
  , colorRamStart
  , swapStart
  , bitmapStart
  , checkScreen
  , bitmapPlace
  , padTo
  , chars
  , program
  , peek
  , poke
  , and_
  , or_
  , get
  , if_
  , then_
  , equals
  , sys
  ) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty as NEA
import Data.Char (toCharCode)
import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.String.CodeUnits (toCharArray)
import Partial.Unsafe (unsafePartial)
import Puregrain.Internal.Machine (isGrid, sizeOf, word)
import Puregrain.Palette.Presets (c64)
import Puregrain.Pixel (RGB)

-- | A color code's color, from the `c64` preset, which lists the colors in
-- | code order.
color :: Int -> RGB
color code = unsafePartial (NEA.unsafeIndex c64 code)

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

-- | `Left` for an image that isn't 320 × 200 or cells that don't form the
-- | matching 40 × 25 grid, before anything reads the arrays by index.
-- | `name` is the caller's and `mode` the screen mode's ("hires",
-- | "multicolor"), for the messages.
checkScreen
  :: forall cell
   . String
  -> String
  -> { cells :: Array (Array cell), image :: Array (Array RGB) }
  -> Either String Unit
checkScreen name mode { cells, image } =
  if not (isGrid 320 200 image) then
    Left (name <> ": the image must be 320x200, a C64 " <> mode <> " screen; it's " <> sizeOf image)
  else if not (isGrid 40 25 cells) then
    Left (name <> ": the cells must form a 40x25 grid, one per 8x8 cell of the image; they're " <> sizeOf cells)
  else Right unit

-- | Where the bitmap byte at offset `o` belongs, in either mode: the column
-- | of its cell, 0 to 39, and its pixel row, 0 to 199. The cells come row
-- | by row, 40 to a row of cells, each as 8 bytes, its top pixel row first.
bitmapPlace :: Int -> { column :: Int, y :: Int }
bitmapPlace o = { column: (o / 8) `mod` 40, y: (o / 320) * 8 + o `mod` 8 }

-- | The bytes, then zeros up to `n` bytes in all: a part of a file and the
-- | gap after it, up to the next part's address.
padTo :: Int -> Array Int -> Array Int
padTo n bytes = bytes <> Array.replicate (n - Array.length bytes) 0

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
