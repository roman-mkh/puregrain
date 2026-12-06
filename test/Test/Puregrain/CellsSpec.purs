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
import Data.Maybe (Maybe(..), fromMaybe, maybe)
import Data.Number (abs, infinity)
import Data.Traversable (for)
import Data.Tuple (Tuple(..), fst, snd, uncurry)
import Effect.Class (liftEffect)
import Partial.Unsafe (unsafeCrashWith)
import Test.QuickCheck (class Arbitrary, arbitrary, (===))
import Test.QuickCheck.Gen (Gen, choose, chooseInt, elements, vectorOf)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual, shouldSatisfy)
import Test.Spec.QuickCheck (quickCheck)

import Puregrain.Cells (CellMode, CellPalette, CellSize, cellColors, cellMode, colorPair, colorSet, ditherBands, ditherBandsBy, ditherCells, ditherCellsBy, modeCandidates, modePalette, modePixelWidth, modeSize, nearestInCell, orderedInCell, singleColor, withCandidates, withNoiseWeight, withPixelWidth)
import Puregrain.Dither (DitherParams, defaults, ditherImageBy, ostromoukhov, serpentine, withDiffusion, withGamma, withKernel, withScan, zhouFang)
import Puregrain.Gamma (Gamma, fromLight, gammaOff, gammaSrgb, toLight)
import Puregrain.Internal.Cells (cellTone, nearestColor, nearestColorError, pixelScore, raisedInCell, scorerFor)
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
paletteMode size candidates = cellMode { size, palette: identity, candidates }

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
modeOf t = cellMode { size: t.size, palette: paletteOf t, candidates: indices t }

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

-- | Random cells with palettes of one to four colors, at a noise weight.
-- | The colors come mostly from a small set of whole bytes, so that colors
-- | repeat across candidates, palettes are often flat (the set's grays lie
-- | on a line; black, white, red and cyan in a plane), and images of the
-- | candidates' own colors give exact ties; the last candidate is a copy of
-- | the first.
type ManyCells =
  { size :: CellSize
  , weight :: Number
  , candidates :: Array (NonEmptyArray RGB)
  , image :: Array (Array RGB)
  }

newtype TestManyCells = TestManyCells ManyCells

instance Arbitrary TestManyCells where
  arbitrary = TestManyCells <$> genManyCells genWeight

-- | As `TestManyCells`, with a weight above 0, where a pixel that isn't
-- | one of a palette's colors always scores above 0 against it.
newtype NoisyManyCells = NoisyManyCells ManyCells

