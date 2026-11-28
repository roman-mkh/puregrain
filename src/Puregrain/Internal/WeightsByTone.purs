-- | Weights by tone: a fixed set of neighbours whose weights depend on the
-- | pixel's tone, one table of 256 weights per neighbour. The general form
-- | of Ostromoukhov's method (`Puregrain.Internal.Ostromoukhov`), so that
-- | nothing in the diffusion core knows a method's name, and its engine
-- | can be checked on random tables. Internal: may change without notice.
module Puregrain.Internal.WeightsByTone
  ( WeightsByTone
  , fromRows
  , withStrength
  , columns
  , strength
  , compileWeightsByTone
  ) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Number (isFinite)
import Partial.Unsafe (unsafePartial)
import Data.Int (round, toNumber)
import Puregrain.Internal.Kernel (CompiledKernel, byTone, compileOffsets)
import Puregrain.Internal.Noise (noise)
import Puregrain.Kernel (fromOffsets)
import Puregrain.Pixel (class MapChannels, mapChannels)

-- | The neighbours, each with its column: the weight it gets for each
-- | tone, 0 to 255. One column per neighbour, not a row of weights per
-- | tone, so that the shape is fixed by construction: a tone changes how
-- | much error a neighbour gets, never which neighbours get it.
-- |
-- | And the threshold's modulation strength by tone, 0 to 1, for a method
-- | that modulates its threshold (Zhou–Fang's): 0 everywhere for the
-- | others.
newtype WeightsByTone = WeightsByTone
  { neighbours :: Array { dx :: Int, dy :: Int, column :: Array Number }
  , strength :: Array Number
  }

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
          Nothing -> Right (WeightsByTone { neighbours: Array.mapWithIndex withColumn neighbours, strength: Array.replicate 256 0.0 })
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

-- | The table with a threshold's modulation strength by tone: Zhou and
-- | Fang's m(i), which raises the threshold by `noise × m(tone) / 255` of
-- | the interval between the two levels around the value (the noise from 0
-- | to 127), so below one half.
-- |
-- | - `Array Number`: exactly 256 strengths, one per tone, each from 0 to 1.
-- | - `WeightsByTone`: the table.
-- |
-- | `Left` names the first rule broken.
withStrength :: Array Number -> WeightsByTone -> Either String WeightsByTone
withStrength m (WeightsByTone t)
  | Array.length m /= 256 = Left ("a strength by tone has " <> show (Array.length m) <> " values; it needs one per tone, 256")
  | otherwise = case Array.findIndex (\s -> not (isFinite s && s >= 0.0 && s <= 1.0)) m of
      Just i -> Left ("the strength for tone " <> show i <> " isn't a number from 0 to 1")
      Nothing -> Right (WeightsByTone t { strength = m })

-- | The neighbours and their columns, as built.
columns :: WeightsByTone -> Array { dx :: Int, dy :: Int, column :: Array Number }
columns (WeightsByTone t) = t.neighbours

-- | The threshold's modulation strength by tone, as built.
strength :: WeightsByTone -> Array Number
strength (WeightsByTone t) = t.strength

-- | The table compiled for a pixel type: each neighbour looks its weight
-- | up in its column by the tone, channel by channel; and, where the
-- | strength isn't 0 everywhere, the threshold's raise for each pixel: the
-- | position's noise times each channel's strength, by its own tone, / 255.
compileWeightsByTone :: forall a. MapChannels a => WeightsByTone -> CompiledKernel a
compileWeightsByTone (WeightsByTone t) =
  (compileOffsets true (map (\n -> byTone n.dx n.dy n.column) t.neighbours))
    { thresholdRaise = if Array.all (_ == 0.0) t.strength then Nothing else Just raise }
  where
  strengthAt tone = unsafePartial (Array.unsafeIndex t.strength (clamp 0 255 (round tone)))
  raise position tone =
    let r = toNumber (noise position.x position.y)
    in mapChannels (\toneOfChannel -> r * strengthAt toneOfChannel / 255.0) tone
