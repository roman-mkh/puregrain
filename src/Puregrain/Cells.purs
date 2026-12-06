-- | Dithering with cells: the image is divided into cells of `width ×
-- | height` pixels, and each cell may use only a few colors, one to four,
-- | chosen for it from a list of candidates. That's how the attribute
-- | cells of 8-bit home computers work, such as the ZX Spectrum's 8 × 8
-- | cells with an ink and a paper color (`Puregrain.Machine.ZxSpectrum`).
-- | A `CellMode` holds the cell size and the candidates; a machine module
-- | exports one per screen mode. How it works and which rule suits which
-- | picture: [docs/machine-screens/](https://github.com/roman-mkh/puregrain/blob/master/docs/machine-screens/README.md).
-- |
-- | The image is processed in bands, one row of cells at a time. In each
-- | band:
-- |
-- | 1. Every cell gets the candidate that fits its original pixels best.
-- |    A candidate's score is the sum, over the cell's pixels, of each
-- |    pixel's squared distance (in r, g and b) to the nearest mix of the
-- |    candidate's colors, since dithering can mix any shares of them: for
-- |    two colors, the nearest point on the segment between them; for one,
-- |    the color itself. A middle gray, for example, fits black and white
-- |    perfectly, blue and white poorly. A mode's noise weight
-- |    (`withNoiseWeight`) adds a cost for the dots a mix needs. The
-- |    lowest score wins; on an exact tie the earlier candidate, except
-- |    that a palette of three or four colors in the tie brings a second
-- |    score: the sum of each pixel's squared distance to the nearest of
-- |    the candidate's colors, the lower winning (then the earlier).
-- | 2. The band's rows are dithered: a `CellQuantizer` turns each pixel
-- |    into one of its cell's colors, and the kernel passes the error on,
-- |    across cell and band borders.
-- |
-- | A `CellMode` is built with `cellMode` and changed with the `with…`
-- | functions, as `Puregrain.Dither.DitherParams` is. A mode can have
-- | wide pixels (`withPixelWidth`), as the C64's multicolor screen has:
-- | each run of that many pixels in a row is then averaged into one wide
-- | pixel, the cells are chosen and the rows dithered in wide pixels, and
-- | each comes out as that many equal pixels.
-- |
-- | `ditherCells` works on an image in memory, `ditherBands` on a lazy
-- | stream of rows, with the same result:
-- |
-- | ```purescript
-- | -- error diffusion inside the cells
-- | ditherCells floydSteinberg nearestInCell mode image
-- |
-- | -- pure ordered dithering inside the cells, with a threshold map m
-- | ditherCells noDiffusion (orderedInCell m) mode image
-- | ```
-- |
-- | `ditherCellsBy` and `ditherBandsBy` take their settings as a
-- | `Puregrain.Dither.DitherParams` (the kernel, the gamma, …) in place of
-- | the kernel. Under a gamma the cells are the same, with the rows
-- | dithered in light.
module Puregrain.Cells
  ( CellSize
  , module Exports
  , singleColor
  , colorPair
  , colorSet
  , cellColors
  , CellMode
  , cellMode
  , withCandidates
  , withNoiseWeight
  , withPixelWidth
  , modeSize
  , modeCandidates
  , modePalette
  , modePixelWidth
  , CellQuantizer
  , nearestInCell
  , orderedInCell
  , ditherCellsBy
  , ditherCells
  , ditherBandsBy
  , ditherBands
  ) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.CatQueue (CatQueue)
import Data.Either (Either(..))
import Data.Foldable (any, foldl)
import Data.Int (toNumber)
import Data.Lazy (defer)
import Data.List.Lazy as LL
import Data.List.Lazy.Types (List(..), Step(..))
import Data.Maybe (Maybe(..), maybe)
import Data.Number (infinity)
import Data.Traversable (mapAccumL)
import Data.Tuple (Tuple(..), fst, snd)
import Partial.Unsafe (unsafeCrashWith, unsafePartial)
import Puregrain.Internal.Gamma (Conversion, conversionFor, isOff)
import Puregrain.Internal.Image (rowsIn, rowsOut)
import Puregrain.Internal.Params (CompiledParams, DitherParams, compileParams, defaults, gammaOf, withKernel)
import Puregrain.Internal.Row (orStop, rowLengthProblem, stepRow)
import Puregrain.Internal.State (DitherState, initState)
import Puregrain.Internal.Util (safeRange)
import Puregrain.Kernel (Kernel)
import Puregrain.Ordered (ThresholdMap, thresholdAt)
import Puregrain.Pixel (RGB(..))
import Puregrain.Internal.Quantize (CompiledQuantize, ignoresRaise)
import Puregrain.Internal.Cells (CellPalette) as Exports
import Puregrain.Internal.Cells (CellPalette(..), Pair, Scorer, cellTone, nearestColor, nearestColorError, nearestPair, paletteOf, pixelScore, raisedInCell, scorerFor, scorerPalette, singlePalette)

-- | The size of a cell in the image's pixels (with wide pixels too), for
-- | `cellMode`. A width or height below 1 counts as 1.
type CellSize = { width :: Int, height :: Int }

-- | A cell palette of one color.
singleColor :: RGB -> CellPalette
singleColor = singlePalette

-- | A cell palette of two colors. The same color twice is a single color.
-- |
-- | - `RGB`: the first color.
-- | - `RGB`: the second color; the order matters only for
-- |   `orderedInCell`.
colorPair :: RGB -> RGB -> CellPalette
colorPair a b = if a == b then singleColor a else paletteOf (NEA.cons' a [ b ])

-- | A cell palette of one to four colors, which dithering mixes. A color
-- | given twice counts once, at its first place; with one or two colors,
-- | it's `singleColor`'s or `colorPair`'s palette.
-- |
-- | - `NonEmptyArray RGB`: the colors. Their order matters only for
-- |   `orderedInCell`: of the two colors a pixel is mixed from, the one
-- |   given first is the base.
-- |
-- | `Nothing` for more than four different colors.
-- |
-- | ```purescript
-- | colorSet (NEA.cons' black [ red, white ])   -- Just, three colors
-- | ```
colorSet :: NonEmptyArray RGB -> Maybe CellPalette
colorSet colors =
  let
    distinct = NEA.nubEq colors
  in
    if NEA.length distinct > 4 then Nothing else Just (paletteOf distinct)

-- | The palette's colors, in the order they were given, each once.
cellColors :: CellPalette -> NonEmptyArray RGB
cellColors (CellPalette s) = s.colors

-- | A screen mode for cells: how big a cell is, and which palettes a cell
-- | may use. A machine module exports one per screen mode, such as
-- | `Puregrain.Machine.ZxSpectrum.screen`. Build one with `cellMode`,
-- | change one with the `with…` functions, read one with the `mode…`
-- | functions.
-- |
-- | - `c`: the candidate type, anything that stands for a cell's palette
-- |   (for the ZX Spectrum, `Attribute`).
-- Opaque, so that settings can join it later without breaking anyone, as
-- in `DitherParams`.
newtype CellMode c = CellMode
  { size :: CellSize
  , palette :: c -> CellPalette
  , candidates :: NonEmptyArray c
  , noiseWeight :: Number
  , pixelWidth :: Int
  }

-- | A screen mode from its cell size, its candidates and their colors,
-- | with a noise weight of 0 and pixels one wide.
-- |
-- | - `c`: the candidate type (see `CellMode`).
-- | - `{ size, palette, candidates }`: the cell's width and height in
-- |   pixels (`CellSize`); a candidate's colors; and the candidates, what
-- |   a cell may use, in the order they're tried (on a tie the earlier
-- |   wins).
-- |
-- | For cells of your own, the candidates can be the palettes themselves:
-- |
-- | ```purescript
-- | mode :: CellMode CellPalette
-- | mode = cellMode
-- |   { size: { width: 4, height: 4 }
-- |   , palette: identity
-- |   , candidates: NEA.cons' (colorPair black white) [ colorPair blue yellow ]
-- |   }
-- | ```
cellMode :: forall c. { size :: CellSize, palette :: c -> CellPalette, candidates :: NonEmptyArray c } -> CellMode c
cellMode m = CellMode
  { size: { width: max 1 m.size.width, height: max 1 m.size.height }
  , palette: m.palette
  , candidates: m.candidates
  , noiseWeight: 0.0
  , pixelWidth: 1
  }

-- | The same screen mode with other candidates, with the mode's colors for
-- | them.
-- |
-- | - `c`: the candidate type.
-- | - `NonEmptyArray c`: the candidates, in the order they're tried.
-- | - `CellMode c`: the mode.
-- |
-- | ```purescript
-- | -- the Spectrum's screen without the cells that mix two colors
-- | Zx.screen # withCandidates (NEA.filter … Zx.attributes)
-- | ```
withCandidates :: forall c. NonEmptyArray c -> CellMode c -> CellMode c
withCandidates candidates (CellMode m) = CellMode m { candidates = candidates }

-- | The same screen mode with another noise weight: how much the dots a
-- | mix of colors needs count against it, when a cell's colors are
-- | chosen, and inside a cell of three or four colors, when the two a
-- | pixel is mixed from are.
-- |
-- | - `c`: the candidate type.
-- | - `Number`: the weight, from 0 to 1; below 0 counts as 0, above 1
-- |   as 1.
-- | - `CellMode c`: the mode.
-- |
-- | A pixel's score against a cell's colors is then the least, over the
-- | mixes of the colors, of the squared distance from the pixel to the
-- | mix plus the weight times the mix's noise, the mean squared distance
-- | of its dots from it (for two colors, a share s of the way from one to
-- | the other, s (1 − s) times their squared distance). With 0, the mode's
-- | default, any mix counts as well as its average, and four colors fit
-- | most pixels by mixing even far-apart colors: confetti. With 1, only
-- | single colors count. Machines with four colors to a cell, like the
-- | C64's multicolor mode, use a weight between.
-- |
-- | ```purescript
-- | myMode # withNoiseWeight 0.4
-- | ```
withNoiseWeight :: forall c. Number -> CellMode c -> CellMode c
withNoiseWeight weight (CellMode m) = CellMode m { noiseWeight = clamp 0.0 1.0 weight }

-- | The same screen mode with wide pixels: each pixel of the screen as
-- | wide as that many of the image's, as on the C64's multicolor screen,
-- | whose pixels are two wide.
-- |
-- | - `c`: the candidate type.
-- | - `Int`: the pixel width, in the image's pixels; below 1 counts as
-- |   1, the mode's default.
-- | - `CellMode c`: the mode.
-- |
-- | The cell size still counts the image's pixels, and a cell holds whole
-- | wide pixels: its width divided by the pixel width, rounded up. Each
-- | run of that many pixels in a row (fewer at the row's end) is averaged
-- | into one wide pixel, in light under a gamma; the cells are chosen
-- | from the wide pixels, and the rows dithered in them, so a kernel's
-- | offsets and a threshold map's positions count wide pixels; each wide
-- | pixel then comes out as that many equal pixels, and the result has
-- | the image's size.
-- |
-- | ```purescript
-- | myMode # withPixelWidth 2
-- | ```
withPixelWidth :: forall c. Int -> CellMode c -> CellMode c
withPixelWidth width (CellMode m) = CellMode m { pixelWidth = max 1 width }

-- | A screen mode's cell size in pixels, each side at least 1.
modeSize :: forall c. CellMode c -> CellSize
modeSize (CellMode m) = m.size

-- | A screen mode's candidates, in the order they're tried.
modeCandidates :: forall c. CellMode c -> NonEmptyArray c
modeCandidates (CellMode m) = m.candidates

-- | A screen mode's colors for a candidate.
-- |
-- | - `c`: the candidate type.
-- | - `CellMode c`: the mode.
-- | - `c`: the candidate.
modePalette :: forall c. CellMode c -> c -> CellPalette
modePalette (CellMode m) = m.palette

-- | A screen mode's pixel width, in the image's pixels, at least 1.
modePixelWidth :: forall c. CellMode c -> Int
modePixelWidth (CellMode m) = m.pixelWidth

-- | How a pixel becomes one of its cell's colors. Build it with
-- | `nearestInCell` or `orderedInCell`.
data CellQuantizer = NearestRule | OrderedRule ThresholdMap

-- | Each pixel becomes the nearest of its cell's colors, by squared RGB
-- | distance (the first on a tie). With a kernel, that's error diffusion
-- | inside the cells.
nearestInCell :: CellQuantizer
nearestInCell = NearestRule

-- | Ordered dithering inside the cells. A pixel lies some fraction of the
-- | way from its cell's first color to the second, measured along the
-- | line between them; it becomes the second color where that fraction is
-- | above the map's threshold at the pixel's position, else the first. A
-- | single-color cell keeps its color. In a cell of three or four colors,
-- | that's along the two the pixel is best mixed from, by the same score
-- | as the choice of cells (at the mode's noise weight; on an exact tie,
-- | the two with the nearer color, then the earlier), the one given first
-- | as the base.
-- |
-- | - `ThresholdMap`: the thresholds, from `Puregrain.Ordered.bayer` or
-- |   `compileThresholdMap`. Positions count from the image's corner, so
-- |   any size works: a map whose side divides the cell's repeats in every
-- |   cell, a larger one spreads more tone steps over several cells.
-- |
-- | With `noDiffusion`, that's pure ordered dithering. With another kernel
-- | it's the hybrid: the difference between a pixel's value and its color
-- | is passed on.
orderedInCell :: ThresholdMap -> CellQuantizer
orderedInCell = OrderedRule

-- | Dithers an image in memory with cells, with the settings given.
-- |
-- | - `c`: the mode's candidate type (see `CellMode`).
-- | - `DitherParams`: the kernel, the gamma and the scan, from
-- |   `Puregrain.Dither.defaults` and the `with…` functions.
-- | - `CellQuantizer`: how each pixel picks one of its cell's colors.
-- | - `CellMode c`: the cell size, and the candidates with their colors.
-- | - `Array (Array RGB)`: the image, rows top to bottom, all of the same
-- |   length.
-- |
-- | Returns the candidate chosen for each cell, as rows of cells (top to
-- | bottom, each left to right), and the dithered image. An image whose
-- | size isn't a multiple of the cell size gets partial cells at the
-- | right and bottom edges. Stops with an error naming a row whose length
-- | differs from the first row's.
-- |
-- | Under a gamma other than `gammaOff`, each cell's colors are still
-- | chosen from the original pixels, as stored, so the cells are the same
-- | (with wide pixels, from their averages, which are made in light); the
-- | band's rows are then dithered in light. `orderedInCell` measures
-- | where a pixel lies between its cell's two colors in light;
-- | `nearestInCell` still picks the nearer color on stored values, while
-- | the error stays in light. When the cells' colors are whole numbers from
-- | 0 to 255, as a machine's are, every pixel comes out as exactly one of
-- | its cell's colors, as a screen file needs.
-- |
-- | ```purescript
-- | ditherCellsBy (defaults # withKernel atkinson) nearestInCell Zx.screen picture
-- | ```
ditherCellsBy
  :: forall c
   . DitherParams
  -> CellQuantizer
  -> CellMode c
  -> Array (Array RGB)
  -> { cells :: Array (Array c), image :: Array (Array RGB) }
ditherCellsBy params = ditherCellsVia (conversionFor (gammaOf params)) (compileParams params)

-- | Dithers an image in memory with cells, with a kernel and no other
-- | setting.
-- |
-- | - `c`, `CellQuantizer`, `CellMode c`, `Array (Array RGB)`: as for
-- |   `ditherCellsBy`.
-- | - `Kernel`: where each pixel's error goes; `noDiffusion` for nowhere.
-- |
-- | Returns what `ditherCellsBy (defaults # withKernel kernel)` returns.
ditherCells
  :: forall c
   . Kernel
  -> CellQuantizer
  -> CellMode c
  -> Array (Array RGB)
  -> { cells :: Array (Array c), image :: Array (Array RGB) }
ditherCells kernel = ditherCellsBy (defaults # withKernel kernel)

ditherCellsVia
  :: forall c
   . Conversion RGB
  -> CompiledParams RGB
  -> CellQuantizer
  -> CellMode c
  -> Array (Array RGB)
  -> { cells :: Array (Array c), image :: Array (Array RGB) }
ditherCellsVia conversion compiled rule mode image =
  { cells: map _.cells bands, image: Array.concatMap _.rows bands }
  where
  setup = bandSetup conversion compiled rule mode
  ch = setup.cellHeight
  bandsIn = map (\i -> Array.slice (i * ch) (i * ch + ch) image) (safeRange 0 ((Array.length image + ch - 1) / ch - 1))
  next state rows =
    let
      Tuple state' band = orStop (stepBand setup state rows)
    in
      { accum: state', value: band }
  bands = (mapAccumL next (initBandState setup) bandsIn).value

-- | Dithers a stream of rows with cells, one band (row of cells) at a
-- | time, with the settings given.
-- |
-- | - `c`, `DitherParams`, `CellQuantizer` and `CellMode c`: as for
-- |   `ditherCellsBy`.
-- | - `LL.List (Array RGB)`: the image as a lazy list of rows, top to
-- |   bottom, all of the same length; it may be endless.
-- |
-- | Returns a lazy list of bands, top to bottom, each with the candidates
-- | chosen for its cells (left to right) and its dithered rows: the same
-- | result as `ditherCellsBy`. A band's rows are read and dithered only when
-- | the band is first needed, so only one band is in memory. When a band
-- | holds a row whose length differs from the first row's, `ditherBands`
-- | stops there with an error naming it; the bands before it have come out.
ditherBandsBy
  :: forall c
   . DitherParams
  -> CellQuantizer
  -> CellMode c
  -> LL.List (Array RGB)
  -> LL.List { cells :: Array c, rows :: Array (Array RGB) }
ditherBandsBy params = ditherBandsVia (conversionFor (gammaOf params)) (compileParams params)

-- | Dithers a stream of rows with cells, one band at a time, with a kernel
-- | and no other setting.
-- |
-- | - `c`, `CellQuantizer`, `CellMode c`, `LL.List (Array RGB)`: as for
-- |   `ditherBandsBy`.
-- | - `Kernel`: where each pixel's error goes; `noDiffusion` for nowhere.
-- |
-- | Returns what `ditherBandsBy (defaults # withKernel kernel)` returns.
ditherBands
  :: forall c
   . Kernel
  -> CellQuantizer
  -> CellMode c
  -> LL.List (Array RGB)
  -> LL.List { cells :: Array c, rows :: Array (Array RGB) }
ditherBands kernel = ditherBandsBy (defaults # withKernel kernel)

ditherBandsVia
  :: forall c
   . Conversion RGB
  -> CompiledParams RGB
  -> CellQuantizer
  -> CellMode c
  -> LL.List (Array RGB)
  -> LL.List { cells :: Array c, rows :: Array (Array RGB) }
ditherBandsVia conversion compiled rule mode input = go (initBandState setup) input
  where
  setup = bandSetup conversion compiled rule mode

  -- All the work happens inside `defer`: a band's rows are read and
  -- dithered only when its cell is forced.
  go :: BandState -> LL.List (Array RGB) -> LL.List { cells :: Array c, rows :: Array (Array RGB) }
  go state rows = List $ defer \_ ->
    let
      Tuple bandIn rest = takeBand setup.cellHeight rows
    in
      if Array.null bandIn then Nil
      else
        let
          Tuple state' band = orStop (stepBand setup state bandIn)
        in
          Cons band (go state' rest)

-- | What every band needs, prepared once per image: the conversion to
-- | light, the compiled settings, the rule inside the cells, the pixel
-- | width, the cell size (its width in wide pixels), the noise weight,
-- | each candidate with its scorer (its palette ready to score pixels at
-- | the weight), and whether any candidate has three or four colors.
type Setup c =
  { conversion :: Conversion RGB
  , compiled :: CompiledParams RGB
  , rule :: CellQuantizer
  , pixelWidth :: Int
  , cellWidth :: Int
  , cellHeight :: Int
  , weight :: Number
  , candidates :: NonEmptyArray (Tuple c Scorer)
  , rich :: Boolean
  }

bandSetup :: forall c. Conversion RGB -> CompiledParams RGB -> CellQuantizer -> CellMode c -> Setup c
bandSetup conversion compiled rule (CellMode mode) =
  { conversion
  , compiled
  , rule
  , pixelWidth: mode.pixelWidth
  -- a cell holds whole wide pixels: its width divided by theirs, rounded up
  , cellWidth: (mode.size.width + mode.pixelWidth - 1) / mode.pixelWidth
  , cellHeight: mode.size.height
  , weight: mode.noiseWeight
  , candidates
  , rich: any (rich <<< snd) candidates
  }
  where
  candidates = map (\c -> Tuple c (scorerFor mode.noiseWeight (mode.palette c))) mode.candidates

-- | What a band hands on to the next: the diffusion's state, and the
-- | first row's length in the image's pixels, which the diffusion's state
-- | doesn't know with wide pixels (rows of 7 and 8 pixels both make 4 wide
-- | ones).
type BandState = { diffusion :: DitherState CatQueue RGB, width :: Maybe Int }

initBandState :: forall c. Setup c -> BandState
initBandState setup = { diffusion: initState setup.compiled.kernel, width: Nothing }

-- | One band: chooses its row of cells from the original pixels, as
-- | stored (with wide pixels, from their averages), then dithers its rows
-- | with them, in light when there's a curve, carrying the state on.
-- | `Left` for a row whose length differs from the first row's, with
-- | `stepRow`'s message.
stepBand
  :: forall c
   . Setup c
  -> BandState
  -> Array (Array RGB)
  -> Either String (Tuple BandState { cells :: Array c, rows :: Array (Array RGB) })
stepBand setup state0 rows = go state0 0 []
  where
  pw = setup.pixelWidth
  -- The rows in light (as stored with `gammaOff`), as wide pixels when
  -- they're wider than 1: the whole band at once, before any row's length
  -- is checked, which is harmless, since a row of any length converts and
  -- averages.
  lightRows = map (widePixels pw <<< rowsIn setup.conversion) rows
  -- The cells are chosen on stored values: the original pixels, or the
  -- wide pixels taken back from light.
  chosen = bandCells setup (if pw == 1 then rows else map (rowsOut setup.conversion) lightRows)
  quantizer = bandQuantize setup.conversion setup.rule setup.weight setup.cellWidth (map snd chosen)
  go state i out = case Array.index rows i, Array.index lightRows i of
    Just row, Just lightRow -> case state.width of
      Just width | width /= Array.length row -> Left (rowLengthProblem state.diffusion.nextRow (Array.length row) width)
      _ -> case stepRow setup.compiled quantizer state.diffusion lightRow of
        Left problem -> Left problem
        Right (Tuple diffusion dithered) ->
          go { diffusion, width: Just (Array.length row) } (i + 1)
            (Array.snoc out (screenPixels pw (Array.length row) (rowsOut setup.conversion dithered)))
    _, _ -> Right (Tuple state { cells: map fst chosen, rows: out })

-- | A row as wide pixels of `n` of its pixels: each run of `n` averaged,
-- | their sum divided by their count, the last run shorter when the row's
-- | length isn't a multiple of `n`. With 1, the row itself.
widePixels :: Int -> Array RGB -> Array RGB
widePixels n row =
  if n == 1 then row
  else map average (safeRange 0 ((Array.length row + n - 1) / n - 1))
  where
  average i =
    let
      run = Array.slice (i * n) (i * n + n) row
      count = toNumber (Array.length run)
    in
      case foldl (+) zero run of
        RGB s -> RGB { r: s.r / count, g: s.g / count, b: s.b / count }

-- | A row of wide pixels of `n` back to `width` of the image's pixels:
-- | each repeated `n` times, the last cut where the row ends. With 1, the
-- | row itself.
screenPixels :: Int -> Int -> Array RGB -> Array RGB
screenPixels n width row =
  if n == 1 then row
  else Array.take width (Array.concatMap (Array.replicate n) row)

-- | The candidate, with its palette, chosen for each cell of a band, left
-- | to right.
bandCells :: forall c. Setup c -> Array (Array RGB) -> Array (Tuple c CellPalette)
bandCells setup rows = map (\cx -> map scorerPalette (bestCandidate setup.rich setup.candidates (cellPixels cx))) (safeRange 0 (columns - 1))
  where
  cw = setup.cellWidth
  columns = (maybe 0 Array.length (Array.head rows) + cw - 1) / cw
  -- The cell's pixels, row by row; fewer at the right edge.
  cellPixels cx = Array.concatMap (Array.slice (cx * cw) (cx * cw + cw)) rows

-- | The quantizer for a band's rows, resolved: each pixel becomes one of
-- | its cell's colors, by the rule. With a curve, the pixels arrive in
-- | light: `nearestInCell` compares on stored values, bringing each pixel
-- | back (table first) and taking the chosen color to light; `orderedInCell`
-- | measures between the cell's colors taken to light, once per band, and
-- | chooses the two a pixel is mixed from there too.
-- |
-- | Its tone (`cellTone`) is measured in light too, between the cell's
-- | colors taken to light.
bandQuantize :: Conversion RGB -> CellQuantizer -> Number -> Int -> Array CellPalette -> CompiledQuantize RGB
bandQuantize conversion rule weight cellWidth palettes =
  { quantize: decide
  -- Zhou–Fang's raise moves nearestInCell's cut along the two colors the
  -- pixel is mixed from (the raise is the same in every channel, as the
  -- cell's tone is); orderedInCell's map modulates the threshold already.
  , quantizeRaised: case rule of
      NearestRule -> \position (RGB raise) v ->
        if raise.r == 0.0 then decide position v
        else raisedInCell weight raise.r (paletteAt lightPalettes position.x) v
      OrderedRule _ -> ignoresRaise decide
  , tone: \position v -> cellTone weight (paletteAt lightPalettes position.x) v
  }
  where
  -- the cells' colors in light, once per band (as stored with `gammaOff`)
  lightPalettes = if isOff conversion.gamma then palettes else map (paletteInLight conversion) palettes
  decide =
    if isOff conversion.gamma then case rule of
      NearestRule -> \position v -> nearestColor (paletteAt palettes position.x) v
      OrderedRule m -> \position v -> orderedIn (thresholdAt m position) (paletteAt palettes position.x) v
    else case rule of
      NearestRule -> \position v -> conversion.toLight (nearestColor (paletteAt palettes position.x) (conversion.fromLight v))
      OrderedRule m -> \position v -> orderedIn (thresholdAt m position) (paletteAt lightPalettes position.x) v
  orderedIn t palette v = ordered t (nearestPair weight palette v) v
  paletteAt cellPalettes x = case Array.index cellPalettes (x / cellWidth) of
    Just palette -> palette
    -- `stepRow` rejects a row of a different length before quantizing it,
    -- and the band's cells span the width of its rows.
    Nothing -> unsafeCrashWith "Puregrain.Cells.bandQuantize: pixel outside its band's cells - row width invariant violated"

-- | A cell's colors taken to light, in the same order, so that the lines
-- | between them, along which `orderedInCell` measures, are lines of light.
paletteInLight :: Conversion RGB -> CellPalette -> CellPalette
paletteInLight conversion (CellPalette s) = case NEA.fromArray (NEA.tail s.colors) of
  Nothing -> singlePalette (conversion.toLight (NEA.head s.colors))
  Just _ -> paletteOf (map conversion.toLight s.colors)

-- | The first `n` rows (fewer at the end of the input) and the rest,
-- | reading no more than those `n` rows.
takeBand :: forall a. Int -> LL.List a -> Tuple (Array a) (LL.List a)
takeBand n = go [] n
  where
  go acc k rows =
    if k <= 0 then Tuple acc rows
    else case LL.step rows of
      Nil -> Tuple acc LL.nil
      Cons row rest -> go (Array.snoc acc row) (k - 1) rest

-- | The candidate with the lowest score; on an exact tie the earlier one,
-- | except that when either of the two has three or four colors, the one
-- | with the lower second score (`secondScore`) wins, then the earlier.
-- | Two shortcuts leave the result unchanged: a candidate's sum stops as
-- | soon as it exceeds the best score so far, since it can no longer win
-- | or tie; and the search stops at a score of 0, which nothing can beat,
-- | when the second score can't decide (no candidate has three or four
-- | colors) or is 0 too. The best's second score is worked out only when
-- | needed, and kept.
-- |
-- | Why only then: a palette of three or four colors can tie with a
-- | smaller one whose hull holds its extra colors (black, gray and white
-- | with black and white, for gray pixels, at noise weight 0), and must win
-- | when the pixels are those colors. Among one- and two-color palettes the
-- | order decides, as a machine module arranges it, narrowest first.
bestCandidate :: forall c. Boolean -> NonEmptyArray (Tuple c Scorer) -> Array RGB -> Tuple c Scorer
bestCandidate anyRich candidates pixels = go 1 first (score infinity (snd first) pixels) Nothing
  where
  first = NEA.head candidates
  others = NEA.toArray candidates
  count = Array.length others
  secondOf best known = case known of
    Just s -> s
    Nothing -> secondScore (snd best) pixels
  go i best bestScore known =
    if i >= count then best
    else if bestScore == 0.0 then
      if not anyRich then best
      else
        let
          bestSecond = secondOf best known
        in
          if bestSecond == 0.0 then best else try i best bestScore (Just bestSecond)
    else try i best bestScore known
  try i best bestScore known =
    let
      candidate = unsafePartial (Array.unsafeIndex others i)
      s = score bestScore (snd candidate) pixels
    in
      if s < bestScore then go (i + 1) candidate s Nothing
      else if s == bestScore && (rich (snd best) || rich (snd candidate)) then
        let
          bestSecond = secondOf best known
          second = secondScore (snd candidate) pixels
        in
          if second < bestSecond then go (i + 1) candidate s (Just second)
          else go (i + 1) best bestScore (Just bestSecond)
      else go (i + 1) best bestScore known

-- | The sum of the pixels' scores, stopping once it exceeds `limit`.
score :: Number -> Scorer -> Array RGB -> Number
score limit scorer pixels = go 0 0.0
  where
  count = Array.length pixels
  go i sum =
    if sum > limit || i >= count then sum
    else go (i + 1) (sum + pixelScore scorer (unsafePartial (Array.unsafeIndex pixels i)))

-- | Whether the scorer's palette has three or four colors.
rich :: Scorer -> Boolean
rich scorer = case scorerPalette scorer of
  CellPalette s -> NEA.length s.colors >= 3

-- | The sum of each pixel's squared distance to the nearest of the
-- | candidate's colors: on an exact tie of scores, the candidate whose
-- | colors the pixels lie nearer to wins. A cell of black, gray and white
-- | pixels scores 0 with black and white alone, and with black, gray and
-- | white; only the latter keeps the gray.
secondScore :: Scorer -> Array RGB -> Number
secondScore scorer pixels = foldl (\sum p -> sum + nearestColorError (scorerPalette scorer) p) 0.0 pixels

-- | The second color of the pair where the pixel's fraction of the way
-- | from the first to the second, along the line between them, is above
-- | `t`; else the first. Without a division, like `Puregrain.Ordered`: (v −
-- | first) · direction > t · length². A fraction below 0 or above 1 thus
-- | counts as 0 or 1, since thresholds lie strictly between them.
ordered :: Number -> Pair -> RGB -> RGB
ordered t s (RGB p) = case s.first of
  RGB a ->
    if s.length2 == 0.0 then s.first
    else if (p.r - a.r) * s.direction.r + (p.g - a.g) * s.direction.g + (p.b - a.b) * s.direction.b > t * s.length2 then s.second
    else s.first
