module Test.Puregrain.MsxSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Either (Either(..), either)
import Data.Foldable (all, and, for_, sum)
import Data.Int (toNumber)
import Data.Maybe (Maybe(..), fromMaybe)
import Data.Traversable (traverse)
import Test.QuickCheck (Result(..), arbitrary, (===))
import Test.QuickCheck.Gen (Gen, chooseInt, elements, vectorOf)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual, shouldSatisfy)
import Test.Spec.QuickCheck (quickCheck)

import Puregrain.Cells (CellMode, cellColors, ditherCells, ditherCellsBy)
import Puregrain.Dither (DitherParams, defaults, withGamma, withKernel)
import Puregrain.Gamma (Gamma)
import Puregrain.Kernel (Kernel)
import Puregrain.Machine.Msx (Screen2Cell, background, foreground, mamePalette, screen2, screen2Cells, screen2Palette, screen2With)
import Puregrain.Palette.Presets (msx1)
import Puregrain.Pixel (RGB(..))
import Test.Puregrain.Arbitrary (TestCellQuantizer(..), TestKernel(..))
import Test.Puregrain.Util (curves, mentions)

hex :: Int -> RGB
hex n = RGB { r: toNumber (n / 65536), g: toNumber ((n / 256) `mod` 256), b: toNumber (n `mod` 256) }

-- | WebMSX's palette "V9928", for the codes 1 to 15, written out
-- | independently of the preset (WebMSX stores them as 0xAABBGGRR).
v9928 :: Array RGB
v9928 = map hex
  [ 0x000000, 0x40B74A, 0x75CF7E, 0x5956D7, 0x8077EF, 0xB85F51, 0x66DBEE, 0xD9665A
  , 0xFD8A7E, 0xCCC360, 0xDED088, 0x3BA142, 0xB667B4, 0xCCCCCC, 0xFFFFFF
  ]

-- | MAME's colors, for the codes 1 to 15, written out independently of
-- | the module.
mame :: Array RGB
mame = map hex
  [ 0x000000, 0x21C842, 0x5EDC78, 0x5455ED, 0x7D76FC, 0xD4524D, 0x42EBF5, 0xFC5554
  , 0xFF7978, 0xD4C154, 0xE6CE80, 0x21B03B, 0xC95BBA, 0xCCCCCC, 0xFFFFFF
  ]

-- | A code's color in a list of 15, which starts with code 1.
colorIn :: Array RGB -> Int -> RGB
colorIn colors code = fromMaybe (RGB { r: -1.0, g: -1.0, b: -1.0 }) (Array.index colors (code - 1))

luma :: RGB -> Number
luma (RGB p) = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b

-- | The squared distance between two colors, written out here.
distance :: RGB -> RGB -> Number
distance (RGB a) (RGB b) = sum (map (\d -> d * d) [ a.r - b.r, a.g - b.g, a.b - b.b ])

colorsOf :: CellMode Screen2Cell -> Screen2Cell -> NonEmptyArray RGB
colorsOf mode = cellColors <<< mode.palette

-- | Two cells look the same if their colors are the same set.
sameColors :: CellMode Screen2Cell -> Screen2Cell -> Screen2Cell -> Boolean
sameColors mode a b = all (\c -> NEA.elem c (colorsOf mode b)) (colorsOf mode a) && all (\c -> NEA.elem c (colorsOf mode a)) (colorsOf mode b)

-- | The pair of these two codes in a mode, whichever is its foreground.
pairIn :: CellMode Screen2Cell -> Int -> Int -> Maybe Screen2Cell
pairIn mode a b = NEA.find (\c -> (foreground c == a && background c == b) || (foreground c == b && background c == a)) mode.candidates

-- | Whether a picture made only of a mode's cells comes back unchanged
-- | from `dither`; for a `Left` in place of the mode, a failure with its
-- | message.
keepsValidCells :: Either String (CellMode Screen2Cell) -> (CellMode Screen2Cell -> Array (Array RGB) -> Array (Array RGB)) -> Gen Result
keepsValidCells (Left message) _ = pure (Failed message)
keepsValidCells (Right mode) dither = do
  picture <- genPicture mode
  pure (dither mode picture === picture)

