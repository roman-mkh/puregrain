module Test.Puregrain.CellsSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Foldable (for_, sum)
import Data.Int (toNumber)
import Data.Lazy (defer)
import Data.List.Lazy as LL
import Data.List.Lazy.Types (List(..))
import Data.Maybe (Maybe(..), maybe)
import Data.Tuple (Tuple(..), fst, snd)
import Effect.Class (liftEffect)
import Partial.Unsafe (unsafeCrashWith)
import Test.QuickCheck (class Arbitrary, arbitrary, (===))
import Test.QuickCheck.Gen (Gen, choose, chooseInt, elements, vectorOf)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual, shouldSatisfy)
import Test.Spec.QuickCheck (quickCheck)

import Puregrain.Cells (CellMode, CellPalette, CellSize, cellColors, colorPair, ditherBands, ditherBandsBy, ditherCells, ditherCellsBy, nearestInCell, orderedInCell, singleColor)
import Puregrain.Dither (DitherParams, defaults, ditherImageBy, ostromoukhov, serpentine, withDiffusion, withGamma, withKernel, withScan, zhouFang)
import Puregrain.Gamma (Gamma, fromLight, gammaOff, gammaSrgb, toLight)
import Puregrain.Internal.Cells (cellTone, raisedInCell)
import Puregrain.Internal.Util (safeRange)
import Puregrain.Kernel (Kernel, floydSteinberg, noDiffusion)
import Puregrain.Ordered (ThresholdMap, thresholdAt)
import Puregrain.Pixel (RGB(..), scale)
import Puregrain.Quantize (evenRamp, nearestLevel)
import Test.Puregrain.Arbitrary (TestCellQuantizer(..), TestKernel(..), TestRanks(..), genByteRGB, genRGB)
import Test.Puregrain.Util (approxEqual, bayerMap, compiledMap, curves, errorOf, mentions)

black :: RGB
black = RGB { r: 0.0, g: 0.0, b: 0.0 }

white :: RGB
white = RGB { r: 216.0, g: 216.0, b: 216.0 }

blue :: RGB
blue = RGB { r: 0.0, g: 0.0, b: 216.0 }

gray :: RGB
gray = RGB { r: 128.0, g: 128.0, b: 128.0 }

uniform :: Int -> Int -> RGB -> Array (Array RGB)
uniform width height c = Array.replicate height (Array.replicate width c)

-- | The cells `ditherCells` chooses. They don't depend on the kernel.
cellsOf :: forall c. CellMode c -> Array (Array RGB) -> Array (Array c)
cellsOf mode image = (ditherCells floydSteinberg nearestInCell mode image).cells

-- | A mode whose candidates are the palettes themselves.
paletteMode :: CellSize -> NonEmptyArray CellPalette -> CellMode CellPalette
paletteMode size candidates = { size, palette: identity, candidates }

-- | Collects the lazy bands into what `ditherCells` returns.
collect :: forall c. LL.List { cells :: Array c, rows :: Array (Array RGB) } -> { cells :: Array (Array c), image :: Array (Array RGB) }
collect bands = { cells: map _.cells all, image: Array.concatMap _.rows all }
  where
  all = LL.toUnfoldable bands :: Array { cells :: Array c, rows :: Array (Array RGB) }

-- | Random cells: a cell size, candidates (each a pair of colors, the same
-- | color twice for a single color) and an image. The last candidate is a
-- | copy of the first, an exact tie the first must win. Half the images
-- | use only the candidates' own colors, so zero scores, and the early
-- | stop at 0, happen often.
type Cells =
  { size :: CellSize
  , candidates :: Array (Tuple RGB RGB)
  , image :: Array (Array RGB)
  }

newtype TestCells = TestCells Cells

instance Arbitrary TestCells where
  arbitrary = TestCells <$> genCells genRGB

