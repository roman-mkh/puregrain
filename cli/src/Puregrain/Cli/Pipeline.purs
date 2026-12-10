-- | The CLI's decisions, as pure functions: which kind of dithering a
-- | command line asks for, and how a color pixel becomes gray. Kept out of
-- | `Puregrain.Cli.Main` (which only does I/O) so they can be tested.
module Puregrain.Cli.Pipeline
  ( Pipeline(..)
  , ScreenChoice
  , pipelineFor
  , DitheredScreen(..)
  , ditherScreen
  , screenImage
  , screenFile
  , tapeFile
  , programFile
  , artStudioFile
  , koalaFile
  , sc2File
  , tapeName
  , tapeNameOf
  , Prepared
  , prepare
  , screenOf
  , screenSizeCheck
  , paramsOf
  , diffusionOf
  , scansSerpentine
  , paletteOf
  , gammaOf
  , isNeutral
  , toNeutral
  ) where

import Prelude

import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array as Array
import Data.Int (toNumber)
import Data.Char (toCharCode)
import Data.Either (Either(..))
import Data.Generic.Rep (class Generic)
import Data.Maybe (Maybe(..), fromMaybe, maybe)
import Data.Show.Generic (genericShow)
import Data.String (joinWith)
import Data.String.CodeUnits as CodeUnits
import Puregrain (Diffusion, DitherParams, Gamma, Quantize, RGB(..), RGBA(..), ThresholdMap, ansi16, ansi256, atkinson, bayer, blackWhite, burkes, c64, cga16, defaults, evenRamp, fan, floydSteinberg, gamma1p2, gamma1p5, gamma1p8, gammaOff, gammaSrgb, fixedKernel, jarvisJudiceNinke, msx1, nearestColor, noDiffusion, nearestLevel, ordered, ostromoukhov, perChannel, shiauFan, shiauFan2, sierra2, sierra3, sierraLite, stucki, raster, serpentine, threshold, toGray, websafe216, withDiffusion, withGamma, withScan, zhouFang, zxSpectrum)
import Partial.Unsafe (unsafeCrashWith)
-- The cells and the machines aren't in the facade (a specialty, "start
-- closed"), so the CLI imports them directly, as any application would.
import Puregrain.Cells (CellQuantizer, ditherCellsBy, nearestInCell, orderedInCell)
import Puregrain.Cli.Options (Background, FormatName(..), GammaName(..), KernelName(..), MachineName(..), MachinePaletteName(..), PaletteName(..), QuantizerChoice(..), backgroundHex, defaultTapeName, formatName, splitFileName)
import Puregrain.Preprocess (fit, flatten, placement)
import Puregrain.Machine.C64 as C64
import Puregrain.Machine.Msx as Msx
import Puregrain.Machine.ZxSpectrum as Zx

-- | Dither in one gray channel, in RGB, or to a machine's screen (RGB,
-- | cell by cell, with the machine's palette and background and a rule
-- | inside the cells).
data Pipeline
  = Gray (Quantize Number)
  | Color (Quantize RGB)
  | Screen ScreenChoice

-- | A machine's screen: the machine, its palette, its background's color
-- | code for a screen that has one (see `QuantizerChoice`), and the rule
-- | inside the cells.
type ScreenChoice =
  { machine :: MachineName
  , palette :: MachinePaletteName
  , background :: Maybe Int
  , rule :: CellQuantizer
  }

