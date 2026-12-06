module Test.Puregrain.C64Spec (spec) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Char (fromCharCode)
import Data.Either (Either(..), either)
import Data.Foldable (all, and, any, for_, sum)
import Data.Int (fromString, pow, toNumber)
import Data.Maybe (Maybe(..), fromMaybe, isJust, isNothing, maybe)
import Data.String (Pattern(..), contains, joinWith, split, stripPrefix, takeWhile)
import Data.String.CodeUnits as CodeUnits
import Data.String.CodePoints (codePointFromChar)
import Data.Traversable (traverse)
import Partial.Unsafe (unsafeCrashWith)
import Test.QuickCheck (class Arbitrary, Result(..), (===))
import Test.QuickCheck.Gen (Gen, chooseInt, elements, vectorOf)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual, shouldNotEqual, shouldSatisfy)
import Test.Spec.QuickCheck (quickCheck, quickCheck')

import Puregrain.Cells (CellMode, cellColors, ditherCells, ditherCellsBy, modeCandidates, modePalette, modePixelWidth, modeSize, nearestInCell, orderedInCell, withNoiseWeight)
import Puregrain.Dither (DitherParams, defaults, withGamma, withKernel)
import Puregrain.Gamma (Gamma, gammaSrgb)
import Puregrain.Kernel (Kernel, floydSteinberg, noDiffusion)
import Puregrain.Machine.C64 (HiresCell, MulticolorCell, background, foreground, hiresCells, hiresPalette, hiresScreen, multicolorScreen, multicolorScreenOn, pair00, pair01, pair10, pair11, toArtStudio, toHiresPrg, toKoala, toMulticolorPrg)
import Puregrain.Pixel (RGB(..))
import Test.Puregrain.Arbitrary (TestCellQuantizer(..), TestKernel(..))
import Test.Puregrain.Util (bayerMap, curves, mentions)

-- | The 16 colors by code, written out independently of the preset:
-- | Colodore's values, as in VICE's data/C64/colodore.vpl.
colodore :: Array RGB
colodore = map hex
  [ 0x000000, 0xFFFFFF, 0x96282E, 0x5BD6CE, 0x9F2DAD, 0x41B936, 0x2724C4, 0xEFF347
  , 0x9F4815, 0x5E3500, 0xDA5F66, 0x474747, 0x787878, 0x91FF84, 0x6864FF, 0xAEAEAE
  ]
  where
  hex n = RGB { r: toNumber (n / 65536), g: toNumber ((n / 256) `mod` 256), b: toNumber (n `mod` 256) }

expectedColor :: Int -> RGB
expectedColor code = fromMaybe (RGB { r: -1.0, g: -1.0, b: -1.0 }) (Array.index colodore code)

luma :: RGB -> Number
luma (RGB p) = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b

-- | The squared distance between two colors, written out here.
distance :: RGB -> RGB -> Number
distance (RGB a) (RGB b) = sum (map (\d -> d * d) [ a.r - b.r, a.g - b.g, a.b - b.b ])

colorsOf :: HiresCell -> NonEmptyArray RGB
colorsOf = cellColors <<< hiresPalette

-- | Two cells look the same if their colors are the same set.
sameColors :: HiresCell -> HiresCell -> Boolean
sameColors a b = all (\c -> NEA.elem c (colorsOf b)) (colorsOf a) && all (\c -> NEA.elem c (colorsOf a)) (colorsOf b)

all136 :: Array HiresCell
all136 = NEA.toArray hiresCells

-- | The hires cell with these colors. Crashes for one that `hiresCells`
-- | doesn't have; the tests ask only for ones it has.
hiresCell :: Int -> Int -> HiresCell
hiresCell fg bg = case Array.find (\c -> foreground c == fg && background c == bg) all136 of
  Just c -> c
  Nothing -> unsafeCrashWith "no such hires cell"

-- | The hires cell with these two colors, whichever is its foreground.
pairOf :: Int -> Int -> HiresCell
pairOf a b = case Array.find (\c -> (foreground c == a && background c == b) || (foreground c == b && background c == a)) all136 of
  Just c -> c
  Nothing -> unsafeCrashWith "no such hires cell"

-- | Black on white: black is the darker, so it's the foreground.
blackOnWhite :: HiresCell
blackOnWhite = hiresCell 0 1

-- | Cells and pixels, as `ditherCells` returns them and `toHiresPrg`
-- | takes them.
type Screen = { cells :: Array (Array HiresCell), image :: Array (Array RGB) }

-- | A width × height grid from a function of the position (x, y).
grid :: forall a. Int -> Int -> (Int -> Int -> a) -> Array (Array a)
grid width height f = map (\y -> map (\x -> f x y) (Array.range 0 (width - 1))) (Array.range 0 (height - 1))

-- | A whole screen, 40 × 25 cells of 8 × 8 pixels, from each cell's
-- | colors and each pixel's color by position.
screenOf :: (Int -> Int -> HiresCell) -> (Int -> Int -> RGB) -> Screen
screenOf cellAt pixelAt = { cells: grid 40 25 cellAt, image: grid 320 200 pixelAt }

-- | Black on white everywhere; white pixels, except black ones at the
-- | given points.
foregroundAt :: Array { x :: Int, y :: Int } -> Screen
foregroundAt points = screenOf (\_ _ -> blackOnWhite) \x y ->
  if Array.elem { x, y } points then expectedColor 0 else expectedColor 1

-- | The bytes other than `usual`, with their offsets: a short answer to
-- | compare, and a readable failure.
unusual :: Int -> Array Int -> Array { offset :: Int, value :: Int }
unusual usual bytes = Array.filter (\b -> b.value /= usual) (Array.mapWithIndex (\offset value -> { offset, value }) bytes)

-- | The bytes of a .prg that load from the address `from` up to `to`
-- | (exclusive): the file loads at 2049, after its two-byte load address.
region :: Int -> Int -> Array Int -> Array Int
region from to = Array.slice (from - 2049 + 2) (to - 2049 + 2)

-- | The byte a .prg loads at `address`, or 0 past its end.
loadedAt :: Array Int -> Int -> Int
loadedAt bytes address = fromMaybe 0 (Array.index bytes (address - 2049 + 2))

-- | What a cell's color byte holds.
type Codes = { foreground :: Int, background :: Int }

codesOf :: HiresCell -> Codes
codesOf c = { foreground: foreground c, background: background c }

-- | Reads a picture back, written independently of the library: each
-- | pixel's byte by the forward address formula (the library goes from the
-- | byte to the pixels), with arithmetic instead of bit operations, and
-- | the colors from the list above. `bitmapAt` and `colorsAt` give the
-- | bitmap's and the colors' bytes by their offset in each.
readPicture :: (Int -> Int) -> (Int -> Int) -> { cells :: Array (Array Codes), image :: Array (Array RGB) }
readPicture bitmapAt colorsAt = { cells: grid 40 25 codesAt, image: grid 320 200 pixelAt }
  where
  codesAt column row =
    let
      c = colorsAt (row * 40 + column)
    in
      { foreground: c / 16, background: c `mod` 16 }
  pixelAt x y =
    let
      byte = bitmapAt ((y / 8) * 320 + (x / 8) * 8 + y `mod` 8)
      isForeground = (byte / pow 2 (7 - x `mod` 8)) `mod` 2 == 1
      codes = codesAt (x / 8) (y / 8)
    in
      expectedColor (if isForeground then codes.foreground else codes.background)

