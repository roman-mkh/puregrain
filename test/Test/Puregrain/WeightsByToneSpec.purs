module Test.Puregrain.WeightsByToneSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..), isLeft)
import Data.Int (toNumber)
import Data.Number (infinity, nan)
import Data.String (Pattern(..), contains)
import Test.QuickCheck ((===))
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual, shouldSatisfy)
import Test.Spec.QuickCheck (quickCheck)

import Puregrain.Internal.Kernel (CompiledKernel, CompiledOffset)
import Puregrain.Internal.WeightsByTone (columns, compileWeightsByTone, fromRows)
import Puregrain.Pixel (RGB(..))
import Test.Puregrain.Arbitrary (TestTable(..))


-- | One neighbour, right, whose weight for tone i is i itself, so a
-- | lookup shows which row it read.
identityTable :: Array (Array Number)
identityTable = map (\i -> [ toNumber i ]) (Array.range 0 255)

right :: Array { dx :: Int, dy :: Int }
right = [ { dx: 1, dy: 0 } ]

spec :: Spec Unit
spec = describe "Puregrain.Internal.WeightsByTone" do

  describe "fromRows" do
    it "turns rows into one column per neighbour" do
      quickCheck \(TestTable t) ->
        case fromRows t.neighbours t.rows of
          Left problem -> problem === "accepted"
          Right table ->
            map (\n -> { dx: n.dx, dy: n.dy, column: n.column }) (columns table)
              === Array.mapWithIndex
                (\k n -> { dx: n.dx, dy: n.dy, column: map (\row -> Array.index row k) t.rows # Array.catMaybes })
                t.neighbours

    it "rejects a neighbour that doesn't point forward, or one given twice" do
      isLeft (fromRows [ { dx: -1, dy: 0 } ] (Array.replicate 256 [ 1.0 ])) `shouldEqual` true
      case fromRows [ { dx: 1, dy: 0 }, { dx: 1, dy: 0 } ] (Array.replicate 256 [ 0.5, 0.5 ]) of
        Left problem -> problem `shouldSatisfy` contains (Pattern "only once")
        Right _ -> fail "a neighbour given twice was accepted"

    it "rejects a table without exactly 256 rows" do
      case fromRows right (Array.replicate 255 [ 1.0 ]) of
        Left problem -> problem `shouldSatisfy` contains (Pattern "256")
        Right _ -> fail "255 rows were accepted"
      isLeft (fromRows right (Array.replicate 257 [ 1.0 ])) `shouldEqual` true

    it "rejects a row without one weight per neighbour, or with a weight that isn't a finite number" do
      case fromRows right (Array.snoc (Array.replicate 255 [ 1.0 ]) [ 1.0, 0.0 ]) of
        Left problem -> problem `shouldSatisfy` contains (Pattern "row 255")
        Right _ -> fail "a row of two weights was accepted for one neighbour"
      case fromRows right (Array.cons [ nan ] (Array.replicate 255 [ 1.0 ])) of
        Left problem -> problem `shouldSatisfy` contains (Pattern "row 0")
        Right _ -> fail "a NaN weight was accepted"
      isLeft (fromRows right (Array.cons [ infinity ] (Array.replicate 255 [ 1.0 ]))) `shouldEqual` true

  describe "compiled: each channel's weight is its own tone's row" do
    it "rounds the tone to the nearest row and keeps it within 0..255" do
      case fromRows right identityTable of
        Left problem -> fail problem
        Right table -> case (compileWeightsByTone table).currentOffsets of
          [ o ] -> do
            let weightFor = (o :: CompiledOffset Number).weightFor
            map weightFor [ 0.0, 2.4, 2.5, 127.5, 254.6, -7.0, 300.0 ] `shouldEqual` [ 0.0, 2.0, 3.0, 128.0, 255.0, 0.0, 255.0 ]
            -- a tone that isn't a finite number reads row 0
            map weightFor [ nan, infinity ] `shouldEqual` [ 0.0, 0.0 ]
          _ -> fail "one neighbour expected"

    it "looks each channel up by its own tone" do
      case fromRows right identityTable of
        Left problem -> fail problem
        Right table -> case (compileWeightsByTone table).currentOffsets of
          [ o ] ->
            (o :: CompiledOffset RGB).weightFor (RGB { r: 10.0, g: 200.4, b: 31.6 })
              `shouldEqual` RGB { r: 10.0, g: 200.0, b: 32.0 }
          _ -> fail "one neighbour expected"

    it "sorts the neighbours by row, as a kernel's are, and says the weights need the tone" do
      case fromRows [ { dx: 0, dy: 1 }, { dx: 1, dy: 0 }, { dx: -1, dy: 2 } ] (Array.replicate 256 [ 0.25, 0.5, 0.25 ]) of
        Left problem -> fail problem
        Right table -> do
          let compiled = compileWeightsByTone table :: CompiledKernel Number
          map (map _.dy) (Array.cons compiled.currentOffsets compiled.futureLayers) `shouldEqual` [ [ 0 ], [ 1 ], [ 2 ] ]
          compiled.maxDepth `shouldEqual` 2
          compiled.needsTone `shouldEqual` true
