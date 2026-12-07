-- | `CellPalette`'s inside, and what is measured with it, for
-- | `Puregrain.Cells` and its tests. Internal: may change without notice.
-- | `Puregrain.Cells` re-exports the type, opaquely, with its
-- | constructors.
-- |
-- | The score of a pixel against a cell's colors, at a noise weight λ
-- | from 0 to 1: the least, over the mixes of the colors (shares wᵢ ≥ 0
-- | summing to 1, the mix q = Σ wᵢ cᵢ), of |p − q|² + λ Σ wᵢ |cᵢ − q|²,
-- | the squared distance to the mix plus λ times its noise, how far its
-- | dots lie from it. As (1 − λ) |q − p|² + λ Σ wᵢ |cᵢ − p|², which is the
-- | same, it's a sum of two terms that are never negative, so it's never
-- | negative itself. With λ = 0 it's the squared distance to the convex
-- | hull of the colors; with λ = 1, to the nearest color.
-- |
-- | The least lies at the stationary point of one of the faces of the
-- | colors' simplex (a color, a pair's segment, a triangle, the
-- | tetrahedron) that lies inside that face, so the score is the lowest
-- | such value. On a face, the stationary point is an affine function of
-- | the pixel, worked out once per palette and weight (`scorerFor`). A
-- | face whose colors are flat (three on a line, four in a plane) has no
-- | single stationary point, and its least lies on its edge, which a
-- | smaller face covers; it's left out, by exact tests (a cross product, a
-- | triple product), which are exact for colors of whole numbers. Every
-- | value is computed from the shares found, at a mix that exists, so a
-- | rounding error in the shares can't give a score below the true one by
-- | more than rounding.
module Puregrain.Internal.Cells
  ( CellPalette(..)
  , Pair
  , Vec
  , singlePalette
  , paletteOf
  , pairOf
  , pairScore
  , pairShare
  , nearestPair
  , nearestColor
  , nearestColorError
  , Scorer
  , Face
  , scorerFor
  , scorerPalette
  , pixelScore
  , cellTone
  , raisedInCell
  ) where

import Prelude

import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Foldable (foldl)
import Data.Maybe (Maybe(..))
import Data.Number (infinity)
import Partial.Unsafe (unsafePartial)
import Puregrain.Internal.Util (safeRange)
import Puregrain.Palette (distance2)
import Puregrain.Pixel (RGB(..))

-- | The colors one cell may use: one color, or two to four that dithering
-- | mixes. Build it with `singleColor`, `colorPair` or `colorSet`. The
-- | order of the colors doesn't change which cells choose them, nor what
-- | `nearestInCell` gives; with `orderedInCell` it sets the pattern's
-- | direction: of two colors, the one given first is the base.
-- (The comment above is what Pursuit shows, through the re-export.)
newtype CellPalette = CellPalette
  { colors :: NonEmptyArray RGB
  -- Every two of the colors, in their order: (1, 2), (1, 3) … (3, 4);
  -- a single color paired with itself, so that there's always a pair.
  , pairs :: NonEmptyArray Pair
  }

-- | Two of a cell's colors, with what measuring along the line between
-- | them needs: second − first, and its squared length (0 for a color
-- | paired with itself).
type Pair =
  { first :: RGB
  , second :: RGB
  , direction :: Vec
  , length2 :: Number
  }

type Vec = { r :: Number, g :: Number, b :: Number }

-- | A palette of one color.
singlePalette :: RGB -> CellPalette
singlePalette c = CellPalette
  { colors: NEA.singleton c
  , pairs: NEA.singleton { first: c, second: c, direction: { r: 0.0, g: 0.0, b: 0.0 }, length2: 0.0 }
  }

-- | A palette of the colors given, in their order. The caller has made
-- | them distinct, one to four.
paletteOf :: NonEmptyArray RGB -> CellPalette
paletteOf colors = case NEA.fromArray pairs of
  Just ps -> CellPalette { colors, pairs: ps }
  Nothing -> singlePalette (NEA.head colors)
  where
  list = NEA.toArray colors
  n = Array.length list
  at i = unsafePartial (Array.unsafeIndex list i)
  pairs = do
    i <- safeRange 0 (n - 2)
    j <- safeRange (i + 1) (n - 1)
    pure (pairOf (at i) (at j))