-- | A threshold always runs on gray. Levels, with or without `--bayer`,
-- | run on gray when the image is gray, and per channel (scalarED)
-- | otherwise. A palette always runs on RGB (vectorED) — its colors
-- | needn't be gray, even for a gray input; so does a machine's screen,
-- | with the nearer of each cell's colors, or with `--bayer` ordered
-- | dithering inside the cells.
-- | `grayImage` is true for an all-neutral input, or after `--gray`. This
-- | is the table in cli/README.md, "How the output is chosen".
pipelineFor :: QuantizerChoice -> Boolean -> Pipeline
pipelineFor choice grayImage = case choice of
  Threshold t -> Gray (threshold t)
  Levels n
    | grayImage -> Gray (nearestLevel (evenRamp n))
    | otherwise -> Color (perChannel (nearestLevel (evenRamp n)))
  Palette p -> Color (nearestColor (paletteOf p))
  Bayer { side, levels }
    | grayImage -> Gray (ordered (bayerOf side) (evenRamp levels))
    | otherwise -> Color (perChannel (ordered (bayerOf side) (evenRamp levels)))
  Machine { name, palette, background, bayer: side } ->
    Screen { machine: name, palette, background, rule: maybe nearestInCell (orderedInCell <<< bayerOf) side }

-- | A machine's screen after dithering: the picture, and each cell's
-- | choice in the machine's own terms, which its files need.
data DitheredScreen
  = ZxDithered { cells :: Array (Array Zx.Attribute), image :: Array (Array RGB) }
  | C64HiresDithered { cells :: Array (Array C64.HiresCell), image :: Array (Array RGB) }
  | C64MulticolorDithered { cells :: Array (Array C64.MulticolorCell), image :: Array (Array RGB) }
  | Msx1Dithered { cells :: Array (Array Msx.Screen2Cell), image :: Array (Array RGB) }

derive instance Eq DitheredScreen
derive instance Generic DitheredScreen _
instance Show DitheredScreen where
  show = genericShow

-- | The dithered picture.
screenImage :: DitheredScreen -> Array (Array RGB)
screenImage = case _ of
  ZxDithered s -> s.image
  C64HiresDithered s -> s.image
  C64MulticolorDithered s -> s.image
  Msx1Dithered s -> s.image

-- | Dithers an RGB image to the machine's screen, cell by cell, with the
-- | settings (kernel, gamma), the machine's palette and background, and
-- | the rule inside the cells.
-- | (The options check a machine's palette against what it offers, and the
-- | background's code: `c64-hires`, `c64-multicolor` and `msx1-screen2`
-- | have only the full palette, and only `c64-multicolor` a background,
-- | from 0 to 15.)
ditherScreen :: DitherParams -> ScreenChoice -> Array (Array RGB) -> DitheredScreen
ditherScreen params { machine, palette, background, rule } image = case machine of
  ZxSpectrumScreen -> ZxDithered (ditherCellsBy params rule zxMode image)
  C64HiresScreen -> C64HiresDithered (ditherCellsBy params rule C64.hiresScreen image)
  -- `multicolorScreenOn`, not `multicolorScreen`: a bundle leaves out a
  -- value nothing uses, and building the candidates of
  -- `multicolorScreen` would cost every run, `--help` included, the time
  -- it takes when the module loads.
  C64MulticolorScreen -> case C64.multicolorScreenOn (fromMaybe 0 background) of
    Just mode -> C64MulticolorDithered (ditherCellsBy params rule mode image)
    Nothing -> unsafeCrashWith ("Puregrain.Cli.Pipeline.ditherScreen: no multicolor screen on the background " <> show background)
  Msx1Screen2 -> Msx1Dithered (ditherCellsBy params rule Msx.screen2 image)
  where
  zxMode = case palette of
    FullPalette -> Zx.screen
    NormalPalette -> Zx.normalScreen
    BrightPalette -> Zx.brightScreen

-- | The ZX Spectrum's screen file for a dithered screen, as bytes: a .scr
-- | file. `Left` for a screen of the wrong size, which `screenSizeCheck`
-- | rules out before dithering, and for another machine's screen, which
-- | the options rule out.
screenFile :: DitheredScreen -> Either String (Array Int)
screenFile = case _ of
  ZxDithered s -> Zx.toScr s
  C64HiresDithered _ -> Left "a .scr file holds a ZX Spectrum screen, not a C64's"
  C64MulticolorDithered _ -> Left "a .scr file holds a ZX Spectrum screen, not a C64's"
  Msx1Dithered _ -> Left "a .scr file holds a ZX Spectrum screen, not an MSX1's"

