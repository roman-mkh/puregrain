module Test.Puregrain.DiffusionMechanicsSpec
  ( spec
  ) where

import Prelude

import Data.Array (mapWithIndex)
import Data.Array as Array
import Data.Array.NonEmpty as NEA
import Data.CatQueue (CatQueue)
import Data.Either (Either(..))
import Data.Foldable (for_)
import Data.Int (toNumber)
import Data.List.Lazy as LL
import Data.List as DL
import Data.Maybe (fromMaybe)
import Data.Tuple (Tuple(..))
import Partial.Unsafe (unsafeCrashWith)
import Test.QuickCheck (Result, (===))
import Test.Spec (Spec, describe, it)
import Test.Spec.QuickCheck (quickCheck)
import Type.Proxy (Proxy(..))

import Puregrain.Internal.Fifo (class Fifo)
import Puregrain.Internal.Gamma (noConversion)
import Puregrain.Internal.Image (ditherImageVia)
import Puregrain.Internal.Params (Diffusion(..), Scan, compileParams, defaults, raster, serpentine, withDiffusion, withKernel, withScan)
import Puregrain.Internal.WeightsByTone (fromRows, withStrength)
import Puregrain.Kernel (Kernel, offsets)
import Puregrain.Ordered (ordered)
import Puregrain.Quantize (Quantize, evenRamp, nearestLevel, quantize, quantizeWith, runQuantize, threshold)
import Test.Puregrain.Arbitrary (TestImage(..), TestKernel(..), TestLevels(..), TestStrength(..), TestTable(..))
import Test.Puregrain.Reference (RowOrder(..), referenceDitherByTone, referenceDitherByToneRaised, referenceDitherIn)
import Test.Puregrain.Util (bayerMap, raisedNearest, raisedThreshold, referenceTone)

-- | A fixed, simple, position-blind quantizer. These properties check the
-- | DIFFUSION MECHANICS (padding, Fifo backend, DelayLine growth) against
-- | an independent reference — not the quantizer — so a simple one is
-- | enough.
testQuantize :: Quantize Number
testQuantize = quantize \x -> if x < 128.0 then 0.0 else 255.0

-- | A threshold that varies with the pixel's position. If a backend gave
-- | any pixel a wrong position, its output would differ from the
-- | reference's, so agreement proves the positions match pixel for pixel.
positionalThreshold :: Quantize Number
positionalThreshold = quantizeWith \c v -> if v < toNumber (32 + (37 * c.x + 61 * c.y) `mod` 192) then 0.0 else 255.0

-- | Ordered dithering over three levels with the 4×4 Bayer map: the
-- | position-dependent quantizer the library actually ships, run through
-- | diffusion (the hybrid).
bayerHybrid :: Quantize Number
bayerHybrid = ordered (bayerMap 4) (evenRamp 3)

-- | Ignores the value and returns the pixel's position as x + 1000·y, so
-- | the dithered image shows exactly which position each pixel was given.
revealPosition :: Quantize Number
revealPosition = quantizeWith \c _ -> toNumber (c.x + 1000 * c.y)

runWith
  :: forall f
   . Fifo f
  => Proxy f
  -> Scan
  -> Kernel
  -> Quantize Number
  -> Array (Array Number)
  -> Array (Array Number)