-- | The picture in a .prg: the bitmap loads at 8192, the colors at 3072.
readPrg :: Array Int -> { cells :: Array (Array Codes), image :: Array (Array RGB) }
readPrg bytes = readPicture (\o -> loadedAt bytes (8192 + o)) (\o -> loadedAt bytes (3072 + o))

-- | The picture in an Art Studio file, as RECOIL reads one: the bitmap
-- | from offset 2, after the load address, the colors from offset 8002.
readArt :: Array Int -> { cells :: Array (Array Codes), image :: Array (Array RGB) }
readArt bytes = readPicture (\o -> byteAt (2 + o)) (\o -> byteAt (8002 + o))
  where
  byteAt i = fromMaybe 0 (Array.index bytes i)

-- | The BASIC keywords the viewer uses, with their one-byte tokens
-- | (C64-Wiki: BASIC token), written out independently of the library.
keywords :: Array { name :: String, token :: Int }
keywords =
  [ { name: "PEEK", token: 0xC2 }, { name: "POKE", token: 0x97 }, { name: "AND", token: 0xAF }
  , { name: "OR", token: 0xB0 }, { name: "GET", token: 0xA1 }, { name: "IF", token: 0x8B }
  , { name: "THEN", token: 0xA7 }, { name: "=", token: 0xB2 }, { name: "SYS", token: 0x9E }
  ]

