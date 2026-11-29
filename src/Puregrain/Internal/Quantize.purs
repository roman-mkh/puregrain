-- | `Quantize`'s inside, for the drivers that resolve a quantizer once per
-- | run. Internal: may change without notice. `Puregrain.Quantize`
-- | re-exports the type, opaquely, with its constructors and runner.
module Puregrain.Internal.Quantize
  ( Quantize(..)
  , Context
  , Quantizer
  , CompiledQuantize
  , compileQuantize
  , ignoresRaise
  , raisedBetween
  , levelsAndCutsInLight
  , plainTone
  , toneBetween
  , levelsInLight
  ) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Number (round)
import Partial.Unsafe (unsafePartial)
import Puregrain.Internal.Gamma (Conversion, Gamma, isOff, toLightValue)

-- | A quantizer: picks a pixel's output value; `a` is the pixel type.
-- | Build one with `quantize`, or `quantizeWith` when the decision depends
-- | on the pixel's position; run one with `runQuantize`. Opaque, so its
-- | representation can change without breaking anyone.
-- |
-- | It gets the pixel's corrected value, with the error diffused into it
-- | already added, and must be total: accumulated error pushes values
-- | beyond the nominal range, below 0 or above 255, and the quantizer must
-- | still return a sensible value. `ditherImage` diffuses the difference
-- | between the corrected value and the output to the neighbours.
-- Inside: a function of the driver's conversion between stored values and
-- light, called once per run, before the first pixel, so that whatever
-- the quantizer prepares (converted levels, say) is prepared once. (The
-- comment above is what Pursuit shows, through the re-export.)
newtype Quantize a = Quantize (Conversion a -> CompiledQuantize a)

-- | Where the pixel being quantized sits: column `x` and row `y`, from 0
-- | at the top-left. A record so it can grow, with a seed say, without
-- | breaking quantizers: a helper that needs only some fields can take
-- | `forall r. { x :: Int, y :: Int | r }`.
type Context = { x :: Int, y :: Int }

-- | A quantizer's decision, resolved for one run: from the pixel's
-- | position and its corrected value (in light) to the written level (in
-- | light). What the core calls for each pixel.
type Quantizer a = Context -> a -> a