-- | The ZX Spectrum's screen as a tape image that loads and shows it, as
-- | bytes: a .tap file, with the name on the tape. `Left` as for
-- | `screenFile`.
tapeFile :: String -> DitheredScreen -> Either String (Array Int)
tapeFile name = case _ of
  ZxDithered s -> Zx.toTap name s
  C64HiresDithered _ -> Left "a .tap file holds a ZX Spectrum screen, not a C64's"
  C64MulticolorDithered _ -> Left "a .tap file holds a ZX Spectrum screen, not a C64's"
  Msx1Dithered _ -> Left "a .tap file holds a ZX Spectrum screen, not an MSX1's"

-- | The C64 program that shows a dithered C64 screen, hires or
-- | multicolor, as bytes: a .prg file. `Left` as for `screenFile`, and
-- | for another machine's screen.
programFile :: DitheredScreen -> Either String (Array Int)
programFile = case _ of
  C64HiresDithered s -> C64.toHiresPrg s
  C64MulticolorDithered s -> C64.toMulticolorPrg s
  ZxDithered _ -> Left "a .prg file holds a C64 screen, not a ZX Spectrum's"
  Msx1Dithered _ -> Left "a .prg file holds a C64 screen, not an MSX1's"

-- | An Art Studio picture file of a dithered hires screen, as bytes: an
-- | .art file. `Left` as for `programFile`.
artStudioFile :: DitheredScreen -> Either String (Array Int)
artStudioFile = case _ of
  C64HiresDithered s -> C64.toArtStudio s
  C64MulticolorDithered _ -> Left "an .art file holds a C64 hires screen, not a multicolor one"
  ZxDithered _ -> Left "an .art file holds a C64 hires screen, not a ZX Spectrum's"
  Msx1Dithered _ -> Left "an .art file holds a C64 hires screen, not an MSX1's"

-- | A Koala Painter picture file of a dithered multicolor screen, as bytes:
-- | a .koa (or .kla) file. `Left` as for `programFile`.
koalaFile :: DitheredScreen -> Either String (Array Int)
koalaFile = case _ of
  C64MulticolorDithered s -> C64.toKoala s
  C64HiresDithered _ -> Left "a .koa file holds a C64 multicolor screen, not a hires one"
  ZxDithered _ -> Left "a .koa file holds a C64 multicolor screen, not a ZX Spectrum's"
  Msx1Dithered _ -> Left "a .koa file holds a C64 multicolor screen, not an MSX1's"

-- | The MSX's screen file of a dithered SCREEN 2, as bytes: an .sc2 file,
-- | which Disk BASIC's `BLOAD` shows. `Left` as for `screenFile`, and for
-- | another machine's screen.
sc2File :: DitheredScreen -> Either String (Array Int)
sc2File = case _ of
  Msx1Dithered s -> Msx.toSc2 s
  ZxDithered _ -> Left "an .sc2 file holds an MSX1 SCREEN 2, not a ZX Spectrum's screen"
  C64HiresDithered _ -> Left "an .sc2 file holds an MSX1 SCREEN 2, not a C64's screen"
  C64MulticolorDithered _ -> Left "an .sc2 file holds an MSX1 SCREEN 2, not a C64's screen"

-- | The name on the tape: `--tape-name`'s, if given, else the one
-- | `tapeName` makes from the output path.
tapeNameOf :: forall r. { output :: String, tapeName :: Maybe String | r } -> String
tapeNameOf opts = fromMaybe (tapeName opts.output) opts.tapeName

