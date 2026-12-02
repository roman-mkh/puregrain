module Test.Puregrain.OklabSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Foldable (all)
import Data.Int (toNumber)
import Data.Number (abs, pow)
import Test.QuickCheck ((===))
import Test.QuickCheck.Gen (choose)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)
import Test.Spec.QuickCheck (quickCheck)

import Puregrain.Internal.Oklab (Oklab, oklabOf, xyzToOklab)
import Puregrain.Pixel (RGB(..))

-- | Ottosson's own code (https://bottosson.github.io/posts/oklab/, the
-- | matrices as updated 2021-01-25, 10 digits): linear sRGB straight to
-- | LMS, written here independently of the module, which goes through XYZ
-- | with the W3C's 16-digit matrices. With JavaScript's own `pow` for the
-- | curve and the cube root, so the two agree only to about 1e-7.
ottosson :: RGB -> Oklab
ottosson (RGB p) =
  { l: 0.2104542553 * l' + 0.7936177850 * m' - 0.0040720468 * s'
  , a: 1.9779984951 * l' - 2.4285922050 * m' + 0.4505937099 * s'
  , b: 0.0259040371 * l' + 0.7827717662 * m' - 0.8086757660 * s'
  }
  where
  r = linear p.r
  g = linear p.g
  b = linear p.b
  l' = cbrt (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
  m' = cbrt (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
  s' = cbrt (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
  -- sRGB's curve, mirrored for negative values, as CSS Color 4's lin_sRGB
  linear v =
    let
      c = v / 255.0
      sign = if c < 0.0 then -1.0 else 1.0
      x = abs c
    in
      if x <= 0.04045 then c / 12.92 else sign * pow ((x + 0.055) / 1.055) 2.4
  cbrt v = if v < 0.0 then negate (pow (negate v) (1.0 / 3.0)) else pow v (1.0 / 3.0)

near :: Number -> Oklab -> Oklab -> Boolean
near tolerance p q = abs (p.l - q.l) <= tolerance && abs (p.a - q.a) <= tolerance && abs (p.b - q.b) <= tolerance

gray :: Number -> RGB
gray v = RGB { r: v, g: v, b: v }

spec :: Spec Unit
spec = describe "Puregrain.Internal.Oklab" do

  -- The article's table: XYZ in, OKLab rounded to three decimals.
  it "gives Ottosson's table, XYZ to OKLab, to its three decimals" do
    let
      rows =
        [ { xyz: { x: 0.950, y: 1.000, z: 1.089 }, lab: { l: 1.000, a: 0.000, b: 0.000 } }
        , { xyz: { x: 1.000, y: 0.000, z: 0.000 }, lab: { l: 0.450, a: 1.236, b: -0.019 } }
        , { xyz: { x: 0.000, y: 1.000, z: 0.000 }, lab: { l: 0.922, a: -0.671, b: 0.263 } }
        , { xyz: { x: 0.000, y: 0.000, z: 1.000 }, lab: { l: 0.153, a: -1.415, b: -0.449 } }
        ]
    map (\row -> near 0.0005 (xyzToOklab row.xyz) row.lab) rows `shouldEqual` [ true, true, true, true ]

  it "agrees with Ottosson's own code, linear sRGB straight to LMS, to 1e-6, beyond 0..255 too" do
    quickCheck do
      r <- choose (-128.0) 383.0
      g <- choose (-128.0) 383.0
      b <- choose (-128.0) 383.0
      let c = RGB { r, g, b }
      pure (near 1.0e-6 (oklabOf c) (ottosson c) === true)

  it "gives white a lightness of 1 and black 0, both without color" do
    near 1.0e-6 (oklabOf (gray 255.0)) { l: 1.0, a: 0.0, b: 0.0 } `shouldEqual` true
    oklabOf (gray 0.0) `shouldEqual` { l: 0.0, a: 0.0, b: 0.0 }

  it "gives every gray byte no color, and a lightness rising with the byte" do
    let grays = map (oklabOf <<< gray <<< toNumber) (Array.range 0 255)
    all (\c -> abs c.a <= 1.0e-6 && abs c.b <= 1.0e-6) grays `shouldEqual` true
    and (Array.zipWith (\p q -> p.l < q.l) grays (Array.drop 1 grays)) `shouldEqual` true

  -- Every step is odd: the curve mirrored, the matrices linear, the cube
  -- root keeping the sign; exactly, since negation is exact.
  it "is exactly odd: a color's negation gives its OKLab negated" do
    quickCheck do
      r <- choose 0.0 383.0
      g <- choose 0.0 383.0
      b <- choose 0.0 383.0
      let
        p = oklabOf (RGB { r, g, b })
        q = oklabOf (RGB { r: negate r, g: negate g, b: negate b })
      pure ({ l: negate p.l, a: negate p.a, b: negate p.b } === q)
  -- Pinned to every digit, computed by the module once its matrices and
  -- fractions were compared, number for number, with the W3C's sample
  -- code (2026-12-01): a later slip in a digit, too small for the 1e-6
  -- comparison above, changes them. Red and blue agree with CSS Color 4's
  -- examples, oklch(62.8% 0.2577 29.23) and oklch(0.452 0.313 264.1).
  it "gives the pinned values, to every digit" do
    map oklabOf
      [ RGB { r: 255.0, g: 0.0, b: 0.0 }
      , RGB { r: 0.0, g: 255.0, b: 0.0 }
      , RGB { r: 0.0, g: 0.0, b: 255.0 }
      , RGB { r: 200.0, g: 120.0, b: 40.0 }
      , RGB { r: 17.0, g: 99.0, b: 201.0 }
      , RGB { r: -20.0, g: 10.0, b: 300.0 }
      ]
      `shouldEqual`
        [ { l: 0.6279553639214313, a: 0.2248630684262742, b: 0.125846277330585 }
        , { l: 0.8664396175234368, a: -0.23388758093655793, b: 0.1794984451609376 }
        , { l: 0.45201371817442365, a: -0.03245697517079771, b: -0.3115281656775778 }
        , { l: 0.6465039400440175, a: 0.06595928690414793, b: 0.11700614147709887 }
        , { l: 0.5150296448777145, a: -0.0381850517385135, b: -0.1707839833484725 }
        , { l: 0.5115835178805811, a: -0.043025033069598706, b: -0.35216509012247954 }
        ]
  where
  and = all identity
