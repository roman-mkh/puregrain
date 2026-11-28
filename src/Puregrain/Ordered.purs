-- | Ordered dithering: a quantizer whose decision between two
-- | neighbouring levels depends on the pixel's position, through a
-- | repeating grid of thresholds — a threshold map. The best known one is
-- | the Bayer matrix (Bryce E. Bayer, Kodak, 1973).
-- |
-- | It's an ordinary `Quantize`, so it works with `ditherImage` like any
-- | other quantizer. With `noDiffusion` (no error passed on), that gives
-- | pure ordered dithering; with any other kernel, the hybrid
-- | "threshold modulation": error diffusion keeps the tones right, and
-- | the map decides where the dots land. Background, formulas and what to
-- | look for: [docs/ordered-dithering.md](https://github.com/roman-mkh/puregrain/blob/master/docs/ordered-dithering.md).
module Puregrain.Ordered
  ( ThresholdMap
  , bayer
  , bayerMatrix
  , compileThresholdMap
  , thresholdAt
  , ordered
  ) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Either (Either(..))
import Data.Foldable (foldl)
import Data.Int (toNumber)
import Data.Maybe (Maybe(..), maybe)
import Data.Number (round)
import Puregrain.Internal.Gamma (isOff, toLightValue)
import Puregrain.Internal.Quantize (Quantize(..), ignoresRaise, levelsInLight, toneBetween)
import Partial.Unsafe (unsafePartial)

-- | A threshold map: a grid of thresholds, each strictly between 0 and 1,
-- | repeated across the image. Build one with `bayer` or
-- | `compileThresholdMap`; opaque, so every map is checked: rectangular
-- | and non-empty.
-- Precomputed, so `thresholdAt` looks a threshold up in O(1).
newtype ThresholdMap = ThresholdMap
  { width :: Int
  , height :: Int
  , thresholds :: Array Number -- row-major, width × height entries
  }

-- | The ranks of a Bayer matrix: the order in which its cells turn on.
-- |
-- | - `Int`: the side, a power of 2 (1, 2, 4, 8, …).
-- |
-- | `Nothing` for any other side. Built by the standard recursion from the
-- | 1 × 1 matrix `[[0]]`:
-- |
-- | ```
-- | M₂ₙ = | 4·Mₙ + 0   4·Mₙ + 2 |
-- |       | 4·Mₙ + 3   4·Mₙ + 1 |
-- | ```
-- |
-- | so `bayerMatrix 2 == Just [[0, 2], [3, 1]]`, and every rank from 0 to
-- | n² − 1 appears exactly once. The result has n² entries: mind the size
-- | for large `n`.
bayerMatrix :: Int -> Maybe (Array (Array Int))
bayerMatrix n = if isPowerOf2 n then Just (build n) else Nothing
  where
    build m
      | m <= 1 = [ [ 0 ] ]
      | otherwise =
          let
            half = build (m / 2)
            quadrant offset = map (map (\rank -> 4 * rank + offset)) half
          in
            Array.zipWith (<>) (quadrant 0) (quadrant 2)
              <> Array.zipWith (<>) (quadrant 3) (quadrant 1)

isPowerOf2 :: Int -> Boolean
isPowerOf2 n
  | n == 1 = true
  | n < 1 || n `mod` 2 /= 0 = false
  | otherwise = isPowerOf2 (n / 2)

-- | The Bayer threshold map.
-- |
-- | - `Int`: the side, a power of 2 (1, 2, 4, 8, …).
-- |
-- | `Nothing` for any other side. The thresholds are `(rank + 0.5) / n²`
-- | for side `n` (see `compileThresholdMap`). `bayer 1` is 0.5 everywhere:
-- | `ordered` with it picks the nearer level, like `nearestLevel`.
-- |
-- | ```purescript
-- | -- pure 1-bit ordered dithering with the 8 × 8 map
-- | map (\m -> ditherImage noDiffusion (ordered m (evenRamp 2)) image) (bayer 8)
-- | ```
bayer :: Int -> Maybe ThresholdMap
bayer n = fromRanks <$> bayerMatrix n

-- | A threshold map from your own ranks: a clustered-dot screen or a
-- | blue-noise mask, say.
-- |
-- | - `Array (Array Int)`: the ranks, row by row: the order in which the
-- |   cells turn on as the input rises. The grid needn't be square, and
-- |   ranks may repeat or skip values.
-- |
-- | Each cell's threshold is `(rank + 0.5) / (maxRank + 1)`, strictly
-- | between 0 and 1. `Left` says what's wrong: no rows, an empty row, rows
-- | of different lengths, or a negative rank (rows and columns counted
-- | from 0).
compileThresholdMap :: Array (Array Int) -> Either String ThresholdMap
compileThresholdMap rows = case Array.head rows of
  Nothing -> Left "a threshold map needs at least one row"
  Just first
    | Array.null first -> Left "a threshold map's rows need at least one entry"
    | otherwise ->
        let
          width = Array.length first
        in
          case Array.findIndex (\row -> Array.length row /= width) rows of
            Just i ->
              Left
                ( "all rows of a threshold map must have the same length: row 0 has "
                    <> show width
                    <> " entries, row "
                    <> show i
                    <> " has "
                    <> show (maybe 0 Array.length (Array.index rows i))
                )
            Nothing -> case firstNegative of
              Just { row, column, rank } ->
                Left
                  ( "ranks in a threshold map must not be negative: row "
                      <> show row
                      <> ", column "
                      <> show column
                      <> " is "
                      <> show rank
                  )
              Nothing -> Right (fromRanks rows)
  where
    firstNegative = Array.findMap identity (Array.mapWithIndex negativeIn rows)
    negativeIn row cells =
      Array.findIndex (_ < 0) cells <#> \column ->
        { row, column, rank: unsafePartial (Array.unsafeIndex cells column) }

-- | Ranks to thresholds, for ranks already known to be valid.
fromRanks :: Array (Array Int) -> ThresholdMap
fromRanks rows = ThresholdMap
  { width: maybe 0 Array.length (Array.head rows)
  , height: Array.length rows
  , thresholds: map (\rank -> (toNumber rank + 0.5) / count) flat
  }
  where
    flat = Array.concat rows
    count = toNumber (foldl max 0 flat + 1)

-- | The threshold at a pixel's position; the map repeats across the image.
-- |
-- | - `ThresholdMap`: the map.
-- | - `{ x :: Int, y :: Int | r }`: the position, any record with `x` and
-- |   `y`, such as a quantizer's `Context`.
-- |
-- | Column `x` uses the map's column `x mod width`, row `y` its row
-- | `y mod height`.
thresholdAt :: forall r. ThresholdMap -> { x :: Int, y :: Int | r } -> Number
thresholdAt (ThresholdMap m) { x, y } =
  unsafePartial (Array.unsafeIndex m.thresholds ((y `mod` m.height) * m.width + x `mod` m.width))

-- | Ordered dithering over levels. For a value `v` between two
-- | neighbouring levels `lo` < `hi`, it picks `hi` exactly when
-- | `(v − lo) / (hi − lo)` is above the pixel's threshold, else `lo`.
-- |
-- | - `ThresholdMap`: the thresholds, from `bayer` or
-- |   `compileThresholdMap`.
-- | - `NonEmptyArray Number`: the levels, in any order; with 0 and 255,
-- |   classic 1-bit ordered dithering.
-- |
-- | A value at a level stays that level; values beyond the lowest or
-- | highest level snap to it, as accumulated error can push them there in
-- | the hybrid with error diffusion. For color, lift it with `perChannel`,
-- | which gives every channel the same position.
-- |
-- | With a gamma (`Puregrain.Dither.ditherImageWith`), `v`, `lo` and `hi`
-- | are amounts of light, so each pattern gives off the light it stands
-- | for; levels that aren't whole numbers are rounded first. With few
-- | patterns, such as `bayer 2` over two levels, the darkest grays then
-- | turn black: they're nearer to black's light than to the first
-- | pattern's.
-- The levels are sorted once per image, when the driver resolves the
-- quantizer, not per pixel.
ordered :: ThresholdMap -> NonEmptyArray Number -> Quantize Number
ordered thresholdMap levels = Quantize \conversion ->
  let
    gamma = conversion.gamma
    -- the levels as given with gammaOff (the same numbers as before
    -- gammas existed); with a curve, rounded to whole bytes and in light
    sorted = NEA.toArray (NEA.sort (map (toLightValue gamma) (if isOff gamma then levels else map round levels)))
    lastIndex = Array.length sorted - 1
    level i = unsafePartial (Array.unsafeIndex sorted i)
    lowest = level 0
    highest = level lastIndex
    -- Invariant: level (i − 1) <= v. Stops at the first level above v; the
    -- `i >= lastIndex` test also ends the scan for a NaN.
    go t v i =
      if i >= lastIndex || v < level i then pick t v (level (i - 1)) (level i)
      else go t v (i + 1)
    -- (v − lo) / (hi − lo) > t, without the division.
    pick t v lo hi = if v - lo > t * (hi - lo) then hi else lo
    between t v =
      if lastIndex == 0 || v <= lowest then lowest
      else if v >= highest then highest
      else go t v 1
    -- the tone: where a value lies between the levels the map chooses from
    tone = toneBetween (levelsInLight gamma levels)
    decide context v = between (thresholdAt thresholdMap context) v
  in
    -- the map modulates the threshold already: a raise is ignored
    { quantize: decide
    , quantizeRaised: ignoresRaise decide
    , tone: \_ v -> tone v
    }
