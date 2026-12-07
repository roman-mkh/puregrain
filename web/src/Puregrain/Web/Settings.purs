-- | The dithering settings the page offers, with their rules, as in the
-- | CLI (decisions 7 and 21 in web/ROADMAP.md): the target (any screen,
-- | or a machine's), the colors (for any screen a gray threshold, levels
-- | or a palette; for a machine, its own colors) and the method (a
-- | kernel, a Bayer map, or both; serpentine scanning with a kernel).
-- | Pure, so the page and the worker share it, and specs test it.
module Puregrain.Web.Settings
  ( KernelName(..)
  , PaletteName(..)
  , MachineName(..)
  , MachinePaletteName(..)
  , GammaName(..)
  , Target(..)
  , Colors(..)
  , Settings
  , initial
  , allKernels
  , kernelMenu
  , allPalettes
  , allMachines
  , machinePalettesOf
  , screenBackgroundsOf
  , screenBackgroundId
  , allGammas
  , bayerSides
  , kernelId
  , paletteId
  , machineId
  , machinePaletteId
  , gammaId
  , screenSizeOf
  , isOriginal
  , colorsAllowed
  , bayerAllowed
  , bayerTakesColors
  , flatCells
  , serpentineAllowed
  , serpentineFixed
  , scansSerpentine
  , gammaActs
  , chooseTarget
  , chooseColors
  , chooseKernel
  , chooseSerpentine
  , chooseBayer
  , chooseGray
  , chooseGamma
  , chooseScreenBackground
  , SettingsMessage
  , toMessage
  , fromMessage
  ) where

import Prelude

import Data.Array as Array
import Data.Generic.Rep (class Generic)
import Data.Maybe (Maybe(..), fromMaybe, maybe)
import Data.Show.Generic (genericShow)

-- | The kernels, as the CLI calls them. A table of the web package's own:
-- | after v1, with two clients side by side, it's decided whether the
-- | library should offer one (decision 12).
data KernelName
  = NoDiffusion
  | FloydSteinberg
  | Atkinson
  | JarvisJudiceNinke
  | Stucki
  | Burkes
  | Sierra3
  | Sierra2
  | SierraLite
  | Fan
  | ShiauFan
  | ShiauFan2
  | Ostromoukhov
  | ZhouFang

derive instance Eq KernelName
derive instance Generic KernelName _
instance Show KernelName where
  show = genericShow

-- | The palettes, as the CLI calls them.
data PaletteName = BlackWhite | Websafe216 | Cga16 | Ansi16 | Ansi256 | C64 | ZxSpectrum | Msx1

derive instance Eq PaletteName
derive instance Generic PaletteName _
instance Show PaletteName where
  show = genericShow

-- | The machines, as the CLI calls them, named for their screens:
-- | `ZxSpectrum`, `C64` and `Msx1` are the palettes.
data MachineName = ZxSpectrumScreen | C64HiresScreen | C64MulticolorScreen | Msx1Screen2

derive instance Eq MachineName
derive instance Generic MachineName _
instance Show MachineName where
  show = genericShow

-- | Which of a machine's colors its cells may use, in the Spectrum's own
-- | terms, as the CLI's `--machine-palette`: all of them, the normal ones
-- | or the bright ones.
data MachinePaletteName = FullPalette | NormalPalette | BrightPalette

derive instance Eq MachinePaletteName
derive instance Generic MachinePaletteName _
instance Show MachinePaletteName where
  show = genericShow

-- | What the picture is made for: any screen, or a machine's, with that
-- | machine's colors in cells.
-- | How the stored values turn into light, which the dithering then
-- | keeps: the CLI's `--gamma`, the library's five presets.
data GammaName = GammaOff | Gamma1p2 | Gamma1p5 | Gamma1p8 | GammaSrgb

derive instance Eq GammaName
derive instance Generic GammaName _
instance Show GammaName where
  show = genericShow

data Target = AnyScreen | Machine MachineName

derive instance Eq Target
derive instance Generic Target _
instance Show Target where
  show = genericShow

-- | The colors: none (the picture as it is), and then, for any screen, a
-- | gray threshold (0 to 255), levels per channel (2 to 256; gray for a
-- | gray picture) or a palette, or, for a machine, one of its palettes.
data Colors
  = Original
  | Threshold Int
  | Levels Int
  | Palette PaletteName
  | MachineColors MachinePaletteName

