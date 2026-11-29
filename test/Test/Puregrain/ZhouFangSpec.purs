module Test.Puregrain.ZhouFangSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty as NEA
import Data.Either (Either(..))
import Data.Foldable (all, for_, sum)
import Data.Int (toNumber)
import Data.List.Lazy as LL
import Data.Maybe (Maybe(..), fromMaybe)
import Data.Number (abs)
import Test.QuickCheck ((===))
import Test.QuickCheck.Gen (elements)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)
import Test.Spec.QuickCheck (quickCheck)

import Puregrain.Dither (Dithering, defaults, ditherImageBy, ditherRow, ditherRowsBy, initDitheringBy, raster, serpentine, withDiffusion, withGamma, withScan, zhouFang)
import Puregrain.Gamma (fromLight, toLight)
import Puregrain.Internal.Gamma (toLightValue)
import Puregrain.Internal.Ostromoukhov (neighbours)
import Puregrain.Internal.WeightsByTone (columns, strength)
import Puregrain.Internal.ZhouFang (coefficients, strengthPercent, zhouFangWeights)
import Puregrain.Pixel (class Scalable, RGB(..))
import Puregrain.Quantize (evenRamp, nearestLevel, perChannel, runQuantize, threshold)
import Puregrain.Palette (nearestColor)
import Test.Puregrain.Arbitrary (genPalette, genImage, genLevels, genRGBImage)
import Test.Puregrain.Reference (RowOrder(..), referenceDitherByToneChannels, referenceDitherByToneRaised)
import Test.Puregrain.Util (curves, raisedNearest, raisedThreshold, referenceTone)

-- | The authors' code's rows at its key levels and where it differs from
-- | the paper, written out from tmed.cpp, independently of the module.
codeRows :: Array { level :: Int, weights :: Array Int }
codeRows =
  [ { level: 0, weights: [ 13, 0, 5 ] }
  , { level: 1, weights: [ 1300249, 0, 499250 ] }
  , { level: 40, weights: [ 45959, 24089, 29950 ] }
  , { level: 44, weights: [ 43024, 42131, 14826 ] }
  , { level: 102, weights: [ 35132, 36059, 28807 ] }
  , { level: 127, weights: [ 35269, 36066, 28664 ] }
  ]

-- | The code's strengths, in percent, at the paper's key levels and where
-- | the code departs from the paper's interpolation (80).
codeStrengths :: Array { level :: Int, percent :: Int }
codeStrengths =
  [ { level: 0, percent: 0 }, { level: 44, percent: 34 }, { level: 64, percent: 50 }, { level: 80, percent: 100 }
  , { level: 85, percent: 100 }, { level: 95, percent: 17 }, { level: 102, percent: 50 }, { level: 107, percent: 70 }
  , { level: 112, percent: 79 }, { level: 127, percent: 100 } ]

builtRows :: Array (Array Number)
builtRows = map (\i -> map (\n -> fromMaybe 0.0 (Array.index n.column i)) cols) (Array.range 0 255)
  where
  cols = columns (zhouFangWeights unit)

builtRow :: Int -> Array Number
builtRow i = fromMaybe [] (Array.index builtRows i)

builtStrength :: Int -> Number
builtStrength i = fromMaybe 0.0 (Array.index (strength (zhouFangWeights unit)) i)

-- | Every row through `ditherRow`, from the given start.
stepAll :: forall a. Ring a => Scalable a => Dithering a -> Array (Array a) -> Array (Array a)
stepAll start rows = (Array.foldl next { dithering: start, out: [] } rows).out
  where
  next acc row = case ditherRow acc.dithering row of
    Right r -> { dithering: r.next, out: Array.snoc acc.out r.row }
    Left _ -> acc

flat :: Int -> Int -> Number -> Array (Array Number)
flat width height v = Array.replicate height (Array.replicate width v)

red :: RGB -> Number
red (RGB p) = p.r

green :: RGB -> Number
green (RGB p) = p.g

blue :: RGB -> Number
blue (RGB p) = p.b

-- | A palette's tone: the pixel's mean, in every channel.
meanOf :: RGB -> RGB
meanOf (RGB p) = let m = (p.r + p.g + p.b) / 3.0 in RGB { r: m, g: m, b: m }

