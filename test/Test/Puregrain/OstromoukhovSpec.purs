module Test.Puregrain.OstromoukhovSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Either (Either(..))
import Data.Foldable (all, for_, sum)
import Data.Int (toNumber)
import Data.List.Lazy as LL
import Data.Maybe (Maybe(..), fromMaybe)
import Data.Number (abs, round)
import Test.QuickCheck ((===))
import Test.QuickCheck.Gen (Gen, chooseInt, elements, vectorOf)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)
import Test.Spec.QuickCheck (quickCheck)

import Puregrain.Dither (Dithering, defaults, ditherImageBy, ditherRow, ditherRowsBy, initDitheringBy, ostromoukhov, raster, serpentine, withDiffusion, withGamma, withScan)
import Puregrain.Gamma (fromLight, toLight)
import Puregrain.Internal.Gamma (conversionFor, toLightValue)
import Puregrain.Internal.Ostromoukhov (coefficients, neighbours, ostromoukhovWeights)
import Puregrain.Internal.Quantize (compileQuantize)
import Puregrain.Internal.WeightsByTone (columns)
import Puregrain.Pixel (class Scalable, RGB(..))
import Puregrain.Quantize (evenRamp, nearestLevel, perChannel, runQuantize, threshold)
import Puregrain.Palette (nearestColor)
import Test.Puregrain.Arbitrary (genPalette, genByte, genImage, genLevels, genRGBImage)
import Test.Puregrain.Reference (RowOrder(..), referenceDitherByTone, referenceDitherByToneChannels)
import Test.Puregrain.Util (curves, referenceTone)

