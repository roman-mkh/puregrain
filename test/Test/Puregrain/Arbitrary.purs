module Test.Puregrain.Arbitrary where

import Prelude

import Data.Array ((..))
import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Int (toNumber)
import Data.Traversable (traverse)
import Puregrain.Cells (CellQuantizer, nearestInCell, orderedInCell)
import Puregrain.Kernel (Kernel, Offset)
import Test.Puregrain.Util (compiledMap, validKernel)
import Puregrain.Pixel (RGB(..), RGBA(..))
import Puregrain.Internal.Util (safeRange)
import Test.QuickCheck (class Arbitrary, arbitrary)
import Test.QuickCheck.Gen (Gen, chooseInt, choose, elements, shuffle, vectorOf)

-- | Generates the offsets of a structurally arbitrary kernel: 0-3
-- | "current" (dy=0) offsets with distinct dx in [1,3], and, for each dy
-- | from 1 up to a random maxDy (0-3), 0-3 offsets with distinct dx in
-- | [-3,3]; weights in [0,1]. So every generated list is a valid kernel
-- | (forward, finite, no duplicates). An empty kernel (no diffusion at
-- | all) is a valid, occasionally-generated edge case — deliberately not
-- | excluded.
genOffsets :: Gen (Array Offset)
genOffsets = do
  currentOffsets <- genLayer 0 (1 .. 3)
  maxDy <- chooseInt 0 3
  futureOffsets <- Array.concat <$> traverse (\dy -> genLayer dy ((-3) .. 3)) (safeRange 1 maxDy)
  pure (currentOffsets <> futureOffsets)
  where
    genLayer :: Int -> Array Int -> Gen (Array Offset)
    genLayer dy candidates = do
      n <- chooseInt 0 3
      dxs <- Array.take n <$> shuffle candidates
      traverse (\dx -> { dx, dy, weight: _ } <$> choose 0.0 1.0) dxs

-- | A kernel made from `genOffsets`; `fromOffsets` always accepts those
-- | (`Test.Puregrain.KernelSpec` checks that it does).
genKernel :: Gen Kernel
genKernel = validKernel <$> genOffsets

newtype TestKernel = TestKernel Kernel

instance Arbitrary TestKernel where
  arbitrary = TestKernel <$> genKernel

-- | Generates a single arbitrary grayscale pixel row of the given
-- | width, pixel values in [0,255]. Factored out of genImage so a
-- | single-row generator (Step-level tests) and a many-same-width-rows
-- | generator (Row/Image-level tests) share one source of pixel values.
genRow :: Int -> Gen (Array Number)
genRow width = vectorOf width (choose 0.0 255.0)

-- | Generates a rectangular grayscale test image: width and height each
-- | in [1,6] (small, so property-test iteration stays fast), pixel
-- | values in [0,255].
genImage :: Gen (Array (Array Number))
genImage = do
  width <- chooseInt 1 6
  height <- chooseInt 1 6
  vectorOf height (genRow width)

newtype TestImage = TestImage (Array (Array Number))

instance Arbitrary TestImage where
  arbitrary = TestImage <$> genImage

-- | Generates a single arbitrary grayscale pixel row: width in [1,6]
-- | (same range as genImage), pixel values in [0,255].
newtype TestRow = TestRow (Array Number)

instance Arbitrary TestRow where
  arbitrary = TestRow <$> (chooseInt 1 6 >>= genRow)

-- | Generates one arbitrary RGB color, channels in [0,255] — same
-- | range convention as genImage's grayscale pixel values.
genRGB :: Gen RGB
genRGB = do
  r <- choose 0.0 255.0
  g <- choose 0.0 255.0
  b <- choose 0.0 255.0
  pure (RGB { r, g, b })

-- | A whole byte, 0 to 255: the values whose light comes back exactly.
genByte :: Gen Number
genByte = toNumber <$> chooseInt 0 255

-- | A color of whole bytes.
genByteRGB :: Gen RGB
genByteRGB = (\r g b -> RGB { r, g, b }) <$> genByte <*> genByte <*> genByte

newtype TestRGB = TestRGB RGB

instance Arbitrary TestRGB where
  arbitrary = TestRGB <$> genRGB

-- | Generates a rectangular RGB test image: width and height each in
-- | [1,6], like genImage. Each pixel's three channels are independent
-- | draws, so projecting out one channel gives three independent
-- | grayscale planes of the same shape — what the scalarED-equivalence
-- | property in `Test.Puregrain.PixelSpec` compares against.
genRGBImage :: Gen (Array (Array RGB))
genRGBImage = do
  width <- chooseInt 1 6
  height <- chooseInt 1 6
  vectorOf height (vectorOf width genRGB)

newtype TestRGBImage = TestRGBImage (Array (Array RGB))

instance Arbitrary TestRGBImage where
  arbitrary = TestRGBImage <$> genRGBImage

-- | Generates a rectangular RGBA test image, as `genRGBImage`, with
-- | alpha an independent draw in [0,255] too: four independent planes.
genRGBAImage :: Gen (Array (Array RGBA))
genRGBAImage = do
  width <- chooseInt 1 6
  height <- chooseInt 1 6
  vectorOf height (vectorOf width ((\r g b a -> RGBA { r, g, b, a }) <$> channel <*> channel <*> channel <*> channel))
  where
  channel = choose 0.0 255.0

newtype TestRGBAImage = TestRGBAImage (Array (Array RGBA))

instance Arbitrary TestRGBAImage where
  arbitrary = TestRGBAImage <$> genRGBAImage