spec :: Spec Unit
spec = describe "Puregrain.Internal.ZhouFang" do

  describe "the tables, as the authors' code prints them" do
    it "has 128 rows of right, down-left and down, and 128 strengths" do
      { rows: Array.length coefficients, threes: all (\r -> Array.length r == 3) coefficients, strengths: Array.length strengthPercent }
        `shouldEqual` { rows: 128, threes: true, strengths: 128 }

    it "has the code's rows and strengths where the code and the paper part" do
      for_ codeRows \k -> Array.index coefficients k.level `shouldEqual` Just k.weights
      for_ codeStrengths \k -> Array.index strengthPercent k.level `shouldEqual` Just k.percent

  describe "the table by tone" do
    it "holds each row divided by its sum, and the strengths by 100, both mirrored to 256" do
      let
        divided row = map (\w -> toNumber w / toNumber (sum row)) row
        half = map divided coefficients
        strengths = map (\p -> toNumber p / 100.0) strengthPercent
      builtRows `shouldEqual` (half <> Array.reverse half)
      map builtStrength (Array.range 0 255) `shouldEqual` (strengths <> Array.reverse strengths)

    it "has Ostromoukhov's three neighbours, and passes on all the error at every tone" do
      map (\n -> { dx: n.dx, dy: n.dy }) (columns (zhouFangWeights unit)) `shouldEqual` neighbours
      all (\row -> abs (sum row - 1.0) < 1.0e-12) builtRows `shouldEqual` true

  describe "zhouFang in the drivers" do
    -- The reference raises the threshold by noise × strength(tone) / 255,
    -- and decides with the cut raised as written above.
    it "dithers as the independent reference does, with black and white and with levels" do
      quickCheck do
        image <- genImage
        levels <- genLevels
        c <- elements
          ( NEA.cons' { q: threshold 128.0, toneOf: identity, decide: \_ r v -> raisedThreshold 128.0 r v }
              [ { q: nearestLevel levels, toneOf: referenceTone (NEA.toArray levels), decide: \_ r v -> raisedNearest (NEA.toArray levels) r v } ]
          )
        pure
          ( ditherImageBy (defaults # withDiffusion zhouFang) c.q image
              === referenceDitherByToneRaised Alternating neighbours builtRow builtStrength c.toneOf c.decide image
          )

    -- A palette couples the channels, so the picture can't be split into
    -- gray planes: the reference dithers it whole, every channel's weights
    -- by the pixel's mean; a palette has no threshold to raise.
    it "dithers a color image with a palette as the reference does, every channel's row by the pixel's mean" do
      quickCheck do
        image <- genRGBImage
        palette <- genPalette
        pure
          ( ditherImageBy (defaults # withDiffusion zhouFang) (nearestColor palette) image
              === referenceDitherByToneChannels Alternating neighbours builtRow meanOf (runQuantize (nearestColor palette)) image
          )

    it "always scans serpentine, whatever the scan set" do
      quickCheck do
        image <- genImage
        pure
          ( ditherImageBy (defaults # withDiffusion zhouFang # withScan raster) (threshold 128.0) image
              === ditherImageBy (defaults # withDiffusion zhouFang # withScan serpentine) (threshold 128.0) image
          )

    it "gives the same rows in memory, streamed and one at a time" do
      quickCheck do
        image <- genImage
        levels <- genLevels
        let
          params = defaults # withDiffusion zhouFang
          q = nearestLevel levels
          inMemory = ditherImageBy params q image
        pure
          ( { rows: LL.toUnfoldable (ditherRowsBy params q (LL.fromFoldable image)), each: stepAll (initDitheringBy params q) image }
              === { rows: inMemory, each: inMemory }
          )

    -- The noise is shared by the channels, the strength each channel's own:
    -- a gray pass, which knows no channel, gives the same.
    it "dithers an RGB image as its three planes dithered as gray" do
      quickCheck do
        image <- genRGBImage
        levels <- genLevels
        let
          params = defaults # withDiffusion zhouFang
          plane channel = map (map channel) image
          gray = map (\channel -> ditherImageBy params (nearestLevel levels) (plane channel)) [ red, green, blue ]
          color = ditherImageBy params (perChannel (nearestLevel levels)) image
        pure (map (\channel -> map (map channel) color) [ red, green, blue ] === gray)

    for_ curves \c ->
      it ("under " <> c.name <> ", dithers in light as the reference does on rows taken to light and back") do
        quickCheck do
          image <- genImage
          let
            inLight = map (map (toLight c.gamma)) image
            cut = toLightValue c.gamma 128.0
            expected = map (map (fromLight c.gamma))
              (referenceDitherByToneRaised Alternating neighbours builtRow builtStrength identity (\_ r v -> raisedThreshold cut r v) inLight)
          pure (ditherImageBy (defaults # withDiffusion zhouFang # withGamma c.gamma) (threshold 128.0) image === expected)

    -- The raise is a fraction of the interval, the noise and the strength
    -- the same at the same tone and position: between two levels, Zhou–Fang
    -- too is its black-and-white self scaled down (four levels, as for
    -- Ostromoukhov: 85 is a third of 255 exactly).
    it "dithers four levels as black and white, scaled: a flat v as a flat 3v" do
      for_ [ 10.0, 32.0, 64.0, 80.0 ] \v ->
        map (map (_ * 3.0)) (ditherImageBy (defaults # withDiffusion zhouFang) (nearestLevel (evenRamp 4)) (flat 64 32 v))
          `shouldEqual` ditherImageBy (defaults # withDiffusion zhouFang) (nearestLevel (evenRamp 2)) (flat 64 32 (3.0 * v))
