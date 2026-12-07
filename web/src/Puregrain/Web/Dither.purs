-- | The settings as library values, as the CLI builds them from its
-- | options. A picture turns gray by the library's `toGray`, as in the
-- | CLI, so both clients turn it gray alike; `isNeutral` and `toNeutral`
-- | are the CLI's too. The machines' modules aren't in the `Puregrain`
-- | facade, so they're imported directly, as the CLI does.
module Puregrain.Web.Dither
  ( Pipeline(..)
  , pipelineFor
  , paramsOf
  , diffusionOf
  , paletteOf
  , zxModeOf
  , screenBackgroundColors
  , gammaOf
  , isNeutral
  , toNeutral
  ) where

import Prelude

import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Int (toNumber)
import Data.Maybe (Maybe(..), maybe)
import Partial.Unsafe (unsafeCrashWith)
import Puregrain (Diffusion, DitherParams, Gamma, Quantize, RGB(..), ThresholdMap, ansi16, ansi256, atkinson, bayer, blackWhite, burkes, c64, cga16, defaults, evenRamp, fan, floydSteinberg, gamma1p2, gamma1p5, gamma1p8, gammaOff, gammaSrgb, fixedKernel, jarvisJudiceNinke, msx1, nearestColor, nearestLevel, noDiffusion, ordered, ostromoukhov, perChannel, shiauFan, shiauFan2, sierra2, sierra3, sierraLite, stucki, raster, serpentine, threshold, toGray, websafe216, withDiffusion, withGamma, withScan, zhouFang, zxSpectrum)
import Puregrain.Cells (CellMode, CellQuantizer, nearestInCell, orderedInCell)
import Puregrain.Machine.ZxSpectrum as Zx
import Puregrain.Web.Settings (Colors(..), GammaName(..), KernelName(..), MachineName(..), MachinePaletteName(..), PaletteName(..), Settings, Target(..))

-- | Dither in one gray channel, in RGB, or to a machine's screen (RGB,
-- | cell by cell, with the machine's palette and background and a rule
-- | inside the cells).
data Pipeline
  = Gray (Quantize Number)
  | Color (Quantize RGB)
  | Screen { machine :: MachineName, palette :: MachinePaletteName, background :: Int, rule :: CellQuantizer }

-- | The quantizer for the settings, as the CLI chooses it: a threshold
-- | always on gray; levels, with or without a Bayer map, on gray for a
-- | gray picture and per channel otherwise; a palette always on RGB; a
-- | machine's colors on RGB too, with the nearer of each cell's colors,
-- | or with a Bayer map ordered dithering inside the cells.
-- | `grayPicture` is true for an all-neutral picture, or when the settings
-- | turn it gray. `Nothing` for the original: nothing to dither.
pipelineFor :: Settings -> Boolean -> Maybe Pipeline
pipelineFor s grayPicture = case s.colors of
  Original -> Nothing
  Threshold t -> Just (Gray (threshold (toNumber t)))
  Levels n ->
    let
      scalar = case s.bayer of
        Nothing -> nearestLevel (evenRamp n)
        Just side -> ordered (bayerOf side) (evenRamp n)
    in
      Just (if grayPicture then Gray scalar else Color (perChannel scalar))
  Palette p -> Just (Color (nearestColor (paletteOf p)))
  MachineColors palette -> case s.target of
    Machine machine -> Just (Screen { machine, palette, background: s.screenBackground, rule: maybe nearestInCell (orderedInCell <<< bayerOf) s.bayer })
    -- The settings' rules rule these colors out for any screen.
    AnyScreen -> Nothing

-- | The library's settings for the lab's: the kernel and the gamma, as
-- | the CLI's `paramsOf` builds them from its options: the kernel, the
-- | gamma and the scan.
paramsOf :: forall r. { kernel :: KernelName, gamma :: GammaName, serpentine :: Boolean | r } -> DitherParams
paramsOf s =
  defaults
    # withDiffusion (diffusionOf s.kernel)
    # withGamma (gammaOf s.gamma)
    # withScan (if s.serpentine then serpentine else raster)

-- | The library's diffusion for a kernel's name, as the CLI's
-- | `diffusionOf`: a kernel, or a method by tone (Ostromoukhov's,
-- | Zhou-Fang's).
diffusionOf :: KernelName -> Diffusion
diffusionOf = case _ of
  NoDiffusion -> fixedKernel noDiffusion
  FloydSteinberg -> fixedKernel floydSteinberg
  Atkinson -> fixedKernel atkinson
  JarvisJudiceNinke -> fixedKernel jarvisJudiceNinke
  Stucki -> fixedKernel stucki
  Burkes -> fixedKernel burkes
  Sierra3 -> fixedKernel sierra3
  Sierra2 -> fixedKernel sierra2
  SierraLite -> fixedKernel sierraLite
  Fan -> fixedKernel fan
  ShiauFan -> fixedKernel shiauFan
  ShiauFan2 -> fixedKernel shiauFan2
  Ostromoukhov -> ostromoukhov
  ZhouFang -> zhouFang

paletteOf :: PaletteName -> NonEmptyArray RGB
paletteOf = case _ of
  BlackWhite -> blackWhite
  Websafe216 -> websafe216
  Cga16 -> cga16
  Ansi16 -> ansi16
  Ansi256 -> ansi256
  C64 -> c64
  Msx1 -> msx1
  ZxSpectrum -> zxSpectrum

-- | The ZX Spectrum's screen mode with these of its colors.
zxModeOf :: MachinePaletteName -> CellMode Zx.Attribute
zxModeOf = case _ of
  FullPalette -> Zx.screen
  NormalPalette -> Zx.normalScreen
  BrightPalette -> Zx.brightScreen

-- | The colors a machine's screen may have as its background, by color
-- | code, as `screenBackgroundsOf` names them: the C64's, for its
-- | multicolor screen, the `c64` preset's, which the library's machine
-- | module takes them from; none for a screen without a background.
screenBackgroundColors :: MachineName -> Array RGB
screenBackgroundColors = case _ of
  C64MulticolorScreen -> NEA.toArray c64
  ZxSpectrumScreen -> []
  C64HiresScreen -> []
  Msx1Screen2 -> []

-- | The settings offer only powers of 2, for which `bayer` always has a
-- | map.
bayerOf :: Int -> ThresholdMap
bayerOf side = case bayer side of
  Just m -> m
  Nothing -> unsafeCrashWith ("Puregrain.Web.Dither.bayerOf: no Bayer map of side " <> show side)

gammaOf :: GammaName -> Gamma
gammaOf = case _ of
  GammaOff -> gammaOff
  Gamma1p2 -> gamma1p2
  Gamma1p5 -> gamma1p5
  Gamma1p8 -> gamma1p8
  GammaSrgb -> gammaSrgb

isNeutral :: RGB -> Boolean
isNeutral (RGB p) = p.r == p.g && p.g == p.b

-- | A neutral pixel at the color's gray, by the gamma, as the CLI's
-- | `toNeutral`: luma on the stored values with `gammaOff`, else the
-- | gray with the color's light; a neutral pixel stays exactly as it is.
toNeutral :: Gamma -> RGB -> RGB
toNeutral gamma px = let v = toGray gamma px in RGB { r: v, g: v, b: v }
