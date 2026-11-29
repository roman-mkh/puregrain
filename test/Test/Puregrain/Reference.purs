module Test.Puregrain.Reference where

import Prelude

import Control.Monad.ST (ST, run)
import Data.Array as Array
import Data.Array.ST as STArray
import Data.Int (round, toNumber)
import Data.Maybe (Maybe(..))
import Puregrain.Internal.Noise (noise)
import Puregrain.Kernel (Kernel, Offset, offsets)
import Puregrain.Pixel (class MapChannels, class Scalable, mapChannels, scale)
import Puregrain.Quantize (Context, Quantize, runQuantize)

-- | Flattens a rectangular Array (Array a) into a single Array a,
-- | row-major (row 0 first, then row 1, ...).
flatten :: forall a. Array (Array a) -> Array a
flatten = Array.concat

-- | Splits a flat, row-major Array a back into `height` rows of
-- | `width` each. Assumes `Array.length flat == width * height`.
unflatten :: forall a. Int -> Int -> Array a -> Array (Array a)
unflatten width height flat =
  map (\y -> Array.slice (y * width) (y * width + width) flat) (Array.range 0 (height - 1))

-- | A direct, textbook implementation of error-diffusion dithering,
-- | independent of this library's `Fifo`/`DelayLine`/padding machinery.
-- | Used as a QuickCheck oracle: `ditherImage` (and each `Fifo`
-- | backend) is expected to produce EXACTLY the same result as this
-- | function for any kernel/image, since they implement the same
-- | mathematics via a different (padding/FIFO-based, streaming) route.
-- |
-- | Deliberately simple and easy to verify by hand: one mutable 2D
-- | buffer (`working`) accumulates diffused error and is read back
-- | before each pixel is quantized; a separate `output` buffer holds
-- | only the quantized values. No bounds-checking trickery beyond the
-- | direct `0 <= x' < width && 0 <= y' < height` check the mathematics
-- | itself calls for.
-- |
-- | Every row left to right; `referenceDitherIn` also does serpentine
-- | scanning. Assumes `image` is rectangular and non-empty.
referenceDither
  :: forall a
   . Ring a
  => Scalable a
  => Kernel
  -> Quantize a
  -> Array (Array a)
  -> Array (Array a)
referenceDither kernel quantize = referenceDitherIn AllLeftToRight kernel (runQuantize quantize)

