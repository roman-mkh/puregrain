-- | The Commodore 64's two bitmap screens, for `Puregrain.Cells`: pictures
-- | the C64 could show, and files the C64 shows them from.
-- |
-- | - **Hires** (`hiresScreen`): 320 × 200 pixels in cells of 8 × 8, each
-- |   cell with two of the machine's 16 colors, a foreground and a
-- |   background, chosen freely.
-- | - **Multicolor** (`multicolorScreen`): pixels twice as wide as high,
-- |   160 × 200 of them on the same screen, in cells of 4 × 8, each cell
-- |   with up to four colors: the screen's background, which every cell
-- |   shares, and up to three of its own, chosen freely.
-- |
-- | ```purescript
-- | import Puregrain.Cells (ditherCells, nearestInCell, orderedInCell)
-- | import Puregrain.Machine.C64 as C64
-- |
-- | -- ordered dithering inside the cells, with a threshold map m
-- | { cells, image } = ditherCells noDiffusion (orderedInCell m) C64.hiresScreen picture
-- |
-- | -- error diffusion inside the cells
-- | { cells, image } = ditherCells atkinson nearestInCell C64.multicolorScreen picture
-- | ```
-- |
-- | `cells` holds each cell's colors as the machine's memory needs them
-- | (`HiresCell`, `MulticolorCell`). `toHiresPrg` and `toMulticolorPrg` turn
-- | the whole result into a C64 program that shows it; `toArtStudio` into
-- | an Art Studio picture file, and `toKoala` into a Koala Painter one. The
-- | colors are those of `Puregrain.Palette.Presets.c64`.
module Puregrain.Machine.C64
  ( module Puregrain.Internal.Machine.C64.Hires
  , module Puregrain.Internal.Machine.C64.Multicolor
  ) where

import Puregrain.Internal.Machine.C64.Hires (HiresCell, background, foreground, hiresCells, hiresPalette, hiresScreen, toArtStudio, toHiresPrg)
import Puregrain.Internal.Machine.C64.Multicolor (MulticolorCell, multicolorScreen, multicolorScreenOn, pair00, pair01, pair10, pair11, toKoala, toMulticolorPrg)
