module Test.Puregrain.NoiseSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Foldable (all, maximum, minimum)
import Data.Maybe (fromMaybe)
import Test.QuickCheck ((===))
import Test.QuickCheck.Gen (chooseInt)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)
import Test.Spec.QuickCheck (quickCheck)

import Puregrain.Internal.Noise (imul, noise)

spec :: Spec Unit
spec = describe "Puregrain.Internal.Noise" do

  -- The values were computed with JavaScript's own Math.imul, in Node,
  -- so the 16-bit halves are checked against the engine's 32-bit product,
  -- signs, wrap-around and all.
  it "imul is JavaScript's Math.imul" do
    map (\p -> imul p.a p.b)
      [ { a: 0, b: 0 }, { a: 1, b: 0 }, { a: 0, b: 1 }, { a: 123456, b: -789 }, { a: -1, b: -1 }
      , { a: 2147483647, b: 2147483647 }, { a: 65535, b: 65537 }, { a: -2048144789, b: 1234567 } ]
      `shouldEqual` [ 0, 0, 0, -97406784, 1, 1, -1, -166514579 ]

  it "imul is multiplication where the product fits" do
    quickCheck do
      a <- chooseInt (-30000) 30000
      b <- chooseInt (-30000) 30000
      pure (imul a b === a * b)

  -- Pinned: a changed hash changes every Zhou–Fang picture, so it may
  -- change only on purpose (the values from the same hash in JavaScript).
  it "gives the pinned noise at a few positions" do
    map (\p -> noise p.x p.y) [ { x: 0, y: 0 }, { x: 1, y: 0 }, { x: 0, y: 1 }, { x: 5, y: 7 }, { x: 255, y: 191 }, { x: 1023, y: 1023 }, { x: 4000, y: 3000 } ]
      `shouldEqual` [ 120, 45, 126, 34, 19, 101, 54 ]

  it "lies from 0 to 127" do
    quickCheck do
      x <- chooseInt 0 100000
      y <- chooseInt 0 100000
      let n = noise x y
      pure ((n >= 0 && n <= 127) === true)

  -- White noise, roughly: over 64 × 64 positions, 32 of each value on
  -- average; the hash gives 20 to 48 (JavaScript's count), so every value
  -- comes, and none dominates.
  it "spreads over all 128 values" do
    let
      values = do
        y <- Array.range 0 63
        x <- Array.range 0 63
        pure (noise x y)
      counts = map (\v -> Array.length (Array.filter (_ == v) values)) (Array.range 0 127)
    { least: fromMaybe 0 (minimum counts), most: fromMaybe 0 (maximum counts), everyValue: all (_ > 0) counts }
      `shouldEqual` { least: 20, most: 48, everyValue: true }