-- | As `TestCells`, with every color, in the candidates and the image,
-- | made of whole bytes, as a machine's colors are: under a curve, those
-- | are the colors whose light comes back exactly.
newtype ByteCells = ByteCells Cells

instance Arbitrary ByteCells where
  arbitrary = ByteCells <$> genCells genByteRGB

genCells :: Gen RGB -> Gen Cells
genCells genColor = do
  width <- chooseInt 1 3
  height <- chooseInt 1 3
  first <- genCandidate
  others <- chooseInt 0 5 >>= \n -> vectorOf n genCandidate
  let
    candidates = Array.snoc (Array.cons first others) first
    colors = NEA.cons' (fst first) (Array.concatMap (\(Tuple a b) -> [ a, b ]) (Array.cons first others))
  ownColors <- arbitrary
  imageWidth <- chooseInt 1 7
  imageHeight <- chooseInt 1 7
  image <- vectorOf imageHeight (vectorOf imageWidth (if ownColors then elements colors else genColor))
  pure { size: { width, height }, candidates, image }
  where
  genCandidate = do
    single <- arbitrary
    a <- genColor
    b <- if single then pure a else genColor
    pure (Tuple a b)

-- | Candidates are passed as their indices.
indices :: Cells -> NonEmptyArray Int
indices t = NEA.range 0 (Array.length t.candidates - 1)

-- | The random cells as a mode: candidates by index.
modeOf :: Cells -> CellMode Int
modeOf t = { size: t.size, palette: paletteOf t, candidates: indices t }

paletteOf :: Cells -> Int -> CellPalette
paletteOf t i = case Array.index t.candidates i of
  Just (Tuple a b) -> colorPair a b
  Nothing -> singleColor black

-- | An independent, plain version of the choice: each pixel's squared
-- | distance to the segment between the two colors, summed over the cell,
-- | for every candidate, without stopping early; the lowest wins, the
-- | earlier on a tie. Sums run in the same order as in the library, so
-- | equal scores are exactly equal in both.
naiveCells :: Cells -> Array (Array Int)
naiveCells t = map row (safeRange 0 (rows - 1))
  where
  w = maybe 0 Array.length (Array.head t.image)
  h = Array.length t.image
  rows = (h + t.size.height - 1) / t.size.height
  columns = (w + t.size.width - 1) / t.size.width
  row cy = map (cell cy) (safeRange 0 (columns - 1))
  cell cy cx =
    let
      pixels = do
        y <- safeRange (cy * t.size.height) (min h (cy * t.size.height + t.size.height) - 1)
        x <- safeRange (cx * t.size.width) (min w (cx * t.size.width + t.size.width) - 1)
        maybe [] pure (Array.index t.image y >>= \r -> Array.index r x)
      scores = Array.mapWithIndex (\i c -> Tuple i (sum (map (naiveError c) pixels))) t.candidates
      lower best current = if snd current < snd best then current else best
    in
      case Array.uncons scores of
        Just { head, tail } -> fst (Array.foldl lower head tail)
        Nothing -> 0

-- | An independent, plain version of the ordered rule: the second color
-- | where the pixel's projection onto the line from the first color,
-- | (v − a) · d, is above the threshold times d · d; else the first. Same
-- | sums in the same order as the library, so ties come out the same.
naiveOrdered :: Number -> Tuple RGB RGB -> RGB -> RGB
naiveOrdered threshold (Tuple first@(RGB a) second@(RGB b)) (RGB p) =
  if first == second then first
  else if dot v d > threshold * dot d d then second
  else first
  where
  d = [ b.r - a.r, b.g - a.g, b.b - a.b ]
  v = [ p.r - a.r, p.g - a.g, p.b - a.b ]
  dot xs ys = sum (Array.zipWith (*) xs ys)

