-- | One pixel of the diffusion: add up the error arriving from earlier
-- | pixels, quantize, and send the new error on to the queues.
-- | The queues work in scan order: on a row scanned right to left
-- | (serpentine), an offset's `dx` counts to the left, so the kernel is
-- | mirrored without being touched. Internal: may change without notice.
module Puregrain.Internal.Step
  ( step
  , dequeueAllLayer
  ) where

import Prelude

import Data.Array as Array
import Data.Maybe (Maybe(..))
import Data.Tuple (Tuple(..), fst, snd)
import Partial.Unsafe (unsafeCrashWith)
import Puregrain.Internal.Fifo (class Fifo, dequeue, enqueue)
import Puregrain.Internal.Kernel (CompiledKernel, CompiledOffset)
import Puregrain.Internal.State (RowLayer, RowState)
import Puregrain.Internal.Quantize (CompiledQuantize)

dequeueOne :: forall f a. Fifo f => f a -> Tuple a (f a)
dequeueOne fifo = case dequeue fifo of
  Nothing -> unsafeCrashWith "Puregrain.Internal.Step.dequeueOne: FIFO exhausted - padding/kernel invariant violated"
  Just { head, tail } -> Tuple head tail

dequeueAllLayer :: forall f a. Fifo f => RowLayer f a -> Tuple (Array a) (RowLayer f a)
dequeueAllLayer fifos = Tuple (map fst results) (map snd results)
  where
    results = map dequeueOne fifos

sumErrors :: forall a. Ring a => Array a -> a
sumErrors = Array.foldl (+) zero

-- | An offset's share of the error, sent to its queue: the offset's weights
-- | for the tone, multiplied by the error channel by channel.
enqueueWeighted :: forall f a. Fifo f => Semiring a => a -> a -> CompiledOffset a -> f a -> f a
enqueueWeighted tone err offset fifo = enqueue fifo (offset.weightFor tone * err)

step
  :: forall f a
   . Fifo f
  => Ring a
  => CompiledKernel a
  -> CompiledQuantize a
  -> RowState f a
  -> a
  -> Tuple (RowState f a) a
step compiled quantizer { current, matured, building, x, xStep, y } pixel =
  let
    Tuple currentErrs current' = dequeueAllLayer current

    maturedResults = map dequeueAllLayer matured
    maturedErrs = map fst maturedResults
    matured' = map snd maturedResults

    incomingError :: a
    incomingError =
      sumErrors currentErrs
        + Array.foldl (\acc errs -> acc + sumErrors errs) zero maturedErrs

    corrected = pixel + incomingError
    -- with a threshold's raise (Zhou–Fang), the raised decision; without,
    -- the plain one, exactly as before
    quantized = case compiled.thresholdRaise of
      Nothing -> quantizer.quantize { x, y } corrected
      Just raise -> quantizer.quantizeRaised { x, y } (raise { x, y } tone) corrected
    outErr    = corrected - quantized

    -- The weights' tone: the quantizer's, from the original pixel, for a
    -- method by tone; for a kernel, whose weights ignore it (`fixed`), the
    -- pixel itself, so the tone costs nothing there.
    tone = if compiled.needsTone then quantizer.tone { x, y } pixel else pixel

    current'' = Array.zipWith (enqueueWeighted tone outErr) compiled.currentOffsets current'

    building' = Array.zipWith enqueueLayer compiled.futureLayers building
      where
        enqueueLayer offsets layer = Array.zipWith (enqueueWeighted tone outErr) offsets layer
  in
    Tuple { current: current'', matured: matured', building: building', x: x + xStep, xStep, y } quantized