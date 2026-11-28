-- | The compiled form of a kernel, built once per image so the per-pixel
-- | step doesn't filter the kernel again for every pixel (PureScript
-- | shares nothing automatically). Internal: may change without notice.
module Puregrain.Internal.Kernel
  ( CompiledOffset
  , CompiledKernel
  , compileKernel
  , fixed
  , paddingFor
  , skipFor
  ) where

import Prelude

import Data.Array as Array
import Puregrain.Internal.Util (safeRange)
import Puregrain.Kernel (Kernel, Offset, offsets)
import Puregrain.Pixel (class Scalable, scale)

-- | One neighbour of a compiled kernel: where its share of the error goes
-- | (`dx`, `dy`, as in `Offset`), and the weights it gets, one per channel,
-- | as a function of the pixel's tone. A kernel's weights don't depend on
-- | the tone (`fixed`); a method by tone's do. The positions stay plain
-- | data, so a tone can change how much error a neighbour gets, never
-- | where it goes.
type CompiledOffset a =
  { dx :: Int
  , dy :: Int
  , weightFor :: a -> a
  }

-- | Precomputed per kernel: the offsets in the current row, the offsets
-- | of each later row grouped by `dy` (layer i holds those with
-- | `dy == i + 1`), and the deepest `dy`. Built once by `compileKernel`,
-- | then passed on as plain data through the row and step code.
type CompiledKernel a =
  { currentOffsets :: Array (CompiledOffset a)
  , futureLayers   :: Array (Array (CompiledOffset a))
  , maxDepth       :: Int
  }

-- | An offset whose weight is the same for every tone and channel: the
-- | weight's pixel, (w, w, w), is built once. The step multiplies it by the
-- | error, channel by channel, which gives the same numbers as
-- | `scale w error`: w × 1 is w, and the products are the same.
fixed :: forall a. Semiring a => Scalable a => Offset -> CompiledOffset a
fixed { dx, dy, weight } = { dx, dy, weightFor: const (scale weight one) }

compileKernel :: forall a. Semiring a => Scalable a => Kernel -> CompiledKernel a
compileKernel kernel =
  { currentOffsets: currentOffsets list
  , futureLayers:   layeredFutureOffsets list
  , maxDepth:       maxDepth list
  }
  where
    list = map fixed (offsets kernel)

currentOffsets :: forall a. Array (CompiledOffset a) -> Array (CompiledOffset a)
currentOffsets = Array.filter (\o -> o.dy == 0)

-- | The offsets of one later row (`dy > 0`).
offsetsForDy :: forall a. Array (CompiledOffset a) -> Int -> Array (CompiledOffset a)
offsetsForDy list dy = Array.filter (\o -> o.dy == dy) list

-- | The offsets of every later row, grouped by `dy` from 1 to `maxDepth`:
-- | layer i (counted from 0) holds the offsets with `dy == i + 1`.
layeredFutureOffsets :: forall a. Array (CompiledOffset a) -> Array (Array (CompiledOffset a))
layeredFutureOffsets list = map (offsetsForDy list) (safeRange 1 (maxDepth list))

-- | The zeros a queue starts with: one per column its error skips to the
-- | right. For any offset with a `dx`, compiled or not.
paddingFor :: forall r. { dx :: Int | r } -> Int
paddingFor o = max 0 o.dx

-- | The entries a finished queue drops at its front: one per column its
-- | error went past the left edge.
skipFor :: forall r. { dx :: Int | r } -> Int
skipFor o = max 0 (negate o.dx)

maxDepth :: forall a. Array (CompiledOffset a) -> Int
maxDepth list =
  Array.foldl (\acc o -> max acc o.dy) 0 list