derive instance Eq Colors
derive instance Generic Colors _
instance Show Colors where
  show = genericShow

-- | `serpentine` scans every other row right to left, like the CLI's
-- | `--serpentine`, and is on only where it acts (`serpentineAllowed`);
-- | `bayer` is the side of the Bayer map, `Nothing` for none; `gray`
-- | turns the picture gray first, like the CLI's `--gray`; `gamma` is
-- | the CLI's `--gamma`; `screenBackground` is the color code of the
-- | screen's background, for a machine whose screen has one (the C64's
-- | multicolor screen), the CLI's `--machine-background`: kept when the
-- | target changes, like the fit, and used only where the screen has one
-- | (`screenBackgroundsOf`).
type Settings = { target :: Target, colors :: Colors, kernel :: KernelName, serpentine :: Boolean, bayer :: Maybe Int, gray :: Boolean, gamma :: GammaName, screenBackground :: Int }

-- | Every setting at "none", for any screen: the page shows the original
-- | (decision 16). The screen's background is the CLI's default, black (0).
initial :: Settings
initial = { target: AnyScreen, colors: Original, kernel: NoDiffusion, serpentine: false, bayer: Nothing, gray: false, gamma: GammaOff, screenBackground: 0 }

-- | Every kernel, in the CLI's order with None first (v2.2 in
-- | ROADMAP.md).
allKernels :: Array KernelName
allKernels =
  [ NoDiffusion, FloydSteinberg, Atkinson, JarvisJudiceNinke, Stucki, Burkes, Sierra3, Sierra2, SierraLite, Fan, ShiauFan, ShiauFan2, Ostromoukhov, ZhouFang ]

-- | The kernel menu (the user's choice, 2026-11-15; ROADMAP.md, "Between
-- | v2 and v3"): None and the three originals first, then the others in
-- | two groups, by the original each derives from, as its sources say
-- | (docs/error-diffusion.md), and the methods whose weights depend on
-- | the pixel's tone, "Weights by tone" (v2.7, decision 38; Zhou-Fang
-- | since v2.8, decision 39). Every kernel
-- | once.
kernelMenu
  :: { main :: Array KernelName
     , likeFloydSteinberg :: Array KernelName
     , likeJarvisJudiceNinke :: Array KernelName
     , weightsByTone :: Array KernelName
     }
kernelMenu =
  { main: [ NoDiffusion, FloydSteinberg, Atkinson, JarvisJudiceNinke ]
  , likeFloydSteinberg: [ SierraLite, Fan, ShiauFan, ShiauFan2 ]
  , likeJarvisJudiceNinke: [ Stucki, Burkes, Sierra3, Sierra2 ]
  , weightsByTone: [ Ostromoukhov, ZhouFang ]
  }

allPalettes :: Array PaletteName
allPalettes = [ BlackWhite, Websafe216, Cga16, Ansi16, Ansi256, C64, ZxSpectrum, Msx1 ]

allMachines :: Array MachineName
allMachines = [ ZxSpectrumScreen, C64HiresScreen, C64MulticolorScreen, Msx1Screen2 ]

-- | The palettes a machine offers, the default first, as the CLI's
-- | `machinePalettesOf`.
machinePalettesOf :: MachineName -> Array MachinePaletteName
machinePalettesOf = case _ of
  ZxSpectrumScreen -> [ FullPalette, NormalPalette, BrightPalette ]
  C64HiresScreen -> [ FullPalette ]
  C64MulticolorScreen -> [ FullPalette ]
  Msx1Screen2 -> [ FullPalette ]

-- | The ids of the colors a machine's screen may have as its background,
-- | by color code, the default (code 0) first, as the CLI's
-- | `backgroundNames`: the names `--machine-background` takes, which the
-- | messages to the worker and the downloads' names use too. None for a
-- | screen without a background of its own. No wildcard: a new machine
-- | must say whether it has one.
screenBackgroundsOf :: MachineName -> Array String
screenBackgroundsOf = case _ of
  C64MulticolorScreen ->
    [ "black", "white", "red", "cyan", "purple", "green", "blue", "yellow", "orange", "brown"
    , "light-red", "dark-grey", "grey", "light-green", "light-blue", "light-grey"
    ]
  ZxSpectrumScreen -> []
  C64HiresScreen -> []
  Msx1Screen2 -> []

-- | A background's id by its code, or the code for one without an id.
screenBackgroundId :: MachineName -> Int -> String
screenBackgroundId machine code = fromMaybe (show code) (Array.index (screenBackgroundsOf machine) code)

