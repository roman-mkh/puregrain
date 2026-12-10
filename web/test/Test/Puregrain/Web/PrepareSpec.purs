module Test.Puregrain.Web.PrepareSpec (spec) where

import Prelude

import Data.Array ((..))
import Data.Array as Array
import Data.ArrayBuffer.Types (Uint8ClampedArray)
import Data.Foldable (for_)
import Data.Int (round, toNumber)
import Data.Maybe (Maybe(..), fromMaybe)
import Data.Number (pow)
import Effect (Effect)
import Effect.Class (liftEffect)
import Puregrain.Gamma (toLight)
import Puregrain.Pixel (RGB(..), RGBA(..))
import Puregrain.Preprocess as Preprocess
import Puregrain.Web.Dither (gammaOf)
import Puregrain.Web.Prepare (Background, LightTables, backgroundFromHex, backgroundHex, backgroundShows, byteOfLight, fitOnto, flatten, hasTransparency, lightTables, screenToFit, white)
import Puregrain.Web.Settings (GammaName(..), MachineName(..), Target(..))
import Test.QuickCheck.Gen (Gen, chooseInt, randomSample', vectorOf)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)

foreign import rgbaOf :: Array Int -> Effect Uint8ClampedArray
foreign import valuesOf :: Uint8ClampedArray -> Effect (Array Int)

type Size = { width :: Int, height :: Int }

-- | A picture's RGBA values from a function of the position.
pictureOf :: Size -> (Int -> Int -> { r :: Int, g :: Int, b :: Int, a :: Int }) -> Array Int
pictureOf size f = do
  y <- 0 .. (size.height - 1)
  x <- 0 .. (size.width - 1)
  let p = f x y
  [ p.r, p.g, p.b, p.a ]

-- | Every gamma's name, off first.
gammaNames :: Array GammaName
gammaNames = [ GammaOff, Gamma1p2, Gamma1p5, Gamma1p8, GammaSrgb ]

-- | The four curves' names, for the tests in light.
curveNames :: Array GammaName
curveNames = [ Gamma1p2, Gamma1p5, Gamma1p8, GammaSrgb ]

-- | A curve's tables; every curve but off has them.
tablesOf :: GammaName -> LightTables
tablesOf name = fromMaybe { light: [], cuts: [] } (lightTables name)

rgbOf :: Background -> RGB
rgbOf c = RGB { r: toNumber c.r, g: toNumber c.g, b: toNumber c.b }

-- | RGBA values, four per pixel, as the library's rows of pixels.
rowsOf :: forall p. Int -> (Number -> Number -> Number -> Number -> p) -> Array Int -> Array (Array p)
rowsOf width pixel values = map row (0 .. (Array.length values / (4 * width) - 1))
  where
  row y = map (\x -> let v k = toNumber (fromMaybe 0 (Array.index values ((y * width + x) * 4 + k))) in pixel (v 0) (v 1) (v 2) (v 3)) (0 .. (width - 1))

-- | The library's rows of opaque pixels as RGBA values, as the loops give
-- | them.
valuesFrom :: Array (Array RGB) -> Array Int
valuesFrom rows = do
  RGB p <- Array.concat rows
  [ round p.r, round p.g, round p.b, 255 ]

-- | Where two lists of values first differ, for a failure's message.
firstDifference :: Array Int -> Array Int -> String
firstDifference got want =
  case Array.find (\i -> Array.index got i /= Array.index want i) (0 .. (max (Array.length got) (Array.length want) - 1)) of
    Just i -> "value " <> show i <> ": " <> show (Array.index got i) <> " against the library's " <> show (Array.index want i)
    Nothing -> "no difference"

-- | A random opaque picture, its size and a screen's, each side 1 to 60
-- | and 1 to 16: pictures larger, smaller, and larger one way only.
type FitCase = { picture :: Size, screen :: Size, values :: Array Int, background :: Background }

genFitCase :: Gen FitCase
genFitCase = do
  picture <- { width: _, height: _ } <$> chooseInt 1 60 <*> chooseInt 1 60
  screen <- { width: _, height: _ } <$> chooseInt 1 16 <*> chooseInt 1 16
  colors <- vectorOf (picture.width * picture.height) (vectorOf 3 genByte)
  background <- genBackground
  pure { picture, screen, values: Array.concat (map (_ <> [ 255 ]) colors), background }

genByte :: Gen Int
genByte = chooseInt 0 255

genBackground :: Gen Background
genBackground = { r: _, g: _, b: _ } <$> genByte <*> genByte <*> genByte

-- | sRGB's curve on the 0–255 scale, both ways, written with `pow` as the
-- | W3C's sample code has it: an independent reference for decision 6's
-- | examples (approximated by the standard, so used only where the result
-- | lies far from a half-step).
srgbToLight :: Number -> Number
srgbToLight v = let c = v / 255.0 in 255.0 * (if c <= 0.04045 then c / 12.92 else pow ((c + 0.055) / 1.055) 2.4)

srgbFromLight :: Number -> Number
srgbFromLight v = let l = v / 255.0 in 255.0 * (if l > 0.0031308 then 1.055 * pow l (1.0 / 2.4) - 0.055 else 12.92 * l)

spec :: Spec Unit
spec = describe "Puregrain.Web.Prepare" do
  describe "the background" do
    it "is written and read as six hex digits, as a color input gives them" do
      backgroundHex white `shouldEqual` "ffffff"
      backgroundHex { r: 42, g: 90, b: 200 } `shouldEqual` "2a5ac8"
      backgroundHex { r: 0, g: 5, b: 16 } `shouldEqual` "000510"
      backgroundFromHex "#2A5AC8" `shouldEqual` Just { r: 42, g: 90, b: 200 }
      backgroundFromHex "000510" `shouldEqual` Just { r: 0, g: 5, b: 16 }
      for_ [ "", "#12345", "#1234567", "zzzzzz", "#12 456" ] \s -> backgroundFromHex s `shouldEqual` Nothing

    it "shows under transparent parts, and around a fitted picture that doesn't fill the screen" do
      let screen = { width: 256, height: 192 }
      backgroundShows true Nothing `shouldEqual` true
      backgroundShows false Nothing `shouldEqual` false
      backgroundShows false (Just { screen, placement: Preprocess.placement screen { width: 100, height: 80 } }) `shouldEqual` true
      backgroundShows false (Just { screen, placement: Preprocess.placement screen { width: 6000, height: 4000 } }) `shouldEqual` false

  describe "flattening" do
    it "puts every value at every alpha onto a background as the library's flatten does, under every gamma" do
      let all = pictureOf { width: 256, height: 256 } \x y -> { r: y, g: 255 - y, b: (y * 37) `mod` 256, a: x }
      pixels <- liftEffect (rgbaOf all)
      random <- liftEffect (randomSample' 3 genBackground)
      for_ gammaNames \name -> for_ ([ white, { r: 0, g: 0, b: 0 }, { r: 42, g: 90, b: 200 } ] <> random) \bg -> do
        got <- liftEffect (valuesOf =<< flatten (lightTables name) pixels bg)
        let want = valuesFrom (map (map (Preprocess.flatten (gammaOf name) (rgbOf bg))) (rowsOf 256 (\r g b a -> RGBA { r, g, b, a }) all))
        when (got /= want) (fail ("differs from the library onto " <> backgroundHex bg <> " under " <> show name <> ", " <> firstDifference got want))

    it "finds transparency in any pixel's alpha" do
      opaque <- liftEffect (rgbaOf (pictureOf { width: 3, height: 2 } \_ _ -> { r: 1, g: 2, b: 3, a: 255 }))
      oneBelow <- liftEffect (rgbaOf (pictureOf { width: 3, height: 2 } \x y -> { r: 1, g: 2, b: 3, a: if x == 2 && y == 1 then 254 else 255 }))
      transparentOrNot <- liftEffect ((\a b -> [ a, b ]) <$> hasTransparency opaque <*> hasTransparency oneBelow)
      transparentOrNot `shouldEqual` [ false, true ]

  describe "in a curve's light (linear light's decision 6)" do
    it "has no tables for off" do
      (lightTables GammaOff == Nothing) `shouldEqual` true

    it "brings every byte back from its light, and goes up exactly at a half-step" do
      for_ curveNames \name -> do
        let
          t = tablesOf name
          gamma = gammaOf name
          wrong = Array.filter (\b -> byteOfLight t (toLight gamma (toNumber b)) /= b) (0 .. 255)
          atCuts = Array.filter (\b -> byteOfLight t (toLight gamma (toNumber b + 0.5)) /= b + 1) (0 .. 254)
          between = Array.filter (\b -> byteOfLight t ((toLight gamma (toNumber b) + toLight gamma (toNumber b + 0.5)) / 2.0) /= b) (0 .. 254)
        { name, wrong, atCuts, between } `shouldEqual` { name, wrong: [], atCuts: [], between: [] }
        { name, below: byteOfLight t (-1.0), above: byteOfLight t 300.0 } `shouldEqual` { name, below: 0, above: 255 }

    it "flattens half-transparent black over white to sRGB's gray of half the light, 187 or 188" do
      let
        expected alpha = round (srgbFromLight (srgbToLight 0.0 * a + srgbToLight 255.0 * (1.0 - a)))
          where
          a = toNumber alpha / 255.0
        halves = pictureOf { width: 2, height: 1 } \x _ -> { r: 0, g: 0, b: 0, a: 127 + x }
        reds values = Array.mapMaybe (Array.index values) [ 0, 4 ]
      pixels <- liftEffect (rgbaOf halves)
      inLight <- liftEffect (valuesOf =<< flatten (lightTables GammaSrgb) pixels white)
      stored <- liftEffect (valuesOf =<< flatten Nothing pixels white)
      reds inLight `shouldEqual` map expected [ 127, 128 ]
      reds inLight `shouldEqual` [ 188, 187 ]
      reds stored `shouldEqual` [ 128, 127 ]

    it "fits fine black and white lines, halved, to sRGB's gray of half the light, 188, not 128" do
      let lines = pictureOf { width: 8, height: 4 } \x _ -> let v = if x `mod` 2 == 0 then 0 else 255 in { r: v, g: v, b: v, a: 255 }
      pixels <- liftEffect (rgbaOf lines)
      inLight <- liftEffect (valuesOf =<< fitOnto (lightTables GammaSrgb) pixels { width: 8, height: 4 } { width: 4, height: 2 } white)
      stored <- liftEffect (valuesOf =<< fitOnto Nothing pixels { width: 8, height: 4 } { width: 4, height: 2 } white)
      Array.nub inLight `shouldEqual` [ 188, 255 ]
      Array.nub stored `shouldEqual` [ 128, 255 ]
      round (srgbFromLight ((srgbToLight 0.0 + srgbToLight 255.0) / 2.0)) `shouldEqual` 188

  describe "the fit, by decision 22" do
    it "fits only to a machine's screen, when asked, and a picture of another size" do
      let size = { width: 640, height: 480 }
      screenToFit AnyScreen true size `shouldEqual` Nothing
      screenToFit (Machine ZxSpectrumScreen) false size `shouldEqual` Nothing
      screenToFit (Machine ZxSpectrumScreen) true { width: 256, height: 192 } `shouldEqual` Nothing
      screenToFit (Machine ZxSpectrumScreen) true size `shouldEqual` Just { width: 256, height: 192 }
      screenToFit (Machine C64HiresScreen) true size `shouldEqual` Just { width: 320, height: 200 }

    it "places by the library's rule, as the roadmap's table says: scaled down, never up, to cover the screen, centered" do
      let screen = { width: 256, height: 192 }
      Preprocess.placement screen { width: 4000, height: 3000 } `shouldEqual` { width: 256, height: 192, left: 0, top: 0 }
      Preprocess.placement screen { width: 6000, height: 4000 } `shouldEqual` { width: 288, height: 192, left: -16, top: 0 }
      Preprocess.placement screen { width: 100, height: 80 } `shouldEqual` { width: 100, height: 80, left: 78, top: 56 }
      Preprocess.placement screen { width: 300, height: 100 } `shouldEqual` { width: 300, height: 100, left: -22, top: 46 }
      Preprocess.placement screen { width: 256, height: 192 } `shouldEqual` { width: 256, height: 192, left: 0, top: 0 }
      -- a tall picture: the width decides; an odd overflow crops one more row at the top
      Preprocess.placement screen { width: 1000, height: 5000 } `shouldEqual` { width: 256, height: 1280, left: 0, top: -544 }
      Preprocess.placement screen { width: 289, height: 192 } `shouldEqual` { width: 289, height: 192, left: -17, top: 0 }

    it "fits random pictures as the library's fit does, byte for byte, under every gamma" do
      cases <- liftEffect (randomSample' 150 genFitCase)
      for_ cases \c -> do
        pixels <- liftEffect (rgbaOf c.values)
        let picture = rowsOf c.picture.width (\r g b _ -> RGB { r, g, b }) c.values
        for_ gammaNames \name -> do
          got <- liftEffect (valuesOf =<< fitOnto (lightTables name) pixels c.picture c.screen c.background)
          let want = valuesFrom (Preprocess.fit (gammaOf name) c.screen (rgbOf c.background) picture)
          when (got /= want)
            (fail ("the fit differs for " <> show { picture: c.picture, screen: c.screen, background: c.background } <> " under " <> show name <> ", " <> firstDifference got want))

    it "fits a larger picture as the library's fit does, under every gamma: 300 × 220 onto the ZX Spectrum's screen" do
      let
        size = { width: 300, height: 220 }
        screen = { width: 256, height: 192 }
        values = pictureOf size \x y -> { r: (x * 37 + y * 11) `mod` 256, g: (x * y * 13) `mod` 256, b: (x + y * 7) `mod` 256, a: 255 }
        bg = { r: 42, g: 90, b: 200 }
      pixels <- liftEffect (rgbaOf values)
      for_ gammaNames \name -> do
        got <- liftEffect (valuesOf =<< fitOnto (lightTables name) pixels size screen bg)
        let want = valuesFrom (Preprocess.fit (gammaOf name) screen (rgbOf bg) (rowsOf size.width (\r g b _ -> RGB { r, g, b }) values))
        when (got /= want) (fail ("the fit differs under " <> show name <> ", " <> firstDifference got want))
