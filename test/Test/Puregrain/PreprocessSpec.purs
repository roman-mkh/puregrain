module Test.Puregrain.PreprocessSpec (spec) where

import Prelude

import Data.Array ((..))
import Data.Array as Array
import Data.Array.NonEmpty as NEA
import Data.Foldable (and, foldl, for_)
import Data.Int (round, toNumber)
import Data.Maybe (fromMaybe)
import Data.Number (nan)
import Data.Ord (abs)
import Effect.Class (liftEffect)
import Test.QuickCheck ((<?>), (===))
import Test.QuickCheck.Gen (Gen, chooseInt, elements, vectorOf)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual, shouldSatisfy)
import Test.Spec.QuickCheck (quickCheck)

import Puregrain.Gamma (Gamma, gamma1p2, gamma1p5, gamma1p8, gammaOff, gammaSrgb, toLight)
import Puregrain.Pixel (RGB(..), RGBA(..))
import Puregrain.Preprocess (fit, flatten, placement)
import Test.Puregrain.Arbitrary (genByteRGB)
import Test.Puregrain.Util (curves, errorOf, mentions)

type Size = { width :: Int, height :: Int }

allGammas :: Array Gamma
allGammas = [ gammaOff, gamma1p2, gamma1p5, gamma1p8, gammaSrgb ]