-- | The Bayer maps offered, by side, as on the command line.
bayerSides :: Array Int
bayerSides = [ 2, 4, 8, 16 ]

-- | The CLI's names, which the messages to the worker and the downloads'
-- | names use too.
kernelId :: KernelName -> String
kernelId = case _ of
  NoDiffusion -> "none"
  FloydSteinberg -> "floyd-steinberg"
  Atkinson -> "atkinson"
  JarvisJudiceNinke -> "jjn"
  Stucki -> "stucki"
  Burkes -> "burkes"
  Sierra3 -> "sierra-3"
  Sierra2 -> "sierra-2"
  SierraLite -> "sierra-lite"
  Fan -> "fan"
  ShiauFan -> "shiau-fan"
  ShiauFan2 -> "shiau-fan-2"
  Ostromoukhov -> "ostromoukhov"
  ZhouFang -> "zhou-fang"

paletteId :: PaletteName -> String
paletteId = case _ of
  BlackWhite -> "bw"
  Websafe216 -> "websafe216"
  Cga16 -> "cga16"
  Ansi16 -> "ansi16"
  Ansi256 -> "ansi256"
  C64 -> "c64"
  ZxSpectrum -> "zx15"
  Msx1 -> "msx1"

machineId :: MachineName -> String
machineId = case _ of
  ZxSpectrumScreen -> "zx-spectrum"
  C64HiresScreen -> "c64-hires"
  C64MulticolorScreen -> "c64-multicolor"
  Msx1Screen2 -> "msx1-screen2"

machinePaletteId :: MachinePaletteName -> String
machinePaletteId = case _ of
  FullPalette -> "full"
  NormalPalette -> "normal"
  BrightPalette -> "bright"

-- | The gammas in the segments' order, off first.
allGammas :: Array GammaName
allGammas = [ GammaOff, Gamma1p2, Gamma1p5, Gamma1p8, GammaSrgb ]

-- | The CLI's names for `--gamma`.
gammaId :: GammaName -> String
gammaId = case _ of
  GammaOff -> "off"
  Gamma1p2 -> "1.2"
  Gamma1p5 -> "1.5"
  Gamma1p8 -> "1.8"
  GammaSrgb -> "srgb"

-- | A machine's screen in pixels: the size its files hold.
screenSizeOf :: MachineName -> { width :: Int, height :: Int }
screenSizeOf = case _ of
  ZxSpectrumScreen -> { width: 256, height: 192 }
  C64HiresScreen -> { width: 320, height: 200 }
  C64MulticolorScreen -> { width: 320, height: 200 }
  Msx1Screen2 -> { width: 256, height: 192 }

-- | Whether nothing is dithered: the colors are "none".
isOriginal :: Settings -> Boolean
isOriginal s = s.colors == Original

-- | Whether the colors go with the target: a threshold, levels or a
-- | palette with any screen, a machine's own palettes with that machine,
-- | and "none" with every target. The page offers only these.
colorsAllowed :: Target -> Colors -> Boolean
colorsAllowed target colors = case target, colors of
  _, Original -> true
  AnyScreen, MachineColors _ -> false
  AnyScreen, _ -> true
  Machine machine, MachineColors palette -> Array.elem palette (machinePalettesOf machine)
  Machine _, _ -> false

-- | Whether a Bayer map goes with the settings: with their colors
-- | (`bayerTakesColors`), and not with Zhou-Fang, which raises the
-- | threshold by noise of its own, where a map sets it already (as the
-- | CLI rejects `--bayer` with `--kernel zhou-fang`; decision 39).
bayerAllowed :: Settings -> Boolean
bayerAllowed s = bayerTakesColors s.colors && s.kernel /= ZhouFang

-- | Whether a Bayer map goes with these colors: over levels, as in the
-- | CLI, or inside a machine's cells; not with a threshold or a palette.
-- | With no colors yet, choosing a map also chooses them (see
-- | `chooseBayer`).
bayerTakesColors :: Colors -> Boolean
bayerTakesColors = case _ of
  Threshold _ -> false
  Palette _ -> false
  _ -> true

-- | Whether a machine's cells are dithered with no method at all, each
-- | pixel just the nearer of its cell's colors: valid, but rarely
-- | wanted, so the page names the recommended method then (decision 21).
flatCells :: Settings -> Boolean
flatCells s = case s.colors of
  MachineColors _ -> s.kernel == NoDiffusion && s.bayer == Nothing
  _ -> false

