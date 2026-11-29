-- | Pixel types: a single gray channel (`Gray`, a plain `Number`), `RGB`
-- | and `RGBA`, with channel values on the 0–255 scale by convention.
-- |
-- | Error diffusion adds and subtracts error, so a pixel type must be a
-- | `Ring`, and `Scalable` by the kernel's `Number` weights. `MapChannels`
-- | lets a one-channel quantizer work on every channel of a pixel (see
-- | `Puregrain.Quantize.perChannel`), and `ColorChannels` lets a pixel be
-- | converted to light and back, alpha excepted (see `Puregrain.Gamma`).
module Puregrain.Pixel
  ( Gray
  , RGB(..)
  , RGBA(..)
  , class Scalable
  , scale
  , class MapChannels
  , mapChannels
  , zipChannels
  , class ColorChannels
  , mapColorChannels
  ) where

import Prelude

-- | A gray pixel: one channel, a plain `Number`, from 0 (black) to 255
-- | (white) by convention.
type Gray = Number

-- | A pixel type that error diffusion can scale by a kernel's weights.
-- | With `Ring`, for adding and subtracting error, it's what `ditherImage`
-- | needs from a pixel type.
class Ring a <= Scalable a where
  -- | Multiplies every channel by a weight.
  -- |
  -- | - `Number`: the weight, a kernel's share of the error.
  -- | - `a`: the pixel.
  -- Kernel weights are a `Number` however many channels `a` has, hence
  -- not `a -> a -> a`: a separate operation from `Ring`'s own `mul`.
  scale :: Number -> a -> a

instance Scalable Number where
  scale w x = w * x

-- | A color pixel: red, green and blue, each from 0 to 255 by convention.
-- | Adds, subtracts and scales channel by channel, as error diffusion
-- | needs.
newtype RGB = RGB { r :: Number, g :: Number, b :: Number }

-- | Compared and shown like the record inside.
derive newtype instance Eq RGB
derive newtype instance Show RGB

-- | Channel by channel, `mul` and `one` too: error diffusion multiplies
-- | each channel's error by its weight.
instance Semiring RGB where
  add (RGB a) (RGB b) = RGB { r: a.r + b.r, g: a.g + b.g, b: a.b + b.b }
  zero = RGB { r: 0.0, g: 0.0, b: 0.0 }
  mul (RGB a) (RGB b) = RGB { r: a.r * b.r, g: a.g * b.g, b: a.b * b.b }
  one = RGB { r: 1.0, g: 1.0, b: 1.0 }

instance Ring RGB where
  sub (RGB a) (RGB b) = RGB { r: a.r - b.r, g: a.g - b.g, b: a.b - b.b }

instance Scalable RGB where
  scale w (RGB p) = RGB { r: w * p.r, g: w * p.g, b: w * p.b }

-- | A color pixel with alpha: as `RGB`, plus `a`, which error diffusion
-- | treats like the other channels.
newtype RGBA = RGBA { r :: Number, g :: Number, b :: Number, a :: Number }

instance Semiring RGBA where
  add (RGBA x) (RGBA y) = RGBA { r: x.r + y.r, g: x.g + y.g, b: x.b + y.b, a: x.a + y.a }
  zero = RGBA { r: 0.0, g: 0.0, b: 0.0, a: 0.0 }
  mul (RGBA x) (RGBA y) = RGBA { r: x.r * y.r, g: x.g * y.g, b: x.b * y.b, a: x.a * y.a }
  one = RGBA { r: 1.0, g: 1.0, b: 1.0, a: 1.0 }

instance Ring RGBA where
  sub (RGBA x) (RGBA y) = RGBA { r: x.r - y.r, g: x.g - y.g, b: x.b - y.b, a: x.a - y.a }

instance Scalable RGBA where
  scale w (RGBA p) = RGBA { r: w * p.r, g: w * p.g, b: w * p.b, a: w * p.a }

-- | A pixel type whose channels can be mapped one by one: what
-- | `Puregrain.Quantize.perChannel` needs to run a one-channel quantizer
-- | on every channel, and what weights by tone (`Puregrain.Dither.ostromoukhov`)
-- | need to look each channel's weight up by its own tone. Laws, as for
-- | any functor-like mapping, and for `zipChannels` channel by channel:
-- |
-- | ```purescript
-- | mapChannels identity == identity
-- | mapChannels (f <<< g) == mapChannels f <<< mapChannels g
-- | zipChannels (\x _ -> x) p q == p
-- | zipChannels (\_ y -> y) p q == q
-- | mapChannels f (zipChannels g p q) == zipChannels (\x y -> f (g x y)) p q
-- | ```
-- Separate from `Scalable`, although `scale w == mapChannels (w * _)` for
-- every instance here: `Scalable` is what the diffusion core needs,
-- `MapChannels` only what building quantizers needs. Folding one into
-- the other later is easy if the split doesn't earn its keep.
class MapChannels a where
  -- | Applies the function to every channel, independently.
  -- |
  -- | - `Number -> Number`: the function for one channel.
  -- | - `a`: the pixel.
  mapChannels :: (Number -> Number) -> a -> a
  -- | Combines two pixels channel by channel: red with red, green with
  -- | green, and so on.
  -- |
  -- | - `Number -> Number -> Number`: the function for one channel, from
  -- |   the first pixel's value and the second's.
  -- | - `a`, `a`: the two pixels.
  zipChannels :: (Number -> Number -> Number) -> a -> a -> a

-- | A gray pixel is its one channel: `perChannel` on `Number` is the
-- | quantizer itself.
instance MapChannels Number where
  mapChannels f x = f x
  zipChannels f x y = f x y

instance MapChannels RGB where
  mapChannels f (RGB p) = RGB { r: f p.r, g: f p.g, b: f p.b }
  zipChannels f (RGB p) (RGB q) = RGB { r: f p.r q.r, g: f p.g q.g, b: f p.b q.b }

-- | Alpha too, like the other channels, as in the `Ring` and `Scalable`
-- | instances.
instance MapChannels RGBA where
  mapChannels f (RGBA p) = RGBA { r: f p.r, g: f p.g, b: f p.b, a: f p.a }
  zipChannels f (RGBA p) (RGBA q) = RGBA { r: f p.r q.r, g: f p.g q.g, b: f p.b q.b, a: f p.a q.a }

-- | A pixel type whose color channels can be mapped one by one, leaving
-- | any other channel as it is: what converting a pixel between stored
-- | values and light needs (`Puregrain.Gamma.toLight` and `fromLight`),
-- | since alpha isn't on a light curve. Laws, as for `MapChannels`:
-- |
-- | ```purescript
-- | mapColorChannels identity == identity
-- | mapColorChannels (f <<< g) == mapColorChannels f <<< mapColorChannels g
-- | ```
class ColorChannels a where
  -- | Applies the function to every color channel, independently.
  -- |
  -- | - `Number -> Number`: the function for one channel.
  -- | - `a`: the pixel.
  mapColorChannels :: (Number -> Number) -> a -> a

-- | A gray pixel is its one color channel.
instance ColorChannels Number where
  mapColorChannels f x = f x

instance ColorChannels RGB where
  mapColorChannels f (RGB p) = RGB { r: f p.r, g: f p.g, b: f p.b }

-- | Red, green and blue; alpha stays as it is.
instance ColorChannels RGBA where
  mapColorChannels f (RGBA p) = RGBA { r: f p.r, g: f p.g, b: f p.b, a: p.a }