-- | `naiveOrdered` for every pixel, in the cells `naiveCells` chooses, with
-- | the threshold at the pixel's position in the image. `into` takes the
-- | colors to where the rule measures, `back` brings the chosen one back:
-- | `identity` both for stored values, `toLight` and `fromLight` for light.
naiveOrderedImage :: (RGB -> RGB) -> (RGB -> RGB) -> ThresholdMap -> Cells -> Array (Array RGB)
naiveOrderedImage into back m t = Array.mapWithIndex (\y row -> Array.mapWithIndex (expected y) row) t.image
  where
  cells = naiveCells t
  expected y x pixel =
    case Array.index cells (y / t.size.height) >>= \r -> Array.index r (x / t.size.width) >>= Array.index t.candidates of
      Just (Tuple a b) -> back (naiveOrdered (thresholdAt m { x, y }) (Tuple (into a) (into b)) (into pixel))
      Nothing -> black

-- | How many pixels of a result aren't one of their own cell's colors.
foreignPixels :: Cells -> { cells :: Array (Array Int), image :: Array (Array RGB) } -> Int
foreignPixels t result = Array.length (Array.filter not (Array.concat (Array.mapWithIndex (\y r -> Array.mapWithIndex (ownColor y) r) result.image)))
  where
  ownColor y x pixel =
    case Array.index result.cells (y / t.size.height) >>= \r -> Array.index r (x / t.size.width) of
      Just c -> NEA.elem pixel (cellColors (paletteOf t c))
      Nothing -> false

naiveError :: Tuple RGB RGB -> RGB -> Number
naiveError (Tuple (RGB a) (RGB b)) (RGB p) =
  let
    d = [ b.r - a.r, b.g - a.g, b.b - a.b ]
    v = [ p.r - a.r, p.g - a.g, p.b - a.b ]
    dot xs ys = sum (Array.zipWith (*) xs ys)
    length2 = dot d d
    t = if length2 == 0.0 then 0.0 else max 0.0 (min 1.0 (dot v d / length2))
  in
    sum (map (\e -> e * e) (Array.zipWith (\vi di -> vi - t * di) v d))

-- | Two colors at least 1 apart, so that the line between them has a
-- | direction to measure along.
genDistinctColors :: Gen (Tuple RGB RGB)
genDistinctColors = do
  a <- genRGB
  b <- genRGB
  if dotRGB (b - a) (b - a) < 1.0 then genDistinctColors else pure (Tuple a b)

-- | The point a share `s` of the way from `a` to `b`.
along :: RGB -> RGB -> Number -> RGB
along a b s = a + scale s (b - a)

dotRGB :: RGB -> RGB -> Number
dotRGB (RGB p) (RGB q) = p.r * q.r + p.g * q.g + p.b * q.b

-- | A gamma and a kernel, the two settings these specs vary.
paramsIn :: Gamma -> Kernel -> DitherParams
paramsIn gamma kernel = defaults # withKernel kernel # withGamma gamma

