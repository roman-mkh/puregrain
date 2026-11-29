module Test.Puregrain.QuantizeSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Int (toNumber)
import Data.Foldable (for_)
import Data.Maybe (Maybe(..))
import Data.Number (round)
import Data.Ord (abs)
import Test.QuickCheck (Result(..), arbitrary, (===))
import Test.QuickCheck.Gen (choose, chooseInt, elements)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)
import Test.Spec.QuickCheck (quickCheck)

import Puregrain.Dither (defaults, ditherImage, ditherImageBy, fixedKernel, ostromoukhov, withDiffusion, withGamma, zhouFang)
import Puregrain.Kernel (floydSteinberg)
import Puregrain.Ordered (ordered)
import Puregrain.Palette (nearestColor)
import Puregrain.Palette.Presets (websafe216)
import Puregrain.Pixel (RGB(..), RGBA(..))
import Puregrain.Gamma (gammaOff)
import Puregrain.Internal.Gamma (toLightValue)
import Puregrain.Quantize (evenRamp, nearestLevel, perChannel, quantize, quantizeInLight, quantizeWith, runQuantize, threshold)
import Test.Puregrain.Arbitrary (genFractionalLevels, genImage, TestImage(..), TestKernel(..), TestLevels(..), TestLevelsRGBImage(..), TestRGB(..), TestRGBAImage(..), TestRGBImage(..), TestSample(..))
import Test.Puregrain.Util (bayerMap, curves, neutral, nonNeutralCount, raisedAt, referenceTone, runAtOrigin, toneAt)

-- | An independent reference for `nearestLevel`, written as the
-- | specification itself rather than as another fold: "the FIRST level
-- | in `levels` whose distance to `x` equals the minimum distance".
-- | That makes the earlier-wins tie-break explicit. (Deliberately not
-- | `Data.Foldable.minimumBy`: it breaks exact ties toward the LATER
-- | element — `if cmp x y == LT then x else y` — the opposite rule.)
referenceNearestLevel :: NonEmptyArray Number -> Number -> Number
referenceNearestLevel levels x =
  case NEA.find (\l -> abs (x - l) == minDist) levels of
    Just l -> l
    Nothing -> x -- unreachable: minDist is attained by some level
  where
  minDist = NEA.foldl1 min (map (\l -> abs (x - l)) levels)

red :: RGB -> Number
red (RGB p) = p.r

green :: RGB -> Number
green (RGB p) = p.g

blue :: RGB -> Number
blue (RGB p) = p.b

-- | Projects one channel out of an RGB image, as a grayscale plane.
plane :: (RGB -> Number) -> Array (Array RGB) -> Array (Array Number)
plane channel = map (map channel)

