-- | Preparing a picture before it's dithered (decisions 22 and 27 in
-- | web/ROADMAP.md): its transparent parts put onto a background color,
-- | and, for a machine's screen, the picture fitted to the screen. Our own
-- | code, not the browser's compositing or scaling, so the result is the
-- | same in every browser and the CLI's: the rules are the library's
-- | (`Puregrain.Preprocess`, which the CLI runs), the loops over a whole
-- | picture here, in `Prepare.js`, for speed and memory (a picture stays
-- | one byte array); `PrepareSpec` pins them to the library byte for
-- | byte. With a gamma other than off, both mix in the curve's light
-- | (linear light's decision 6, root CLAUDE.md), with `LightTables`.
module Puregrain.Web.Prepare
  ( Background
  , white
  , backgroundHex
  , backgroundFromHex
  , LightTables
  , lightTables
  , byteOfLight
  , Placement
  , screenToFit
  , isScaledDown
  , isCropped
  , leavesBackground
  , backgroundShows
  , hasTransparency
  , flatten
  , fitOnto
  ) where

import Prelude

import Data.ArrayBuffer.Types (Uint8ClampedArray)
import Data.Array ((..))
import Data.Int (fromStringAs, hexadecimal, toNumber, toStringAs)
import Data.Maybe (Maybe(..), maybe)
import Data.String.CodeUnits as CodeUnits
import Data.String.Common (joinWith, toLower)
import Data.Traversable (traverse)
import Effect (Effect)
import Puregrain.Gamma (toLight)
import Puregrain.Preprocess (placement)
import Puregrain.Web.Dither (gammaOf)
import Puregrain.Web.Settings (GammaName(..), Target(..), screenSizeOf)

-- | A background color, each channel 0 to 255.
type Background = { r :: Int, g :: Int, b :: Int }

white :: Background
white = { r: 255, g: 255, b: 255 }

-- | As six hex digits, `ffffff` (a color input's value without its `#`,
-- | and the part of a download's name).
backgroundHex :: Background -> String
backgroundHex c = joinWith "" (map two [ c.r, c.g, c.b ])
  where
  two v = let s = toStringAs hexadecimal v in if v < 16 then "0" <> s else s

-- | From `#rrggbb` or `rrggbb`, as a color input gives it.
backgroundFromHex :: String -> Maybe Background
backgroundFromHex s = do
  let digits = toLower (if CodeUnits.take 1 s == "#" then CodeUnits.drop 1 s else s)
  if CodeUnits.length digits /= 6 then Nothing
  else do
    channels <- traverse (\i -> fromStringAs hexadecimal (CodeUnits.slice i (i + 2) digits)) [ 0, 2, 4 ]
    case channels of
      [ r, g, b ] -> Just { r, g, b }
      _ -> Nothing

-- | A curve's light, for preparing a picture in it: `light`, each byte's
-- | light (0 to 255), and `cuts`, the light of each half-step between two
-- | bytes, b + 0.5 for b = 0 to 254, where a mixed light goes from one byte
-- | to the next.
type LightTables = { light :: Array Number, cuts :: Array Number }

-- | The tables for a gamma, by the library's `toLight`; `Nothing` for off,
-- | which mixes the stored values as they are.
lightTables :: GammaName -> Maybe LightTables
lightTables = case _ of
  GammaOff -> Nothing
  name ->
    let
      gamma = gammaOf name
    in
      Just { light: map (\b -> toLight gamma (toNumber b)) (0 .. 255), cuts: map (\b -> toLight gamma (toNumber b + 0.5)) (0 .. 254) }

-- | A light back to a byte: the one whose half-steps enclose it, the count
-- | of cuts at or below it. The nearest byte on stored values, as
-- | `Math.round` gives it, a half-step going up; each byte's own light
-- | gives that byte. The loops' own function, in `Prepare.js`, so that
-- | its tests test theirs (a light exactly at a half-step never came up in
-- | the whole pictures, so a copy here left the loops' unchecked there).
byteOfLight :: LightTables -> Number -> Int
byteOfLight t = byteOfLightImpl t.cuts

foreign import byteOfLightImpl :: Array Number -> Number -> Int

-- | The screen to fit a picture to: a machine's, when fitting is asked
-- | for and the picture isn't the screen's size (decision 22). Only a
-- | machine has a screen.
screenToFit :: Target -> Boolean -> { width :: Int, height :: Int } -> Maybe { width :: Int, height :: Int }
screenToFit target fit picture = case target of
  Machine machine | fit && screenSizeOf machine /= picture -> Just (screenSizeOf machine)
  _ -> Nothing

-- | Where a picture goes on a screen (the library's `placement`, by the
-- | rule of decision 22): its size after scaling, and its left and top
-- | edges on the screen, negative where it's cropped.
type Placement = { width :: Int, height :: Int, left :: Int, top :: Int }

isScaledDown :: { width :: Int, height :: Int } -> Placement -> Boolean
isScaledDown picture p = p.width < picture.width

isCropped :: { width :: Int, height :: Int } -> Placement -> Boolean
isCropped screen p = p.width > screen.width || p.height > screen.height

-- | Whether the background shows around the picture on the screen.
leavesBackground :: { width :: Int, height :: Int } -> Placement -> Boolean
leavesBackground screen p = p.width < screen.width || p.height < screen.height

-- | Whether the background shows in the result (decision 27): under a
-- | picture's transparent parts, or around a fitted picture that doesn't
-- | fill the screen.
backgroundShows :: Boolean -> Maybe { screen :: { width :: Int, height :: Int }, placement :: Placement } -> Boolean
backgroundShows transparent fitted = transparent || maybe false (\f -> leavesBackground f.screen f.placement) fitted

-- | Whether any pixel of the RGBA bytes isn't fully opaque.
foreign import hasTransparency :: Uint8ClampedArray -> Effect Boolean

foreign import flattenImpl :: Uint8ClampedArray -> Int -> Int -> Int -> Effect Uint8ClampedArray
foreign import flattenLightImpl :: Uint8ClampedArray -> Array Number -> Array Number -> Int -> Int -> Int -> Effect Uint8ClampedArray

-- | The RGBA bytes put onto the background, as the library's `flatten`
-- | puts each pixel: new bytes, every pixel opaque.
flatten :: Maybe LightTables -> Uint8ClampedArray -> Background -> Effect Uint8ClampedArray
flatten tables pixels c = case tables of
  Nothing -> flattenImpl pixels c.r c.g c.b
  Just t -> flattenLightImpl pixels t.light t.cuts c.r c.g c.b

foreign import fitImpl
  :: Uint8ClampedArray -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> Effect Uint8ClampedArray

foreign import fitLightImpl
  :: Uint8ClampedArray -> Array Number -> Array Number -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> Effect Uint8ClampedArray

-- | The opaque picture (`picture`'s size) fitted to the screen, as the
-- | library's `fit` fits it: new bytes of the screen's size, the
-- | background where the picture doesn't reach, by area averaging with
-- | whole-number weights; with tables, in light, summed in the library's
-- | order, the mean back to a byte with `byteOfLight`.
fitOnto
  :: Maybe LightTables
  -> Uint8ClampedArray
  -> { width :: Int, height :: Int }
  -> { width :: Int, height :: Int }
  -> Background
  -> Effect Uint8ClampedArray
fitOnto tables pixels picture screen c = case tables of
  Nothing -> fitImpl pixels picture.width picture.height screen.width screen.height p.width p.height p.left p.top c.r c.g c.b
  Just t -> fitLightImpl pixels t.light t.cuts picture.width picture.height screen.width screen.height p.width p.height p.left p.top c.r c.g c.b
  where
  p = placement screen picture