-- | The pair of two colors, the first given first.
pairOf :: RGB -> RGB -> Pair
pairOf a@(RGB p) b@(RGB q) =
  let
    d = { r: q.r - p.r, g: q.g - p.g, b: q.b - p.b }
  in
    { first: a, second: b, direction: d, length2: d.r * d.r + d.g * d.g + d.b * d.b }

-- | A pixel's score against a pair, at a noise weight (0 to 1): for a mix
-- | a share t of the way from the first color to the second, the noise is
-- | t (1 − t) times the pair's squared length. With weight 0, the squared
-- | distance to the segment between the colors, as `Puregrain.Cells` has
-- | always measured it. With a weight above 0, a best mix at an end is
-- | scored as that color alone, the squared distance to it, exactly as a
-- | single color or a vertex of a larger palette scores it, so that equal
-- | scores are equal to the last bit.
-- |
-- | Given the weight and the pair, it's a function of the pixel, which a
-- | scorer makes once: the pixel's score is then one call, with nothing
-- | built for it.
pairScore :: Number -> Pair -> RGB -> Number
pairScore weight s = case s.first, s.second of
  RGB a, RGB b -> \(RGB p) ->
    let
      vr = p.r - a.r
      vg = p.g - a.g
      vb = p.b - a.b
      along = vr * s.direction.r + vg * s.direction.g + vb * s.direction.b
    in
      if weight == 0.0 then
        let
          -- How far along the segment the nearest point lies, from 0
          -- (first) to 1 (second).
          t = if s.length2 == 0.0 then 0.0 else clamp01 (along / s.length2)
          er = vr - t * s.direction.r
          eg = vg - t * s.direction.g
          eb = vb - t * s.direction.b
        in
          er * er + eg * eg + eb * eb
      else
        let
          -- Where the best mix lies, as the share t: the score is a
          -- parabola in t, least at (along − weight · length² / 2) /
          -- ((1 − weight) · length²), held to the segment; with weight 1
          -- a straight line, least at the nearer end (the first on a tie).
          t =
            if s.length2 == 0.0 then 0.0
            else if weight >= 1.0 then (if along > s.length2 / 2.0 then 1.0 else 0.0)
            else clamp01 ((along - weight * s.length2 / 2.0) / ((1.0 - weight) * s.length2))
        in
          -- the squared distance to an end, as `Puregrain.Palette.distance2`
          -- computes it
          if t == 0.0 then vr * vr + vg * vg + vb * vb
          else if t == 1.0 then
            let
              wr = p.r - b.r
              wg = p.g - b.g
              wb = p.b - b.b
            in
              wr * wr + wg * wg + wb * wb
          else
            let
              er = vr - t * s.direction.r
              eg = vg - t * s.direction.g
              eb = vb - t * s.direction.b
              fr = vr - s.direction.r
              fg = vg - s.direction.g
              fb = vb - s.direction.b
            in
              (1.0 - weight) * (er * er + eg * eg + eb * eb)
                + weight * ((1.0 - t) * (vr * vr + vg * vg + vb * vb) + t * (fr * fr + fg * fg + fb * fb))

-- | `clamp 0.0 1.0`, the same to the last bit (+0 for −0 too), without
-- | `Ord`'s dictionary in the per-pixel code.
clamp01 :: Number -> Number
clamp01 x =
  let
    y = if 0.0 < x then x else 0.0
  in
    if y < 1.0 then y else 1.0

-- | How far along a pair, from its first color to its second, the pixel's
-- | nearest point on the line between them lies, from 0 to 1; 0 for a
-- | color paired with itself.
pairShare :: Pair -> RGB -> Number
pairShare s (RGB p) = case s.first of
  RGB a ->
    if s.length2 == 0.0 then 0.0
    else clamp 0.0 1.0 (((p.r - a.r) * s.direction.r + (p.g - a.g) * s.direction.g + (p.b - a.b) * s.direction.b) / s.length2)

-- | The pair of the palette's colors that a pixel is best mixed from: the
-- | lowest `pairScore` at the weight; on an exact tie the one with the
-- | nearer color, then the earlier. A palette of one or two colors has
-- | only one pair, which needs no score.
nearestPair :: Number -> CellPalette -> RGB -> Pair
nearestPair weight (CellPalette s) pixel =
  if NEA.length s.pairs == 1 then NEA.head s.pairs
  else (foldl better { pair: first, score: pairScore weight first pixel } (NEA.tail s.pairs)).pair
  where
  first = NEA.head s.pairs
  better best pair =
    let
      score = pairScore weight pair pixel
    in
      if score < best.score then { pair, score }
      else if score == best.score && endError pair < endError best.pair then { pair, score }
      else best
  endError pair = min (distance2 pixel pair.first) (distance2 pixel pair.second)