spec :: Spec Unit
spec = describe "Puregrain.Quantize" do

  describe "Context (the pixel's position)" do
    -- What makes runAtOrigin (used throughout these tests) sound.
    it "position-blind quantizers give the same answer at every position" do
      quickCheck do
        x <- chooseInt 0 4096
        y <- chooseInt 0 4096
        v <- choose (-128.0) 383.0
        t <- choose 0.0 255.0
        TestLevels levels <- arbitrary
        let sameEverywhere q = runQuantize q { x, y } v == runAtOrigin q v
        pure (Array.all sameEverywhere [ threshold t, nearestLevel levels ] === true)

    -- A quantizer that ignores the value and returns its position as
    -- x + 1000·y, making the position it was given directly visible.
    it "perChannel hands every channel the same position" do
      let revealPosition = quantizeWith \c _ -> toNumber (c.x + 1000 * c.y)
      runQuantize (perChannel revealPosition) { x: 3, y: 5 } (RGB { r: 0.0, g: 0.0, b: 0.0 })
        `shouldEqual` RGB { r: 5003.0, g: 5003.0, b: 5003.0 }

  describe "perChannel" do
    it "on Number, is the scalar quantizer itself, unchanged" do
      quickCheck \(TestLevels levels) (TestSample x) ->
        let q = nearestLevel levels
        in runAtOrigin (perChannel q) x === runAtOrigin q x

    it "on RGB, applies the scalar quantizer to each channel independently" do
      quickCheck \(TestLevels levels) (TestRGB p@(RGB c)) ->
        let q = runAtOrigin (nearestLevel levels)
        in runAtOrigin (perChannel (nearestLevel levels)) p
             === RGB { r: q c.r, g: q c.g, b: q c.b }

    -- The claim the whole scalarED design rests on: because RGB's
    -- Ring/Scalable instances are component-wise, and a perChannel
    -- quantizer can't couple channels, dithering an RGB image once
    -- must give — channel for channel, exactly — what dithering each
    -- channel plane separately as grayscale gives.
    it "dithering RGB via perChannel == dithering each channel plane separately (scalarED equivalence)" do
      quickCheck \(TestKernel kernel) (TestLevels levels) (TestRGBImage image) ->
        let
          q = nearestLevel levels
          out = ditherImage kernel (perChannel q) image
        in
          { r: plane red out, g: plane green out, b: plane blue out }
            ===
              { r: ditherImage kernel q (plane red image)
              , g: ditherImage kernel q (plane green image)
              , b: ditherImage kernel q (plane blue image)
              }

    -- The same for RGBA, whose alpha error diffusion treats like the
    -- other channels: four planes. Nothing else dithers RGBA, so this
    -- is also what runs its Ring and Scalable instances (found by a
    -- coverage run, 2026-11-17).
    it "dithering RGBA via perChannel == dithering each of its four planes separately" do
      quickCheck \(TestKernel kernel) (TestLevels levels) (TestRGBAImage image) ->
        let
          q = nearestLevel levels
          out = ditherImage kernel (perChannel q) image
          planeOf channel = map (map (\(RGBA p) -> channel p))
        in
          { r: planeOf _.r out, g: planeOf _.g out, b: planeOf _.b out, a: planeOf _.a out }
            ===
              { r: ditherImage kernel q (planeOf _.r image)
              , g: ditherImage kernel q (planeOf _.g image)
              , b: ditherImage kernel q (planeOf _.b image)
              , a: ditherImage kernel q (planeOf _.a image)
              }

    -- The exact checks from docs/test-images.md, stated for arbitrary
    -- input (npm run check:cli runs them end to end on the test images).
    -- Both also follow from the equivalence above; kept as direct
    -- statements of the documented claims.
    it "an image whose every channel value is a level comes back unchanged (zero error), for any levels and kernel" do
      quickCheck \(TestKernel kernel) (TestLevelsRGBImage { levels, image }) ->
        ditherImage kernel (perChannel (nearestLevel levels)) image === image

    it "a neutral image stays exactly neutral, for any levels and kernel" do
      quickCheck \(TestKernel kernel) (TestLevels levels) (TestImage gray) ->
        nonNeutralCount (ditherImage kernel (perChannel (nearestLevel levels)) (map (map neutral) gray)) === 0

  describe "nearestLevel" do
    it "agrees with an independent reference (first level at minimum distance)" do
      quickCheck \(TestLevels levels) (TestSample x) ->
        runAtOrigin (nearestLevel levels) x === referenceNearestLevel levels x

    it "always returns one of the given levels" do
      quickCheck \(TestLevels levels) (TestSample x) ->
        NEA.elem (runAtOrigin (nearestLevel levels) x) levels === true

    it "is total for out-of-range input: below the lowest level snaps to it, above the highest snaps to that" do
      quickCheck \(TestLevels levels) (TestSample x) ->
        let
          lo = NEA.foldl1 min levels
          hi = NEA.foldl1 max levels
          result = runAtOrigin (nearestLevel levels) x
        in
          if x <= lo then result === lo
          else if x >= hi then result === hi
          else true === true

    it "a single-level set maps every input to that level" do
      quickCheck \(TestSample x) ->
        runAtOrigin (nearestLevel (NEA.singleton 42.0)) x === 42.0

    it "an input exactly equal to a level maps to that level" do
      let q = runAtOrigin (nearestLevel (evenRamp 4))
      q 0.0 `shouldEqual` 0.0
      q 85.0 `shouldEqual` 85.0
      q 170.0 `shouldEqual` 170.0
      q 255.0 `shouldEqual` 255.0

    it "breaks an exact tie in favor of the earlier level" do
      runAtOrigin (nearestLevel (NEA.cons' 0.0 [ 255.0 ])) 127.5 `shouldEqual` 0.0
      runAtOrigin (nearestLevel (NEA.cons' 255.0 [ 0.0 ])) 127.5 `shouldEqual` 255.0

    -- A file stores whole numbers, so the error is measured against the
    -- level rounded: with any curve, and with gammaOff too since 0.4.0.
    -- ordered (Puregrain.Ordered) rounds alike; checked here together, on
    -- whole images, so that the decision, the raise (Zhou–Fang) and the
    -- tone (both methods by tone) are all covered.
    it "rounds levels that aren't whole numbers: nearestLevel and ordered dither as with the levels rounded, under every gamma" do
      quickCheck do
        levels <- genFractionalLevels
        image <- genImage
        gamma <- elements (NEA.cons' gammaOff (map _.gamma curves))
        diffusion <- elements (NEA.cons' (fixedKernel floydSteinberg) [ ostromoukhov, zhouFang ])
        let
          params = defaults # withDiffusion diffusion # withGamma gamma
          dithered ls = { nearest: ditherImageBy params (nearestLevel ls) image, ordered: ditherImageBy params (ordered (bayerMap 4) ls) image }
        pure (dithered levels === dithered (map round levels))

    it "does not depend on the order levels are given in (away from ties)" do
      quickCheck \(TestLevels levels) (TestSample x) ->
        runAtOrigin (nearestLevel (NEA.reverse levels)) x
          === runAtOrigin (nearestLevel levels) x

  describe "evenRamp" do
    it "matches hand-computed ramps" do
      NEA.toArray (evenRamp 2) `shouldEqual` [ 0.0, 255.0 ]
      NEA.toArray (evenRamp 3) `shouldEqual` [ 0.0, 128.0, 255.0 ]
      NEA.toArray (evenRamp 4) `shouldEqual` [ 0.0, 85.0, 170.0, 255.0 ]
      NEA.toArray (evenRamp 5) `shouldEqual` [ 0.0, 64.0, 128.0, 191.0, 255.0 ]
      NEA.toArray (evenRamp 6) `shouldEqual` [ 0.0, 51.0, 102.0, 153.0, 204.0, 255.0 ]

    it "n <= 1 (including zero and negative) collapses to a single middle level, 128" do
      NEA.toArray (evenRamp 1) `shouldEqual` [ 128.0 ]
      NEA.toArray (evenRamp 0) `shouldEqual` [ 128.0 ]
      NEA.toArray (evenRamp (-3)) `shouldEqual` [ 128.0 ]

    it "for n >= 2: exactly n whole levels, from 0 to 255 inclusive, each within half a step of even spacing" do
      quickCheck do
        n <- chooseInt 2 64
        let
          ramp = evenRamp n
          levels = NEA.toArray ramp
          near i l = abs (l - 255.0 * toNumber i / toNumber (n - 1)) <= 0.5
        pure $
          { length: NEA.length ramp
          , first: NEA.head ramp
          , last: NEA.last ramp
          , whole: Array.all (\l -> l == round l) levels
          , nearEven: Array.all identity (Array.mapWithIndex near levels)
          }
            ===
              { length: n, first: 0.0, last: 255.0, whole: true, nearEven: true }

  describe "threshold" do
    it "below the cut maps to 0, at or above it to 255" do
      let q = runAtOrigin (threshold 128.0)
      q 127.9 `shouldEqual` 0.0
      q 128.0 `shouldEqual` 255.0
      q 128.1 `shouldEqual` 255.0

    it "is total for out-of-range input" do
      let q = runAtOrigin (threshold 128.0)
      q (-50.0) `shouldEqual` 0.0
      q 400.0 `shouldEqual` 255.0

    it "only ever outputs 0 or 255, for any cut and any input" do
      quickCheck \(TestSample t) (TestSample x) ->
        let out = runAtOrigin (threshold t) x
        in (out == 0.0 || out == 255.0) === true

    -- The relationship its doc comment claims: threshold 127.5 and the
    -- 2-level ramp differ only exactly at the cut, where threshold says
    -- 255 (not below the cut) and nearestLevel breaks the tie toward the
    -- earlier level, 0.
    it "agrees with nearestLevel (evenRamp 2) everywhere except exactly at 127.5" do
      quickCheck \(TestSample x) ->
        if x == 127.5 then Success
        else runAtOrigin (threshold 127.5) x === runAtOrigin (nearestLevel (evenRamp 2)) x
      runAtOrigin (threshold 127.5) 127.5 `shouldEqual` 255.0
      runAtOrigin (nearestLevel (evenRamp 2)) 127.5 `shouldEqual` 0.0

  -- Zhou–Fang's threshold modulation: the cut between two levels moves up
  -- by a fraction of their interval (raisedAt).
  describe "the raised decision" do
    it "with a raise of 0, decides as without one (away from exact ties)" do
      quickCheck \(TestLevels levels) (TestSample v) (TestSample t) ->
        let same q = raisedAt gammaOff q 0.0 v == runAtOrigin q v
        in Array.all same [ threshold t, nearestLevel levels, ordered (bayerMap 4) levels, quantize (\x -> x / 2.0) ] === true

    it "raises the threshold by the fraction of 0..255" do
      map (\r -> raisedAt gammaOff (threshold 128.0) r 200.0) [ 0.0, 0.2, 0.3 ] `shouldEqual` [ 255.0, 255.0, 0.0 ]

    it "raises the nearest level's cut by the fraction of the interval around the value" do
      -- 3 levels, 0, 128 and 255: the cut between 0 and 128 at 64, raised by
      -- 0.1 × 128 to 76.8; the one between 128 and 255 at 191.5, raised by
      -- 0.2 × 127 to 216.9
      map (\r -> raisedAt gammaOff (nearestLevel (evenRamp 3)) r 70.0) [ 0.0, 0.1 ] `shouldEqual` [ 128.0, 0.0 ]
      map (\r -> raisedAt gammaOff (nearestLevel (evenRamp 3)) r 200.0) [ 0.0, 0.2 ] `shouldEqual` [ 255.0, 128.0 ]
      -- outside the levels, the nearest end
      map (\r -> raisedAt gammaOff (nearestLevel (evenRamp 3)) r (-10.0)) [ 0.4 ] `shouldEqual` [ 0.0 ]

    it "perChannel raises each channel's cut by its own raise" do
      raisedAt gammaOff (perChannel (nearestLevel (evenRamp 2))) (RGB { r: 0.0, g: 0.4, b: 0.05 }) (RGB { r: 150.0, g: 150.0, b: 150.0 })
        `shouldEqual` RGB { r: 255.0, g: 0.0, b: 255.0 }

    it "is ignored by quantizers without a cut to raise: ordered dithering, palettes and one's own" do
      quickCheck \(TestLevels levels) (TestSample v) (TestRGB p) ->
        { ordered: raisedAt gammaOff (ordered (bayerMap 4) levels) 0.45 v, own: raisedAt gammaOff (quantize (\x -> x / 2.0)) 0.45 v, palette: raisedAt gammaOff (nearestColor websafe216) (RGB { r: 0.45, g: 0.45, b: 0.45 }) p }
          === { ordered: runAtOrigin (ordered (bayerMap 4) levels) v, own: v / 2.0, palette: runAtOrigin (nearestColor websafe216) p }

  describe "tone (where an original value lies between the levels around it)" do
    it "is the value itself for a quantizer that knows no levels, under any gamma" do
      quickCheck \(TestSample v) (TestSample t) ->
        let
          quantizers =
            [ threshold t
            , quantize (\x -> x)
            , quantizeWith (\_ x -> x)
            , quantizeInLight (\_ _ x -> x)
            ]
          plain gamma = Array.all (\q -> toneAt gamma q v == v) quantizers
        in
          Array.all plain (Array.cons gammaOff (map _.gamma curves)) === true

    it "nearestLevel: the position between the two levels around the value, scaled to 0..255" do
      quickCheck \(TestLevels levels) (TestSample v) ->
        toneAt gammaOff (nearestLevel levels) v === referenceTone (NEA.toArray levels) v

    it "nearestLevel: worked examples" do
      let tone levels = toneAt gammaOff (nearestLevel levels)
      -- 3 levels, 0, 128 and 255: 64 is halfway from 0 to 128, the 50%
      -- pattern, 127.5; 191.5 halfway from 128 to 255
      tone (evenRamp 3) 64.0 `shouldEqual` 127.5
      tone (evenRamp 3) 191.5 `shouldEqual` 127.5
      -- at a level: the start of the interval above
      tone (evenRamp 3) 128.0 `shouldEqual` 0.0
      -- 2 levels, 0 and 255: the value itself, exactly
      map (tone (evenRamp 2)) [ 0.0, 1.0, 100.0, 127.5, 254.0, 255.0 ] `shouldEqual` [ 0.0, 1.0, 100.0, 127.5, 254.0, 255.0 ]
      -- 5 levels, 0, 64, 128, 191 and 255: 255/64 times the distance to the
      -- level below
      map (tone (evenRamp 5)) [ 32.0, 70.0, 200.0 ] `shouldEqual` [ 127.5, 23.90625, 35.859375 ]
      -- outside the levels, and a single level
      map (tone (evenRamp 3)) [ -5.0, 300.0 ] `shouldEqual` [ 0.0, 255.0 ]
      tone (evenRamp 1) 30.0 `shouldEqual` 0.0

    it "nearestLevel under a curve: between the levels in light, rounded to whole bytes as it writes them" do
      for_ curves \c ->
        quickCheck \(TestLevels levels) (TestSample v) ->
          toneAt c.gamma (nearestLevel levels) v
            === referenceTone (map (toLightValue c.gamma <<< round) (NEA.toArray levels)) v

    it "perChannel: each channel's tone, from its own value" do
      quickCheck \(TestLevels levels) (TestRGB p@(RGB c)) ->
        let t = referenceTone (NEA.toArray levels)
        in toneAt gammaOff (perChannel (nearestLevel levels)) p === RGB { r: t c.r, g: t c.g, b: t c.b }