-- | Generates a non-empty set of 1-8 quantization levels in [0,255],
-- | whole numbers, as a file stores them, in arbitrary (not sorted) order
-- | — `nearestLevel` must not depend on the order it's given. Repeats
-- | happen. The quantizers round levels that aren't whole: that has
-- | properties of its own, on `genFractionalLevels`.
genLevels :: Gen (NonEmptyArray Number)
genLevels = do
  n <- chooseInt 0 7
  h <- level
  t <- vectorOf n level
  pure (NEA.cons' h t)
  where
  level = toNumber <$> chooseInt 0 255

-- | Like `genLevels`, but any numbers in [0,255], most of them not
-- | whole: for the properties of the rounding.
genFractionalLevels :: Gen (NonEmptyArray Number)
genFractionalLevels = do
  n <- chooseInt 0 7
  h <- choose 0.0 255.0
  t <- vectorOf n (choose 0.0 255.0)
  pure (NEA.cons' h t)

newtype TestLevels = TestLevels (NonEmptyArray Number)

instance Arbitrary TestLevels where
  arbitrary = TestLevels <$> genLevels

-- | Generates a single value to quantize, in [-128,383] — deliberately
-- | wider than [0,255]: accumulated diffusion error routinely pushes
-- | `corrected` outside a channel's nominal range, and a Quantize must
-- | be total over that too (see `Puregrain.Pixel.Quantize`).
newtype TestSample = TestSample Number

instance Arbitrary TestSample where
  arbitrary = TestSample <$> choose (-128.0) 383.0

-- | Generates a small non-empty palette of 1-8 random RGB colors
-- | (small, so property-test iteration stays fast — same rationale as
-- | genImage's [1,6] width/height).
genPalette :: Gen (NonEmptyArray RGB)
genPalette = do
  n <- chooseInt 0 7
  h <- genRGB
  t <- vectorOf n genRGB
  pure (NEA.cons' h t)

newtype TestPalette = TestPalette (NonEmptyArray RGB)

instance Arbitrary TestPalette where
  arbitrary = TestPalette <$> genPalette

-- | A random palette, plus a rectangular image (width and height in
-- | [1,6]) made only of that palette's colors — every pixel is already a
-- | palette color, so dithering it with that palette has zero error.
newtype TestPaletteImage = TestPaletteImage { palette :: NonEmptyArray RGB, image :: Array (Array RGB) }

instance Arbitrary TestPaletteImage where
  arbitrary = do
    palette <- genPalette
    width <- chooseInt 1 6
    height <- chooseInt 1 6
    image <- vectorOf height (vectorOf width (elements palette))
    pure (TestPaletteImage { palette, image })

-- | Random levels, plus a rectangular RGB image (width and height in
-- | [1,6]) whose every channel value is one of those levels — the
-- | scalarED counterpart of TestPaletteImage.
newtype TestLevelsRGBImage = TestLevelsRGBImage { levels :: NonEmptyArray Number, image :: Array (Array RGB) }

instance Arbitrary TestLevelsRGBImage where
  arbitrary = do
    levels <- genLevels
    width <- chooseInt 1 6
    height <- chooseInt 1 6
    let level = elements levels
    image <- vectorOf height (vectorOf width (RGB <$> ({ r: _, g: _, b: _ } <$> level <*> level <*> level)))
    pure (TestLevelsRGBImage { levels, image })
-- | The ranks of a random custom threshold map: rectangular, width and
-- | height each in [1,5], every rank in [0,24]. Repeats and gaps are
-- | allowed, as they are in custom maps (`Puregrain.Ordered.compileThresholdMap`);
-- | the Bayer matrices, which use each rank exactly once, are tested
-- | separately.
newtype TestRanks = TestRanks (Array (Array Int))

instance Arbitrary TestRanks where
  arbitrary = do
    width <- chooseInt 1 5
    height <- chooseInt 1 5
    TestRanks <$> vectorOf height (vectorOf width (chooseInt 0 24))

-- | A random rule inside the cells: the nearer color, or ordered
-- | dithering with a random custom map (see `TestRanks`), whose size often
-- | doesn't divide the cell size.
newtype TestCellQuantizer = TestCellQuantizer CellQuantizer

instance Arbitrary TestCellQuantizer where
  arbitrary = do
    isOrdered <- arbitrary
    if isOrdered then (\(TestRanks ranks) -> TestCellQuantizer (orderedInCell (compiledMap ranks))) <$> arbitrary
    else pure (TestCellQuantizer nearestInCell)

-- | A random table by tone: the neighbours of `genOffsets`, and 256 rows,
-- | one weight per neighbour in [0,1], each row drawn on its own, so the
-- | weights of neighbouring tones differ and a pixel given another tone's
-- | row shows in the result.
genTable :: Gen { neighbours :: Array { dx :: Int, dy :: Int }, rows :: Array (Array Number) }
genTable = do
  offsets <- genOffsets
  let neighbours = map (\o -> { dx: o.dx, dy: o.dy }) offsets
  rows <- vectorOf 256 (vectorOf (Array.length neighbours) (choose 0.0 1.0))
  pure { neighbours, rows }

-- | A strength by tone for a table, from 0 to 1: drawn per tone, or 0
-- | over a random stretch of tones, so that a raise of 0 (where the step
-- | must decide as without one) comes too.
genStrength :: Gen (Array Number)
genStrength = do
  values <- vectorOf 256 (choose 0.0 1.0)
  from <- chooseInt 0 255
  to <- chooseInt from 255
  pure (Array.mapWithIndex (\i s -> if i >= from && i <= to then 0.0 else s) values)

newtype TestStrength = TestStrength (Array Number)

instance Arbitrary TestStrength where
  arbitrary = TestStrength <$> genStrength

newtype TestTable = TestTable { neighbours :: Array { dx :: Int, dy :: Int }, rows :: Array (Array Number) }

instance Arbitrary TestTable where
  arbitrary = TestTable <$> genTable
