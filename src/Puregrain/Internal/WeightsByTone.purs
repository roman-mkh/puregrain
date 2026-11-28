-- | Weights by tone: a fixed set of neighbours whose weights depend on the
-- | pixel's tone, one table of 256 weights per neighbour. The general form
-- | of Ostromoukhov's method (`Puregrain.Internal.Ostromoukhov`), so that
-- | nothing in the diffusion core knows a method's name, and its engine
-- | can be checked on random tables. Internal: may change without notice.
module Puregrain.Internal.WeightsByTone
  ( WeightsByTone
  , fromRows
  , columns
  , compileWeightsByTone
  ) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Number (isFinite)
import Partial.Unsafe (unsafePartial)
import Puregrain.Internal.Kernel (CompiledKernel, byTone, compileOffsets)
import Puregrain.Kernel (fromOffsets)
import Puregrain.Pixel (class MapChannels)

-- | The neighbours, each with its column: the weight it gets for each
-- | tone, 0 to 255. One column per neighbour, not a row of weights per
-- | tone, so that the shape is fixed by construction: a tone changes how
-- | much error a neighbour gets, never which neighbours get it.
newtype WeightsByTone = WeightsByTone (Array { dx :: Int, dy :: Int, column :: Array Number })

-- | A table by tone from its rows, as tables are printed: row i holds the
-- | weights for tone i, one per neighbour, in the neighbours' order.
-- |
-- | - `Array { dx :: Int, dy :: Int }`: the neighbours, under the rules
-- |   of `Puregrain.Kernel.fromOffsets`: each points forward, none twice.
-- | - `Array (Array Number)`: exactly 256 rows, each with one finite
-- |   weight per neighbour.
-- |
-- | `Left` names the first rule broken.
fromRows :: Array { dx :: Int, dy :: Int } -> Array (Array Number) -> Either String WeightsByTone
fromRows neighbours rows =
  case fromOffsets (map (\n -> { dx: n.dx, dy: n.dy, weight: 0.0 }) neighbours) of
    Left problem -> Left problem
    Right _
      | Array.length rows /= 256 ->
          Left ("a table by tone has " <> show (Array.length rows) <> " rows; it needs one per tone, 256")
      | otherwise -> case Array.findMap identity (Array.mapWithIndex rowProblem rows) of
          Just problem -> Left problem
          Nothing -> Right (WeightsByTone (Array.mapWithIndex withColumn neighbours))
  where
  count = Array.length neighbours

  rowProblem i row
    | Array.length row /= count =
        Just ("row " <> show i <> " has " <> show (Array.length row) <> " weights; it needs one per neighbour, " <> show count)
    | not (Array.all isFinite row) =
        Just ("row " <> show i <> " has a weight that isn't a finite number")
    | otherwise = Nothing

  -- neighbour k's column: the k-th weight of every row (each row checked
  -- to have `count` weights)
  withColumn k n = { dx: n.dx, dy: n.dy, column: map (\row -> unsafePartial (Array.unsafeIndex row k)) rows }

-- | The neighbours and their columns, as built.
columns :: WeightsByTone -> Array { dx :: Int, dy :: Int, column :: Array Number }
columns (WeightsByTone list) = list

-- | The table compiled for a pixel type: each neighbour looks its weight
-- | up in its column by the tone, channel by channel.
compileWeightsByTone :: forall a. MapChannels a => WeightsByTone -> CompiledKernel a
compileWeightsByTone (WeightsByTone list) =
  compileOffsets true (map (\n -> byTone n.dx n.dy n.column) list)