-- | Whether serpentine scanning acts: where error is passed on, which
-- | needs a kernel, and colors to dither with. Elsewhere the page disables
-- | its switch, as the CLI rejects `--serpentine` with `--kernel none`.
serpentineAllowed :: Settings -> Boolean
serpentineAllowed s = s.kernel /= NoDiffusion && not (isOriginal s)

-- | Whether the method decides the scan itself: the methods by tone,
-- | Ostromoukhov's and Zhou-Fang's, always scan serpentine (the library
-- | forces it). The page then shows the switch on
-- | and disabled, and keeps the user's own choice for the other kernels
-- | (decision 38).
serpentineFixed :: Settings -> Boolean
serpentineFixed s = s.kernel == Ostromoukhov || s.kernel == ZhouFang

-- | Whether the rows alternate in the result: serpentine chosen, or a
-- | method that scans so, and only where scanning acts. What the switch
-- | shows, and what the result's name and the download's say, as the
-- | CLI's report line.
scansSerpentine :: Settings -> Boolean
scansSerpentine s = serpentineAllowed s && (s.serpentine || serpentineFixed s)

-- | Whether the gamma can change the picture: where light is spread, by a
-- | kernel passing the error on or a Bayer map placing dots, and in the
-- | gray that "gray first" makes, all only once there are colors to
-- | dither with; and when the picture is mixed while it's prepared
-- | (`mixed`: put onto a background, or fitted to a screen). Otherwise
-- | each pixel takes the nearest of the colors, chosen on stored values,
-- | which no curve changes (linear light's decision 3, root CLAUDE.md), so
-- | the page says so under the gamma.
gammaActs :: Boolean -> Settings -> Boolean
gammaActs mixed s = mixed || (not (isOriginal s) && (s.gray || s.kernel /= NoDiffusion || s.bayer /= Nothing))

-- | A new target. The colors start again: none for any screen, and all of
-- | a machine's colors for a machine, so that its screen is dithered at
-- | once (decision 21). The method stays.
chooseTarget :: Target -> Settings -> Settings
chooseTarget target s =
  if target == s.target then s
  else fitSerpentine (s { target = target, colors = colors })
  where
  colors = case target of
    AnyScreen -> Original
    Machine _ -> MachineColors FullPalette

-- | New colors, if they go with the target. A Bayer map that doesn't go
-- | with them is turned off.
chooseColors :: Colors -> Settings -> Settings
chooseColors colors s =
  if colorsAllowed s.target colors then fitSerpentine (fitBayer (s { colors = colors }))
  else s

-- | A new kernel. With no colors yet, they take the target's default
-- | (see `withColors`), so there's something to dither with (decision 16).
-- | A Bayer map that doesn't go with it (Zhou-Fang's) is turned off.
chooseKernel :: KernelName -> Settings -> Settings
chooseKernel kernel s = fitSerpentine (withColors (fitBayer (s { kernel = kernel })))

-- | The Bayer map turned off where it no longer goes (`bayerAllowed`):
-- | after new colors or a new kernel.
fitBayer :: Settings -> Settings
fitBayer s = if s.bayer /= Nothing && not (bayerAllowed s) then s { bayer = Nothing } else s

-- | Serpentine scanning on or off. Turning it on is ignored where it
-- | wouldn't act (`serpentineAllowed`), and any change while the method
-- | decides the scan (`serpentineFixed`), where the page disables its
-- | switch.
chooseSerpentine :: Boolean -> Settings -> Settings
chooseSerpentine on s =
  if (on && not (serpentineAllowed s)) || serpentineFixed s then s
  else s { serpentine = on }

-- | Serpentine scanning turned off where it no longer acts: after the
-- | kernel became none, or the colors none. As a Bayer map that doesn't go
-- | with new colors, it doesn't come back by itself (the user's choice).
fitSerpentine :: Settings -> Settings
fitSerpentine s = if s.serpentine && not (serpentineAllowed s) then s { serpentine = false } else s

-- | A new Bayer map, or none. Ignored with colors or a kernel it doesn't
-- | go with, which the page doesn't offer it with.
chooseBayer :: Maybe Int -> Settings -> Settings
chooseBayer bayer s =
  if bayer == Nothing || bayerAllowed s then withColors (s { bayer = bayer })
  else s