-- | The nearest of the palette's colors, by squared RGB distance; the
-- | earliest on a tie.
nearestColor :: CellPalette -> RGB -> RGB
nearestColor (CellPalette s) v = (foldl nearer start (NEA.tail s.colors)).color
  where
  start = { color: NEA.head s.colors, distance: distance2 v (NEA.head s.colors) }
  nearer best c =
    let
      d = distance2 v c
    in
      if d < best.distance then { color: c, distance: d } else best

-- | The squared distance from a pixel to the nearest of the palette's
-- | colors: the second score of a cell's choice, for exact ties.
nearestColorError :: CellPalette -> RGB -> Number
nearestColorError (CellPalette s) p = foldl (\m c -> min m (distance2 p c)) (distance2 p (NEA.head s.colors)) (NEA.tail s.colors)

-- | A pixel's tone in its cell: where it lies along the pair it's best
-- | mixed from (`nearestPair`), from 0 at the pair's first color to 1 at
-- | its second, times 255, the same in every channel (the cell mixes its
-- | colors as a whole); 0 for a single color. The direction doesn't
-- | matter to a method by tone: its table is symmetric, so a share and its
-- | complement pick the same row.
-- |
-- | - `Number`: the mode's noise weight, for the choice of the pair.
-- | - `CellPalette`: the cell's colors, in light when the dithering has a
-- |   curve.
-- | - `RGB`: the original pixel, in light likewise.
cellTone :: Number -> CellPalette -> RGB -> RGB
cellTone weight palette pixel =
  let t = pairShare (nearestPair weight palette pixel) pixel * 255.0
  in RGB { r: t, g: t, b: t }

-- | `nearestInCell`'s decision with its cut raised, along the pair the
-- | pixel is best mixed from: the pair's second color where the pixel's
-- | share of the way to it is above one half plus the raise, else its
-- | first; a single color always.
-- |
-- | - `Number`: the mode's noise weight, for the choice of the pair.
-- | - `Number`: the raise, a fraction of the way between the two colors.
-- | - `CellPalette`: the cell's colors.
-- | - `RGB`: the corrected value.
raisedInCell :: Number -> Number -> CellPalette -> RGB -> RGB
raisedInCell weight raise palette v =
  let
    pair = nearestPair weight palette v
  in
    if pair.length2 == 0.0 then pair.first
    else if pairShare pair v > 0.5 + raise then pair.second
    else pair.first

-- | A palette ready to score pixels at a noise weight: `score`, the
-- | pixel's score, made once with the palette's faces of three and four
-- | colors worked out.
type Scorer =
  { palette :: CellPalette
  , weight :: Number
  , score :: RGB -> Number
  }

-- | A face of three or four colors: the first color, the others minus
-- | it, and each share of the others in the best mix as `coefficient · u
-- | + offset`, u being the pixel minus the first color.
data Face
  = Triangle { origin :: Vec, d1 :: Vec, d2 :: Vec, a1 :: Vec, a2 :: Vec, m1 :: Number, m2 :: Number }
  | Tetrahedron { origin :: Vec, d1 :: Vec, d2 :: Vec, d3 :: Vec, a1 :: Vec, a2 :: Vec, a3 :: Vec, m1 :: Number, m2 :: Number, m3 :: Number }