runWith proxy scan kernel q image =
  ditherImageVia proxy noConversion (compileParams (defaults # withKernel kernel # withScan scan)) q image

-- | The library's scans, each with the reference's own row order for it.
scans :: Array { name :: String, scan :: Scan, order :: RowOrder }
scans =
  [ { name: "every row left to right", scan: raster, order: AllLeftToRight }
  , { name: "serpentine", scan: serpentine, order: Alternating }
  ]

agreesWithReference :: forall f. Fifo f => Proxy f -> Scan -> RowOrder -> Quantize Number -> TestKernel -> TestImage -> Result
agreesWithReference proxy scan order q (TestKernel kernel) (TestImage image) =
  runWith proxy scan kernel q image === referenceDitherIn order kernel (runQuantize q) image

-- | A generated table by tone as the library's diffusion. The generator's
-- | tables are always valid: its neighbours are `genOffsets`', its rows
-- | full.
byToneOf :: { neighbours :: Array { dx :: Int, dy :: Int }, rows :: Array (Array Number) } -> Diffusion
byToneOf t = case fromRows t.neighbours t.rows of
  Right table -> ByTone (\_ -> table)
  Left problem -> unsafeCrashWith ("a generated table by tone was rejected: " <> problem)

-- | The same with a strength by tone, as Zhou and Fang's method has.
byToneWithStrength :: { neighbours :: Array { dx :: Int, dy :: Int }, rows :: Array (Array Number) } -> Array Number -> Diffusion
byToneWithStrength t m = case fromRows t.neighbours t.rows >>= withStrength m of
  Right table -> ByTone (\_ -> table)
  Left problem -> unsafeCrashWith ("a generated table with a strength was rejected: " <> problem)

strengthOf :: Array Number -> Int -> Number
strengthOf m i = fromMaybe 0.0 (Array.index m i)

rowOf :: Array (Array Number) -> Int -> Array Number
rowOf rows i = fromMaybe [] (Array.index rows i)

runByTone
  :: forall f
   . Fifo f
  => Proxy f
  -> Scan
  -> Diffusion
  -> Quantize Number
  -> Array (Array Number)
  -> Array (Array Number)
runByTone proxy scan diffusion q image =
  ditherImageVia proxy noConversion (compileParams (defaults # withDiffusion diffusion # withScan scan)) q image

-- | Against the reference, which scans serpentine as the textbooks do and
-- | looks each pixel's row up by `toneOf` its original value, written in
-- | the test, independently of the quantizer's tone.
agreesByTone :: forall f. Fifo f => Proxy f -> Quantize Number -> (Number -> Number) -> TestTable -> TestImage -> Result
agreesByTone proxy q toneOf (TestTable t) (TestImage image) =
  runByTone proxy serpentine (byToneOf t) q image
    === referenceDitherByTone Alternating t.neighbours (rowOf t.rows) toneOf (runQuantize q) image

-- | Against the reference with the threshold raised: the decision written
-- | in the test (`decide`), the raise by the reference's own noise and
-- | strength lookup.
agreesRaised
  :: forall f
   . Fifo f
  => Proxy f
  -> Quantize Number
  -> (Number -> Number)
  -> (Number -> Number -> Number)
  -> TestTable
  -> TestStrength
  -> TestImage
  -> Result
agreesRaised proxy q toneOf decide (TestTable t) (TestStrength m) (TestImage image) =
  runByTone proxy serpentine (byToneWithStrength t m) q image
    === referenceDitherByToneRaised Alternating t.neighbours (rowOf t.rows) (strengthOf m) toneOf (\_ -> decide) image

spec :: Spec Unit
spec = describe "Puregrain.Internal.Image properties" do

  describe "weights by tone with a threshold raised (random tables and strengths)" do
    for_
      [ { label: "black and white, the cut raised", q: threshold 128.0, toneOf: identity, decide: raisedThreshold 128.0 }
      , { label: "three levels, the cut between two raised", q: nearestLevel (evenRamp 3), toneOf: referenceTone [ 0.0, 127.5, 255.0 ], decide: raisedNearest [ 0.0, 127.5, 255.0 ] }
      , { label: "a quantizer of one's own, which ignores the raise", q: testQuantize, toneOf: identity, decide: \_ v -> if v < 128.0 then 0.0 else 255.0 }
      ]
      \c ->
        describe ("agree with the independent reference, with " <> c.label) do
          it "CatQueue backend" do
            quickCheck (agreesRaised (Proxy :: Proxy CatQueue) c.q c.toneOf c.decide)
          it "List.Lazy backend" do
            quickCheck (agreesRaised (Proxy :: Proxy LL.List) c.q c.toneOf c.decide)
          it "List backend" do
            quickCheck (agreesRaised (Proxy :: Proxy DL.List) c.q c.toneOf c.decide)
          it "Array backend" do
            quickCheck (agreesRaised (Proxy :: Proxy Array) c.q c.toneOf c.decide)

    it "agree with the reference for random levels" do
      quickCheck \(TestLevels levels) (TestTable t) (TestStrength m) (TestImage image) ->
        runByTone (Proxy :: Proxy CatQueue) serpentine (byToneWithStrength t m) (nearestLevel levels) image
          === referenceDitherByToneRaised Alternating t.neighbours (rowOf t.rows) (strengthOf m) (referenceTone (NEA.toArray levels)) (\_ -> raisedNearest (NEA.toArray levels)) image

    it "a strength of 0 everywhere dithers as the table without one, bit for bit" do
      quickCheck \(TestLevels levels) (TestTable t) (TestImage image) ->
        runByTone (Proxy :: Proxy CatQueue) serpentine (byToneWithStrength t (Array.replicate 256 0.0)) (nearestLevel levels) image
          === runByTone (Proxy :: Proxy CatQueue) serpentine (byToneOf t) (nearestLevel levels) image

  describe "weights by tone (random tables)" do
    for_
      [ { label: "a threshold, whose tone is the value itself", q: testQuantize, toneOf: identity }
      , { label: "a position-dependent threshold", q: positionalThreshold, toneOf: identity }
      , { label: "three levels, whose tone is the position between two of them", q: nearestLevel (evenRamp 3), toneOf: referenceTone [ 0.0, 127.5, 255.0 ] }
      , { label: "ordered (Bayer 4×4) dithering over three levels", q: bayerHybrid, toneOf: referenceTone [ 0.0, 127.5, 255.0 ] }
      ]
      \c ->
        describe ("agree with the independent reference, with " <> c.label) do
          it "CatQueue backend" do
            quickCheck (agreesByTone (Proxy :: Proxy CatQueue) c.q c.toneOf)
          it "List.Lazy backend" do
            quickCheck (agreesByTone (Proxy :: Proxy LL.List) c.q c.toneOf)
          it "List backend" do
            quickCheck (agreesByTone (Proxy :: Proxy DL.List) c.q c.toneOf)
          it "Array backend" do
            quickCheck (agreesByTone (Proxy :: Proxy Array) c.q c.toneOf)

    it "agree with the reference for random levels, each pixel's row the position of its value between them" do
      quickCheck \(TestLevels levels) (TestTable t) (TestImage image) ->
        runByTone (Proxy :: Proxy CatQueue) serpentine (byToneOf t) (nearestLevel levels) image
          === referenceDitherByTone Alternating t.neighbours (rowOf t.rows) (referenceTone (NEA.toArray levels)) (runQuantize (nearestLevel levels)) image

    it "always scan serpentine, whatever the scan set" do
      quickCheck \(TestTable t) (TestImage image) ->
        runByTone (Proxy :: Proxy CatQueue) raster (byToneOf t) testQuantize image
          === runByTone (Proxy :: Proxy CatQueue) serpentine (byToneOf t) testQuantize image

    it "a table whose rows are all alike gives the kernel with those weights, bit for bit" do
      quickCheck \(TestKernel kernel) (TestImage image) ->
        let
          neighbours = map (\o -> { dx: o.dx, dy: o.dy }) (offsets kernel)
          rows = Array.replicate 256 (map _.weight (offsets kernel))
        in
          runByTone (Proxy :: Proxy CatQueue) serpentine (byToneOf { neighbours, rows }) testQuantize image
            === runWith (Proxy :: Proxy CatQueue) serpentine kernel testQuantize image

  for_ scans \s -> describe s.name do
    for_
      [ Tuple "a position-blind threshold" testQuantize
      , Tuple "a position-dependent threshold" positionalThreshold
      , Tuple "ordered (Bayer 4×4) dithering" bayerHybrid
      ]
      \(Tuple label q) ->
        describe ("agrees with the independent reference implementation, with " <> label) do
          it "CatQueue backend" do
            quickCheck (agreesWithReference (Proxy :: Proxy CatQueue) s.scan s.order q)
          it "List.Lazy backend" do
            quickCheck (agreesWithReference (Proxy :: Proxy LL.List) s.scan s.order q)
          it "List backend" do
            quickCheck (agreesWithReference (Proxy :: Proxy DL.List) s.scan s.order q)
          it "Array backend" do
            quickCheck (agreesWithReference (Proxy :: Proxy Array) s.scan s.order q)

    describe "pixel positions" do
      -- Under serpentine too: a row scanned right to left still gives each
      -- pixel its column counted from the left edge.
      it "each pixel's quantizer gets its own position: x from 0 in every row, y from 0 for the image" do
        quickCheck \(TestKernel kernel) (TestImage image) ->
          runWith (Proxy :: Proxy CatQueue) s.scan kernel revealPosition image
            === mapWithIndex (\y row -> mapWithIndex (\x _ -> toNumber (x + 1000 * y)) row) image