-- | What a quantizer becomes once the driver has given it the gamma's
-- | conversion: its targets (levels, palette colors, cell colors) converted
-- | to light once, before the first pixel.
-- |
-- | - `quantize`: the decision, `Quantizer a`.
-- | - `quantizeRaised`: the same with the cut between the two levels
-- |   around the value raised, per channel, by a fraction of their
-- |   interval (the second argument, `thresholdRaise`, from 0 up to
-- |   below one half: the threshold modulation of Zhou–Fang's method).
-- |   Quantizers without such a cut (palettes, ordered dithering,
-- |   quantizers of one's own) ignore it (`ignoresRaise`). Called only
-- |   with a raise: without one, the drivers call `quantize`, so every
-- |   kernel decides exactly as before.
-- | - `tone`: from the pixel's position and its original value (before
-- |   any error, in light) to its tone per channel, 0 to 255: where the
-- |   value lies between the two levels around it, scaled to 0..255. With
-- |   black and white, the value itself; for quantizers of one's own, the
-- |   value itself (`plainTone`); for palettes, the pixel's mean in every
-- |   channel; for cells, the share along
-- |   the cell's two colors, the same in every channel. What a method by
-- |   tone looks its weights up by (Ostromoukhov's: the pattern a row of
-- |   its table was tuned for has that share of the upper level's dots).
type CompiledQuantize a =
  { quantize :: Quantizer a
  , quantizeRaised :: Context -> a -> a -> a
  , tone :: Context -> a -> a
  }

-- | A quantizer resolved with the driver's conversion, once per run. Bind
-- | the result and call its functions for every pixel: calling
-- | `compileQuantize` again for each pixel would redo the quantizer's
-- | preparation each time, since PureScript shares nothing by itself.
compileQuantize :: forall a. Conversion a -> Quantize a -> CompiledQuantize a
compileQuantize conversion (Quantize q) = q conversion

-- | The raised decision of a quantizer without a cut to raise: its
-- | ordinary one, the raise ignored.
ignoresRaise :: forall a. Quantizer a -> Context -> a -> a -> a
ignoresRaise q context _ v = q context v

-- | A decision between sorted levels with the cut between two neighbours
-- | raised: the value takes the lower level below the cut plus `raise`
-- | times their interval, else the upper; the lowest level at or below it,
-- | the highest at or above.
-- |
-- | - `Array Number`: the levels, sorted ascending, without duplicates.
-- | - `Array Number`: the cuts, one between each two neighbours.
-- | - `Number`: the raise, a fraction of the interval.
-- | - `Number`: the value.
raisedBetween :: Array Number -> Array Number -> Number -> Number -> Number
raisedBetween levels cuts raise v =
  if lastIndex <= 0 || v <= level 0 then level 0
  else if v >= level lastIndex then level lastIndex
  else go 1
  where
  lastIndex = Array.length levels - 1
  level i = unsafePartial (Array.unsafeIndex levels i)
  cut i = unsafePartial (Array.unsafeIndex cuts i)
  -- Invariant: level (i − 1) <= v < highest; `i >= lastIndex` also ends
  -- the scan.
  go i =
    if i >= lastIndex || v < level i then
      let
        lo = level (i - 1)
        hi = level i
      in
        if v < cut (i - 1) + raise * (hi - lo) then lo else hi
    else go (i + 1)

-- | The levels a quantizer writes, in light, sorted and without
-- | duplicates, with the cuts between neighbours: their midpoints with
-- | `gammaOff`; under a curve, the midpoints on stored values (whole
-- | bytes, as written) converted to light, as `nearestLevel` decides.
levelsAndCutsInLight :: Gamma -> NonEmptyArray Number -> { levels :: Array Number, cuts :: Array Number }
levelsAndCutsInLight gamma given =
  { levels: map (toLightValue gamma) stored
  , cuts: Array.zipWith (\a b -> toLightValue gamma ((a + b) / 2.0)) stored (Array.drop 1 stored)
  }
  where
  stored = Array.nub (Array.sort (NEA.toArray (if isOff gamma then given else map round given)))

-- | The tone of a quantizer that knows no levels: the value itself, as
-- | with black and white.
plainTone :: forall a. Context -> a -> a
plainTone _ v = v

-- | Where a value lies between the two neighbouring levels around it,
-- | scaled to 0..255: (v − lo) × 255 / (hi − lo), multiplied first, so
-- | that with 2 levels the tone is the value itself exactly, and with
-- | 3 or 5 even levels a whole value's tone is whole. 0 at or below the
-- | lowest level, 255 at or above the highest, and 0 with a single level
-- | (no interval to lie in); at a level between two others, 0, the start
-- | of the interval above (255, the end of the one below, picks the same
-- | row of a symmetric table).
-- |
-- | - `Array Number`: the levels, sorted ascending, without duplicates.
-- | - `Number`: the value.
toneBetween :: Array Number -> Number -> Number
toneBetween levels =
  let
    lastIndex = Array.length levels - 1
    level i = unsafePartial (Array.unsafeIndex levels i)
    -- Invariant: level (i − 1) <= v < highest. Stops at the first level
    -- above v; `i >= lastIndex` also ends the scan.
    go v i =
      if i >= lastIndex || v < level i then
        let lo = level (i - 1)
        in (v - lo) * 255.0 / (level i - lo)
      else go v (i + 1)
  in
    \v ->
      if lastIndex <= 0 then 0.0
      else if v <= level 0 then 0.0
      else if v >= level lastIndex then 255.0
      else go v 1

-- | The levels a quantizer writes, in light, sorted and without
-- | duplicates, for `toneBetween`: as given with `gammaOff`, rounded to
-- | whole bytes under a curve (as `Puregrain.Quantize.nearestLevel` and
-- | `Puregrain.Ordered.ordered` round them there).
levelsInLight :: Gamma -> NonEmptyArray Number -> Array Number
levelsInLight gamma levels =
  Array.nub (Array.sort (map (toLightValue gamma) (NEA.toArray (if isOff gamma then levels else map round levels))))