-- | The same, with the quantizer already resolved: a function of the
-- | pixel's position and corrected value, as the library's drivers resolve
-- | one, once per image, with a conversion to light (for checking the
-- | drivers' plumbing with a gamma against this reference).
referenceDitherResolved
  :: forall a
   . Ring a
  => Scalable a
  => Kernel
  -> (Context -> a -> a)
  -> Array (Array a)
  -> Array (Array a)
referenceDitherResolved = referenceDitherIn AllLeftToRight

-- | The order the reference visits the pixels in: every row left to right,
-- | or alternating, serpentine scanning as the textbooks define it: the
-- | odd rows (counted from 0) right to left, with each offset mirrored, so
-- | a pixel at x sends its error to x - dx instead of x + dx. Written out
-- | here directly, in image coordinates, independently of the library's
-- | queues, which reach the same result by reversing them between rows.
data RowOrder = AllLeftToRight | Alternating

derive instance Eq RowOrder

-- | The reference in either row order, with a resolved quantizer.
referenceDitherIn
  :: forall a
   . Ring a
  => Scalable a
  => RowOrder
  -> Kernel
  -> (Context -> a -> a)
  -> Array (Array a)
  -> Array (Array a)
referenceDitherIn order kernel quantize = referenceDitherWeighted order (const (offsets kernel)) (\c _ v -> quantize c v)

-- | The reference with weights by tone, for gray: each pixel's error goes
-- | to `neighbours` with the weights of one row of the table, the row
-- | of the pixel's tone, `toneOf` its original value (before any error),
-- | rounded to the nearest whole row and kept within 0..255.
-- |
-- | - `RowOrder`: as for `referenceDitherIn`.
-- | - `Array { dx :: Int, dy :: Int }`: the neighbours.
-- | - `Int -> Array Number`: a row of the table, one weight per neighbour.
-- | - `Number -> Number`: the tone of an original value.
-- | - the quantizer, resolved, and the image.
referenceDitherByTone
  :: RowOrder
  -> Array { dx :: Int, dy :: Int }
  -> (Int -> Array Number)
  -> (Number -> Number)
  -> (Context -> Number -> Number)
  -> Array (Array Number)
  -> Array (Array Number)
referenceDitherByTone order neighbours row toneOf quantize =
  referenceDitherWeighted order (byToneOffsets neighbours row toneOf) (\c _ v -> quantize c v)

-- | The reference with weights by tone and a threshold raised as Zhou and
-- | Fang raise it, for gray: the decision gets, besides the position and
-- | the corrected value, the raise `noise × strength(tone) / 255`, the
-- | noise from the position (`Puregrain.Internal.Noise.noise`, pinned in
-- | its own spec), the strength by the tone's row.
referenceDitherByToneRaised
  :: RowOrder
  -> Array { dx :: Int, dy :: Int }
  -> (Int -> Array Number)
  -> (Int -> Number)
  -> (Number -> Number)
  -> (Context -> Number -> Number -> Number)
  -> Array (Array Number)
  -> Array (Array Number)
referenceDitherByToneRaised order neighbours row strengthAt toneOf decide =
  referenceDitherWeighted order (byToneOffsets neighbours row toneOf) \c original v ->
    decide c (toNumber (noise c.x c.y) * strengthAt (rowOf toneOf original) / 255.0) v

-- | The reference with weights by tone for any pixel type, each channel's
-- | weights the row of its own tone: neighbour k's weight is, channel by
-- | channel, entry k of the row of that channel's tone. For color with a
-- | palette, whose quantizer couples the channels, so that the image can't
-- | be split into gray planes.
-- |
-- | - `RowOrder`, the neighbours and the table's rows: as for
-- |   `referenceDitherByTone`.
-- | - `a -> a`: the tone of an original pixel, per channel.
-- | - the quantizer, resolved, and the image.
referenceDitherByToneChannels
  :: forall a
   . Ring a
  => MapChannels a
  => RowOrder
  -> Array { dx :: Int, dy :: Int }
  -> (Int -> Array Number)
  -> (a -> a)
  -> (Context -> a -> a)
  -> Array (Array a)
  -> Array (Array a)
referenceDitherByToneChannels order neighbours row toneOf quantize =
  referenceDitherPixelWeighted order offsetsFor (\c _ v -> quantize c v)
  where
  offsetsFor original =
    let tone = toneOf original
    in
      Array.mapWithIndex
        (\k n -> { dx: n.dx, dy: n.dy, weight: mapChannels (\t -> weightAt k (rowOf identity t)) tone })
        neighbours
  weightAt k i = case Array.index (row i) k of
    Just w -> w
    Nothing -> 0.0

rowOf :: (Number -> Number) -> Number -> Int
rowOf toneOf original = clamp 0 255 (round (toneOf original))

byToneOffsets :: Array { dx :: Int, dy :: Int } -> (Int -> Array Number) -> (Number -> Number) -> Number -> Array Offset
byToneOffsets neighbours row toneOf original =
  Array.zipWith (\n weight -> { dx: n.dx, dy: n.dy, weight }) neighbours (row (rowOf toneOf original))

-- | The reference's core: each pixel's error goes to the offsets that
-- | `offsetsFor` gives for its original value (a kernel's ignore it), and
-- | the decision gets the original value too (for a raise by its tone).
referenceDitherWeighted
  :: forall a
   . Ring a
  => Scalable a
  => RowOrder
  -> (a -> Array Offset)
  -> (Context -> a -> a -> a)
  -> Array (Array a)
  -> Array (Array a)
referenceDitherWeighted order offsetsFor =
  referenceDitherPixelWeighted order (map (\o -> { dx: o.dx, dy: o.dy, weight: scale o.weight one }) <<< offsetsFor)

-- | The reference's core, with a weight per neighbour that is a pixel,
-- | one number per channel, multiplied with the error channel by channel
-- | (a kernel's weight w is w in every channel: `scale w one`, so w × 1 ×
-- | the error, which is w × the error exactly).
referenceDitherPixelWeighted
  :: forall a
   . Ring a
  => RowOrder
  -> (a -> Array { dx :: Int, dy :: Int, weight :: a })
  -> (Context -> a -> a -> a)
  -> Array (Array a)
  -> Array (Array a)
referenceDitherPixelWeighted order offsetsFor quantize image =
  unflatten width height (run (ditherFlat width height (flatten image)))
  where
    width :: Int
    width = case Array.head image of
      Nothing -> 0
      Just row -> Array.length row

    height :: Int
    height = Array.length image

    ditherFlat :: forall r. Int -> Int -> Array a -> ST r (Array a)
    ditherFlat w h flat = do
      working <- STArray.thaw flat
      output <- STArray.thaw flat  -- placeholder contents; every cell is overwritten below

      let
        indexOf :: Int -> Int -> Int
        indexOf x y = y * w + x

      forE_ 0 h \y -> do
        let mirrored = order == Alternating && y `mod` 2 == 1
        forE_ 0 w \i -> do
          let
            x = if mirrored then w - 1 - i else i
            idx = indexOf x y
          maybeCorrected <- STArray.peek idx working
          case maybeCorrected of
            Nothing -> pure unit  -- unreachable: idx is always in range by construction
            Just corrected -> do
              let
                -- the pixel as it came in, before any error
                original = case Array.index flat idx of
                  Just v -> v
                  Nothing -> corrected  -- unreachable: idx is always in range
                quantized = quantize { x, y } original corrected
                err = corrected - quantized
              _ <- STArray.poke idx quantized output
              forOffsets_ (offsetsFor original) \{ dx, dy, weight } -> do
                let
                  x' = if mirrored then x - dx else x + dx
                  y' = y + dy
                when (x' >= 0 && x' < w && y' >= 0 && y' < h) do
                  maybeNeighbor <- STArray.peek (indexOf x' y') working
                  case maybeNeighbor of
                    Nothing -> pure unit  -- unreachable: bounds already checked
                    Just neighborVal -> do
                      _ <- STArray.poke (indexOf x' y') (neighborVal + weight * err) working
                      pure unit

      STArray.freeze output

    -- Small local helpers to avoid pulling in a Traversable-based loop
    -- (kept explicit/imperative on purpose — clarity for a reference
    -- implementation matters more than idiom here).
    forE_ :: forall r. Int -> Int -> (Int -> ST r Unit) -> ST r Unit
    forE_ lo hi f = go lo
      where
        go i = when (i < hi) do
          f i
          go (i + 1)

    forOffsets_ :: forall r. Array { dx :: Int, dy :: Int, weight :: a } -> ({ dx :: Int, dy :: Int, weight :: a } -> ST r Unit) -> ST r Unit
    forOffsets_ ks f = go 0
      where
        n = Array.length ks
        go i = when (i < n) do
          case Array.index ks i of
            Nothing -> pure unit
            Just o -> f o
          go (i + 1)