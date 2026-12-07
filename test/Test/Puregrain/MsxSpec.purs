module Test.Puregrain.MsxSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Either (Either(..), either)
import Data.Foldable (all, and, for_, sum)
import Data.Int (pow, toNumber)
import Data.Maybe (Maybe(..), fromMaybe)
import Data.Traversable (traverse)
import Partial.Unsafe (unsafeCrashWith)
import Test.QuickCheck (Result(..), arbitrary, (===))
import Test.QuickCheck.Gen (Gen, chooseInt, elements, vectorOf)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual, shouldSatisfy)
import Test.Spec.QuickCheck (quickCheck, quickCheck')

import Puregrain.Cells (CellMode, cellColors, ditherCells, ditherCellsBy, modeCandidates, modePalette, modeSize, nearestInCell, orderedInCell)
import Puregrain.Dither (DitherParams, defaults, withGamma, withKernel)
import Puregrain.Gamma (Gamma, gammaSrgb)
import Puregrain.Kernel (Kernel, floydSteinberg)
import Puregrain.Machine.Msx (Screen2Cell, background, foreground, mamePalette, screen2, screen2Cells, screen2Palette, screen2With, toSc2)
import Puregrain.Palette.Presets (msx1)
import Puregrain.Pixel (RGB(..))
import Test.Puregrain.Arbitrary (TestCellQuantizer(..), TestKernel(..))
import Test.Puregrain.Util (bayerMap, curves, mentions)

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
colorsOf mode = cellColors <<< (modePalette mode)

-- | Two cells look the same if their colors are the same set.
sameColors :: CellMode Screen2Cell -> Screen2Cell -> Screen2Cell -> Boolean
sameColors mode a b = all (\c -> NEA.elem c (colorsOf mode b)) (colorsOf mode a) && all (\c -> NEA.elem c (colorsOf mode a)) (colorsOf mode b)

-- | The pair of these two codes in a mode, whichever is its foreground.
pairIn :: CellMode Screen2Cell -> Int -> Int -> Maybe Screen2Cell
pairIn mode a b = NEA.find (\c -> (foreground c == a && background c == b) || (foreground c == b && background c == a)) (modeCandidates mode)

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

-- | Cells and pixels, as `ditherCells` returns them and `toSc2` takes them.
type Screen = { cells :: Array (Array Screen2Cell), image :: Array (Array RGB) }

-- | `columns` × `rows` of the mode's cells, each pixel one of its cell's
-- | colors (a cell is one pixel high).
genScreen :: CellMode Screen2Cell -> Int -> Int -> Gen Screen
genScreen mode columns rows = do
  cells <- vectorOf rows (vectorOf columns (elements (modeCandidates mode)))
  image <- traverse (\row -> Array.concat <$> traverse (\c -> vectorOf 8 (elements (colorsOf mode c))) row) cells
  pure { cells, image }

-- | A picture made only of the mode's cells: 1 to 3 cells across, 1 to 4
-- | rows of cells.
genPicture :: CellMode Screen2Cell -> Gen (Array (Array RGB))
genPicture mode = do
  columns <- chooseInt 1 3
  rows <- chooseInt 1 4
  _.image <$> genScreen mode columns rows

-- | A width × height grid from a function of the position (x, y).
grid :: forall a. Int -> Int -> (Int -> Int -> a) -> Array (Array a)
grid width height f = map (\y -> map (\x -> f x y) (Array.range 0 (width - 1))) (Array.range 0 (height - 1))

-- | A whole screen, 32 × 192 cells of 8 × 1 pixels, from each cell's
-- | colors and each pixel's color by position.
screenOf :: (Int -> Int -> Screen2Cell) -> (Int -> Int -> RGB) -> Screen
screenOf cellAt pixelAt = { cells: grid 32 192 cellAt, image: grid 256 192 pixelAt }

-- | A mode's cell with these codes. Crashes for one it doesn't have; the
-- | tests ask only for ones it has.
cellIn :: CellMode Screen2Cell -> Int -> Int -> Screen2Cell
cellIn mode fg bg = case NEA.find (\c -> foreground c == fg && background c == bg) (modeCandidates mode) of
  Just c -> c
  Nothing -> unsafeCrashWith "no such cell"

-- | `screen2`'s cell with these codes.
cellOf :: Int -> Int -> Screen2Cell
cellOf = cellIn screen2

-- | Black on white everywhere: white pixels, except black ones at the given
-- | points. Black is the darker, so it's the foreground.
blackAt :: Array { x :: Int, y :: Int } -> Screen
blackAt points = screenOf (\_ _ -> cellOf 1 15) \x y ->
  if Array.elem { x, y } points then colorIn v9928 1 else colorIn v9928 15

-- | The bytes other than `usual`, with their offsets: a short answer to
-- | compare, and a readable failure.
unusual :: Int -> Array Int -> Array { offset :: Int, value :: Int }
unusual usual bytes = Array.filter (\b -> b.value /= usual) (Array.mapWithIndex (\offset value -> { offset, value }) bytes)

-- | The bytes of an .sc2 file that hold the video memory from `from` up to
-- | `to` (exclusive): the file has 7 bytes before the video memory.
region :: Int -> Int -> Array Int -> Array Int
region from to = Array.slice (7 + from) (7 + to)

-- | What a cell's color byte holds.
type Codes = { foreground :: Int, background :: Int }

codesOf :: Screen2Cell -> Codes
codesOf c = { foreground: foreground c, background: background c }

-- | Reads an .sc2 file back as RECOIL 7.0.0 does (`DecodeSc2Sc4`),
-- | written independently of the library, with arithmetic instead of bit
-- | operations: each pixel's pattern byte through the name table, in its
-- | third of the screen; its bit, the leftmost pixel the highest; the color
-- | byte at the same place in the color table, which holds the codes; and
-- | each code's color from `colors`.
readSc2 :: Array RGB -> Array Int -> { cells :: Array (Array Codes), image :: Array (Array RGB) }
readSc2 colors bytes = { cells: grid 32 192 codesAt, image: grid 256 192 pixelAt }
  where
  byteAt i = fromMaybe (-1) (Array.index bytes i)
  -- The file's offset of the pattern byte of the cell (column, y): the
  -- name table, at 6144 in the video memory, holds a number per 8 x 8
  -- block, which picks one of its third's 256 blocks of 8 bytes.
  patternOffset column y = 7 + (y / 64) * 2048 + y `mod` 8 + 8 * byteAt (7 + 6144 + (y / 8) * 32 + column)
  -- The color table starts 8192 after the pattern table.
  codesAt column y =
    let
      c = byteAt (8192 + patternOffset column y)
    in
      { foreground: c / 16, background: c `mod` 16 }
  pixelAt x y =
    let
      pattern = byteAt (patternOffset (x / 8) y)
      isForeground = (pattern / pow 2 (7 - x `mod` 8)) `mod` 2 == 1
      codes = codesAt (x / 8) y
    in
      colorIn colors (if isForeground then codes.foreground else codes.background)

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
        cellsOf mode = NEA.toArray (modeCandidates mode)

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

      it "uses its colors, foreground first, which screen2Palette reads from the cells" do
        let
          expected c =
            if foreground c == background c then NEA.singleton (color (foreground c))
            else NEA.cons' (color (foreground c)) [ color (background c) ]
        map (\mode -> Array.filter (\c -> colorsOf mode c /= expected c) (cellsOf mode)) set.mode `shouldEqual` Right []
        map (Array.filter (\c -> cellColors (screen2Palette c) /= expected c) <<< cellsOf) set.mode `shouldEqual` Right []

      it "has cells of 8x1 pixels" do
        map modeSize set.mode `shouldEqual` Right { width: 8, height: 1 }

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
      NEA.toArray screen2Cells `shouldEqual` NEA.toArray (modeCandidates screen2)
      map (cellColors <<< screen2Palette) (NEA.toArray screen2Cells)
        `shouldEqual` map (colorsOf screen2) (NEA.toArray (modeCandidates screen2))

  describe "screen2With" do
    it "gives screen2 for the msx1 preset" do
      let summary mode = { size: (modeSize mode), cells: NEA.toArray (modeCandidates mode), colors: map (colorsOf mode) (NEA.toArray (modeCandidates mode)) }
      map summary (screen2With msx1) `shouldEqual` Right (summary screen2)

    -- Light green is the darker of the two in V9928's colors (luma 170.9
    -- against 171.0), light red in MAME's (170.9 against 161.0).
    it "chooses the foregrounds by the colors given: light green and light red swap with MAME's colors" do
      map foreground (pairIn screen2 3 9) `shouldEqual` Just 3
      map (\mode -> map foreground (pairIn mode 3 9)) (screen2With mamePalette) `shouldEqual` Right (Just 9)

    it "gives cells that hold its colors: the same codes from MAME's colors and from msx1 make different cells" do
      map (\mode -> map codesOf (pairIn mode 2 15)) (screen2With mamePalette) `shouldEqual` Right (map codesOf (pairIn screen2 2 15))
      map (\mode -> pairIn mode 2 15 == pairIn screen2 2 15) (screen2With mamePalette) `shouldEqual` Right false

    it "orders the cells and chooses the foregrounds by the colors given, for any 15 colors" do
      quickCheck do
        colors <- genFewColors
        pure case screen2With colors of
          Left message -> Failed message
          Right mode ->
            let
              color = colorIn (NEA.toArray colors)
              cells = NEA.toArray (modeCandidates mode)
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

  describe "toSc2" do
    it "starts with the header, $FE and the addresses 0, $37FF and 0, low byte first, and is 14,343 bytes long" do
      let bytes = toSc2 (blackAt [])
      map (Array.take 7) bytes `shouldEqual` Right [ 0xFE, 0, 0, 0xFF, 0x37, 0, 0 ]
      map Array.length bytes `shouldEqual` Right 14343

    it "writes between the two tables what SCREEN 2 leaves: the name table, 0 to 255 three times, the sprites above the screen, zeros" do
      let bytes = toSc2 (blackAt [])
      map (region 0x1800 0x1B00) bytes `shouldEqual` Right (Array.range 0 255 <> Array.range 0 255 <> Array.range 0 255)
      -- Each sprite's vertical position 209, its other three bytes 0.
      map (unusual 0 <<< region 0x1B00 0x1B80) bytes `shouldEqual` Right (map (\i -> { offset: 4 * i, value: 209 }) (Array.range 0 31))
      map (unusual 0 <<< region 0x1B80 0x2000) bytes `shouldEqual` Right []

    -- Worked out by hand from the Red Book's layout: thirds of 2048 bytes,
    -- each 256 blocks of 8 bytes, 32 blocks to a row, a byte per pixel row.
    it "puts the leftmost pixel in the highest bit, and the screen in thirds of 8x8 blocks, a block's rows in a row" do
      let
        bytes = toSc2 (blackAt [ { x: 0, y: 0 }, { x: 9, y: 1 }, { x: 255, y: 63 }, { x: 8, y: 64 }, { x: 7, y: 191 } ])
      map (unusual 0 <<< region 0 0x1800) bytes `shouldEqual` Right
        [ { offset: 0, value: 0x80 } -- (0, 0): the first block's first row
        , { offset: 9, value: 0x40 } -- (9, 1): the second block, its second row, the second pixel
        , { offset: 2047, value: 0x01 } -- (255, 63): the first third's last block, its last row
        , { offset: 2056, value: 0x80 } -- (8, 64): the second third's second block
        , { offset: 5895, value: 0x01 } -- (7, 191): the last third, its last row of blocks, the first block
        ]

    it "writes each cell's foreground in the high four bits of its color byte, its background in the low" do
      -- Black (1) on white (15): 1 × 16 + 15.
      map (unusual 31 <<< region 0x2000 0x3800) (toSc2 (blackAt [ { x: 3, y: 5 } ])) `shouldEqual` Right []

    it "gives a single-color cell only 0 bits" do
      let bytes = toSc2 (screenOf (\_ _ -> cellOf 15 15) \_ _ -> colorIn v9928 15)
      map (unusual 0 <<< region 0 0x1800) bytes `shouldEqual` Right []
      map (unusual 0xFF <<< region 0x2000 0x3800) bytes `shouldEqual` Right []

    it "gives a file RECOIL reads back as the same picture and cells, for random full screens" do
      quickCheck' 10 do
        screen <- genScreen screen2 32 192
        pure (map (readSc2 v9928) (toSc2 screen) === Right { cells: map (map codesOf) screen.cells, image: screen.image })

    it "does so with the colors of a mode from screen2With, MAME's" do
      case screen2With mamePalette of
        Left message -> fail message
        Right mode ->
          quickCheck' 10 do
            screen <- genScreen mode 32 192
            pure (map (readSc2 mame) (toSc2 screen) === Right { cells: map (map codesOf) screen.cells, image: screen.image })

    it "accepts a screen dithered in light (gammaSrgb), with either rule" do
      let
        picture = grid 256 192 \x y -> RGB { r: toNumber x, g: 1.3 * toNumber y, b: toNumber ((x + y) `mod` 256) }
        size rule = map Array.length (toSc2 (ditherCellsBy (paramsIn gammaSrgb floydSteinberg) rule screen2 picture))
      size nearestInCell `shouldEqual` Right 14343
      size (orderedInCell (bayerMap 2)) `shouldEqual` Right 14343

    it "fails on an image that isn't 256x192, or cells that don't form a 32x192 grid" do
      let screen = blackAt []
      leftOf (toSc2 screen { image = Array.dropEnd 1 screen.image })
        `shouldSatisfy` mentions "the image must be 256x192, an MSX1 screen; it's 256x191"
      leftOf (toSc2 screen { cells = map (Array.dropEnd 1) screen.cells })
        `shouldSatisfy` mentions "the cells must form a 32x192 grid, one per 8x1 cell of the image; they're 31x192"

    it "fails on a pixel that isn't one of its cell's colors" do
      let red = (blackAt []) { image = grid 256 192 \x y -> if x == 3 && y == 5 then colorIn v9928 8 else colorIn v9928 15 }
      leftOf (toSc2 red) `shouldSatisfy` mentions "pixel (3, 5) isn't one of its cell's colors"

    -- The cells hold their palette's colors, the file only the codes:
    -- medium green (2) on white (15), the pixels in each set's own colors.
    it "writes the same bytes for the same codes, whichever palette the cells come from" do
      case screen2With mamePalette of
        Left message -> fail message
        Right mode -> do
          let
            greenOnWhite cellsFrom colors = screenOf (\_ _ -> cellIn cellsFrom 2 15) \x y ->
              colorIn colors (if (x + y) `mod` 3 == 0 then 2 else 15)
            fromMsx1 = toSc2 (greenOnWhite screen2 v9928)
          map Array.length fromMsx1 `shouldEqual` Right 14343
          toSc2 (greenOnWhite mode mame) `shouldEqual` fromMsx1
          -- msx1's cells don't fit MAME's green: the first pixel, (0, 0),
          -- is green.
          leftOf (toSc2 (greenOnWhite screen2 mame)) `shouldSatisfy` mentions "pixel (0, 0) isn't one of its cell's colors"