leftOf :: forall a. Either String a -> Maybe String
leftOf = either Just (const Nothing)

-- | A picture made only of the mode's cells: 1 to 3 cells across, 1 to 4
-- | rows of cells (a cell is one pixel high), each pixel one of its
-- | cell's colors.
genPicture :: CellMode Screen2Cell -> Gen (Array (Array RGB))
genPicture mode = do
  columns <- chooseInt 1 3
  rows <- chooseInt 1 4
  vectorOf rows do
    cells <- vectorOf columns (elements mode.candidates)
    Array.concat <$> traverse (\c -> vectorOf 8 (elements (colorsOf mode c))) cells

-- | 15 colors with whole-number channels, any.
genColors :: Gen (NonEmptyArray RGB)
genColors = NEA.cons' <$> genColor <*> vectorOf 14 genColor
  where
  genColor = do
    r <- chooseInt 0 255
    g <- chooseInt 0 255
    b <- chooseInt 0 255
    pure (RGB { r: toNumber r, g: toNumber g, b: toNumber b })

-- | 15 colors drawn from 5, so that repeated colors, and with them equal
-- | luma, are common.
genFewColors :: Gen (NonEmptyArray RGB)
genFewColors = NEA.cons' <$> genColor <*> vectorOf 14 genColor
  where
  genColor = elements (NEA.cons' (hex 0x000000) [ hex 0xFFFFFF, hex 0x808080, hex 0x40B74A, hex 0xB85F51 ])

-- | A gamma and a kernel, the two settings these specs vary.
paramsIn :: Gamma -> Kernel -> DitherParams
paramsIn gamma kernel = defaults # withKernel kernel # withGamma gamma

-- | The pairs, after the single colors, break no rule of order: the
-- | darker by luma is the foreground, the lower code on equal luma.
darkerFirst :: (Int -> RGB) -> Screen2Cell -> Boolean
darkerFirst color c =
  foreground c == background c
    || luma (color (foreground c)) < luma (color (background c))
    || (luma (color (foreground c)) == luma (color (background c)) && foreground c < background c)

spec :: Spec Unit
spec = describe "Puregrain.Machine.Msx" do

  describe "the colors" do
    it "msx1 holds WebMSX's palette V9928, and mamePalette MAME's colors, codes 1 to 15 in order" do
      NEA.toArray msx1 `shouldEqual` v9928
      NEA.toArray mamePalette `shouldEqual` mame

  for_
    [ { name: "screen2, with WebMSX's V9928", colors: v9928, mode: Right screen2 }
    , { name: "screen2With mamePalette", colors: mame, mode: screen2With mamePalette }
    ]
    \set -> describe set.name do
      let
        color = colorIn set.colors
        cellsOf mode = NEA.toArray mode.candidates

      it "has the 120 cell palettes SCREEN 2 can show, all looking different" do
        map (Array.length <<< cellsOf) set.mode `shouldEqual` Right 120
        map (\mode -> Array.length (Array.nubByEq (sameColors mode) (cellsOf mode))) set.mode `shouldEqual` Right 120

      it "lists the 15 single colors first, by code, then the pairs, nearest first" do
        let
          order mode =
            let
              singles = Array.takeWhile (\c -> foreground c == background c) (cellsOf mode)
              pairs = Array.drop (Array.length singles) (cellsOf mode)
              spreads = map (\c -> distance (color (foreground c)) (color (background c))) pairs
            in
              { singles: map foreground singles
              , singlesAmongPairs: Array.filter (\c -> foreground c == background c) pairs
              , nearestFirst: and (Array.zipWith (<=) spreads (Array.drop 1 spreads))
              }
        map order set.mode `shouldEqual` Right { singles: Array.range 1 15, singlesAmongPairs: [], nearestFirst: true }

      it "puts the darker color, by luma, in the foreground" do
        map (Array.filter (not <<< darkerFirst color) <<< cellsOf) set.mode `shouldEqual` Right []

      it "uses its colors, foreground first" do
        let
          expected c =
            if foreground c == background c then NEA.singleton (color (foreground c))
            else NEA.cons' (color (foreground c)) [ color (background c) ]
        map (\mode -> Array.filter (\c -> colorsOf mode c /= expected c) (cellsOf mode)) set.mode `shouldEqual` Right []

      it "has cells of 8x1 pixels" do
        map _.size set.mode `shouldEqual` Right { width: 8, height: 1 }

      -- Holds only because of the order: gray lies on the line from black
      -- to white, so a cell of black and gray fits black and white
      -- perfectly too; the nearer pair must come first, or the gray pixels
      -- would turn into black and white dots.
      it "leaves a picture made only of valid cells unchanged, with any kernel and rule" do
        quickCheck do
          TestKernel kernel <- arbitrary
          TestCellQuantizer rule <- arbitrary
          keepsValidCells set.mode \mode picture -> (ditherCells kernel rule mode picture).image

      -- In light too: each pixel's light is exactly its color's, so no
      -- error arises, and the colors' light comes back as the same bytes.
      it "leaves a picture made only of valid cells unchanged under each curve, with any kernel and rule" do
        for_ curves \c ->
          quickCheck do
            TestKernel kernel <- arbitrary
            TestCellQuantizer rule <- arbitrary
            keepsValidCells set.mode \mode picture -> (ditherCellsBy (paramsIn c.gamma kernel) rule mode picture).image

  describe "screen2Cells and screen2Palette" do
    it "are screen2's cells and colors" do
      NEA.toArray screen2Cells `shouldEqual` NEA.toArray screen2.candidates
      map (cellColors <<< screen2Palette) (NEA.toArray screen2Cells)
        `shouldEqual` map (colorsOf screen2) (NEA.toArray screen2.candidates)

  describe "screen2With" do
    it "gives screen2 for the msx1 preset" do
      let summary mode = { size: mode.size, cells: NEA.toArray mode.candidates, colors: map (colorsOf mode) (NEA.toArray mode.candidates) }
      map summary (screen2With msx1) `shouldEqual` Right (summary screen2)

    -- Light green is the darker of the two in V9928's colors (luma 170.9
    -- against 171.0), light red in MAME's (170.9 against 161.0).
    it "chooses the foregrounds by the colors given: light green and light red swap with MAME's colors" do
      map foreground (pairIn screen2 3 9) `shouldEqual` Just 3
      map (\mode -> map foreground (pairIn mode 3 9)) (screen2With mamePalette) `shouldEqual` Right (Just 9)

    it "orders the cells and chooses the foregrounds by the colors given, for any 15 colors" do
      quickCheck do
        colors <- genFewColors
        pure case screen2With colors of
          Left message -> Failed message
          Right mode ->
            let
              color = colorIn (NEA.toArray colors)
              cells = NEA.toArray mode.candidates
              pairs = Array.drop 15 cells
              spreads = map (\c -> distance (color (foreground c)) (color (background c))) pairs
            in
              if map foreground (Array.take 15 cells) /= Array.range 1 15 then Failed "the single colors don't come first, by code"
              else if not (all (darkerFirst color) cells) then Failed "a foreground isn't the darker color, or on equal luma the lower code"
              else if not (and (Array.zipWith (<=) spreads (Array.drop 1 spreads))) then Failed "the pairs aren't nearest first"
              else Success

    it "leaves a picture made only of valid cells unchanged, for any 15 colors, kernel and rule" do
      quickCheck do
        colors <- genColors
        TestKernel kernel <- arbitrary
        TestCellQuantizer rule <- arbitrary
        keepsValidCells (screen2With colors) \mode picture -> (ditherCells kernel rule mode picture).image

    it "rejects any number of colors but 15" do
      for_ [ 1, 14, 16, 30 ] \n -> do
        let colors = NEA.cons' (hex 0) (Array.replicate (n - 1) (hex 0xFFFFFF))
        leftOf (screen2With colors) `shouldSatisfy` mentions ("15 colors are needed, for the codes 1 to 15; there are " <> show n)
