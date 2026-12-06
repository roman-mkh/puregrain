module Test.Puregrain.C64MulticolorSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Either (Either(..), either)
import Data.Foldable (and, for_)
import Data.Int (pow, toNumber)
import Data.Maybe (Maybe(..), fromMaybe, isNothing, maybe)
import Data.Traversable (traverse)
import Partial.Unsafe (unsafeCrashWith)
import Test.QuickCheck (class Arbitrary, Result(..), (===))
import Test.QuickCheck.Gen (Gen, chooseInt, elements, vectorOf)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual, shouldNotEqual, shouldSatisfy)
import Test.Spec.QuickCheck (quickCheck, quickCheck')

import Puregrain.Cells (CellMode, cellColors, ditherCells, ditherCellsBy, modeCandidates, modePalette, modePixelWidth, modeSize, nearestInCell, orderedInCell, withNoiseWeight)
import Puregrain.Gamma (gammaSrgb)
import Puregrain.Kernel (floydSteinberg, noDiffusion)
import Puregrain.Machine.C64 (MulticolorCell, multicolorScreen, multicolorScreenOn, pair00, pair01, pair10, pair11, toKoala, toMulticolorPrg)
import Puregrain.Pixel (RGB(..))
import Test.Puregrain.Arbitrary (TestCellQuantizer(..), TestKernel(..))
import Test.Puregrain.C64Util (distance, expectedColor, grid, listing, loadedAt, luma, paramsIn, pokedAt, region, unusual)
import Test.Puregrain.Util (bayerMap, curves, mentions)

-- | The multicolor modes on the backgrounds 0 to 15, made once: each
-- | makes and sorts its 576 candidates.
multicolorModes :: Array (CellMode MulticolorCell)
multicolorModes = map onBackground (Array.range 0 15)
  where
  onBackground code = case multicolorScreenOn code of
    Just mode -> mode
    Nothing -> unsafeCrashWith "no multicolor mode on this background"

-- | The multicolor mode on the background `code`. Crashes for a code
-- | outside 0 to 15; the tests ask only for those.
multicolorOn :: Int -> CellMode MulticolorCell
multicolorOn code = case Array.index multicolorModes code of
  Just mode -> mode
  Nothing -> unsafeCrashWith "no multicolor mode on this background"

-- | The candidates on the background `code`, in their order.
candidatesOn :: Int -> Array MulticolorCell
candidatesOn = NEA.toArray <<< modeCandidates <<< multicolorOn

-- | What a multicolor cell holds: a color code per pair of bits.
type McCodes = { pair00 :: Int, pair01 :: Int, pair10 :: Int, pair11 :: Int }

mcCodesOf :: MulticolorCell -> McCodes
mcCodesOf c = { pair00: pair00 c, pair01: pair01 c, pair10: pair10 c, pair11: pair11 c }

-- | A cell's own colors: the codes of its pairs 01, 10 and 11, without
-- | those that hold the background's.
ownCodes :: MulticolorCell -> Array Int
ownCodes c = Array.filter (_ /= pair00 c) [ pair01 c, pair10 c, pair11 c ]

-- | All of a cell's codes, the background's first, each once.
codeSet :: MulticolorCell -> Array Int
codeSet c = Array.nub (Array.cons (pair00 c) (ownCodes c))

-- | A cell's colors from the list above, the background's first.
expectedColors :: MulticolorCell -> NonEmptyArray RGB
expectedColors c = NEA.cons' (expectedColor (pair00 c)) (map expectedColor (Array.nub (ownCodes c)))

-- | Darker first, by luma; on equal luma, the lower code first.
darkerFirst :: Int -> Int -> Ordering
darkerFirst a b = compare (luma (expectedColor a)) (luma (expectedColor b)) <> compare a b

-- | The cell on the background `bg` with these own colors, in any order.
-- | Crashes for one the candidates don't have; the tests ask only for
-- | ones they have.
mcCell :: Int -> Array Int -> MulticolorCell
mcCell bg own = case Array.find (\c -> Array.sort (Array.nub (ownCodes c)) == Array.sort own) (candidatesOn bg) of
  Just c -> c
  Nothing -> unsafeCrashWith "no such multicolor cell"

-- | Cells and pixels, as `ditherCells` returns them and `toKoala` takes
-- | them.
type McScreen = { cells :: Array (Array MulticolorCell), image :: Array (Array RGB) }

-- | A whole multicolor screen from each cell and each wide pixel's color
-- | code by position (the wide pixel's x from 0 to 159), each wide pixel
-- | as two equal pixels.
mcScreenOf :: (Int -> Int -> MulticolorCell) -> (Int -> Int -> Int) -> McScreen
mcScreenOf cellAt codeAt = { cells: grid 40 25 cellAt, image: grid 320 200 \x y -> expectedColor (codeAt (x / 2) y) }

-- | Valid multicolor cells on the background `bg`, `columns` × `rows` of
-- | them: each cell a random candidate, each wide pixel one of that cell's
-- | colors, as two equal pixels.
genMcScreen :: Int -> Int -> Int -> Gen McScreen
genMcScreen bg columns rows = do
  cells <- vectorOf rows (vectorOf columns (elements (modeCandidates (multicolorOn bg))))
  image <- Array.concat <$> traverse pixelRows cells
  pure { cells, image }
  where
  -- The 8 pixel rows of one row of cells.
  pixelRows row = vectorOf 8 (Array.concat <$> traverse widePixels row)
  widePixels c = Array.concatMap (\p -> [ p, p ]) <$> vectorOf 4 (elements (expectedColors c))

-- | A picture made only of valid multicolor cells on some background, 1 to
-- | 3 cells each way.
newtype McPicture = McPicture { background :: Int, image :: Array (Array RGB) }

instance Arbitrary McPicture where
  arbitrary = do
    bg <- chooseInt 0 15
    columns <- chooseInt 1 3
    rows <- chooseInt 1 3
    s <- genMcScreen bg columns rows
    pure (McPicture { background: bg, image: s.image })

-- | A whole screen of valid multicolor cells on some background, 320 × 200
-- | pixels.
newtype FullMcScreen = FullMcScreen McScreen

instance Arbitrary FullMcScreen where
  arbitrary = do
    bg <- chooseInt 0 15
    FullMcScreen <$> genMcScreen bg 40 25

-- | Reads a multicolor picture back as RECOIL does (`GetC64Multicolor`),
-- | written independently of the library: each pixel's pair of bits by the
-- | forward address formula, with arithmetic, and the colors from the list
-- | above. `bitmapAt`, `screenAt` and `colorRamAt` give each part's bytes by
-- | their offsets; `bg` is the background's code.
readMulticolor :: (Int -> Int) -> (Int -> Int) -> (Int -> Int) -> Int -> { cells :: Array (Array McCodes), image :: Array (Array RGB) }
readMulticolor bitmapAt screenAt colorRamAt bg = { cells: grid 40 25 codesAt, image: grid 320 200 pixelAt }
  where
  codesAt column row =
    let
      s = screenAt (row * 40 + column)
    in
      { pair00: bg, pair01: s / 16, pair10: s `mod` 16, pair11: colorRamAt (row * 40 + column) `mod` 16 }
  pixelAt x y =
    let
      byte = bitmapAt ((y / 8) * 320 + (x / 8) * 8 + y `mod` 8)
      pair = (byte / pow 2 (6 - 2 * ((x `mod` 8) / 2))) `mod` 4
      codes = codesAt (x / 8) (y / 8)
    in
      expectedColor case pair of
        0 -> codes.pair00
        1 -> codes.pair01
        2 -> codes.pair10
        _ -> codes.pair11

-- | The picture in a Koala file, as RECOIL reads one (`DecodeIpt`): the
-- | bitmap from offset 2, after the load address, the screen memory from
-- | 8002, the color RAM from 9002, the background at 10002.
readKoala :: Array Int -> { cells :: Array (Array McCodes), image :: Array (Array RGB) }
readKoala bytes = readMulticolor (\o -> byteAt (2 + o)) (\i -> byteAt (8002 + i)) (\i -> byteAt (9002 + i)) (byteAt 10002)
  where
  byteAt i = fromMaybe 0 (Array.index bytes i)

-- | The picture in a multicolor .prg: the bitmap loads at 8192, the screen
-- | memory at 3072, the color RAM's bytes at 4096; the background is `bg`,
-- | which the viewer sets.
readMulticolorPrg :: Int -> Array Int -> { cells :: Array (Array McCodes), image :: Array (Array RGB) }
readMulticolorPrg bg bytes = readMulticolor (\o -> loadedAt bytes (8192 + o)) (\i -> loadedAt bytes (3072 + i)) (\i -> loadedAt bytes (4096 + i)) bg

-- | The routine at 5120 that swaps the color RAM with the bytes at 4096,
-- | as in the test file run in C64 emulators, written out from its listing
-- | (docs: the C64's machine screens).
swapBytes :: Array Int
swapBytes =
  [ 0xA2, 0x00
  , 0xBD, 0x00, 0xD8, 0xBC, 0x00, 0x10, 0x9D, 0x00, 0x10, 0x98, 0x9D, 0x00, 0xD8
  , 0xBD, 0x00, 0xD9, 0xBC, 0x00, 0x11, 0x9D, 0x00, 0x11, 0x98, 0x9D, 0x00, 0xD9
  , 0xBD, 0x00, 0xDA, 0xBC, 0x00, 0x12, 0x9D, 0x00, 0x12, 0x98, 0x9D, 0x00, 0xDA
  , 0xBD, 0x00, 0xDB, 0xBC, 0x00, 0x13, 0x9D, 0x00, 0x13, 0x98, 0x9D, 0x00, 0xDB
  , 0xE8, 0xD0, 0xC9, 0x60
  ]

-- | The multicolor viewer's lines, with the background `bg` in line 30.
viewerLines :: Int -> Array String
viewerLines bg =
  [ "10 B=PEEK(53280):C=PEEK(53281):D=PEEK(53265):E=PEEK(53270):M=PEEK(53272)"
  , "20 POKE 53265,D AND 239:SYS 5120"
  , "30 POKE 53280," <> show bg <> ":POKE 53281," <> show bg <> ":POKE 53272,56:POKE 53270,E OR 16:POKE 53265,D OR 32"
  , "40 POKE 198,0"
  , "50 GET K$:IF K$=\"\" THEN 50"
  , "60 POKE 53265,D AND 239:SYS 5120"
  , "70 POKE 53272,M:POKE 53270,E:POKE 53281,C:POKE 53280,B:POKE 53265,D"
  ]

spec :: Spec Unit
spec = describe "Puregrain.Machine.C64, multicolor" do

  describe "multicolorScreen" do
    it "is cells of 8x8 of the image's pixels, its pixels two wide, on a black background" do
      modeSize multicolorScreen `shouldEqual` { width: 8, height: 8 }
      modePixelWidth multicolorScreen `shouldEqual` 2
      Array.filter (\c -> pair00 c /= 0) (NEA.toArray (modeCandidates multicolorScreen)) `shouldEqual` []

    it "has 576 candidates on each background: the background alone, and with one, two or three of the other 15 colors, each set once" do
      for_ (Array.range 0 15) \bg -> do
        let cells = candidatesOn bg
        Array.length cells `shouldEqual` 576
        Array.filter (\c -> pair00 c /= bg) cells `shouldEqual` []
        Array.length (Array.nub (map (Array.sort <<< codeSet) cells)) `shouldEqual` 576
        map (\n -> Array.length (Array.filter (\c -> Array.length (codeSet c) == n) cells)) [ 1, 2, 3, 4 ] `shouldEqual` [ 1, 15, 105, 455 ]

    it "puts a cell's own colors in the pairs 01, 10 and 11, darker first by luma, and the background's code in the pairs it doesn't use" do
      for_ (Array.range 0 15) \bg -> do
        let
          wrong c =
            let
              own = ownCodes c
            in
              Array.nub own /= own
                || [ pair01 c, pair10 c, pair11 c ] /= Array.sortBy darkerFirst own <> Array.replicate (3 - Array.length own) bg
        Array.filter wrong (candidatesOn bg) `shouldEqual` []

    it "lists them fewer colors first, then the narrower, by the largest squared distance between two of their colors, then by the pairs' codes" do
      for_ (Array.range 0 15) \bg -> do
        let
          largest c = Array.foldl max 0.0 do
            a <- codeSet c
            b <- codeSet c
            pure (distance (expectedColor a) (expectedColor b))
          key c = { count: Array.length (codeSet c), spread: largest c, codes: [ pair01 c, pair10 c, pair11 c ] }
          before a b = a.count < b.count || a.count == b.count && (a.spread < b.spread || a.spread == b.spread && a.codes < b.codes)
          keys = map key (candidatesOn bg)
        and (Array.zipWith before keys (Array.drop 1 keys)) `shouldEqual` true

    it "gives a cell's colors darker first, the background at its place, Colodore's values" do
      for_ (Array.range 0 15) \bg ->
        Array.filter (\c -> NEA.toArray (cellColors (modePalette (multicolorOn bg) c)) /= map expectedColor (Array.sortBy darkerFirst (codeSet c))) (candidatesOn bg)
          `shouldEqual` []

    it "is multicolorScreenOn 0; multicolorScreenOn gives the same mode on the other backgrounds, and Nothing outside 0 to 15" do
      NEA.toArray (modeCandidates (multicolorOn 0)) `shouldEqual` NEA.toArray (modeCandidates multicolorScreen)
      for_ (Array.range 1 15) \bg -> do
        modeSize (multicolorOn bg) `shouldEqual` { width: 8, height: 8 }
        modePixelWidth (multicolorOn bg) `shouldEqual` 2
      isNothing (multicolorScreenOn (-1)) `shouldEqual` true
      isNothing (multicolorScreenOn 16) `shouldEqual` true

    it "has the noise weight 0.4" do
      let
        -- A smooth picture of 8 x 2 cells whose cells change with the
        -- weight, at 0.35 and at 0.45 alike.
        picture = grid 64 16 \x y -> RGB { r: 0.79 * toNumber x, g: 1.27 * toNumber y, b: toNumber ((x + y) `mod` 256) }
        cellsIn mode = (ditherCells noDiffusion nearestInCell mode picture).cells
      cellsIn multicolorScreen `shouldEqual` cellsIn (multicolorScreen # withNoiseWeight 0.4)
      cellsIn multicolorScreen `shouldNotEqual` cellsIn (multicolorScreen # withNoiseWeight 0.35)
      cellsIn multicolorScreen `shouldNotEqual` cellsIn (multicolorScreen # withNoiseWeight 0.45)

    -- Above a noise weight of 0, only a cell's own colors fit a pixel
    -- exactly, so a candidate that fits a cell exactly holds all its
    -- pixels' colors, and each pixel stays as it is; the two halves of a
    -- wide pixel are equal, so their average is the color itself.
    it "leaves a picture made only of valid multicolor cells unchanged, on any background, with any kernel and rule" do
      quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (McPicture p) ->
        (ditherCells kernel rule (multicolorOn p.background) p.image).image === p.image

    it "leaves a picture made only of valid multicolor cells unchanged under each curve, with any kernel and rule" do
      -- 25 pictures per curve instead of 100: each dithering sets up 576
      -- candidates.
      for_ curves \c ->
        quickCheck' 25 \(TestKernel kernel) (TestCellQuantizer rule) (McPicture p) ->
          (ditherCellsBy (paramsIn c.gamma kernel) rule (multicolorOn p.background) p.image).image === p.image

    it "gives toKoala and toMulticolorPrg a screen they accept when dithered in light (gammaSrgb), with either rule" do
      let
        picture = grid 320 200 \x y -> RGB { r: 0.79 * toNumber x, g: 1.27 * toNumber y, b: toNumber ((x + y) `mod` 256) }
        dithered rule = ditherCellsBy (paramsIn gammaSrgb floydSteinberg) rule multicolorScreen picture
      map Array.length (toKoala (dithered nearestInCell)) `shouldEqual` Right 10003
      map Array.length (toMulticolorPrg (dithered (orderedInCell (bayerMap 2)))) `shouldEqual` Right 14145

  describe "toKoala" do
    it "writes 10,003 bytes: the load address $6000, the bitmap, the screen memory, the color RAM's bytes, the background" do
      let
        -- Every cell blue (01), red (10) and green (11) on dark grey, but
        -- cell column 2 of cell row 1, yellow (01) alone; every pixel dark
        -- grey.
        special x y = x == 2 && y == 1
        yellow = mcCell 11 [ 7 ]
        colorful = mcCell 11 [ 6, 2, 5 ]
        bytes = toKoala $ mcScreenOf (\x y -> if special x y then yellow else colorful) \_ _ -> 11
      map Array.length bytes `shouldEqual` Right 10003
      map (Array.take 2) bytes `shouldEqual` Right [ 0x00, 0x60 ]
      map (unusual 0 <<< Array.slice 2 8002) bytes `shouldEqual` Right []
      -- Blue x 16 + red; yellow x 16 + dark grey, for its unused pair 10.
      map (unusual (6 * 16 + 2) <<< Array.slice 8002 9002) bytes `shouldEqual` Right [ { offset: 40 + 2, value: 7 * 16 + 11 } ]
      map (unusual 5 <<< Array.slice 9002 10002) bytes `shouldEqual` Right [ { offset: 40 + 2, value: 11 } ]
      map (Array.drop 10002) bytes `shouldEqual` Right [ 11 ]

    it "puts each wide pixel at the C64's address: each cell's 8 bytes in a row, two bits a pixel, the leftmost in the highest two" do
      let
        -- Blue (01), red (10) and green (11) on dark grey in every cell;
        -- dark grey everywhere but at the given wide pixels.
        cell = mcCell 11 [ 6, 2, 5 ]
        bitmapOf points = map (unusual 0 <<< Array.slice 2 8002) $ toKoala $ mcScreenOf (\_ _ -> cell) \x y ->
          maybe 11 _.code (Array.find (\p -> p.x == x && p.y == y) points)
      bitmapOf [ { x: 0, y: 0, code: 6 } ] `shouldEqual` Right [ { offset: 0, value: 64 } ]
      bitmapOf [ { x: 1, y: 0, code: 2 } ] `shouldEqual` Right [ { offset: 0, value: 32 } ]
      bitmapOf [ { x: 2, y: 0, code: 5 } ] `shouldEqual` Right [ { offset: 0, value: 12 } ]
      bitmapOf [ { x: 3, y: 0, code: 6 } ] `shouldEqual` Right [ { offset: 0, value: 1 } ]
      -- One pixel row down is the next byte, one cell to the right 8
      -- bytes on, and one cell row down 320.
      bitmapOf [ { x: 0, y: 1, code: 6 } ] `shouldEqual` Right [ { offset: 1, value: 64 } ]
      bitmapOf [ { x: 4, y: 0, code: 6 } ] `shouldEqual` Right [ { offset: 8, value: 64 } ]
      bitmapOf [ { x: 0, y: 8, code: 6 } ] `shouldEqual` Right [ { offset: 320, value: 64 } ]
      bitmapOf [ { x: 159, y: 199, code: 5 } ] `shouldEqual` Right [ { offset: 7999, value: 3 } ]

    it "gives a pixel of the background's color the pair 00, not a pair that holds the background's code" do
      let
        -- White alone on blue, whose pairs 10 and 11 hold blue's code; the
        -- first cell blue alone, all four pairs blue's. Every pixel blue.
        blue = mcCell 6 []
        whiteOnBlue = mcCell 6 [ 1 ]
        bytes = toKoala $ mcScreenOf (\x y -> if x == 0 && y == 0 then blue else whiteOnBlue) \_ _ -> 6
      map (unusual 0 <<< Array.slice 2 8002) bytes `shouldEqual` Right []

    it "can be read back as RECOIL reads it: the same cells and pixels, for any valid screen" do
      -- 10 screens instead of 100: each has 64,000 pixels.
      quickCheck' 10 \(FullMcScreen s) -> case toKoala s of
        Left message -> Failed message
        Right bytes ->
          let
            decoded = readKoala bytes
          in
            if Array.length bytes /= 10003 then Failed ("got " <> show (Array.length bytes) <> " bytes, not 10003")
            else if decoded.cells /= map (map mcCodesOf) s.cells then Failed "the cells read back differ"
            else if decoded.image /= s.image then Failed "the pixels read back differ"
            else Success

    it "rejects an image that isn't 320x200, cells that don't match it or don't share one background, a wide pixel's differing halves, a pixel that isn't one of its cell's colors" do
      let
        whiteOnBlack = mcCell 0 [ 1 ]
        valid = mcScreenOf (\_ _ -> whiteOnBlack) \_ _ -> 0
        whiteOnBlue = mcCell 6 [ 1 ]
        failure = either Just (const Nothing) <<< toKoala
        -- Black everywhere but at (4, 3) and (5, 3), one wide pixel.
        withPixels a b = valid { image = grid 320 200 \x y -> expectedColor (if y == 3 && x == 4 then a else if y == 3 && x == 5 then b else 0) }
      failure (valid { image = map (Array.drop 1) valid.image }) `shouldSatisfy` mentions "toKoala: the image must be 320x200, a C64 multicolor screen; it's 319x200"
      failure (valid { image = Array.drop 1 valid.image }) `shouldSatisfy` mentions "it's 320x199"
      failure (valid { cells = map (Array.drop 1) valid.cells }) `shouldSatisfy` mentions "toKoala: the cells must form a 40x25 grid, one per 8x8 cell of the image; they're 39x25"
      -- Cell (5, 3) white on blue, its pixels blue: each pixel one of its
      -- cell's colors, but the cell on another background.
      failure (mcScreenOf (\x y -> if x == 5 && y == 3 then whiteOnBlue else whiteOnBlack) \x y -> if x / 4 == 5 && y / 8 == 3 then 6 else 0)
        `shouldSatisfy` mentions "toKoala: the cells must share one background, the screen's; cell (5, 3) has 6, cell (0, 0) 0"
      failure (withPixels 1 0) `shouldSatisfy` mentions "toKoala: pixels (4, 3) and (5, 3) differ, but they're one wide pixel"
      failure (withPixels 0 1) `shouldSatisfy` mentions "toKoala: pixels (4, 3) and (5, 3) differ"
      -- Red in a cell of white on black.
      failure (withPixels 2 2) `shouldSatisfy` mentions "toKoala: pixel (4, 3) isn't one of its cell's colors"

  describe "toMulticolorPrg" do
    it "loads at 2049, where BASIC programs start, with the viewer there: seven lines, keywords as tokens" do
      let
        colorful = mcCell 11 [ 6, 2, 5 ]
        bytes = toMulticolorPrg $ mcScreenOf (\_ _ -> colorful) \_ _ -> 11
      map (Array.take 2) bytes `shouldEqual` Right [ 0x01, 0x08 ]
      (bytes >>= listing) `shouldEqual` Right (viewerLines 11)
      -- The program ends at 2317 with two zero bytes; zeros follow up to
      -- the screen memory at 3072.
      map (unusual 0 <<< region 2317 3072) bytes `shouldEqual` Right []

    it "writes 14,145 bytes: the screen memory at 3072, the color RAM's bytes at 4096, the swap routine at 5120, the bitmap at 8192, zeros between" do
      let
        -- As in toKoala's test, with one blue pixel at (0, 0).
        special x y = x == 2 && y == 1
        yellow = mcCell 11 [ 7 ]
        colorful = mcCell 11 [ 6, 2, 5 ]
        bytes = toMulticolorPrg $ mcScreenOf (\x y -> if special x y then yellow else colorful) \x y ->
          if x == 0 && y == 0 then 6 else 11
      map Array.length bytes `shouldEqual` Right 14145
      map (unusual (6 * 16 + 2) <<< region 3072 4072) bytes `shouldEqual` Right [ { offset: 40 + 2, value: 7 * 16 + 11 } ]
      map (unusual 0 <<< region 4072 4096) bytes `shouldEqual` Right []
      map (unusual 5 <<< region 4096 5096) bytes `shouldEqual` Right [ { offset: 40 + 2, value: 11 } ]
      map (unusual 0 <<< region 5096 5120) bytes `shouldEqual` Right []
      map (region 5120 5178) bytes `shouldEqual` Right swapBytes
      map (unusual 0 <<< region 5178 8192) bytes `shouldEqual` Right []
      map (unusual 0 <<< region 8192 16192) bytes `shouldEqual` Right [ { offset: 0, value: 64 } ]

    it "sets the border and the background to the screen's background; a code of two digits moves only the lines after it" do
      for_ [ 0, 15 ] \bg -> do
        let
          -- Green (01) on the background everywhere, every pixel the
          -- background's color.
          greenOn = mcCell bg [ 5 ]
          bytes = toMulticolorPrg $ mcScreenOf (\_ _ -> greenOn) \_ _ -> bg
        map Array.length bytes `shouldEqual` Right 14145
        (bytes >>= listing) `shouldEqual` Right (viewerLines bg)
        map (unusual (5 * 16 + bg) <<< region 3072 4072) bytes `shouldEqual` Right []
        map (unusual bg <<< region 4096 5096) bytes `shouldEqual` Right []
        map (region 5120 5178) bytes `shouldEqual` Right swapBytes

    it "can be read back: the same cells and pixels, for any valid screen" do
      -- 10 screens instead of 100: each has 64,000 pixels.
      quickCheck' 10 \(FullMcScreen s) -> case toMulticolorPrg s of
        Left message -> Failed message
        Right bytes -> case pokedAt 30 53281 bytes of
          Left message -> Failed message
          Right bg ->
            let
              decoded = readMulticolorPrg bg bytes
            in
              if Array.length bytes /= 14145 then Failed ("got " <> show (Array.length bytes) <> " bytes, not 14145")
              else if decoded.cells /= map (map mcCodesOf) s.cells then Failed "the cells read back differ"
              else if decoded.image /= s.image then Failed "the pixels read back differ"
              else Success

    it "rejects what toKoala rejects, naming itself" do
      let
        whiteOnBlack = mcCell 0 [ 1 ]
        valid = mcScreenOf (\_ _ -> whiteOnBlack) \_ _ -> 0
        whiteOnBlue = mcCell 6 [ 1 ]
        failure = either Just (const Nothing) <<< toMulticolorPrg
      failure (valid { image = Array.drop 1 valid.image }) `shouldSatisfy` mentions "toMulticolorPrg: the image must be 320x200, a C64 multicolor screen; it's 320x199"
      failure (valid { cells = map (Array.drop 1) valid.cells }) `shouldSatisfy` mentions "toMulticolorPrg: the cells must form a 40x25 grid"
      failure (mcScreenOf (\x y -> if x == 5 && y == 3 then whiteOnBlue else whiteOnBlack) \x y -> if x / 4 == 5 && y / 8 == 3 then 6 else 0)
        `shouldSatisfy` mentions "toMulticolorPrg: the cells must share one background"
      failure (valid { image = grid 320 200 \x y -> expectedColor (if y == 3 && x == 5 then 1 else 0) })
        `shouldSatisfy` mentions "toMulticolorPrg: pixels (4, 3) and (5, 3) differ"
      failure (valid { image = grid 320 200 \x y -> expectedColor (if y == 3 && (x == 4 || x == 5) then 2 else 0) })
        `shouldSatisfy` mentions "toMulticolorPrg: pixel (4, 3) isn't one of its cell's colors"
