-- | Colors in OKLab (Björn Ottosson, 2020), a perceptual color space: equal
-- | distances look about equally different. Internal: may change without
-- | notice. Kept for palettes chosen from the picture; as the dithering's
-- | distance it was measured and not adopted (docs/palettes.md, "Why RGB
-- | distance"; the spec: `git show 9791021:docs/oklab-spec.md`).
-- |
-- | The way follows the W3C's sample code for CSS Color 4
-- | (`css-color-4/conversions.js` in w3c/csswg-drafts: `lin_sRGB`,
-- | `lin_sRGB_to_XYZ`, `XYZ_to_OKLab`): a stored sRGB value to linear light
-- | by sRGB's curve, mirrored for negative values; to CIE XYZ (D65) by
-- | sRGB's own matrix, in the fractions the sample code gives; to LMS; the
-- | cube root, keeping the sign; to L, a and b. The XYZ and OKLab matrices
-- | are Ottosson's, recalculated by the W3C and color.js for 64-bit
-- | precision and a consistent white point; color.js
-- | (`src/spaces/oklab.js`) has the same digits. Ottosson's article
-- | (https://bottosson.github.io/posts/oklab/, matrices updated
-- | 2021-01-25) prints them to 10 digits.
-- |
-- | Exact on every engine: the curve is `Puregrain.Internal.Gamma`'s
-- | (from a table for bytes), the cube root `Puregrain.Internal.Exact`'s,
-- | and the rest are products and sums in a fixed order, which JavaScript
-- | computes alike everywhere (it never fuses a multiply and an add).
module Puregrain.Internal.Oklab
  ( Oklab
  , oklabOf
  , xyzOf
  , xyzToOklab
  ) where

import Prelude

import Puregrain.Internal.Exact (cubeRoot)
import Puregrain.Internal.Gamma (srgb, toLightValue)
import Puregrain.Pixel (RGB(..))

-- | A color in OKLab: lightness `l`, 0 for black and about 1 for white;
-- | `a`, green to red; `b`, blue to yellow.
type Oklab = { l :: Number, a :: Number, b :: Number }

-- | A stored sRGB color, each channel 0..255 or beyond (as after error
-- | diffusion), in OKLab.
oklabOf :: RGB -> Oklab
oklabOf rgb = xyzToOklab (xyzOf rgb)

-- | A stored sRGB color in CIE XYZ, relative to D65 (Y = 1 for white):
-- | each channel's light, 0..1, by sRGB's matrix.
xyzOf :: RGB -> { x :: Number, y :: Number, z :: Number }
xyzOf (RGB p) =
  { x: (506752.0 / 1228815.0) * r + (87881.0 / 245763.0) * g + (12673.0 / 70218.0) * b
  , y: (87098.0 / 409605.0) * r + (175762.0 / 245763.0) * g + (12673.0 / 175545.0) * b
  , z: (7918.0 / 409605.0) * r + (87881.0 / 737289.0) * g + (1001167.0 / 1053270.0) * b
  }
  where
  light v = toLightValue srgb v / 255.0
  r = light p.r
  g = light p.g
  b = light p.b

-- | CIE XYZ (D65) in OKLab: to LMS, the cube root keeping the sign, to L,
-- | a and b.
xyzToOklab :: { x :: Number, y :: Number, z :: Number } -> Oklab
xyzToOklab { x, y, z } =
  { l: 0.2104542683093140 * l' + 0.7936177747023054 * m' + (-0.0040720430116193) * s'
  , a: 1.9779985324311684 * l' + (-2.4285922420485799) * m' + 0.4505937096174110 * s'
  , b: 0.0259040424655478 * l' + 0.7827717124575296 * m' + (-0.8086757549230774) * s'
  }
  where
  l' = cubeRoot (0.8190224379967030 * x + 0.3619062600528904 * y + (-0.1288737815209879) * z)
  m' = cubeRoot (0.0329836539323885 * x + 0.9292868615863434 * y + 0.0361446663506424 * z)
  s' = cubeRoot (0.0481771893596242 * x + 0.2642395317527308 * y + 0.6335478284694309 * z)
