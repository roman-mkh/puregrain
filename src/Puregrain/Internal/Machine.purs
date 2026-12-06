-- | Helpers the machine modules (`Puregrain.Machine.*`) share. Internal:
-- | may change without notice.
module Puregrain.Internal.Machine
  ( isGrid
  , sizeOf
  , at
  , word
  , luma
  ) where

import Prelude

import Data.Array as Array
import Data.Int.Bits (shr, (.&.))
import Data.Maybe (maybe)
import Partial.Unsafe (unsafePartial)
import Puregrain.Pixel (RGB(..))

-- | Whether the rows form a grid of exactly `width` × `height`.
isGrid :: forall a. Int -> Int -> Array (Array a) -> Boolean
isGrid width height rows = Array.length rows == height && Array.all (\row -> Array.length row == width) rows

-- | "width x height", or, for rows of different lengths, how many rows:
-- | for a message about a grid of the wrong size.
sizeOf :: forall a. Array (Array a) -> String
sizeOf rows =
  if Array.all (\row -> Array.length row == width) rows then show width <> "x" <> show (Array.length rows)
  else show (Array.length rows) <> " rows of different lengths"
  where
  width = maybe 0 Array.length (Array.head rows)

-- | The element at row `r` and column `c`; only for indices a check has
-- | made safe.
at :: forall a. Array (Array a) -> Int -> Int -> a
at rows r c = unsafePartial (Array.unsafeIndex (Array.unsafeIndex rows r) c)

-- | A two-byte number, 0 to 65535, as the 6502 and the Z80 store it: the
-- | less significant byte first.
word :: Int -> Array Int
word n = [ n .&. 255, shr n 8 .&. 255 ]

-- | A color's brightness as luma: 0.299 R + 0.587 G + 0.114 B.
luma :: RGB -> Number
luma (RGB p) = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b
