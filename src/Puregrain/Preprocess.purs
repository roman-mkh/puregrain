-- | Preparing a picture before it's dithered: its transparent parts put
-- | onto a background color (`flatten`), and the picture fitted to a
-- | machine's screen (`placement`, `fit`), as puregrain's command-line
-- | tool (`--background`, `--fit`) and puregrain lab do.
-- |
-- | Both work on bytes: a channel that isn't a whole number from 0 to 255
-- | (alpha too, 255 opaque) is rounded and clamped to one first. Both mix
-- | colors, so both take a `Gamma`: with `gammaOff` they mix the stored
-- | values, with a curve its light, as the dithering does (why:
-- | [docs/gamma.md](https://github.com/roman-mkh/puregrain/blob/master/docs/gamma.md)).
-- | Their arithmetic is exact or in a fixed order, so the results are the
-- | same on every JavaScript engine.
-- |
-- | ```purescript
-- | -- a picture with transparency, onto white, fitted to the ZX Spectrum's screen
-- | prepared = fit gammaOff { width: 256, height: 192 } white (map (map (flatten gammaOff white)) picture)
-- |   where white = RGB { r: 255.0, g: 255.0, b: 255.0 }
-- | ```
module Puregrain.Preprocess
  ( flatten
  , placement
  , fit
  ) where

import Prelude

import Data.Array ((..))
import Data.Array as Array
import Data.Foldable (foldl)
import Data.Int (floor, toNumber)
import Data.Maybe (Maybe(..), maybe)
import Data.Number as Number
import Partial.Unsafe (unsafeCrashWith, unsafePartial)
import Puregrain.Internal.Gamma (Gamma, isOff, lightTable, toLightValue)
import Puregrain.Internal.Util (safeRange)
import Puregrain.Pixel (RGB(..), RGBA(..))

-- | A pixel put onto a background color: the color where the pixel is
-- | opaque, the background where it's transparent, mixed in between, per
-- | channel: color × alpha + background × (1 − alpha), alpha being the
-- | pixel's `a` ÷ 255, rounded to a byte (halves up). Under a curve the
-- | mix is of the two colors' light, and its byte the one whose light lies
-- | nearest, by the half-steps between bytes, so an opaque pixel stays
-- | exactly as it is.
-- |
-- | - `Gamma`: the curve to mix in; `gammaOff` mixes the stored values.
-- | - `RGB`: the background color.
-- | - `RGBA`: the pixel; `a` from 0 (transparent) to 255 (opaque).
-- |
-- | The result is opaque, its channels whole numbers from 0 to 255.
-- | `flatten gamma background` does its setup once, so map it over a
-- | picture (or a stream of rows) as it is:
-- |
-- | ```purescript
-- | map (map (flatten gammaOff white)) picture
-- | flatten gammaOff (RGB { r: 255.0, g: 255.0, b: 255.0 }) (RGBA { r: 200.0, g: 0.0, b: 0.0, a: 128.0 })
-- |   == RGB { r: 227.0, g: 127.0, b: 127.0 }
-- | ```
flatten :: Gamma -> RGB -> RGBA -> RGB
flatten gamma (RGB background) = go
  where
  light = lightFor gamma
  lr = light.of (byte background.r)
  lg = light.of (byte background.g)
  lb = light.of (byte background.b)
  go (RGBA p) =
    let
      alpha = byte p.a
    in
      if alpha == 255 then RGB { r: toNumber (byte p.r), g: toNumber (byte p.g), b: toNumber (byte p.b) }
      else
        let
          a = toNumber alpha / 255.0
          mix c l = light.back (light.of (byte c) * a + l * (1.0 - a))
        in
          RGB { r: mix p.r lr, g: mix p.g lg, b: mix p.b lb }

-- | Where a picture goes on a screen: scaled down, never up, so that it
-- | covers the screen as far as it can, and centered. One side of a
-- | scaled picture fills the screen exactly, the other is rounded to the
-- | nearest pixel (halves up), and overflows: it's cropped there. A
-- | picture that already reaches the screen's size on one side isn't
-- | scaled; where it doesn't reach, the background shows.
-- |
-- | - `{ width, height }`: the screen's size.
-- | - `{ width, height }`: the picture's size.
-- |
-- | The result is the picture's size on the screen and its left and top
-- | edges, rounded down when centering leaves an odd pixel, negative
-- | where it's cropped.
-- |
-- | ```purescript
-- | placement { width: 256, height: 192 } { width: 6000, height: 4000 }
-- |   == { width: 288, height: 192, left: -16, top: 0 }
-- | placement { width: 256, height: 192 } { width: 100, height: 80 }
-- |   == { width: 100, height: 80, left: 78, top: 56 }
-- | ```
placement :: { width :: Int, height :: Int } -> { width :: Int, height :: Int } -> { width :: Int, height :: Int, left :: Int, top :: Int }
placement screen picture = { width: size.width, height: size.height, left: (screen.width - size.width) `div` 2, top: (screen.height - size.height) `div` 2 }
  where
  -- Covering the screen needs no shrinking when one side already fits.
  fits = screen.width >= picture.width || screen.height >= picture.height
  -- The side whose ratio is larger decides: the other overflows.
  widthDecides = screen.width * picture.height >= screen.height * picture.width
  size =
    if fits then { width: picture.width, height: picture.height }
    else if widthDecides then { width: screen.width, height: roundedRatio (picture.height * screen.width) picture.width }
    else { width: roundedRatio (picture.width * screen.height) picture.height, height: screen.height }

-- n ÷ d rounded to the nearest whole number, halves up, for positive n
-- and d.
roundedRatio :: Int -> Int -> Int
roundedRatio n d = (2 * n + d) `div` (2 * d)

-- | An opaque picture fitted to a screen, as `placement` places it: a
-- | picture of the screen's size, the background where the picture
-- | doesn't reach. Scaled down by area averaging: each screen pixel is the
-- | mean of the picture's pixels it covers, weighted by how much of each
-- | it covers, rounded to a byte (halves up). The weights are whole
-- | numbers (the overlaps, in units of a fraction of a pixel), so with
-- | `gammaOff` every sum is exact; under a curve, the mean is of the
-- | light, summed in a fixed order, and back to the byte whose light lies
-- | nearest. A picture that isn't scaled is copied.
-- |
-- | - `Gamma`: the curve to average in; `gammaOff` averages the stored
-- |   values.
-- | - `{ width, height }`: the screen's size.
-- | - `RGB`: the background color.
-- | - `Array (Array RGB)`: the picture, row by row; for one with
-- |   transparency, `flatten` it first. Every row must be as long as the
-- |   first: a shorter or longer one stops the program with an error, as
-- |   for `Puregrain.Dither.ditherImage`.
-- |
-- | The result has the screen's size, its channels whole numbers from 0
-- | to 255.
-- |
-- | ```purescript
-- | fit gammaOff { width: 256, height: 192 } (RGB { r: 0.0, g: 0.0, b: 0.0 }) photo
-- | ```
fit :: Gamma -> { width :: Int, height :: Int } -> RGB -> Array (Array RGB) -> Array (Array RGB)
fit gamma screen background picture =
  case Array.findIndex (\row -> Array.length row /= pw) picture of
    Just y -> unsafeCrashWith
      ( "Puregrain.Preprocess.fit: row " <> show y <> " has " <> show (maybe 0 Array.length (Array.index picture y))
          <> " pixels, the first row "
          <> show pw
      )
    Nothing -> map screenRow (safeRange 0 (sh - 1))
  where
  ph = Array.length picture
  pw = maybe 0 Array.length (Array.head picture)
  sw = max 0 screen.width
  sh = max 0 screen.height
  p = placement { width: sw, height: sh } { width: pw, height: ph }
  x0 = max 0 p.left
  x1 = min sw (p.left + p.width)
  y0 = max 0 p.top
  y1 = min sh (p.top + p.height)
  backdrop = byteColor background
  copied = p.width == pw && p.height == ph
  light = lightFor gamma
  columns = if copied then [] else coverage pw p.width (x0 - p.left) (x1 - p.left)
  rows = if copied then [] else coverage ph p.height (y0 - p.top) (y1 - p.top)
  -- As a Number: pw · ph may not fit in an Int.
  total = toNumber pw * toNumber ph
  pixelAt y x = unsafePartial (Array.unsafeIndex (Array.unsafeIndex picture y) x)
  screenRow y =
    if y < y0 || y >= y1 || x0 >= x1 then Array.replicate sw backdrop
    else Array.replicate x0 backdrop <> map (screenPixel y) (x0 .. (x1 - 1)) <> Array.replicate (sw - x1) backdrop
  screenPixel y x =
    if copied then byteColor (pixelAt (y - p.top) (x - p.left))
    else averaged (unsafePartial (Array.unsafeIndex rows (y - y0))) (unsafePartial (Array.unsafeIndex columns (x - x0)))
  -- For each picture row the screen pixel covers, in order: the sum
  -- across its columns, in order, then added to the pixel's sums, weighted
  -- by the row's overlap. The order is fixed, so the sums in light come
  -- out the same everywhere.
  averaged rowList columnList =
    let
      sums = foldl (\acc { index: j, weight: wy } -> addScaled acc wy (across j columnList)) zeroSums rowList
    in
      RGB { r: light.back (sums.r / total), g: light.back (sums.g / total), b: light.back (sums.b / total) }
  across j columnList = foldl (\acc { index: i, weight: wx } -> addScaled acc wx (lightOf (pixelAt j i))) zeroSums columnList
  lightOf (RGB c) = { r: light.of (byte c.r), g: light.of (byte c.g), b: light.of (byte c.b) }

type Sums = { r :: Number, g :: Number, b :: Number }

zeroSums :: Sums
zeroSums = { r: 0.0, g: 0.0, b: 0.0 }

addScaled :: Sums -> Number -> Sums -> Sums
addScaled acc w s = { r: acc.r + w * s.r, g: acc.g + w * s.g, b: acc.b + w * s.b }

-- Along an axis of n picture pixels scaled to m (m < n), scaled pixel t
-- covers [t·n, (t+1)·n) and picture pixel i covers [i·m, (i+1)·m), in
-- units of 1/m of a picture pixel: the overlaps are whole numbers, and
-- each scaled pixel's add up to n. For t0 <= t < t1, the picture pixels
-- each covers, in order, with their overlaps. In Numbers, exact below
-- 2^53, since t·n may not fit in an Int.
coverage :: Int -> Int -> Int -> Int -> Array (Array { index :: Int, weight :: Number })
coverage n m t0 t1 = map covered (safeRange t0 (t1 - 1))
  where
  nn = toNumber n
  mm = toNumber m
  covered t =
    let
      lo = toNumber t * nn
      hi = lo + nn
      go i acc =
        let
          start = toNumber i * mm
        in
          if start < hi then
            let
              w = min hi (start + mm) - max lo start
            in
              go (i + 1) (if w > 0.0 then Array.snoc acc { index: i, weight: w } else acc)
          else acc
    in
      go (floor (lo / mm)) []

-- A channel as a byte: rounded (halves up) and clamped to 0–255; NaN
-- gives 0.
byte :: Number -> Int
byte v = if v > 0.0 then (if v < 255.0 then floor (Number.round v) else 255) else 0

byteColor :: RGB -> RGB
byteColor (RGB c) = RGB { r: toNumber (byte c.r), g: toNumber (byte c.g), b: toNumber (byte c.b) }

-- How bytes are mixed: `of`, a byte's value to mix (its light under a
-- curve, the byte itself without), and `back`, a mixed value to its byte
-- as a Number. Without a curve, `Math.round`; under one, the count of the
-- half-steps' lights, b + 0.5 for b = 0 to 254, at or below it: the byte
-- whose half-steps enclose it, a half-step going up, as `Math.round` does
-- on stored values. Each byte's own light gives that byte.
type Mixing = { of :: Int -> Number, back :: Number -> Number }

lightFor :: Gamma -> Mixing
lightFor gamma =
  if isOff gamma then { of: toNumber, back: Number.round }
  else
    let
      table = lightTable gamma
      cuts = map (\b -> toLightValue gamma (toNumber b + 0.5)) (0 .. 254)
      cutAt i = unsafePartial (Array.unsafeIndex cuts i)
      count l lo hi =
        if lo >= hi then lo
        else
          let
            mid = (lo + hi) / 2
          in
            if cutAt mid <= l then count l (mid + 1) hi else count l lo mid
    in
      { of: \b -> unsafePartial (Array.unsafeIndex table b), back: \l -> toNumber (count l 0 255) }