-- | The palette's scorer at a noise weight, from 0 to 1. For one or two
-- | colors, the score is `pairScore`'s. For three or four, it's exactly
-- | 0 at one of the palette's own colors, checked first: there a face's
-- | shares can come out a rounding error inside the face, and its value a
-- | rounding error above 0 (about 1e-27, at weight 0), while a pair's end
-- | is exact. Otherwise, below weight 1 and when the colors aren't flat,
-- | the whole face of all of them is tried: a stationary point strictly
-- | inside it is the least of all (the score is strictly convex there),
-- | so the smaller faces needn't be looked at; else the least of the
-- | pairs and, for four colors, the other faces of three.
scorerFor :: Number -> CellPalette -> Scorer
scorerFor weight palette@(CellPalette s) = { palette, weight, score }
  where
  list = NEA.toArray s.colors
  n = Array.length list
  at i = vecOf (unsafePartial (Array.unsafeIndex list i))
  pairs = map (pairScore weight) (NEA.toArray s.pairs)
  score =
    if NEA.length s.pairs == 1 then pairScore weight (NEA.head s.pairs)
    else if weight >= 1.0 then faces Nothing pairs
    else if n == 3 then faces (map (faceScore weight) (triangle (at 0) (at 1) (at 2))) pairs
    else
      faces (map (faceScore weight) (tetrahedron (at 0) (at 1) (at 2) (at 3)))
        ( pairs <> map (faceScore weight) (Array.mapMaybe identity
            [ triangle (at 0) (at 1) (at 2), triangle (at 0) (at 1) (at 3), triangle (at 0) (at 2) (at 3), triangle (at 1) (at 2) (at 3) ])
        )
  -- Three or four colors, made into one function of the pixel once: the
  -- colors for the check, the whole face's score, and the others' least.
  faces whole others =
    let
      color i = case unsafePartial (Array.unsafeIndex list i) of
        RGB c -> c
      c0 = color 0
      c1 = color 1
      c2 = color 2
      -- the fourth color, or the third again
      c3 = color (n - 1)
      inside = case whole of
        Just face -> face
        Nothing -> const infinity
      rest = leastOf others
    in
      \pixel@(RGB p) ->
        if
          (c0.r == p.r && c0.g == p.g && c0.b == p.b)
            || (c1.r == p.r && c1.g == p.g && c1.b == p.b)
            || (c2.r == p.r && c2.g == p.g && c2.b == p.b)
            || (c3.r == p.r && c3.g == p.g && c3.b == p.b) then 0.0
        else
          let
            v = inside pixel
          in
            if v < infinity then v else rest pixel
  -- The shares t = G⁻¹ (2 Dᵀ u − weight ℓ) / (2 (1 − weight)), D the
  -- directions as columns, G = Dᵀ D, ℓ their squared lengths: where the
  -- score's gradient along the face is 0.
  triangle c0 c1 c2 =
    let
      d1 = minus c1 c0
      d2 = minus c2 c0
      n12 = cross d1 d2
      det = dot n12 n12
      g11 = dot d1 d1
      g22 = dot d2 d2
      g12 = dot d1 d2
      k = (1.0 - weight) * det
    in
      if det == 0.0 then Nothing
      else Just $ Triangle
        { origin: c0
        , d1
        , d2
        , a1: over k (minus (times g22 d1) (times g12 d2))
        , a2: over k (minus (times g11 d2) (times g12 d1))
        , m1: -(weight * g22 * (g11 - g12)) / (2.0 * k)
        , m2: -(weight * g11 * (g22 - g12)) / (2.0 * k)
        }
  -- With D square, G⁻¹ Dᵀ = D⁻¹, whose rows are the cross products of
  -- the other two directions over the triple product.
  tetrahedron c0 c1 c2 c3 =
    let
      d1 = minus c1 c0
      d2 = minus c2 c0
      d3 = minus c3 c0
      n1 = cross d2 d3
      n2 = cross d3 d1
      n3 = cross d1 d2
      det = dot d1 n1
      k = (1.0 - weight) * det
      -- 2 det × the circumcenter minus c0
      z = plus (plus (times (dot d1 d1) n1) (times (dot d2 d2) n2)) (times (dot d3 d3) n3)
    in
      if det == 0.0 then Nothing
      else Just $ Tetrahedron
        { origin: c0
        , d1
        , d2
        , d3
        , a1: over k n1
        , a2: over k n2
        , a3: over k n3
        , m1: -(weight * dot n1 z) / (2.0 * det * k)
        , m2: -(weight * dot n2 z) / (2.0 * det * k)
        , m3: -(weight * dot n3 z) / (2.0 * det * k)
        }

-- | The palette of a scorer.
scorerPalette :: Scorer -> CellPalette
scorerPalette s = s.palette