-- | The C sample's key levels, written out here from varcoeffED.c,
-- | independently of the module's table: right, down-left, down. Between
-- | two of them, the table's rows lie on the straight line from one to the
-- | other (the paper's assumption A2).
keyLevels :: Array { level :: Int, weights :: Array Number }
keyLevels =
  [ { level: 0, weights: [ 13.0, 0.0, 5.0 ] }
  , { level: 1, weights: [ 13.0, 0.0, 5.0 ] }
  , { level: 2, weights: [ 21.0, 0.0, 10.0 ] }
  , { level: 3, weights: [ 7.0, 0.0, 4.0 ] }
  , { level: 4, weights: [ 8.0, 0.0, 5.0 ] }
  , { level: 10, weights: [ 7.0, 3.0, 3.0 ] }
  , { level: 22, weights: [ 3.0, 2.0, 1.0 ] }
  , { level: 36, weights: [ 5.0, 3.0, 3.0 ] }
  , { level: 64, weights: [ 1.0, 1.0, 0.0 ] }
  , { level: 72, weights: [ 5.0, 7.0, 1.0 ] }
  , { level: 77, weights: [ 4.0, 1.0, 1.0 ] }
  , { level: 85, weights: [ 4.0, 1.0, 1.0 ] }
  , { level: 95, weights: [ 5.0, 3.0, 2.0 ] }
  , { level: 107, weights: [ 5.0, 3.0, 2.0 ] }
  , { level: 127, weights: [ 4.0, 1.0, 1.0 ] }
  ]

-- | Weights as shares of their sum.
shares :: Array Number -> Array Number
shares ws = map (_ / sum ws) ws

-- | The line between the key levels around a level, at that level.
onTheLine :: Int -> Array Number
onTheLine i = fromMaybe [] do
  lo <- Array.last (Array.filter (\k -> k.level <= i) keyLevels)
  hi <- Array.head (Array.filter (\k -> k.level >= i) keyLevels)
  let f = if hi.level == lo.level then 0.0 else toNumber (i - lo.level) / toNumber (hi.level - lo.level)
  pure (Array.zipWith (\a b -> a + (b - a) * f) (shares lo.weights) (shares hi.weights))

-- | The table by tone's rows, read back from its columns.
builtRows :: Array (Array Number)
builtRows = map (\i -> map (\n -> fromMaybe 0.0 (Array.index n.column i)) cols) (Array.range 0 255)
  where
  cols = columns (ostromoukhovWeights unit)

builtRow :: Int -> Array Number
builtRow i = fromMaybe [] (Array.index builtRows i)

-- | Every row through `ditherRow`, from the given start.
stepAll :: forall a. Ring a => Scalable a => Dithering a -> Array (Array a) -> Array (Array a)
stepAll start rows = (Array.foldl next { dithering: start, out: [] } rows).out
  where
  next acc row = case ditherRow acc.dithering row of
    Right r -> { dithering: r.next, out: Array.snoc acc.out r.row }
    Left _ -> acc

-- | 1 to 8 levels, whole bytes, in any order, repeats allowed.
genByteLevels :: Gen (NonEmptyArray Number)
genByteLevels = NEA.cons' <$> genByte <*> (chooseInt 0 7 >>= \n -> vectorOf n genByte)

-- | A flat patch, `width` × `height`, of one value.
flat :: Int -> Int -> Number -> Array (Array Number)
flat width height v = Array.replicate height (Array.replicate width v)

-- | A palette's tone: the pixel's mean, in every channel.
meanOf :: RGB -> RGB
meanOf (RGB p) = let m = (p.r + p.g + p.b) / 3.0 in RGB { r: m, g: m, b: m }

spec :: Spec Unit
spec = describe "Puregrain.Internal.Ostromoukhov" do

  describe "the table, as the C sample prints it" do
    it "has 128 rows of right, down-left and down, with their sum" do
      Array.length coefficients `shouldEqual` 128
      all (\row -> Array.length row == 4 && Array.index row 3 == Just (sum (Array.take 3 row))) coefficients
        `shouldEqual` true

    it "has the C sample's key levels, and every other row on the line between the two around it" do
      let
        off i row = case Array.index row 3 of
          Just s -> Array.zipWith (\a b -> abs (toNumber a / toNumber s - b)) (Array.take 3 row) (onTheLine i)
          Nothing -> [ 1.0 ]
        worst = Array.foldl max 0.0 (Array.concat (Array.mapWithIndex off coefficients))
      (worst < 1.0e-12) `shouldEqual` true

    it "starts and ends as the C sample does" do
      Array.index coefficients 0 `shouldEqual` Just [ 13, 0, 5, 18 ]
      Array.index coefficients 32 `shouldEqual` Just [ 108, 67, 56, 231 ]
      Array.index coefficients 64 `shouldEqual` Just [ 1, 1, 0, 2 ]
      Array.index coefficients 127 `shouldEqual` Just [ 4, 1, 1, 6 ]

  describe "the table by tone" do
    it "has the three neighbours, right, down-left and down, each with 256 weights" do
      map (\n -> { dx: n.dx, dy: n.dy, weights: Array.length n.column }) (columns (ostromoukhovWeights unit))
        `shouldEqual` [ { dx: 1, dy: 0, weights: 256 }, { dx: -1, dy: 1, weights: 256 }, { dx: 0, dy: 1, weights: 256 } ]
      neighbours `shouldEqual` [ { dx: 1, dy: 0 }, { dx: -1, dy: 1 }, { dx: 0, dy: 1 } ]

    it "holds each row's integers divided by their sum for tones 0 to 127, and those mirrored for 128 to 255" do
      let
        divided row = case Array.index row 3 of
          Just s -> map (\w -> toNumber w / toNumber s) (Array.take 3 row)
          Nothing -> []
        half = map divided coefficients
      builtRows `shouldEqual` (half <> Array.reverse half)

    it "passes on all the error at every tone: the weights add up to 1" do
      all (\row -> abs (sum row - 1.0) < 1.0e-12) builtRows `shouldEqual` true

  describe "ostromoukhov in the drivers" do
    -- The reference, written independently of the library's queues,
    -- scans serpentine and looks each pixel's row up by its tone.
    it "dithers as the independent reference does, the row by the position between the levels" do
      quickCheck do
        image <- genImage
        levels <- genLevels
        -- each quantizer with its tone, written independently: black and
        -- white's is the value, the levels' the position between two
        c <- elements (NEA.cons' { q: threshold 128.0, toneOf: identity } [ { q: nearestLevel levels, toneOf: referenceTone (NEA.toArray levels) } ])
        pure
          ( ditherImageBy (defaults # withDiffusion ostromoukhov) c.q image
              === referenceDitherByTone Alternating neighbours builtRow c.toneOf (runQuantize c.q) image
          )

    -- A palette couples the channels, so the picture can't be split into
    -- gray planes: the reference dithers it whole, every channel's weights
    -- by the pixel's mean.
    it "dithers a color image with a palette as the reference does, every channel's row by the pixel's mean" do
      quickCheck do
        image <- genRGBImage
        palette <- genPalette
        pure
          ( ditherImageBy (defaults # withDiffusion ostromoukhov) (nearestColor palette) image
              === referenceDitherByToneChannels Alternating neighbours builtRow meanOf (runQuantize (nearestColor palette)) image
          )

    it "always scans serpentine, whatever the scan set" do
      quickCheck do
        image <- genImage
        pure
          ( ditherImageBy (defaults # withDiffusion ostromoukhov # withScan raster) (threshold 128.0) image
              === ditherImageBy (defaults # withDiffusion ostromoukhov # withScan serpentine) (threshold 128.0) image
          )

    it "gives the same rows in memory, streamed and one at a time" do
      quickCheck do
        image <- genImage
        levels <- genLevels
        let
          params = defaults # withDiffusion ostromoukhov
          q = nearestLevel levels
          inMemory = ditherImageBy params q image
        pure
          ( { rows: LL.toUnfoldable (ditherRowsBy params q (LL.fromFoldable image)), each: stepAll (initDitheringBy params q) image }
              === { rows: inMemory, each: inMemory }
          )

    it "dithers an RGB image as its three planes dithered as gray, each channel by its own tone" do
      quickCheck do
        image <- genRGBImage
        levels <- genLevels
        let
          params = defaults # withDiffusion ostromoukhov
          plane channel = map (map channel) image
          gray = map (\channel -> ditherImageBy params (nearestLevel levels) (plane channel)) [ red, green, blue ]
          color = ditherImageBy params (perChannel (nearestLevel levels)) image
        pure (map (\channel -> map (map channel) color) [ red, green, blue ] === gray)

    for_ curves \c ->
      it ("under " <> c.name <> ", dithers in light as the reference does on rows taken to light and back") do
        quickCheck do
          image <- genImage
          levels <- genByteLevels
          let lightLevels = map (toLightValue c.gamma <<< round) (NEA.toArray levels)
          k <- elements (NEA.cons' { q: threshold 128.0, toneOf: identity } [ { q: nearestLevel levels, toneOf: referenceTone lightLevels } ])
          let
            inLight = map (map (toLight c.gamma)) image
            resolved = (compileQuantize (conversionFor c.gamma) k.q).quantize
            expected = map (map (fromLight c.gamma)) (referenceDitherByTone Alternating neighbours builtRow k.toneOf resolved inLight)
          pure (ditherImageBy (defaults # withDiffusion ostromoukhov # withGamma c.gamma) k.q image === expected)

    -- Between two levels, error diffusion is black and white scaled down:
    -- with the row chosen by the position between the levels, four levels
    -- (0, 85, 170, 255) at v up to 85 come out as black and white at 3v, dot
    -- for dot (0 for 0, 85 for 255), the patterns the table was tuned for.
    -- Four, since 85 is a third of 255 exactly: with three, the middle
    -- level is 128, not half of 255.
    it "dithers four levels as black and white, scaled: a flat v as a flat 3v" do
      for_ [ 10.0, 32.0, 64.0, 80.0 ] \v ->
        map (map (_ * 3.0)) (ditherImageBy (defaults # withDiffusion ostromoukhov) (nearestLevel (evenRamp 4)) (flat 64 32 v))
          `shouldEqual` ditherImageBy (defaults # withDiffusion ostromoukhov) (nearestLevel (evenRamp 2)) (flat 64 32 (3.0 * v))

red :: RGB -> Number
red (RGB p) = p.r

green :: RGB -> Number
green (RGB p) = p.g

blue :: RGB -> Number
blue (RGB p) = p.b