-- | Lists the BASIC program of a .prg as LIST would, read independently of
-- | `toHiresPrg` and `toMulticolorPrg`: from 2049, line by line through each line's link, which
-- | must point just past the line's 0. `Left` for a wrong link, an unknown
-- | token, or a keyword stored as plain letters, which the C64 wouldn't
-- | run (the viewer quotes nothing, so no keyword is meant as text).
listing :: Array Int -> Either String (Array String)
listing bytes = go 2049 []
  where
  go address lines =
    let
      link = loadedAt bytes address + 256 * loadedAt bytes (address + 1)
      number = loadedAt bytes (address + 2) + 256 * loadedAt bytes (address + 3)
      text = Array.takeWhile (_ /= 0) (Array.drop (address + 4 - 2049 + 2) bytes)
      next = address + 4 + Array.length text + 1
    in
      if link == 0 then Right lines
      else if link /= next then Left ("line " <> show number <> " links to " <> show link <> ", not to " <> show next)
      else do
        line <- detokenize text
        go link (Array.snoc lines (show number <> " " <> line))
  detokenize text = do
    parts <- traverse part text
    let plain = joinWith "" (map (\b -> if b >= 128 then "_" else character b) text)
    if any (\k -> contains (Pattern k.name) plain) keywords then Left ("a keyword stored as plain letters: " <> plain)
    else Right (joinWith "" parts)
  part b =
    if b >= 128 then maybe (Left ("unknown token " <> show b)) (Right <<< _.name) (Array.find (\k -> k.token == b) keywords)
    else Right (character b)
  character b = maybe "?" CodeUnits.singleton (fromCharCode b)

-- | The pixels on the picture's edge, written here as those with x 0 or
-- | 319, or y 0 or 199 (the library walks the four sides).
edgePoints :: Array { x :: Int, y :: Int }
edgePoints = Array.filter onEdge (Array.concat (grid 320 200 \x y -> { x, y }))
  where
  onEdge p = p.x == 0 || p.x == 319 || p.y == 0 || p.y == 199

-- | The border the viewer should set, worked out independently: each edge
-- | pixel's code from the list of colors above, counted; the most frequent,
-- | the lowest code on a tie.
expectedBorder :: Array (Array RGB) -> Int
expectedBorder image = fromMaybe (-1) (Array.find (\code -> count code == most) (Array.range 0 15))
  where
  codeOf pixel = fromMaybe (-1) (Array.findIndex (_ == pixel) colodore)
  codes = map (\p -> maybe (-1) codeOf (Array.index image p.y >>= flip Array.index p.x)) edgePoints
  count code = Array.length (Array.filter (_ == code) codes)
  most = Array.foldl max 0 (map count (Array.range 0 15))

-- | The number that line `number` of the listing pokes into `address`:
-- | the number after `POKE address,`.
pokedAt :: Int -> Int -> Array Int -> Either String Int
pokedAt number address bytes = do
  lines <- listing bytes
  line <- maybe (Left ("no line " <> show number)) Right (Array.find (isJust <<< stripPrefix (Pattern (show number <> " "))) lines)
  after <- maybe (Left ("no POKE " <> show address <> " in " <> line)) Right (Array.index (split (Pattern ("POKE " <> show address <> ",")) line) 1)
  maybe (Left ("no number after POKE " <> show address <> ", in " <> line)) Right (fromString (takeWhile (\c -> c >= codePointFromChar '0' && c <= codePointFromChar '9') after))

