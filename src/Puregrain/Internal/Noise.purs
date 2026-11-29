-- | White noise for threshold modulation (Zhou–Fang's method): a number
-- | from 0 to 127 for each pixel position, from a hash of the position, so
-- | that it doesn't depend on the order the pixels are visited in (rows
-- | streamed, the stepper, cells, serpentine scanning) and is the same on
-- | every engine. Internal: may change without notice.
module Puregrain.Internal.Noise
  ( noise
  , imul
  ) where

import Prelude

import Data.Int.Bits (shl, xor, zshr, (.&.))

-- | The noise at a position: 0 to 127, like C's `rand() % 128` in Zhou
-- | and Fang's formula, whose generator they leave to "the program
-- | library supplied with any programming languages" (their footnote 3).
-- | A fixed seed, so the same picture dithers alike every time.
-- |
-- | - `Int`, `Int`: the column and the row, from the image's top-left.
-- The hash: the two coordinates multiplied by large odd constants, mixed
-- with the seed, then MurmurHash3's 32-bit finalizer (fmix32), which
-- spreads every input bit over the output; the lowest 7 bits are the noise.
noise :: Int -> Int -> Int
noise x y = fmix32 (imul x (-1640531535) `xor` imul y (-2048144777) `xor` seed) .&. 127
  where
  seed = 0x2545F491

fmix32 :: Int -> Int
fmix32 h0 =
  let
    h1 = imul (h0 `xor` (h0 `zshr` 16)) (-2048144789)
    h2 = imul (h1 `xor` (h1 `zshr` 13)) (-1028477387)
  in
    h2 `xor` (h2 `zshr` 16)

-- | 32-bit multiplication, as JavaScript's `Math.imul`, exactly: from
-- | 16-bit halves, so that no product exceeds 2^53. PureScript's own `*`
-- | on `Int` compiles to `a * b | 0`, whose product loses its low bits
-- | once it passes 2^53 (the same on every engine, but not the 32-bit
-- | product a hash needs).
imul :: Int -> Int -> Int
imul a b = lowTimesB + (highTimesLow `shl` 16)
  where
  aLow = a .&. 0xFFFF
  aHigh = (a `zshr` 16) .&. 0xFFFF
  bLow = b .&. 0xFFFF
  bHigh = (b `zshr` 16) .&. 0xFFFF
  lowTimesB = aLow * bLow
  -- the cross terms; their high halves fall off the 32 bits after the shift
  highTimesLow = (aHigh * bLow + aLow * bHigh) .&. 0xFFFF