-- | The name on the tape, from the output path: the file's name without
-- | its directory and extension, printable ASCII characters only, the
-- | first 10 (a Spectrum tape name's length); `defaultTapeName` when
-- | nothing is left, as puregrain lab names it.
tapeName :: String -> String
tapeName path = if kept == "" then defaultTapeName else kept
  where
  kept = CodeUnits.take 10 (CodeUnits.fromCharArray (Array.filter printable (CodeUnits.toCharArray (splitFileName path).stem)))
  printable c = toCharCode c >= 32 && toCharCode c <= 126

-- | The picture as it's dithered, and what was done to it, for the report.
type Prepared = { image :: Array (Array RGB), notes :: Array String }

-- | Prepares a picture as read for dithering, as puregrain lab does
-- | (decisions 22 and 27 in web/ROADMAP.md), by the library's
-- | `Puregrain.Preprocess`, in the gamma's light: its transparent parts put
-- | onto the background, if it has any, then, with `--fit` and a picture
-- | of another size than the machine's screen, fitted to the screen. A
-- | note for each, in the lab's words; none for an opaque picture, not
-- | fitted, which is returned as it is (`--background` doesn't show then).
-- | `--fit` without `--machine` doesn't get here (the options reject it).
prepare :: forall r. { gamma :: GammaName, background :: Background, fit :: Boolean, quantizer :: QuantizerChoice | r } -> Array (Array RGBA) -> Prepared
prepare opts rows = case screenToFit of
  Just screen ->
    let
      p = placement { width: screen.width, height: screen.height } size
      done =
        (if p.width < size.width then [ "scaled down from " <> sizeText size <> " to " <> sizeText p ] else [ "not scaled" ])
          <> (if p.width > screen.width || p.height > screen.height then [ "cropped to the screen" ] else [])
          <> (if p.width < screen.width || p.height < screen.height then [ "the background, " <> hex <> ", around it" ] else [])
    in
      { image: fit gamma { width: screen.width, height: screen.height } background opaque
      , notes: flattened <> [ "Fitted to " <> screen.name <> ", " <> sizeText screen <> ": " <> joinWith ", " done ]
      }
  Nothing -> { image: opaque, notes: flattened }
  where
  gamma = gammaOf opts.gamma
  background = RGB { r: toNumber opts.background.r, g: toNumber opts.background.g, b: toNumber opts.background.b }
  hex = backgroundHex opts.background
  transparent = Array.any (Array.any (\(RGBA p) -> p.a /= 255.0)) rows
  opaque =
    if transparent then map (map (flatten gamma background)) rows
    else map (map (\(RGBA p) -> RGB { r: p.r, g: p.g, b: p.b })) rows
  flattened = if transparent then [ "Transparent parts put onto the background, " <> hex ] else []
  size = { width: maybe 0 Array.length (Array.head rows), height: Array.length rows }
  screenToFit = case opts.quantizer of
    Machine { name } | opts.fit -> let screen = screenOf name in if screen.width /= size.width || screen.height /= size.height then Just screen else Nothing
    _ -> Nothing

-- | A size as the CLI writes it: 256x192.
sizeText :: forall r. { width :: Int, height :: Int | r } -> String
sizeText r = show r.width <> "x" <> show r.height

-- | A machine's screen: its size, and what to call it.
screenOf :: MachineName -> { width :: Int, height :: Int, name :: String }
screenOf = case _ of
  ZxSpectrumScreen -> { width: 256, height: 192, name: "a ZX Spectrum screen" }
  C64HiresScreen -> { width: 320, height: 200, name: "a C64 hires screen" }
  C64MulticolorScreen -> { width: 320, height: 200, name: "a C64 multicolor screen" }
  Msx1Screen2 -> { width: 256, height: 192, name: "an MSX1 SCREEN 2" }

-- | What to say about an image that isn't the size of the machine's
-- | screen, before dithering it. A PNG can have any size (a poster in the
-- | machine's style, say), so for one it's only a note: `Right (Just
-- | note)`. The machine's screen file holds exactly one screen, so for
-- | that it's an error, `Left`, before any time goes into dithering.
-- | `Right Nothing` for an image of the screen's size.
screenSizeCheck :: FormatName -> MachineName -> Int -> Int -> Either String (Maybe String)
screenSizeCheck format machine width height =
  if width == screen.width && height == screen.height then Right Nothing
  else case format of
    Png -> Right (Just ("Note: " <> screen.name <> " is " <> screenSize <> ", this image is " <> size <> " (any size works for a PNG; --fit fits it to the screen)"))
    Scr -> Left (machineFileOnly Scr)
    Tap -> Left (machineFileOnly Tap)
    Prg -> Left (machineFileOnly Prg)
    Art -> Left (machineFileOnly Art)
    Koa -> Left (machineFileOnly Koa)
    Sc2 -> Left (machineFileOnly Sc2)
  where
  screen = screenOf machine
  screenSize = show screen.width <> "x" <> show screen.height
  size = show width <> "x" <> show height
  machineFileOnly f =
    "--format " <> formatName f <> " needs a " <> screenSize <> " image, " <> screen.name <> "; this one is " <> size
      <> ". Add --fit to fit it to the screen, resize it first (see \"Machine screens\" in cli/README.md), or write a PNG, which can have any size."

-- | The `--bayer` option only accepts powers of 2, for which `bayer`
-- | always has a map.
bayerOf :: Int -> ThresholdMap
bayerOf side = case bayer side of
  Just m -> m
  Nothing -> unsafeCrashWith ("Puregrain.Cli.Pipeline.bayerOf: no Bayer map of side " <> show side)

-- | The library's settings for the options: the diffusion, the gamma and
-- | the scan.
paramsOf :: forall r. { kernel :: KernelName, gamma :: GammaName, serpentine :: Boolean | r } -> DitherParams
paramsOf opts =
  defaults
    # withDiffusion (diffusionOf opts.kernel)
    # withGamma (gammaOf opts.gamma)
    # withScan (if opts.serpentine then serpentine else raster)

-- | The library's diffusion for a kernel's name: a kernel, or a method by
-- | tone (Ostromoukhov's, Zhou-Fang's), which the CLI offers among the
-- | kernels.
diffusionOf :: KernelName -> Diffusion
diffusionOf = case _ of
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
  NoDiffusion -> fixedKernel noDiffusion

-- | Whether the rows alternate: with `--serpentine`, and always with the
-- | methods by tone, Ostromoukhov's and Zhou-Fang's, which scan so (the
-- | library forces it); for the report line, which names the scan the
-- | result was made with.
scansSerpentine :: forall r. { kernel :: KernelName, serpentine :: Boolean | r } -> Boolean
scansSerpentine opts = opts.serpentine || opts.kernel == Ostromoukhov || opts.kernel == ZhouFang

paletteOf :: PaletteName -> NonEmptyArray RGB
paletteOf = case _ of
  BlackWhite -> blackWhite
  Websafe216 -> websafe216
  Cga16 -> cga16
  Ansi16 -> ansi16
  Ansi256 -> ansi256
  C64 -> c64
  ZxSpectrum -> zxSpectrum
  Msx1 -> msx1

gammaOf :: GammaName -> Gamma
gammaOf = case _ of
  GammaOff -> gammaOff
  Gamma1p2 -> gamma1p2
  Gamma1p5 -> gamma1p5
  Gamma1p8 -> gamma1p8
  GammaSrgb -> gammaSrgb

isNeutral :: RGB -> Boolean
isNeutral (RGB p) = p.r == p.g && p.g == p.b

-- | A neutral pixel at the color's gray, for `--gray`: by the library's
-- | `toGray`, luma on the stored values with `gammaOff`, as before, and
-- | with a curve the gray that gives off as much light as the color. A
-- | neutral pixel stays exactly as it is: with luma's weights, 65 of the
-- | 256 levels, 128 among them, would land one float step below, which
-- | changed 96% of a flat 128's dots with Floyd-Steinberg (same tone,
-- | another phase); `toGray` keeps them.
toNeutral :: Gamma -> RGB -> RGB
toNeutral gamma px = let v = toGray gamma px in RGB { r: v, g: v, b: v }
