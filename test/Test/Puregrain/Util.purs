module Test.Puregrain.Util where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Either (Either(..))
import Data.Foldable (and, foldl)
import Data.Maybe (Maybe(..), maybe)
import Data.Number (infinity)
import Data.String (Pattern(..), contains)
import Effect (Effect)
import Effect.Exception (message, try)
import Data.Ord (abs)
import Data.List.Lazy as LL
import Partial.Unsafe (unsafePartial)

import Puregrain.Gamma (Gamma, gamma1p2, gamma1p5, gamma1p8, gammaSrgb)
import Puregrain.Internal.Gamma (conversionFor)
import Puregrain.Internal.Quantize (compileQuantize)
import Puregrain.Kernel (Kernel, Offset, fromOffsets)
import Puregrain.Ordered (ThresholdMap, bayer, compileThresholdMap)
import Puregrain.Pixel (class ColorChannels, RGB(..))
import Puregrain.Quantize (Quantize, runQuantize)
import Puregrain.Internal.State (RowLayer)

-- | The four curves other than `gammaOff`, by name, for tests that run
-- | under each.
curves :: Array { name :: String, gamma :: Gamma }
curves =
  [ { name: "gamma1p2", gamma: gamma1p2 }
  , { name: "gamma1p5", gamma: gamma1p5 }
  , { name: "gamma1p8", gamma: gamma1p8 }
  , { name: "gammaSrgb", gamma: gammaSrgb }
  ]

-- | Black and white's decision with the cut raised, written here: the cut
-- | at 128, raised by the fraction of 0..255.
raisedThreshold :: Number -> Number -> Number -> Number
raisedThreshold cut raise v = if v < cut + raise * 255.0 then 0.0 else 255.0

-- | The nearest level's decision with the cut raised, written here, with
-- | `gammaOff`: the cut between two neighbouring levels their midpoint,
-- | raised by the fraction of their interval; the lowest level at or
-- | below it, the highest at or above.
raisedNearest :: Array Number -> Number -> Number -> Number
raisedNearest given raise v =
  let
    levels = Array.nub given
    lowest = foldl min infinity levels
    highest = foldl max (-infinity) levels
    lo = foldl max (-infinity) (Array.filter (_ <= v) levels)
    hi = foldl min infinity (Array.filter (_ > v) levels)
  in
    if Array.length levels < 2 || v <= lowest then lowest
    else if v >= highest then highest
    else if v < (lo + hi) / 2.0 + raise * (hi - lo) then lo
    else hi

approxEqual :: Number -> Number -> Boolean
approxEqual a b = abs (a - b) < 0.0001

approxArrayEqual :: Array Number -> Array Number -> Boolean
approxArrayEqual xs ys =
  Array.length xs == Array.length ys
    && and (Array.zipWith approxEqual xs ys)

takeAsArray :: Int -> LL.List Number -> Array Number
takeAsArray n fifo = LL.toUnfoldable (LL.take n fifo)

takeLayersAsArray :: forall f a. Int -> LL.List (RowLayer f a) -> Array (RowLayer f a)
takeLayersAsArray n dl = LL.toUnfoldable (LL.take n dl)

-- | The six channel values the web-safe cube is built from, written out
-- | independently of `websafe216` (tests check the palette against it).
websafeSteps :: NonEmptyArray Number
websafeSteps = NEA.cons' 0.0 [ 51.0, 102.0, 153.0, 204.0, 255.0 ]

-- | Runs a quantizer at position (0, 0). Only meaningful for position-
-- | blind quantizers (`threshold`, `nearestLevel`, `nearestColor`, …),
-- | which give the same answer everywhere — PixelSpec checks that they do.
runAtOrigin :: forall a. Quantize a -> a -> a
runAtOrigin q = runQuantize q { x: 0, y: 0 }

-- | A quantizer's tone of an original pixel (in light), resolved as the
-- | drivers resolve it under the gamma, at position (0, 0).
toneAt :: forall a. ColorChannels a => Gamma -> Quantize a -> a -> a
toneAt gamma q = (compileQuantize (conversionFor gamma) q).tone { x: 0, y: 0 }

-- | A quantizer's decision with its cut raised (Zhou–Fang's threshold
-- | modulation), resolved under the gamma, at position (0, 0).
raisedAt :: forall a. ColorChannels a => Gamma -> Quantize a -> a -> a -> a
raisedAt gamma q = (compileQuantize (conversionFor gamma) q).quantizeRaised { x: 0, y: 0 }

-- | A neutral (gray) RGB pixel: the same value in every channel.
neutral :: Number -> RGB
neutral v = RGB { r: v, g: v, b: v }

-- | How many pixels of an RGB image are not neutral. A count rather than
-- | a Boolean, so a failing property reports how many pixels broke.
nonNeutralCount :: Array (Array RGB) -> Int
nonNeutralCount = Array.length <<< Array.filter (not <<< isNeutral) <<< Array.concat
  where
  isNeutral (RGB p) = p.r == p.g && p.g == p.b

-- | The n × n Bayer map, for tests that pass a valid side. Crashes
-- | otherwise: `bayer` itself returns `Nothing` there, and
-- | `Test.Puregrain.OrderedSpec` checks that it does.
bayerMap :: Int -> ThresholdMap
bayerMap n = unsafePartial case bayer n of
  Just m -> m

-- | A custom map from ranks that tests know are valid. Crashes
-- | otherwise; `Test.Puregrain.OrderedSpec` checks the rejections.
compiledMap :: Array (Array Int) -> ThresholdMap
compiledMap ranks = unsafePartial case compileThresholdMap ranks of
  Right m -> m

-- | A kernel from offsets that tests know are valid. Crashes otherwise;
-- | `Test.Puregrain.KernelSpec` checks the rejections.
validKernel :: Array Offset -> Kernel
validKernel list = unsafePartial case fromOffsets list of
  Right k -> k

-- | Runs `f` when the effect runs, not when it's built. (A leading `let`
-- | in a `do` block would be evaluated while building the effect, and an
-- | error thrown there would escape `try`.)
whenRun :: forall a. (Unit -> a) -> Effect a
whenRun f = pure unit >>= \_ -> pure (f unit)

-- | The error the computation `f` stops with, if any. `f` runs inside
-- | `try`, which is where the error surfaces; `f` must force the result.
errorOf :: forall a. (Unit -> a) -> Effect (Maybe String)
errorOf f = do
  result <- try (whenRun f)
  pure case result of
    Left err -> Just (message err)
    Right _ -> Nothing

mentions :: String -> Maybe String -> Boolean
mentions text = maybe false (contains (Pattern text))

-- | An independent reference for a quantizer's tone, as the definition
-- | reads: 0 with fewer than two distinct levels, at or below the lowest
-- | and 255 at or above the highest; else, with `lo` the highest level at
-- | or below the value and `hi` the lowest above it, (v − lo) × 255 /
-- | (hi − lo). The levels in any order, duplicates allowed.
referenceTone :: Array Number -> Number -> Number
referenceTone levels v =
  case Array.nub levels of
    distinct | Array.length distinct < 2 -> 0.0
    distinct ->
      let
        lowest = foldl min infinity distinct
        highest = foldl max (-infinity) distinct
        lo = foldl max (-infinity) (Array.filter (_ <= v) distinct)
        hi = foldl min infinity (Array.filter (_ > v) distinct)
      in
        if v <= lowest then 0.0 else if v >= highest then 255.0 else (v - lo) * 255.0 / (hi - lo)