genGamma :: Gen Gamma
genGamma = elements (NEA.cons' gammaOff [ gamma1p2, gamma1p5, gamma1p8, gammaSrgb ])

white :: RGB
white = RGB { r: 255.0, g: 255.0, b: 255.0 }

gray :: Int -> RGB
gray v = RGB { r: toNumber v, g: toNumber v, b: toNumber v }

channels :: RGB -> Array Number
channels (RGB c) = [ c.r, c.g, c.b ]

-- | A stored byte's light, by the public conversion.
lightOf :: Gamma -> Int -> Number
lightOf gamma b = toLight gamma (toNumber b)

-- | A mixed light back to a byte, as the definition reads: the number of
-- | half-steps b + 0.5 (b = 0 to 254) whose light is at or below it,
-- | counted one by one.
byteOfLight :: Gamma -> Number -> Int
byteOfLight gamma l = Array.length (Array.filter (\b -> toLight gamma (toNumber b + 0.5) <= l) (0 .. 254))

-- | `flatten` with `gammaOff`, in whole numbers: c·α + bg·(255 − α) over
-- | 255, rounded halves up. (No mix is ever exactly half-way: that would
-- | need 2·N ≡ 255 mod 510 for a whole N.)
flattenOff :: Int -> Int -> Int -> Int
flattenOff c bg alpha = (2 * (c * alpha + bg * (255 - alpha)) + 255) `div` 510

-- | `flatten` under a curve: the mix of the lights, back by the half-steps.
flattenCurve :: Gamma -> Int -> Int -> Int -> Int
flattenCurve gamma c bg alpha =
  let
    a = toNumber alpha / 255.0
  in
    byteOfLight gamma (lightOf gamma c * a + lightOf gamma bg * (1.0 - a))

-- | The overlap of scaled pixel t (of m along an axis of n picture pixels)
-- | with picture pixel i, in units of 1/m of a picture pixel: the
-- | intervals [t·n, (t+1)·n) and [i·m, (i+1)·m), plain fractions written
-- | with a common denominator.
overlap :: Int -> Int -> Int -> Int -> Int
overlap n m t i = max 0 (min ((t + 1) * n) ((i + 1) * m) - max (t * n) (i * m))

-- | `fit`, written independently: every screen pixel from its place in
-- | the scaled picture, every picture pixel weighed by its overlap (zero
-- | for most). With `gammaOff` in whole numbers, rounded halves up; under
-- | a curve the lights summed in the library's order (rows, and within a
-- | row its columns, each in order; adding a zero changes no sum), back
-- | by the half-steps. `off` tells `gammaOff`. Only for pictures of bytes.
referenceFit :: Gamma -> Boolean -> Size -> RGB -> Array (Array RGB) -> Array (Array RGB)
referenceFit gamma off screen background picture =
  map row (range screen.height)
  where
  ph = Array.length picture
  pw = fromMaybe 0 (Array.length <$> Array.head picture)
  p = placement screen { width: pw, height: ph }
  range k = if k <= 0 then [] else 0 .. (k - 1)
  row y = map (pixel y) (range screen.width)
  at j i = fromMaybe [] (Array.index picture j >>= \r -> Array.index r i <#> channels)
  pixel y x =
    let
      t = x - p.left
      s = y - p.top
    in
      if t < 0 || t >= p.width || s < 0 || s >= p.height then background
      else if p.width == pw && p.height == ph then fromMaybe background (Array.index picture s >>= \r -> Array.index r t)
      else toRGB (map (\k -> average s t k) [ 0, 1, 2 ])
  channel j i k = fromMaybe 0.0 (Array.index (at j i) k)
  average s t k =
    if off then
      let
        total = pw * ph
        sum = foldl (+) 0 do
          j <- range ph
          i <- range pw
          pure (overlap ph p.height s j * overlap pw p.width t i * roundInt (channel j i k))
      in
        toNumber ((2 * sum + total) `div` (2 * total))
    else
      let
        total = toNumber pw * toNumber ph
        sums = foldl
          ( \acc j ->
              acc + toNumber (overlap ph p.height s j)
                * foldl (\sr i -> sr + toNumber (overlap pw p.width t i) * lightOf gamma (roundInt (channel j i k))) 0.0 (range pw)
          )
          0.0
          (range ph)
      in
        toNumber (byteOfLight gamma (sums / total))
  toRGB cs = case cs of
    [ r, g, b ] -> RGB { r, g, b }
    _ -> background
  roundInt = round

genSize :: Int -> Int -> Gen Size
genSize lo hi = (\width height -> { width, height }) <$> chooseInt lo hi <*> chooseInt lo hi

genPicture :: Size -> Gen (Array (Array RGB))
genPicture size = vectorOf size.height (vectorOf size.width genByteRGB)

spec :: Spec Unit
spec = describe "Puregrain.Preprocess" do

  describe "placement" do
    it "gives the doc comment's examples" do
      placement { width: 256, height: 192 } { width: 6000, height: 4000 }
        `shouldEqual` { width: 288, height: 192, left: -16, top: 0 }
      placement { width: 256, height: 192 } { width: 100, height: 80 }
        `shouldEqual` { width: 100, height: 80, left: 78, top: 56 }

    it "scales only a picture larger than the screen both ways, never up, keeping its shape, covering the screen, centered" do
      quickCheck do
        screen <- genSize 1 400
        picture <- genSize 1 2000
        let
          p = placement screen picture
          larger = picture.width > screen.width && picture.height > screen.height
          shape =
            if p.width == screen.width then abs (2 * p.height * picture.width - 2 * picture.height * p.width) <= picture.width
            else abs (2 * p.width * picture.height - 2 * picture.width * p.height) <= picture.height
          covers = (p.width == screen.width && p.height >= screen.height) || (p.height == screen.height && p.width >= screen.width)
          ok =
            p.left == (screen.width - p.width) `div` 2
              && p.top == (screen.height - p.height) `div` 2
              && p.width <= picture.width
              && p.height <= picture.height
              &&
                if larger then covers && shape
                else p.width == picture.width && p.height == picture.height
        pure (ok <?> show { screen, picture, p })

  describe "flatten" do
    it "gives the doc comment's example" do
      flatten gammaOff white (RGBA { r: 200.0, g: 0.0, b: 0.0, a: 128.0 })
        `shouldEqual` RGB { r: 227.0, g: 127.0, b: 127.0 }

    it "with gammaOff, is the mix in whole numbers, rounded halves up, for every alpha" do
      quickCheck do
        c <- chooseInt 0 255
        bg <- chooseInt 0 255
        alpha <- chooseInt 0 255
        pure (flatten gammaOff (gray bg) (RGBA { r: toNumber c, g: toNumber c, b: toNumber c, a: toNumber alpha }) === gray (flattenOff c bg alpha))

    for_ curves \{ name, gamma } ->
      it ("under " <> name <> ", is the lights' mix back by the half-steps") do
        quickCheck do
          c <- chooseInt 0 255
          bg <- chooseInt 0 255
          alpha <- chooseInt 0 255
          pure (flatten gamma (gray bg) (RGBA { r: toNumber c, g: toNumber c, b: toNumber c, a: toNumber alpha }) === gray (flattenCurve gamma c bg alpha))

    it "keeps an opaque pixel and gives the background for a transparent one, under every gamma, each channel on its own" do
      quickCheck do
        RGB c <- genByteRGB
        bg <- genByteRGB
        let
          ok = and do
            gamma <- allGammas
            [ flatten gamma bg (RGBA { r: c.r, g: c.g, b: c.b, a: 255.0 }) == RGB c
            , flatten gamma bg (RGBA { r: c.r, g: c.g, b: c.b, a: 0.0 }) == bg
            ]
        pure (ok <?> show { color: RGB c, bg })

    it "rounds and clamps channels that aren't bytes, alpha and the background included" do
      flatten gammaOff (RGB { r: 300.0, g: -5.0, b: 99.5 }) (RGBA { r: 1.4, g: 254.6, b: nan, a: 0.2 })
        `shouldEqual` RGB { r: 255.0, g: 0.0, b: 100.0 }
      flatten gammaOff white (RGBA { r: 1.4, g: 254.6, b: nan, a: 254.5 })
        `shouldEqual` RGB { r: 1.0, g: 255.0, b: 0.0 }
      flatten gammaSrgb white (RGBA { r: -3.0, g: 1000.0, b: 7.49, a: 300.0 })
        `shouldEqual` RGB { r: 0.0, g: 255.0, b: 7.0 }

  describe "fit" do
    for_ ([ { name: "gammaOff", gamma: gammaOff, off: true } ] <> map (\c -> { name: c.name, gamma: c.gamma, off: false }) curves) \{ name, gamma, off } -> do
      it ("under " <> name <> ", equals the area averaging written out independently") do
        quickCheck do
          screen <- genSize 1 8
          size <- genSize 1 20
          picture <- genPicture size
          background <- genByteRGB
          pure (fit gamma screen background picture === referenceFit gamma off screen background picture)

      it ("under " <> name <> ", the same for a picture over twice the screen's size both ways") do
        quickCheck do
          screen <- genSize 1 5
          width <- chooseInt (2 * screen.width + 1) 30
          height <- chooseInt (2 * screen.height + 1) 30
          picture <- genPicture { width, height }
          pure (fit gamma screen white picture === referenceFit gamma off screen white picture)

    it "copies a picture of the screen's size, its channels rounded and clamped" do
      fit gammaSrgb { width: 2, height: 1 } white [ [ RGB { r: 1.5, g: -2.0, b: 300.0 }, RGB { r: 7.0, g: 8.0, b: nan } ] ]
        `shouldEqual` [ [ RGB { r: 2.0, g: 0.0, b: 255.0 }, RGB { r: 7.0, g: 8.0, b: 0.0 } ] ]

    it "keeps a flat picture flat under every gamma" do
      quickCheck do
        screen <- genSize 1 8
        size <- genSize 1 40
        color <- genByteRGB
        gamma <- genGamma
        let
          p = placement screen size
          result = fit gamma screen white (Array.replicate size.height (Array.replicate size.width color))
          inside y x = x >= p.left && x < p.left + p.width && y >= p.top && y < p.top + p.height
          ok = and do
            y <- 0 .. (screen.height - 1)
            x <- 0 .. (screen.width - 1)
            pure (fromMaybe false (Array.index result y >>= \r -> Array.index r x <#> \c -> c == (if inside y x then color else white)))
        pure (ok <?> show { screen, size, color })

    it "rounds and clamps the background" do
      fit gammaOff { width: 3, height: 1 } (RGB { r: 9.5, g: -1.0, b: 300.0 }) [ [ gray 1 ] ]
        `shouldEqual` [ [ RGB { r: 10.0, g: 0.0, b: 255.0 }, gray 1, RGB { r: 10.0, g: 0.0, b: 255.0 } ] ]

    it "puts a small picture on the background, centered" do
      fit gammaOff { width: 4, height: 3 } (gray 9) [ [ gray 1, gray 2 ] ]
        `shouldEqual`
          [ [ gray 9, gray 9, gray 9, gray 9 ]
          , [ gray 9, gray 1, gray 2, gray 9 ]
          , [ gray 9, gray 9, gray 9, gray 9 ]
          ]

    it "averages by area, rounded halves up: 3 × 2 pixels into 2 × 1" do
      -- the middle column splits half and half: (2·0 + 1·255) / 3 = 85, (1·255 + 2·254) / 3 = 254.33…;
      -- over two rows: (2·0 + 1·255 + 2·1 + 1·0) / 6 = 42.83…, (1·255 + 2·0 + 1·0 + 2·5) / 6 = 44.17…
      fit gammaOff { width: 2, height: 1 } white
        [ [ gray 0, gray 255, gray 254 ], [ gray 0, gray 255, gray 254 ] ]
        `shouldEqual` [ [ gray 85, gray 254 ] ]
      fit gammaOff { width: 2, height: 1 } white
        [ [ gray 0, gray 255, gray 0 ], [ gray 1, gray 0, gray 5 ] ]
        `shouldEqual` [ [ gray 43, gray 44 ] ]
      -- a half rounds up: (1 + 2) / 2 = 1.5
      fit gammaOff { width: 1, height: 1 } white [ [ gray 1, gray 2 ], [ gray 1, gray 2 ] ]
        `shouldEqual` [ [ gray 2 ] ]

    it "gives the background for an empty picture, and nothing for an empty screen" do
      fit gammaOff { width: 2, height: 2 } (gray 5) [] `shouldEqual` Array.replicate 2 (Array.replicate 2 (gray 5))
      fit gammaOff { width: 0, height: 3 } (gray 5) [ [ gray 1 ] ] `shouldEqual` Array.replicate 3 []
      fit gammaOff { width: -1, height: -1 } (gray 5) [ [ gray 1 ] ] `shouldEqual` []

    it "stops with an error on a row of another length" do
      err <- liftEffect $ errorOf \_ -> Array.length (fit gammaOff { width: 1, height: 1 } white [ [ gray 1, gray 2 ], [ gray 3 ] ])
      err `shouldSatisfy` mentions "row 1 has 1 pixels, the first row 2"