-- | Gray first, or not. Not a method: with no colors, still nothing runs.
chooseGray :: Boolean -> Settings -> Settings
chooseGray gray s = s { gray = gray }

-- | A gamma. Not a method either: with no colors, nothing runs.
chooseGamma :: GammaName -> Settings -> Settings
chooseGamma gamma s = s { gamma = gamma }

-- | A screen's background, by color code. Ignored unless the target's
-- | screen has one and the code is one of its colors (the page offers it
-- | only then); kept afterwards, when the target changes.
chooseScreenBackground :: Int -> Settings -> Settings
chooseScreenBackground code s = case s.target of
  Machine machine | code >= 0 && code < Array.length (screenBackgroundsOf machine) -> s { screenBackground = code }
  _ -> s

-- | The target's default colors where there are none yet, once a method
-- | is chosen. For any screen the CLI's: 2 levels with a Bayer map (the
-- | CLI's `--bayer` alone), else a gray threshold at 128; for a machine,
-- | all its colors. Choosing "no Bayer map" isn't a method: with no
-- | colors, it leaves them none.
withColors :: Settings -> Settings
withColors s =
  if s.colors == Original && (s.kernel /= NoDiffusion || s.bayer /= Nothing) then
    s
      { colors = case s.target of
          AnyScreen -> maybe (Threshold 128) (const (Levels 2)) s.bayer
          Machine _ -> MachineColors FullPalette
      }
  else s

-- | The settings as plain data, for a message to the worker: `target` is
-- | "any" or a machine's name; `colors` is "original", "threshold",
-- | "levels", a palette's name, or a machine palette's; `amount` the
-- | threshold or the number of levels; `bayer` a map's side or 0;
-- | `gamma` the CLI's name for it; `background` the screen's background's
-- | color code.
type SettingsMessage = { target :: String, colors :: String, amount :: Int, kernel :: String, serpentine :: Boolean, bayer :: Int, gray :: Boolean, gamma :: String, background :: Int }

toMessage :: Settings -> SettingsMessage
toMessage s = { target, colors, amount, kernel: kernelId s.kernel, serpentine: s.serpentine, bayer: fromMaybe 0 s.bayer, gray: s.gray, gamma: gammaId s.gamma, background: s.screenBackground }
  where
  target = case s.target of
    AnyScreen -> "any"
    Machine machine -> machineId machine
  { colors, amount } = case s.colors of
    Original -> { colors: "original", amount: 0 }
    Threshold t -> { colors: "threshold", amount: t }
    Levels n -> { colors: "levels", amount: n }
    Palette p -> { colors: paletteId p, amount: 0 }
    MachineColors p -> { colors: machinePaletteId p, amount: 0 }

-- | The settings back from a message; `Nothing` for anything the page
-- | wouldn't send.
fromMessage :: SettingsMessage -> Maybe Settings
fromMessage m = do
  target <-
    if m.target == "any" then Just AnyScreen
    else Machine <$> Array.find (\machine -> machineId machine == m.target) allMachines
  colors <- case m.colors of
    "original" -> Just Original
    "threshold" | m.amount >= 0 && m.amount <= 255 -> Just (Threshold m.amount)
    "levels" | m.amount >= 2 && m.amount <= 256 -> Just (Levels m.amount)
    name -> case target of
      AnyScreen -> Palette <$> Array.find (\p -> paletteId p == name) allPalettes
      Machine machine -> MachineColors <$> Array.find (\p -> machinePaletteId p == name) (machinePalettesOf machine)
  kernel <- Array.find (\k -> kernelId k == m.kernel) allKernels
  bayer <-
    if m.bayer == 0 then Just Nothing
    else if Array.elem m.bayer bayerSides then Just (Just m.bayer)
    else Nothing
  gamma <- Array.find (\g -> gammaId g == m.gamma) allGammas
  -- Kept across targets, so any machine's background, whatever the
  -- target (`chooseScreenBackground`).
  screenBackground <-
    if m.background >= 0 && Array.any (\machine -> m.background < Array.length (screenBackgroundsOf machine)) allMachines then Just m.background
    else Nothing
  let settings = { target, colors, kernel, serpentine: m.serpentine, bayer, gray: m.gray, gamma, screenBackground }
  if not (colorsAllowed target colors) || (bayer /= Nothing && not (bayerAllowed settings)) || (m.serpentine && not (serpentineAllowed settings)) then Nothing
  else Just settings