-- | A pixel's score against the scorer's palette at its weight (see the
-- | module's comment and `scorerFor`).
pixelScore :: Scorer -> RGB -> Number
pixelScore s = s.score

-- | The least of the scores of a pixel (`infinity` for none), the
-- | earlier on a tie, as one function: a chain of calls, built once, so
-- | that nothing is built per pixel.
leastOf :: Array (RGB -> Number) -> RGB -> Number
leastOf = Array.foldl next (const infinity)
  where
  next earlier score pixel =
    let
      m = earlier pixel
      x = score pixel
    in
      if x < m then x else m

-- | The score at a face's stationary point when it lies strictly inside
-- | the face, else infinity (a point on its edge is a smaller face's).
-- | Computed at the shares found: (1 − weight) |q − p|² + weight Σ wᵢ
-- | |cᵢ − p|².
-- |
-- | Given the weight and the face, it's a function of the pixel, which a
-- | scorer makes once; written out channel by channel, so that nothing is
-- | built per pixel.
faceScore :: Number -> Face -> RGB -> Number
faceScore weight face = case face of
  Triangle f -> \(RGB p) ->
    let
      -- u, the pixel minus the first color
      ur = p.r - f.origin.r
      ug = p.g - f.origin.g
      ub = p.b - f.origin.b
      t1 = f.a1.r * ur + f.a1.g * ug + f.a1.b * ub + f.m1
      t2 = f.a2.r * ur + f.a2.g * ug + f.a2.b * ub + f.m2
      t0 = 1.0 - t1 - t2
    in
      if t1 > 0.0 && t2 > 0.0 && t0 > 0.0 then
        let
          -- the mix minus the pixel
          er = t1 * f.d1.r + t2 * f.d2.r - ur
          eg = t1 * f.d1.g + t2 * f.d2.g - ug
          eb = t1 * f.d1.b + t2 * f.d2.b - ub
          -- each other color minus the pixel
          fr1 = f.d1.r - ur
          fg1 = f.d1.g - ug
          fb1 = f.d1.b - ub
          fr2 = f.d2.r - ur
          fg2 = f.d2.g - ug
          fb2 = f.d2.b - ub
        in
          (1.0 - weight) * (er * er + eg * eg + eb * eb)
            + weight * (t0 * (ur * ur + ug * ug + ub * ub) + t1 * (fr1 * fr1 + fg1 * fg1 + fb1 * fb1) + t2 * (fr2 * fr2 + fg2 * fg2 + fb2 * fb2))
      else infinity
  Tetrahedron f -> \(RGB p) ->
    let
      ur = p.r - f.origin.r
      ug = p.g - f.origin.g
      ub = p.b - f.origin.b
      t1 = f.a1.r * ur + f.a1.g * ug + f.a1.b * ub + f.m1
      t2 = f.a2.r * ur + f.a2.g * ug + f.a2.b * ub + f.m2
      t3 = f.a3.r * ur + f.a3.g * ug + f.a3.b * ub + f.m3
      t0 = 1.0 - t1 - t2 - t3
    in
      if t1 > 0.0 && t2 > 0.0 && t3 > 0.0 && t0 > 0.0 then
        let
          er = t1 * f.d1.r + t2 * f.d2.r + t3 * f.d3.r - ur
          eg = t1 * f.d1.g + t2 * f.d2.g + t3 * f.d3.g - ug
          eb = t1 * f.d1.b + t2 * f.d2.b + t3 * f.d3.b - ub
          fr1 = f.d1.r - ur
          fg1 = f.d1.g - ug
          fb1 = f.d1.b - ub
          fr2 = f.d2.r - ur
          fg2 = f.d2.g - ug
          fb2 = f.d2.b - ub
          fr3 = f.d3.r - ur
          fg3 = f.d3.g - ug
          fb3 = f.d3.b - ub
        in
          (1.0 - weight) * (er * er + eg * eg + eb * eb)
            + weight * (t0 * (ur * ur + ug * ug + ub * ub) + t1 * (fr1 * fr1 + fg1 * fg1 + fb1 * fb1) + t2 * (fr2 * fr2 + fg2 * fg2 + fb2 * fb2) + t3 * (fr3 * fr3 + fg3 * fg3 + fb3 * fb3))
      else infinity

vecOf :: RGB -> Vec
vecOf (RGB c) = c

dot :: Vec -> Vec -> Number
dot x y = x.r * y.r + x.g * y.g + x.b * y.b

cross :: Vec -> Vec -> Vec
cross x y = { r: x.g * y.b - x.b * y.g, g: x.b * y.r - x.r * y.b, b: x.r * y.g - x.g * y.r }

plus :: Vec -> Vec -> Vec
plus x y = { r: x.r + y.r, g: x.g + y.g, b: x.b + y.b }

minus :: Vec -> Vec -> Vec
minus x y = { r: x.r - y.r, g: x.g - y.g, b: x.b - y.b }

times :: Number -> Vec -> Vec
times k x = { r: k * x.r, g: k * x.g, b: k * x.b }

over :: Number -> Vec -> Vec
over k x = { r: x.r / k, g: x.g / k, b: x.b / k }