-- | The border color the hires viewer sets, in its line 20.
borderOf :: Array Int -> Either String Int
borderOf = pokedAt 20 53280

-- | Valid cells, `columns` × `rows` of them: each cell a random hires
-- | cell, each pixel one of that cell's colors.
genScreen :: Int -> Int -> Gen Screen
genScreen columns rows = do
  cells <- vectorOf rows (vectorOf columns (elements hiresCells))
  image <- Array.concat <$> traverse pixelRows cells
  pure { cells, image }
  where
  -- The 8 pixel rows of one row of cells.
  pixelRows row = vectorOf 8 (Array.concat <$> traverse (\c -> vectorOf 8 (elements (colorsOf c))) row)

-- | A picture made only of valid hires cells, 1 to 3 cells each way.
newtype HiresPicture = HiresPicture (Array (Array RGB))

instance Arbitrary HiresPicture where
  arbitrary = do
    columns <- chooseInt 1 3
    rows <- chooseInt 1 3
    HiresPicture <<< _.image <$> genScreen columns rows

-- | A whole screen of valid cells, 320 × 200 pixels.
newtype FullScreen = FullScreen Screen

instance Arbitrary FullScreen where
  arbitrary = FullScreen <$> genScreen 40 25

-- | A gamma and a kernel, the two settings these specs vary.
paramsIn :: Gamma -> Kernel -> DitherParams
paramsIn gamma kernel = defaults # withKernel kernel # withGamma gamma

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
spec = describe "Puregrain.Machine.C64" do

  describe "hiresCells" do
    it "has the 136 cell palettes hires mode can show, all looking different" do
      Array.length all136 `shouldEqual` 136
      Array.length (Array.nubByEq sameColors all136) `shouldEqual` 136

    it "lists the 16 single colors first, by code, then the pairs, nearest first" do
      let
        singles = Array.takeWhile (\c -> foreground c == background c) all136
        pairs = Array.drop (Array.length singles) all136
        spreads = map (\c -> distance (expectedColor (foreground c)) (expectedColor (background c))) pairs
      map foreground singles `shouldEqual` Array.range 0 15
      Array.filter (\c -> foreground c == background c) pairs `shouldEqual` []
      and (Array.zipWith (<=) spreads (Array.drop 1 spreads)) `shouldEqual` true

    it "puts the darker color, by luma, in the foreground" do
      Array.filter (\c -> luma (expectedColor (foreground c)) > luma (expectedColor (background c))) all136 `shouldEqual` []

    it "uses the C64's colors, Colodore's values, foreground first" do
      let
        expected c =
          if foreground c == background c then NEA.singleton (expectedColor (foreground c))
          else NEA.cons' (expectedColor (foreground c)) [ expectedColor (background c) ]
      Array.filter (\c -> colorsOf c /= expected c) all136 `shouldEqual` []

  describe "hiresScreen" do
    it "is 8x8 cells, with the hires cells in their order and their colors" do
      (modeSize hiresScreen) `shouldEqual` { width: 8, height: 8 }
      NEA.toArray (modeCandidates hiresScreen) `shouldEqual` all136
      map (cellColors <<< (modePalette hiresScreen)) all136 `shouldEqual` map colorsOf all136

    -- Holds only because of the order: grey, for example, lies on the
    -- line from black to white, so a cell of black and grey fits black
    -- and white perfectly too; the nearer pair must come first, or the
    -- grey pixels would turn into black and white dots.
    it "leaves a picture made only of valid hires cells unchanged, with any kernel and rule" do
      quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (HiresPicture picture) ->
        (ditherCells kernel rule hiresScreen picture).image === picture

    -- In light too: each pixel's light is exactly its color's, so no error
    -- arises, and the colors' light comes back as the same bytes.
    it "leaves a picture made only of valid hires cells unchanged under each curve, with any kernel and rule" do
      for_ curves \c ->
        quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (HiresPicture picture) ->
          (ditherCellsBy (paramsIn c.gamma kernel) rule hiresScreen picture).image === picture

    it "gives toHiresPrg a screen it accepts when dithered in light (gammaSrgb), with either rule" do
      let
        picture = grid 320 200 \x y -> RGB { r: 0.79 * toNumber x, g: 1.27 * toNumber y, b: toNumber ((x + y) `mod` 256) }
        size rule = map Array.length (toHiresPrg (ditherCellsBy (paramsIn gammaSrgb floydSteinberg) rule hiresScreen picture))
      size nearestInCell `shouldEqual` Right 14145
      size (orderedInCell (bayerMap 2)) `shouldEqual` Right 14145

  describe "toHiresPrg" do
    it "loads at 2049, where BASIC programs start, with the viewer there: five lines, keywords as tokens" do
      let bytes = toHiresPrg (foregroundAt [])
      map (Array.take 2) bytes `shouldEqual` Right [ 0x01, 0x08 ]
      -- All white, so the border is white, 1.
      (bytes >>= listing) `shouldEqual` Right
        [ "10 B=PEEK(53280):D=PEEK(53265):M=PEEK(53272)"
        , "20 POKE 53265,D AND 239:POKE 53280,1:POKE 53272,56:POKE 53265,D OR 32"
        , "30 POKE 198,0"
        , "40 GET K$:IF K$=\"\" THEN 40"
        , "50 POKE 53265,D AND 239:POKE 53272,M:POKE 53280,B:POKE 53265,D"
        ]
      -- The program ends at 2226 with two zero bytes; zeros follow up to
      -- the colors at 3072.
      map (unusual 0 <<< region 2226 3072) bytes `shouldEqual` Right []

    it "stores a BASIC line as the C64 does: the next line's address and the line number, low byte first, the text, a 0" do
      -- Line 30, after line 10 (37 bytes from 2049) and line 20 (56):
      -- the next line at 2154 ($086A), the number 30, POKE as its token,
      -- the rest as characters.
      map (region 2142 2154) (toHiresPrg (foregroundAt []))
        `shouldEqual` Right [ 0x6A, 0x08, 30, 0, 0x97, 0x20, 0x31, 0x39, 0x38, 0x2C, 0x30, 0 ]

    it "sets the border to the color most frequent along the picture's edge, its 1,036 outermost pixels" do
      Array.length edgePoints `shouldEqual` 1036
      let
        -- White on the edge, black inside: black is far the most frequent
        -- color in the picture, but only the edge counts.
        framed = screenOf (\_ _ -> blackOnWhite) \x y ->
          if x == 0 || x == 319 || y == 0 || y == 199 then expectedColor 1 else expectedColor 0
        -- One pixel in from the edge: white there and inside, black on
        -- the edge itself.
        inner = screenOf (\_ _ -> blackOnWhite) \x y ->
          if x == 0 || x == 319 || y == 0 || y == 199 then expectedColor 0 else expectedColor 1
      (toHiresPrg framed >>= borderOf) `shouldEqual` Right 1
      (toHiresPrg inner >>= borderOf) `shouldEqual` Right 0

    it "takes the lowest color code on a tie, so black wins every tie it's in" do
      let
        -- A checkerboard: the edge's 1,036 pixels, 518 of each color.
        checkerboard a b = screenOf (\_ _ -> pairOf a b) \x y ->
          if (x + y) `mod` 2 == 0 then expectedColor a else expectedColor b
      (toHiresPrg (checkerboard 1 0) >>= borderOf) `shouldEqual` Right 0
      (toHiresPrg (checkerboard 3 2) >>= borderOf) `shouldEqual` Right 2
      (toHiresPrg (checkerboard 15 14) >>= borderOf) `shouldEqual` Right 14

    it "writes a two-digit code as its number, the lines after it still linked, the file still 14,145 bytes" do
      let
        -- Light grey (15) on the edge, black inside.
        bytes = toHiresPrg $ screenOf (\_ _ -> pairOf 0 15) \x y ->
          if x == 0 || x == 319 || y == 0 || y == 199 then expectedColor 15 else expectedColor 0
      map Array.length bytes `shouldEqual` Right 14145
      (bytes >>= listing) `shouldEqual` Right
        [ "10 B=PEEK(53280):D=PEEK(53265):M=PEEK(53272)"
        , "20 POKE 53265,D AND 239:POKE 53280,15:POKE 53272,56:POKE 53265,D OR 32"
        , "30 POKE 198,0"
        , "40 GET K$:IF K$=\"\" THEN 40"
        , "50 POKE 53265,D AND 239:POKE 53272,M:POKE 53280,B:POKE 53265,D"
        ]
      map (unusual 0 <<< region 2227 3072) bytes `shouldEqual` Right []

    it "sets the border to the edge's most frequent color, the lowest code on a tie, for any valid screen" do
      -- 10 screens instead of 100: each has 64,000 pixels.
      quickCheck' 10 \(FullScreen sc) -> (toHiresPrg sc >>= borderOf) === Right (expectedBorder sc.image)

    it "puts each pixel at the C64's address: each cell's 8 bytes in a row, the leftmost pixel in the highest bit" do
      let bitmapOf points = map (unusual 0 <<< region 8192 16192) (toHiresPrg (foregroundAt points))
      bitmapOf [ { x: 0, y: 0 } ] `shouldEqual` Right [ { offset: 0, value: 128 } ]
      bitmapOf [ { x: 7, y: 0 } ] `shouldEqual` Right [ { offset: 0, value: 1 } ]
      -- One pixel row down is the next byte, one cell to the right 8
      -- bytes on, and one cell row down 320.
      bitmapOf [ { x: 0, y: 1 } ] `shouldEqual` Right [ { offset: 1, value: 128 } ]
      bitmapOf [ { x: 8, y: 0 } ] `shouldEqual` Right [ { offset: 8, value: 128 } ]
      bitmapOf [ { x: 0, y: 8 } ] `shouldEqual` Right [ { offset: 320, value: 128 } ]
      bitmapOf [ { x: 319, y: 199 } ] `shouldEqual` Right [ { offset: 7999, value: 1 } ]

    it "writes 14,145 bytes, the colors at 3072, foreground x 16 + background, row by row, the bitmap at 8192, zeros between" do
      let
        -- Cell column 2 of cell row 1: blue (the darker) on yellow, all
        -- background.
        special x y = x == 2 && y == 1
        bytes = toHiresPrg $ screenOf (\x y -> if special x y then hiresCell 6 7 else blackOnWhite) \x y ->
          if special (x / 8) (y / 8) then expectedColor 7 else expectedColor 1
      map Array.length bytes `shouldEqual` Right 14145
      map (unusual 1 <<< region 3072 4072) bytes `shouldEqual` Right [ { offset: 40 + 2, value: 6 * 16 + 7 } ]
      map (unusual 0 <<< region 4072 8192) bytes `shouldEqual` Right []
      map (unusual 0 <<< region 8192 16192) bytes `shouldEqual` Right []

    it "gives a single-color cell the bit 0 everywhere, like a pair's background" do
      let
        -- The first cell is white alone, with white pixels; all the
        -- others are black on white, with black (foreground) pixels.
        bytes = toHiresPrg $ screenOf (\x y -> if x == 0 && y == 0 then hiresCell 1 1 else blackOnWhite) \x y ->
          if x < 8 && y < 8 then expectedColor 1 else expectedColor 0
      map (unusual 255 <<< region 8192 16192) bytes `shouldEqual` Right (map (\row -> { offset: row, value: 0 }) (Array.range 0 7))

    it "can be read back: an independent reader gives the same cells and pixels, for any valid screen" do
      -- 10 screens instead of 100: each has 64,000 pixels.
      quickCheck' 10 \(FullScreen s) -> case toHiresPrg s of
        Left message -> Failed message
        Right bytes ->
          let
            decoded = readPrg bytes
          in
            if Array.length bytes /= 14145 then Failed ("got " <> show (Array.length bytes) <> " bytes, not 14145")
            else if decoded.cells /= map (map codesOf) s.cells then Failed "the cells read back differ"
            else if decoded.image /= s.image then Failed "the pixels read back differ"
            else Success

    it "rejects an image that isn't 320x200, cells that don't match it, and a pixel that isn't one of its cell's colors" do
      let
        valid = foregroundAt []
        failure = either Just (const Nothing) <<< toHiresPrg
      failure (valid { image = map (Array.drop 1) valid.image }) `shouldSatisfy` mentions "the image must be 320x200, a C64 hires screen; it's 319x200"
      failure (valid { image = Array.drop 1 valid.image }) `shouldSatisfy` mentions "it's 320x199"
      failure (valid { cells = map (Array.drop 1) valid.cells }) `shouldSatisfy` mentions "the cells must form a 40x25 grid, one per 8x8 cell of the image; they're 39x25"
      -- Red in a cell of black and white.
      failure (screenOf (\_ _ -> blackOnWhite) \x y -> if x == 3 && y == 5 then expectedColor 2 else expectedColor 1)
        `shouldSatisfy` mentions "pixel (3, 5) isn't one of its cell's colors"

  describe "toArtStudio" do
    it "writes 9009 bytes: the load address 8192, the bitmap and the colors as in the .prg, then 7 zeros" do
      let
        -- Cell column 2 of cell row 1 blue on yellow, all background; the
        -- others black on white, with one black pixel at (0, 0).
        special x y = x == 2 && y == 1
        screen = screenOf (\x y -> if special x y then hiresCell 6 7 else blackOnWhite) \x y ->
          if special (x / 8) (y / 8) then expectedColor 7 else if x == 0 && y == 0 then expectedColor 0 else expectedColor 1
        art = toArtStudio screen
        prg = toHiresPrg screen
      map Array.length art `shouldEqual` Right 9009
      map (Array.take 2) art `shouldEqual` Right [ 0x00, 0x20 ]
      -- Compared as a whole: a failure would print thousands of numbers
      -- otherwise.
      (map (Array.slice 2 8002) art == map (region 8192 16192) prg) `shouldEqual` true
      (map (Array.slice 8002 9002) art == map (region 3072 4072) prg) `shouldEqual` true
      map (Array.drop 9002) art `shouldEqual` Right [ 0, 0, 0, 0, 0, 0, 0 ]

    it "can be read back as RECOIL reads it: the same cells and pixels, for any valid screen" do
      -- 10 screens instead of 100: each has 64,000 pixels.
      quickCheck' 10 \(FullScreen s) -> case toArtStudio s of
        Left message -> Failed message
        Right bytes ->
          let
            decoded = readArt bytes
          in
            if Array.length bytes /= 9009 then Failed ("got " <> show (Array.length bytes) <> " bytes, not 9009")
            else if decoded.cells /= map (map codesOf) s.cells then Failed "the cells read back differ"
            else if decoded.image /= s.image then Failed "the pixels read back differ"
            else Success

    it "rejects what toHiresPrg rejects, naming itself" do
      let
        valid = foregroundAt []
        failure = either Just (const Nothing) <<< toArtStudio
      failure (valid { image = Array.drop 1 valid.image }) `shouldSatisfy` mentions "toArtStudio: the image must be 320x200, a C64 hires screen; it's 320x199"
      failure (valid { cells = map (Array.drop 1) valid.cells }) `shouldSatisfy` mentions "toArtStudio: the cells must form a 40x25 grid"
      failure (screenOf (\_ _ -> blackOnWhite) \x y -> if x == 3 && y == 5 then expectedColor 2 else expectedColor 1)
        `shouldSatisfy` mentions "toArtStudio: pixel (3, 5) isn't one of its cell's colors"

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