spec :: Spec Unit
spec = describe "Puregrain.Cells" do

  describe "CellPalette" do
    it "holds one color, or two in the order given; the same color twice is one color" do
      cellColors (colorPair black white) `shouldEqual` NEA.cons' black [ white ]
      cellColors (colorPair white white) `shouldEqual` NEA.singleton white
      cellColors (singleColor gray) `shouldEqual` NEA.singleton gray

  -- The tone a method by tone looks its weights up by: inside a cell, the
  -- share of the second color in the mix of the two.
  describe "cellTone (Puregrain.Internal.Cells)" do
    it "is the share of the way from the first color to the second, times 255, the same in every channel" do
      quickCheck do
        Tuple a b <- genDistinctColors
        s <- choose 0.0 1.0
        let RGB t = cellTone (colorPair a b) (along a b s)
        pure ((approxEqual t.r (s * 255.0) && t.g == t.r && t.b == t.r) === true)

    it "counts a pixel off the line by its nearest point on it" do
      quickCheck do
        Tuple a b <- genDistinctColors
        s <- choose 0.0 1.0
        v <- genRGB
        let
          d = b - a
          -- v without its part along the line: a step at right angles to it
          offLine = v - scale (dotRGB v d / dotRGB d d) d
          RGB onLine = cellTone (colorPair a b) (along a b s)
          RGB off = cellTone (colorPair a b) (along a b s + offLine)
        pure (approxEqual off.r onLine.r === true)

    it "is 0 before the first color and 255 past the second, exactly" do
      quickCheck do
        Tuple a b <- genDistinctColors
        k <- choose 0.01 2.0
        pure
          ( [ cellTone (colorPair a b) (along a b (-k)), cellTone (colorPair a b) (along a b (1.0 + k)) ]
              === [ RGB { r: 0.0, g: 0.0, b: 0.0 }, RGB { r: 255.0, g: 255.0, b: 255.0 } ]
          )

    it "is 0 for a single color, whatever the pixel" do
      quickCheck do
        c <- genRGB
        p <- genRGB
        pure ([ cellTone (singleColor c) p, cellTone (colorPair c c) p ] === [ RGB { r: 0.0, g: 0.0, b: 0.0 }, RGB { r: 0.0, g: 0.0, b: 0.0 } ])

    it "swapping the colors gives the complement, which picks the same row of a symmetric table" do
      quickCheck do
        Tuple a b <- genDistinctColors
        s <- choose 0.0 1.0
        let
          RGB forward = cellTone (colorPair a b) (along a b s)
          RGB backward = cellTone (colorPair b a) (along a b s)
        pure (approxEqual backward.r (255.0 - forward.r) === true)

  -- Zhou–Fang's raise inside a cell: the cut between the two colors, at
  -- one half of the way, moved toward the second.
  describe "raisedInCell (Puregrain.Internal.Cells)" do
    it "gives the second color past one half plus the raise of the way, else the first" do
      quickCheck do
        Tuple a b <- genDistinctColors
        raise <- choose 0.0 0.45
        below <- choose 0.0 (0.49 + raise)
        above <- choose (0.51 + raise) 1.2
        pure ([ raisedInCell raise (colorPair a b) (along a b below), raisedInCell raise (colorPair a b) (along a b above) ] === [ a, b ])

    it "gives a single color whatever the raise" do
      quickCheck do
        c <- genRGB
        p <- genRGB
        raise <- choose 0.0 0.5
        pure (raisedInCell raise (singleColor c) p === c)

  describe "the choice of cells" do
    it "prefers the pair a gray can be mixed from: black and white, not blue and white" do
      let
        candidates = NEA.cons' { name: "blue-white", palette: colorPair blue white }
          [ { name: "black-white", palette: colorPair black white } ]
      map (map _.name) (cellsOf { size: { width: 8, height: 8 }, palette: _.palette, candidates } (uniform 8 8 gray))
        `shouldEqual` [ [ "black-white" ] ]

    it "lets the earlier candidate win a tie: a white cell fits white alone and black-white" do
      let
        alone = { name: "white", palette: singleColor white }
        pair = { name: "black-white", palette: colorPair black white }
        choose candidates = map (map _.name) (cellsOf { size: { width: 8, height: 8 }, palette: _.palette, candidates } (uniform 8 8 white))
      choose (NEA.cons' alone [ pair ]) `shouldEqual` [ [ "white" ] ]
      choose (NEA.cons' pair [ alone ]) `shouldEqual` [ [ "black-white" ] ]

    it "agrees with a plain search over full scores, for any cells (the early stops change nothing)" do
      quickCheck \(TestCells t) ->
        cellsOf (modeOf t) t.image === naiveCells t

    it "covers the whole image, with partial cells at the right and bottom edges" do
      let cells = cellsOf (paletteMode { width: 4, height: 4 } (NEA.singleton (singleColor gray))) (uniform 10 5 gray)
      map Array.length cells `shouldEqual` [ 3, 3 ]

  describe "ditherCells" do
    it "gives every pixel one of its own cell's colors, with any kernel and rule" do
      quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (TestCells t) ->
        foreignPixels t (ditherCells kernel rule (modeOf t) t.image) === 0

    it "has no cells and no rows for an empty image" do
      let result = ditherCells floydSteinberg nearestInCell (paletteMode { width: 8, height: 8 } (NEA.singleton (singleColor gray))) []
      { cells: Array.length result.cells, rows: Array.length result.image } `shouldEqual` { cells: 0, rows: 0 }

    it "stops with an error naming a row of a different length" do
      let image = [ [ gray, gray, gray ], [ gray, gray ] ]
      result <- liftEffect (errorOf \_ -> Array.length (ditherCells floydSteinberg nearestInCell (paletteMode { width: 2, height: 2 } (NEA.singleton (singleColor gray))) image).image)
      result `shouldSatisfy` mentions "row 1 has 2 pixels, but the first row has 3"

  describe "orderedInCell" do
    it "puts the second color in where the pixel's share of it is above the threshold, in the colors' order" do
      let
        gray' v = RGB { r: v, g: v, b: v }
        dither palette v = (ditherCells noDiffusion (orderedInCell (bayerMap 2)) (paletteMode { width: 2, height: 2 } (NEA.singleton palette)) (uniform 2 2 (gray' v))).image
      -- Halfway between black and white (216): above the 2 × 2 Bayer map's
      -- thresholds 1/8 and 3/8, at (0, 0) and (1, 1), not 5/8 and 7/8.
      dither (colorPair black white) 108.0 `shouldEqual` [ [ white, black ], [ black, white ] ]
      dither (colorPair white black) 108.0 `shouldEqual` [ [ black, white ], [ white, black ] ]
      -- Exactly at a threshold isn't above it: 27 is 1/8 of the way.
      dither (colorPair black white) 27.0 `shouldEqual` uniform 2 2 black

    it "without diffusion, follows a plain per-pixel rule, with the threshold at the pixel's position in the image" do
      quickCheck \(TestCells t) (TestRanks ranks) ->
        let
          m = compiledMap ranks
        in
          (ditherCells noDiffusion (orderedInCell m) (modeOf t) t.image).image
            === naiveOrderedImage identity identity m t

  describe "ditherBands" do
    it "gives the same cells and rows as ditherCells, for any kernel, rule and cells" do
      quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (TestCells t) ->
        collect (ditherBands kernel rule (modeOf t) (LL.fromFoldable t.image))
          === ditherCells kernel rule (modeOf t) t.image

    it "works on an endless stream of rows" do
      let
        row = [ black, gray, white, blue, gray ]
        candidates = NEA.cons' (colorPair black white) [ colorPair blue white ]
        bands = ditherBands floydSteinberg nearestInCell (paletteMode { width: 2, height: 2 } candidates) (LL.repeat row)
      (collect (LL.take 3 bands)).image `shouldEqual`
        (ditherCells floydSteinberg nearestInCell (paletteMode { width: 2, height: 2 } candidates) (Array.replicate 6 row)).image

    it "reads a band's rows only when that band is asked for" do
      let
        row = [ gray, gray ]
        -- Two rows per band; the third row, the second band's first, stops
        -- with an error when it's read.
        input = LL.cons row (LL.cons row (List (defer \_ -> unsafeCrashWith "the third input row was read")))
        bands = ditherBands floydSteinberg nearestInCell (paletteMode { width: 2, height: 2 } (NEA.singleton (singleColor gray))) input
      -- Both inside `errorOf`, so reading too early fails this test
      -- instead of stopping the whole test run.
      firstBand <- liftEffect (errorOf \_ -> Array.length (collect (LL.take 1 bands)).image)
      firstBand `shouldEqual` Nothing
      secondBand <- liftEffect (errorOf \_ -> LL.length (LL.take 2 bands))
      secondBand `shouldSatisfy` mentions "the third input row was read"

    it "stops with an error naming a row of a different length, when its band is reached" do
      let
        rows = [ [ gray, gray ], [ gray, gray ], [ gray, gray, gray ] ]
        bands = ditherBands floydSteinberg nearestInCell (paletteMode { width: 2, height: 2 } (NEA.singleton (singleColor gray))) (LL.fromFoldable rows)
      firstBand <- liftEffect (errorOf \_ -> Array.length (collect (LL.take 1 bands)).image)
      firstBand `shouldEqual` Nothing
      secondBand <- liftEffect (errorOf \_ -> LL.length (LL.take 2 bands))
      secondBand `shouldSatisfy` mentions "row 2 has 3 pixels, but the first row has 2"

  describe "ditherCellsBy and ditherBandsBy with a gamma" do
    it "with gammaOff, give ditherCells' and ditherBands' results" do
      quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (TestCells t) ->
        ditherCellsBy (paramsIn gammaOff kernel) rule (modeOf t) t.image === ditherCells kernel rule (modeOf t) t.image
      quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (TestCells t) ->
        collect (ditherBandsBy (paramsIn gammaOff kernel) rule (modeOf t) (LL.fromFoldable t.image))
          === collect (ditherBands kernel rule (modeOf t) (LL.fromFoldable t.image))

    -- 128 is 128/216 = 0.59 of the way from black to white (216) as stored,
    -- above the 2 × 2 map's thresholds 1/8 and 3/8; in sRGB's light, 0.216
    -- of 0.687, so 0.31, above 1/8 only.
    it "gammaSrgb: orderedInCell gives a gray at 128 between black and white one white dot in four, not two" do
      let
        dither gamma = (ditherCellsBy (paramsIn gamma noDiffusion) (orderedInCell (bayerMap 2)) (paletteMode { width: 2, height: 2 } (NEA.singleton (colorPair black white))) (uniform 2 2 gray)).image
      dither gammaOff `shouldEqual` [ [ white, black ], [ black, white ] ]
      dither gammaSrgb `shouldEqual` [ [ white, black ], [ black, black ] ]

    for_ curves \c -> describe c.name do
      it "chooses the same cells as ditherCells, from the stored values" do
        quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (TestCells t) ->
          (ditherCellsBy (paramsIn c.gamma kernel) rule (modeOf t) t.image).cells === cellsOf (modeOf t) t.image

      it "gives every pixel exactly one of its own cell's colors, with any kernel and rule, when the colors are whole bytes" do
        quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (ByteCells t) ->
          foreignPixels t (ditherCellsBy (paramsIn c.gamma kernel) rule (modeOf t) t.image) === 0

      it "gives the same cells and rows streamed as in memory" do
        quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (TestCells t) ->
          collect (ditherBandsBy (paramsIn c.gamma kernel) rule (modeOf t) (LL.fromFoldable t.image))
            === ditherCellsBy (paramsIn c.gamma kernel) rule (modeOf t) t.image

      it "with nearestInCell and no diffusion, gives ditherCells' picture: the nearer color on stored values" do
        quickCheck \(ByteCells t) ->
          ditherCellsBy (paramsIn c.gamma noDiffusion) nearestInCell (modeOf t) t.image
            === ditherCells noDiffusion nearestInCell (modeOf t) t.image

      it "with orderedInCell and no diffusion, measures where a pixel lies between its cell's colors in light" do
        quickCheck \(ByteCells t) (TestRanks ranks) ->
          let
            m = compiledMap ranks
          in
            (ditherCellsBy (paramsIn c.gamma noDiffusion) (orderedInCell m) (modeOf t) t.image).image
              === naiveOrderedImage (toLight c.gamma) (fromLight c.gamma) m t

  -- Cells mix their two colors, so a method by tone reads the pixel's
  -- share of the second color (`cellTone`), and scans serpentine.
  for_ [ Tuple "ostromoukhov" ostromoukhov, Tuple "zhouFang" zhouFang ] \(Tuple name diffusion) -> describe (name <> " in cells (ditherCellsBy and ditherBandsBy)") do
    let params = defaults # withDiffusion diffusion

    it "chooses the same cells: the diffusion doesn't touch the choice" do
      quickCheck \(TestCellQuantizer rule) (TestCells t) ->
        (ditherCellsBy params rule (modeOf t) t.image).cells === cellsOf (modeOf t) t.image

    it "gives every pixel one of its own cell's colors, with either rule" do
      quickCheck \(TestCellQuantizer rule) (TestCells t) ->
        foreignPixels t (ditherCellsBy params rule (modeOf t) t.image) === 0

    it "gives the same cells and rows streamed as in memory" do
      quickCheck \(TestCellQuantizer rule) (TestCells t) ->
        collect (ditherBandsBy params rule (modeOf t) (LL.fromFoldable t.image))
          === ditherCellsBy params rule (modeOf t) t.image

    it "under every curve, gives every pixel one of its own cell's colors" do
      for_ curves \c ->
        quickCheck \(TestCellQuantizer rule) (ByteCells t) ->
          foreignPixels t (ditherCellsBy (params # withGamma c.gamma) rule (modeOf t) t.image) === 0

  -- A gray picture in cells of black and white is the gray picture
  -- dithered to two levels: the same tone, weights and raise, the cut at
  -- one half in both (127.5).
  describe "zhouFang in cells of black and white" do
    it "dithers a gray picture as two levels do, the raise along the cell's line" do
      quickCheck do
        width <- chooseInt 1 20
        height <- chooseInt 1 12
        rows <- vectorOf height (vectorOf width (toNumber <$> chooseInt 0 255))
        let
          full = RGB { r: 255.0, g: 255.0, b: 255.0 }
          mode = { size: { width: 8, height: 8 }, palette: \_ -> colorPair black full, candidates: NEA.singleton unit }
          params = defaults # withDiffusion zhouFang
          inCells = (ditherCellsBy params nearestInCell mode (map (map (\v -> RGB { r: v, g: v, b: v })) rows)).image
        pure (map (map (\(RGB p) -> p.r)) inCells === ditherImageBy params (nearestLevel (evenRamp 2)) rows)

  describe "serpentine scanning (ditherCellsBy and ditherBandsBy)" do
    let serpentineWith kernel = defaults # withKernel kernel # withScan serpentine

    it "chooses the same cells as every row left to right: the scan doesn't touch the choice" do
      quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (TestCells t) ->
        (ditherCellsBy (serpentineWith kernel) rule (modeOf t) t.image).cells === cellsOf (modeOf t) t.image

    -- On a row scanned right to left, a pixel still finds its cell by its
    -- column counted from the left edge: counted along the scan, it would
    -- take the colors of the cell mirrored across the row.
    it "gives every pixel one of its own cell's colors, with any kernel and rule" do
      quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (TestCells t) ->
        foreignPixels t (ditherCellsBy (serpentineWith kernel) rule (modeOf t) t.image) === 0

    it "gives the same cells and rows streamed as in memory" do
      quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (TestCells t) ->
        collect (ditherBandsBy (serpentineWith kernel) rule (modeOf t) (LL.fromFoldable t.image))
          === ditherCellsBy (serpentineWith kernel) rule (modeOf t) t.image

    it "without diffusion, follows the same plain per-pixel rule as every row left to right" do
      quickCheck \(TestCells t) (TestRanks ranks) ->
        let
          m = compiledMap ranks
        in
          (ditherCellsBy (serpentineWith noDiffusion) (orderedInCell m) (modeOf t) t.image).image
            === naiveOrderedImage identity identity m t