instance Arbitrary NoisyManyCells where
  arbitrary = NoisyManyCells <$> genManyCells (elements (NEA.cons' 0.25 [ 0.4, 0.75, 1.0 ]))

genWeight :: Gen Number
genWeight = do
  fixed <- arbitrary
  if fixed then elements (NEA.cons' 0.0 [ 0.25, 0.4, 0.75, 1.0 ]) else choose 0.0 1.0

-- | Whole-byte colors, from the set or any.
genPoolColor :: Gen RGB
genPoolColor = do
  fromPool <- chooseInt 0 3
  if fromPool > 0 then elements pool else genByteRGB
  where
  byte r g b = RGB { r, g, b }
  pool = NEA.cons' (byte 0.0 0.0 0.0)
    [ byte 64.0 64.0 64.0, byte 128.0 128.0 128.0, byte 216.0 216.0 216.0, byte 255.0 255.0 255.0
    , byte 216.0 0.0 0.0, byte 0.0 216.0 216.0, byte 0.0 0.0 216.0
    ]

genManyCells :: Gen Number -> Gen ManyCells
genManyCells genW = do
  width <- chooseInt 1 3
  height <- chooseInt 1 3
  weight <- genW
  first <- genColors
  others <- chooseInt 0 6 >>= \n -> vectorOf n genColors
  let
    candidates = Array.snoc (Array.cons first others) first
    colors = NEA.cons' (NEA.head first) (Array.concatMap NEA.toArray (Array.cons first others))
  ownColors <- arbitrary
  imageWidth <- chooseInt 1 7
  imageHeight <- chooseInt 1 7
  image <- vectorOf imageHeight (vectorOf imageWidth (if ownColors then elements colors else genPoolColor))
  pure { size: { width, height }, weight, candidates, image }
  where
  genColors = do
    n <- chooseInt 1 4
    c <- genPoolColor
    cs <- vectorOf (n - 1) genPoolColor
    pure (NEA.cons' c cs)

manyPalette :: ManyCells -> Int -> CellPalette
manyPalette t i = case Array.index t.candidates i >>= colorSet of
  Just palette -> palette
  Nothing -> singleColor black

manyMode :: ManyCells -> CellMode Int
manyMode t = cellMode { size: t.size, palette: manyPalette t, candidates: NEA.range 0 (Array.length t.candidates - 1) } # withNoiseWeight t.weight

-- | How many pixels of a result aren't one of their own cell's colors.
manyForeignPixels :: ManyCells -> { cells :: Array (Array Int), image :: Array (Array RGB) } -> Int
manyForeignPixels t result = Array.length (Array.filter not (Array.concat (Array.mapWithIndex (\y r -> Array.mapWithIndex (ownColor y) r) result.image)))
  where
  ownColor y x pixel =
    case Array.index result.cells (y / t.size.height) >>= \r -> Array.index r (x / t.size.width) of
      Just c -> NEA.elem pixel (cellColors (manyPalette t c))
      Nothing -> false

-- | A plain version of the search, over full sums of the library's own
-- | pixel scores (the score has properties of its own): the lowest sum
-- | wins; on an exact tie with a palette of three or four colors in it,
-- | the lower sum of each pixel's squared distance to its nearest color;
-- | then the earlier.
naiveManyCells :: ManyCells -> Array (Array Int)
naiveManyCells t = map row (safeRange 0 (rows - 1))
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
      scored = Array.mapWithIndex
        ( \i _ ->
            let
              palette = manyPalette t i
              scorer = scorerFor t.weight palette
            in
              { index: i
              , score: Array.foldl (\s p -> s + pixelScore scorer p) 0.0 pixels
              , second: Array.foldl (\s p -> s + nearestColorError palette p) 0.0 pixels
              , rich: NEA.length (cellColors palette) >= 3
              }
        )
        t.candidates
      better best c =
        if c.score < best.score then c
        else if c.score == best.score && (best.rich || c.rich) && c.second < best.second then c
        else best
    in
      case Array.uncons scored of
        Just { head, tail } -> (Array.foldl better head tail).index
        Nothing -> 0

-- | A picture made only of valid cells: each cell's pixels are colors of
-- | one candidate, drawn at random.
genValidPicture :: ManyCells -> Gen (Array (Array RGB))
genValidPicture t = do
  imageWidth <- chooseInt 1 7
  imageHeight <- chooseInt 1 7
  let
    columns = (imageWidth + t.size.width - 1) / t.size.width
    rows = (imageHeight + t.size.height - 1) / t.size.height
  chosen <- vectorOf rows (vectorOf columns (chooseInt 0 (Array.length t.candidates - 1)))
  for (Array.range 0 (imageHeight - 1)) \y -> for (Array.range 0 (imageWidth - 1)) \x ->
    case Array.index chosen (y / t.size.height) >>= \r -> Array.index r (x / t.size.width) of
      Just i -> elements (cellColors (manyPalette t i))
      Nothing -> pure black

-- | An independent, plain version of a pixel's score: for every subset of
-- | two or more of the colors, the stationary point of (1 − λ) |Σ wᵢ vᵢ|²
-- | + λ Σ wᵢ |vᵢ|² (vᵢ the color minus the pixel) on the subset's affine
-- | hull, from its Lagrange system solved by Gauss–Jordan elimination, kept
-- | where every share is at least 0; the lowest of those and of the single
-- | colors' squared distances.
referenceScore :: Number -> Array RGB -> RGB -> Number
referenceScore weight colors p = Array.foldl min infinity (map (\x -> dotRGB x x) vs <> Array.mapMaybe subsetScore subsets)
  where
  vs = map (_ - p) colors
  n = Array.length vs
  v i = fromMaybe black (Array.index vs i)
  subsets = Array.filter (\s -> Array.length s >= 2) (Array.foldl (\acc i -> acc <> map (\s -> Array.snoc s i) acc) [ [] ] (safeRange 0 (n - 1)))
  subsetScore s =
    let
      equations = map (\i -> map (\j -> 2.0 * (1.0 - weight) * dotRGB (v i) (v j)) s <> [ 1.0, -(weight * dotRGB (v i) (v i)) ]) s
      sumToOne = map (const 1.0) s <> [ 0.0, 1.0 ]
    in
      gaussJordan (Array.snoc equations sumToOne) >>= \solution ->
        let
          shares = Array.take (Array.length s) solution
          mix = Array.foldl (+) black (Array.zipWith (\w i -> scale w (v i)) shares s)
          spread = Array.foldl (+) 0.0 (Array.zipWith (\w i -> w * dotRGB (v i) (v i)) shares s)
        in
          if Array.all (_ >= 0.0) shares then Just ((1.0 - weight) * dotRGB mix mix + weight * spread) else Nothing

-- | Solves a linear system given as rows of coefficients and the right
-- | side, by Gauss–Jordan elimination with partial pivoting; `Nothing`
-- | when a pivot is nearly 0.
gaussJordan :: Array (Array Number) -> Maybe (Array Number)
gaussJordan = go 0
  where
  go c m =
    let
      n = Array.length m
      at r k = fromMaybe 0.0 (Array.index m r >>= \row -> Array.index row k)
    in
      if c >= n then Just (map (\r -> at r n) (safeRange 0 (n - 1)))
      else
        let
          p = Array.foldl (\best r -> if abs (at r c) > abs (at best c) then r else best) c (safeRange c (n - 1))
          pivot = at p c
          pivotRow = map (_ / pivot) (fromMaybe [] (Array.index m p))
          swapped = Array.mapWithIndex (\r row -> if r == c then fromMaybe [] (Array.index m p) else if r == p then fromMaybe [] (Array.index m c) else row) m
        in
          if abs pivot < 1.0e-9 then Nothing
          else go (c + 1) (Array.mapWithIndex (\r row -> if r == c then pivotRow else let f = fromMaybe 0.0 (Array.index row c) in Array.zipWith (\x y -> x - f * y) row pivotRow) swapped)

-- | A palette of the colors, as `colorSet` makes it (one to four).
manyPalette' :: NonEmptyArray RGB -> CellPalette
manyPalette' colors = fromMaybe (singleColor black) (colorSet colors)

-- | `manyMode` with pixels `n` wide, and cells `n` times as wide, which
-- | then hold as many wide pixels as `manyMode`'s hold pixels.
wideMode :: Int -> ManyCells -> CellMode Int
wideMode n t = manyMode (t { size { width = t.size.width * n } }) # withPixelWidth n

-- | A row with each run of `n` pixels averaged into one: the run's sum,
-- | left to right, divided by its length (the last run may be shorter).
averagedRuns :: Int -> Array RGB -> Array RGB
averagedRuns n row = case Array.uncons (Array.take n row) of
  Nothing -> []
  Just { head, tail } ->
    let
      RGB s = Array.foldl (+) head tail
      k = toNumber (1 + Array.length tail)
    in
      Array.cons (RGB { r: s.r / k, g: s.g / k, b: s.b / k }) (averagedRuns n (Array.drop n row))

-- | A row of wide pixels as `width` pixels: each `n` times, cut to the
-- | width.
repeatedRuns :: Int -> Int -> Array RGB -> Array RGB
repeatedRuns n width row = Array.take width (Array.concatMap (Array.replicate n) row)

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
        let RGB t = cellTone 0.0 (colorPair a b) (along a b s)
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
          RGB onLine = cellTone 0.0 (colorPair a b) (along a b s)
          RGB off = cellTone 0.0 (colorPair a b) (along a b s + offLine)
        pure (approxEqual off.r onLine.r === true)

    it "is 0 before the first color and 255 past the second, exactly" do
      quickCheck do
        Tuple a b <- genDistinctColors
        k <- choose 0.01 2.0
        pure
          ( [ cellTone 0.0 (colorPair a b) (along a b (-k)), cellTone 0.0 (colorPair a b) (along a b (1.0 + k)) ]
              === [ RGB { r: 0.0, g: 0.0, b: 0.0 }, RGB { r: 255.0, g: 255.0, b: 255.0 } ]
          )

    it "is 0 for a single color, whatever the pixel" do
      quickCheck do
        c <- genRGB
        p <- genRGB
        pure ([ cellTone 0.0 (singleColor c) p, cellTone 0.0 (colorPair c c) p ] === [ RGB { r: 0.0, g: 0.0, b: 0.0 }, RGB { r: 0.0, g: 0.0, b: 0.0 } ])

    it "swapping the colors gives the complement, which picks the same row of a symmetric table" do
      quickCheck do
        Tuple a b <- genDistinctColors
        s <- choose 0.0 1.0
        let
          RGB forward = cellTone 0.0 (colorPair a b) (along a b s)
          RGB backward = cellTone 0.0 (colorPair b a) (along a b s)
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
        pure ([ raisedInCell 0.0 raise (colorPair a b) (along a b below), raisedInCell 0.0 raise (colorPair a b) (along a b above) ] === [ a, b ])

    it "gives a single color whatever the raise" do
      quickCheck do
        c <- genRGB
        p <- genRGB
        raise <- choose 0.0 0.5
        pure (raisedInCell 0.0 raise (singleColor c) p === c)

  describe "the choice of cells" do
    it "prefers the pair a gray can be mixed from: black and white, not blue and white" do
      let
        candidates = NEA.cons' { name: "blue-white", palette: colorPair blue white }
          [ { name: "black-white", palette: colorPair black white } ]
      map (map _.name) (cellsOf (cellMode { size: { width: 8, height: 8 }, palette: _.palette, candidates }) (uniform 8 8 gray))
        `shouldEqual` [ [ "black-white" ] ]

    it "lets the earlier candidate win a tie: a white cell fits white alone and black-white" do
      let
        alone = { name: "white", palette: singleColor white }
        pair = { name: "black-white", palette: colorPair black white }
        choose candidates = map (map _.name) (cellsOf (cellMode { size: { width: 8, height: 8 }, palette: _.palette, candidates }) (uniform 8 8 white))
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
          mode = cellMode { size: { width: 8, height: 8 }, palette: \_ -> colorPair black full, candidates: NEA.singleton unit }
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

  describe "colorSet" do
    it "keeps each color once, at its first place, in the order given" do
      map cellColors (colorSet (NEA.cons' black [ white, black, gray, white ])) `shouldEqual` Just (NEA.cons' black [ white, gray ])

    it "has a palette for up to four different colors, repeats not counting, and none for more" do
      map cellColors (colorSet (NEA.cons' black [ white, gray, blue, gray ])) `shouldEqual` Just (NEA.cons' black [ white, gray, blue ])
      map cellColors (colorSet (NEA.cons' black [ white, gray, blue, RGB { r: 1.0, g: 2.0, b: 3.0 } ])) `shouldEqual` Nothing

    it "with one or two colors, gives singleColor's and colorPair's colors" do
      quickCheck do
        a <- genRGB
        b <- genRGB
        pure ([ map cellColors (colorSet (NEA.singleton a)), map cellColors (colorSet (NEA.cons' a [ b ])) ] === [ Just (cellColors (singleColor a)), Just (cellColors (colorPair a b)) ])

  describe "the score of a pixel against a cell's colors (Puregrain.Internal.Cells)" do
    it "with weight 0 and one or two colors, is the squared distance to the segment, exactly as before" do
      quickCheck \(TestCells t) -> do
        p <- genRGB
        pure (map (\c -> pixelScore (scorerFor 0.0 (uncurry colorPair c)) p) t.candidates === map (\c -> naiveError c p) t.candidates)

    it "for one to four colors and any weight, is the least over the mixes, as a plain search over the faces finds it" do
      quickCheck \(TestManyCells t) -> do
        p <- genRGB
        let
          check colors =
            let
              library = pixelScore (scorerFor t.weight (manyPalette' colors)) p
              reference = referenceScore t.weight (NEA.toArray (cellColors (manyPalette' colors))) p
            in
              abs (library - reference) <= 1.0e-6 * (1.0 + reference)
        pure (Array.all check t.candidates === true)

    it "is never below 0, and exactly 0 at each of the palette's colors, at any weight" do
      quickCheck \(TestManyCells t) -> do
        p <- genRGB
        let
          scorers = map (scorerFor t.weight <<< manyPalette') t.candidates
          atOwn = Array.concatMap (\colors -> map (pixelScore (scorerFor t.weight (manyPalette' colors))) (NEA.toArray (cellColors (manyPalette' colors)))) t.candidates
        pure ((Array.all (\s -> pixelScore s p >= 0.0) scorers && Array.all (_ == 0.0) atOwn) === true)

    it "is exactly 0 at a palette's own color where a face's shares round to just inside it (found by the property above)" do
      let
        own = RGB { r: 219.0, g: 19.0, b: 131.0 }
        palette = fromMaybe (singleColor black) (colorSet (NEA.cons' white [ own, RGB { r: 95.0, g: 77.0, b: 82.0 } ]))
      pixelScore (scorerFor 0.0 palette) own `shouldEqual` 0.0

    it "with weight 1, is the squared distance to the nearest color, exactly" do
      quickCheck \(TestManyCells t) -> do
        p <- genRGB
        let
          nearestDistance palette = Array.foldl min infinity (map (dotRGB' p) (NEA.toArray (cellColors palette)))
          dotRGB' a c = dotRGB (a - c) (a - c)
        pure (map (\colors -> pixelScore (scorerFor 1.0 (manyPalette' colors)) p) t.candidates === map (nearestDistance <<< manyPalette') t.candidates)

    it "scores a pair's best mix at an end as that color alone, to the last bit, so that a pair and a single color tie exactly" do
      quickCheck do
        Tuple a b <- genDistinctColors
        s <- choose 0.01 2.0
        weight <- choose 0.01 1.0
        let
          beyond c away = c + scale s (c - away)
          score palette p = pixelScore (scorerFor weight palette) p
        pure
          ( [ score (colorPair a b) (beyond a b), score (colorPair a b) (beyond b a) ]
              === [ score (singleColor a) (beyond a b), score (singleColor b) (beyond b a) ]
          )

    it "counts a mix's noise: a gray halfway between black and white scores 0 with them at weight 0, 0.4 × 216² × 3 / 4 at 0.4" do
      let gray108 = RGB { r: 108.0, g: 108.0, b: 108.0 }
      pixelScore (scorerFor 0.0 (colorPair black white)) gray108 `shouldEqual` 0.0
      pixelScore (scorerFor 0.4 (colorPair black white)) gray108 `shouldSatisfy` (\s -> abs (s - 0.4 * 216.0 * 216.0 * 3.0 / 4.0) < 1.0e-6)

  describe "nearestColor (Puregrain.Internal.Cells)" do
    it "is the nearest of the palette's colors, the earliest on a tie" do
      quickCheck \(TestManyCells t) -> do
        p <- genPoolColor
        let
          naive colors = Array.foldl (\best c -> if dotRGB (p - c) (p - c) < dotRGB (p - best) (p - best) then c else best) (NEA.head colors) (NEA.tail colors)
        pure (map (\colors -> nearestColor (manyPalette' colors) p) t.candidates === map (naive <<< cellColors <<< manyPalette') t.candidates)

  describe "the choice of cells, with palettes of three or four colors" do
    it "keeps a gray that black and white alone could mix, at weight 0: the second score breaks the tie" do
      let
        three = colorSet (NEA.cons' black [ gray, white ])
        candidates = NEA.cons' (colorPair black white) (Array.mapMaybe identity [ three ])
        image = [ [ black, gray ], [ white, gray ] ]
      map (map cellColors) (cellsOf (paletteMode { width: 2, height: 2 } candidates) image) `shouldEqual` [ [ NEA.cons' black [ gray, white ] ] ]
      (ditherCells floydSteinberg nearestInCell (paletteMode { width: 2, height: 2 } candidates) image).image `shouldEqual` image

    it "among one and two colors, keeps the earlier of two candidates tied exactly above 0, even when the later's colors are nearer" do
      let
        gray108 = RGB { r: 108.0, g: 108.0, b: 108.0 }
        -- square to the gray line beside gray 108: 200 from both segments, exactly
        pixel = RGB { r: 118.0, g: 98.0, b: 108.0 }
        candidates = NEA.cons' (colorPair black white) [ colorPair black gray108 ]
      map (map cellColors) (cellsOf (paletteMode { width: 2, height: 2 } candidates) (uniform 2 2 pixel)) `shouldEqual` [ [ NEA.cons' black [ white ] ] ]

    it "compares full scores: three colors each pixel lies nearer to lose to a pair that mixes the pixels exactly" do
      let
        gray108 = RGB { r: 108.0, g: 108.0, b: 108.0 }
        -- gray 108 lies outside the triangle, but 8 from its gray in each channel
        three = colorSet (NEA.cons' (RGB { r: 100.0, g: 100.0, b: 100.0 }) [ RGB { r: 216.0, g: 0.0, b: 0.0 }, blue ])
        candidates = NEA.cons' (colorPair black white) (Array.mapMaybe identity [ three ])
      map (map cellColors) (cellsOf (paletteMode { width: 2, height: 2 } candidates) (uniform 2 2 gray108)) `shouldEqual` [ [ NEA.cons' black [ white ] ] ]

    it "with a noise weight, prefers a near gray alone to a black-and-white mix for a flat gray" do
      let
        near = RGB { r: 100.0, g: 100.0, b: 100.0 }
        candidates = NEA.cons' (colorPair black white) [ singleColor near ]
        image = uniform 2 2 (RGB { r: 108.0, g: 108.0, b: 108.0 })
        chosen weight = map (map cellColors) (cellsOf (paletteMode { width: 2, height: 2 } candidates # withNoiseWeight weight) image)
      chosen 0.0 `shouldEqual` [ [ NEA.cons' black [ white ] ] ]
      chosen 0.4 `shouldEqual` [ [ NEA.singleton near ] ]

    it "agrees with a plain search over full scores, for any cells and weight (the early stops change nothing)" do
      quickCheck \(TestManyCells t) ->
        cellsOf (manyMode t) t.image === naiveManyCells t

    it "keeps a picture made only of valid cells, with any kernel and rule, at a weight above 0" do
      quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (NoisyManyCells t) -> do
        picture <- genValidPicture t
        pure ((ditherCells kernel rule (manyMode t) picture).image === picture)

    it "counts a weight below 0 as 0 and one above 1 as 1" do
      quickCheck \(TestManyCells t) (TestKernel kernel) ->
        [ ditherCells kernel nearestInCell (manyMode t # withNoiseWeight (-2.0)) t.image, ditherCells kernel nearestInCell (manyMode t # withNoiseWeight 5.0) t.image ]
          === [ ditherCells kernel nearestInCell (manyMode t # withNoiseWeight 0.0) t.image, ditherCells kernel nearestInCell (manyMode t # withNoiseWeight 1.0) t.image ]

  describe "dithering with palettes of three or four colors" do
    it "nearestInCell gives the nearest color" do
      let
        red = RGB { r: 216.0, g: 0.0, b: 0.0 }
        candidates = NEA.singleton (fromMaybe (singleColor black) (colorSet (NEA.cons' black [ red, white ])))
        image = [ [ RGB { r: 180.0, g: 30.0, b: 10.0 }, RGB { r: 200.0, g: 190.0, b: 190.0 }, RGB { r: 20.0, g: 10.0, b: 30.0 } ] ]
      (ditherCells noDiffusion nearestInCell (paletteMode { width: 4, height: 1 } candidates) image).image `shouldEqual` [ [ red, white, black ] ]

    it "orderedInCell dithers along the two colors a pixel is best mixed from, never the third" do
      let
        red = RGB { r: 216.0, g: 0.0, b: 0.0 }
        candidates = NEA.singleton (fromMaybe (singleColor black) (colorSet (NEA.cons' black [ red, white ])))
        -- halfway between red and white: above the 2 × 2 map's thresholds
        -- 1/8 and 3/8, at (0, 0) and (1, 1)
        pink = RGB { r: 216.0, g: 108.0, b: 108.0 }
      (ditherCells noDiffusion (orderedInCell (bayerMap 2)) (paletteMode { width: 2, height: 2 } candidates # withNoiseWeight 0.4) (uniform 2 2 pink)).image
        `shouldEqual` [ [ white, red ], [ red, white ] ]

    it "at weight 0, keeps a pixel of a gray between the cell's black and white: of two pairs scoring 0, the one with the nearer color" do
      let
        gray108 = RGB { r: 108.0, g: 108.0, b: 108.0 }
        -- black and white first: (black, white) and (black, gray) both
        -- score exactly 0 for the gray, and only (black, gray) keeps it
        candidates = NEA.singleton (fromMaybe (singleColor black) (colorSet (NEA.cons' black [ white, gray108 ])))
      (ditherCells noDiffusion (orderedInCell (bayerMap 2)) (paletteMode { width: 2, height: 2 } candidates) (uniform 2 2 gray108)).image
        `shouldEqual` uniform 2 2 gray108

    it "gives every pixel one of its own cell's colors, with any kernel, rule and curve, when the colors are whole bytes" do
      for_ curves \c ->
        quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (TestManyCells t) ->
          manyForeignPixels t (ditherCellsBy (paramsIn c.gamma kernel) rule (manyMode t) t.image) === 0

    it "gives every pixel one of its own cell's colors with the methods by tone, serpentine too" do
      for_ [ ostromoukhov, zhouFang ] \diffusion ->
        quickCheck \(TestCellQuantizer rule) (TestManyCells t) ->
          manyForeignPixels t (ditherCellsBy (defaults # withDiffusion diffusion) rule (manyMode t) t.image) === 0

    it "gives the same cells and rows streamed as in memory" do
      quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (TestManyCells t) ->
        collect (ditherBands kernel rule (manyMode t) (LL.fromFoldable t.image))
          === ditherCells kernel rule (manyMode t) t.image

  describe "wide pixels (withPixelWidth)" do
    it "dithers as the image with each run of pixels averaged, in cells narrower by the pixel width, each result pixel repeated" do
      quickCheck \(TestManyCells t) (TestKernel kernel) (TestCellQuantizer rule) -> do
        n <- chooseInt 2 3
        method <- elements (NEA.cons' identity [ withScan serpentine, withDiffusion ostromoukhov, withDiffusion zhouFang ])
        let
          params = defaults # withKernel kernel # method
          width = maybe 0 Array.length (Array.head t.image)
          narrow = ditherCellsBy params rule (manyMode t) (map (averagedRuns n) t.image)
          wide = ditherCellsBy params rule (wideMode n t) t.image
        pure (Tuple wide.cells wide.image === Tuple narrow.cells (map (repeatedRuns n width) narrow.image))

    it "gives a cell whole wide pixels: its width divided by the pixel width, rounded up" do
      let
        mode = paletteMode { width: 3, height: 1 } (NEA.cons' (singleColor black) [ singleColor white ]) # withPixelWidth 2
        image = [ Array.replicate 4 black <> Array.replicate 4 white ]
        result = ditherCells noDiffusion nearestInCell mode image
      map (map cellColors) result.cells `shouldEqual` [ [ NEA.singleton black, NEA.singleton white ] ]
      result.image `shouldEqual` image

    it "averages a run in light under a curve: black and white make a lighter gray than their stored average" do
      let
        grayOf v = RGB { r: v, g: v, b: v }
        mode = paletteMode { width: 2, height: 1 } (NEA.cons' (singleColor (grayOf 108.0)) [ singleColor (grayOf 158.0) ]) # withPixelWidth 2
        chosen gamma = map (map cellColors) (ditherCellsBy (paramsIn gamma noDiffusion) nearestInCell mode [ [ black, white ] ]).cells
      chosen gammaOff `shouldEqual` [ [ NEA.singleton (grayOf 108.0) ] ]
      chosen gammaSrgb `shouldEqual` [ [ NEA.singleton (grayOf 158.0) ] ]

    it "keeps a picture made only of valid cells of wide pixels, with any kernel and rule, with or without a curve" do
      for_ (Array.cons { name: "gammaOff", gamma: gammaOff } curves) \c ->
        quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (NoisyManyCells t) -> do
          n <- chooseInt 2 3
          narrow <- genValidPicture t
          let picture = map (Array.concatMap (Array.replicate n)) narrow
          pure ((ditherCellsBy (paramsIn c.gamma kernel) rule (wideMode n t) picture).image === picture)

    it "gives the same cells and rows streamed as in memory" do
      quickCheck \(TestKernel kernel) (TestCellQuantizer rule) (TestManyCells t) -> do
        n <- chooseInt 2 3
        pure (collect (ditherBands kernel rule (wideMode n t) (LL.fromFoldable t.image)) === ditherCells kernel rule (wideMode n t) t.image)

    it "stops at a row whose length differs from the first row's, even when the two make as many wide pixels" do
      let
        mode = paletteMode { width: 4, height: 2 } (NEA.singleton (colorPair black white)) # withPixelWidth 2
        image = [ Array.replicate 8 gray, Array.replicate 7 gray ]
      result <- liftEffect (errorOf \_ -> Array.length (ditherCells floydSteinberg nearestInCell mode image).image)
      result `shouldSatisfy` mentions "row 1 has 7 pixels, but the first row has 8"

  describe "CellMode" do
    it "has pixels one wide by default, and counts a pixel width below 1 as 1" do
      let mode = paletteMode { width: 8, height: 8 } (NEA.singleton (singleColor gray))
      map modePixelWidth [ mode, mode # withPixelWidth 2, mode # withPixelWidth 0, mode # withPixelWidth (-3) ] `shouldEqual` [ 1, 2, 1, 1 ]

    it "counts a cell side below 1 as 1, and reads back what it was built with" do
      let
        mode = cellMode { size: { width: 0, height: -3 }, palette: identity, candidates: NEA.singleton (singleColor gray) }
        other = NEA.cons' (colorPair black white) [ singleColor gray ]
      modeSize mode `shouldEqual` { width: 1, height: 1 }
      map cellColors (modeCandidates (mode # withCandidates other)) `shouldEqual` map cellColors other
      cellColors (modePalette mode (colorPair black white)) `shouldEqual` NEA.cons' black [ white ]
