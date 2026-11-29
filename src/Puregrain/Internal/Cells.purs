-- | `CellPalette`'s inside, and what is measured along it, for
-- | `Puregrain.Cells` and its tests. Internal: may change without notice.
-- | `Puregrain.Cells` re-exports the type, opaquely, with its
-- | constructors.
module Puregrain.Internal.Cells
  ( CellPalette(..)
  , cellShare
  , cellTone
  , raisedInCell
  ) where

import Prelude

import Puregrain.Pixel (RGB(..))

-- | The colors one cell may use: one color, or two that dithering mixes.
-- | Build it with `singleColor` or `colorPair`. The order of two colors
-- | doesn't change which cells choose them, nor what `nearestInCell`
-- | gives; with `orderedInCell` it sets the pattern's direction.
-- (The comment above is what Pursuit shows, through the re-export.)
newtype CellPalette = CellPalette
  { first :: RGB
  , second :: RGB
  -- Precomputed for the score: second − first, and its squared length
  -- (0 for a single color).
  , direction :: { r :: Number, g :: Number, b :: Number }
  , length2 :: Number
  }

-- | A pixel's tone in its cell: how far along the line from the first
-- | color to the second its nearest point lies, from 0 to 1, times 255,
-- | the same in every channel (the cell mixes the two colors as a whole);
-- | 0 for a single color. The direction doesn't matter to a method by
-- | tone: its table is symmetric, so a share and its complement pick the
-- | same row.
-- |
-- | - `CellPalette`: the cell's colors, in light when the dithering has a
-- |   curve.
-- | - `RGB`: the original pixel, in light likewise.
cellTone :: CellPalette -> RGB -> RGB
cellTone palette pixel =
  let t = cellShare palette pixel * 255.0
  in RGB { r: t, g: t, b: t }

-- | How far along the line from the cell's first color to its second the
-- | pixel's nearest point lies, from 0 to 1; 0 for a single color.
cellShare :: CellPalette -> RGB -> Number
cellShare (CellPalette s) (RGB p) = case s.first of
  RGB a ->
    if s.length2 == 0.0 then 0.0
    else clamp 0.0 1.0 (((p.r - a.r) * s.direction.r + (p.g - a.g) * s.direction.g + (p.b - a.b) * s.direction.b) / s.length2)

-- | `nearestInCell`'s decision with its cut raised: the second color where
-- | the pixel's share of the way to it is above one half plus the raise,
-- | else the first; a single color always.
-- |
-- | - `Number`: the raise, a fraction of the way between the two colors.
-- | - `CellPalette`: the cell's colors.
-- | - `RGB`: the corrected value.
raisedInCell :: Number -> CellPalette -> RGB -> RGB
raisedInCell raise palette@(CellPalette s) v =
  if s.length2 == 0.0 then s.first
  else if cellShare palette v > 0.5 + raise then s.second
  else s.first
