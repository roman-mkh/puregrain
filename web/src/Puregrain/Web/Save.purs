-- | Saving the result: the files' names, made from the picture's name and
-- | the settings, the name on a ZX Spectrum tape, and the downloads
-- | themselves (FFI in `Save.js`).
module Puregrain.Web.Save (fileName, tapeName, stem, pastedName, savePng, saveBytes) where

import Prelude

import Control.Promise (Promise, toAffE)
import Data.Array as Array
import Data.ArrayBuffer.Types (Uint8Array)
import Data.Char (toCharCode)
import Data.Maybe (Maybe(..), maybe)
import Data.String.CodeUnits as CodeUnits
import Data.String.Common (joinWith, toLower)
import Data.String.Pattern (Pattern(..))
import Effect (Effect)
import Effect.Aff (Aff)
import Puregrain.Web.Prepare (Background, backgroundHex)
import Puregrain.Web.Settings (Colors(..), GammaName(..), KernelName(..), MachinePaletteName(..), Settings, Target(..), kernelId, machineId, machinePaletteId, paletteId, scansSerpentine, screenBackgroundId, screenBackgroundsOf)
import Web.HTML.HTMLElement (HTMLElement)

-- | A pasted picture's name (v2.6): `pasted.png` for a picture from the
-- | clipboard, which the browsers call `image.png` (or nothing); a file
-- | copied in a file manager and pasted keeps its own.
pastedName :: String -> String
pastedName name = if name == "" || toLower name == "image.png" then "pasted.png" else name

-- | A file's name for the result: the picture's name without its
-- | extension (what follows its last dot, unless the dot starts the
-- | name), then the settings in the form's order, with the CLI's names,
-- | and the format's extension. A machine's palette appears unless it's
-- | the full one, and a screen's background unless it's the default,
-- | black, as `on-` and its name (`on-dark-grey`); a setting at none is
-- | left out; colors at none, with nothing to save, give `original`. Of the picture's preparation, the
-- | caller says whether it was fitted (`fit`), and the background color
-- | when it shows and isn't white (`bg-` and its hex digits).
-- |
-- | ```purescript
-- | fileName "photo.jpg" (initial { colors = Levels 4, kernel = Atkinson, bayer = Just 8 }) { fitted: false, background: Nothing } "png"
-- |   == "photo-levels4-atkinson-bayer8.png"
-- | ```
-- |
-- | Serpentine scanning follows the kernel: `photo-levels4-atkinson-serpentine.png`.
fileName :: String -> Settings -> { fitted :: Boolean, background :: Maybe Background } -> String -> String
fileName name s prepared extension =
  joinWith "-" ([ stem name ] <> target <> fit <> background <> colors <> screenBackground <> kernel <> scan <> bayer <> gamma <> gray) <> "." <> extension
  where
  target = case s.target of
    AnyScreen -> []
    Machine machine -> [ machineId machine ]
  fit = if prepared.fitted then [ "fit" ] else []
  background = maybe [] (\c -> [ "bg-" <> backgroundHex c ]) prepared.background
  colors = case s.colors of
    Original -> [ "original" ]
    Threshold t -> [ "threshold" <> show t ]
    Levels n -> [ "levels" <> show n ]
    Palette p -> [ paletteId p ]
    MachineColors FullPalette -> []
    MachineColors p -> [ machinePaletteId p ]
  screenBackground = case s.target, s.colors of
    Machine machine, MachineColors _ | s.screenBackground /= 0 && not (Array.null (screenBackgroundsOf machine)) ->
      [ "on-" <> screenBackgroundId machine s.screenBackground ]
    _, _ -> []
  kernel = if s.kernel == NoDiffusion then [] else [ kernelId s.kernel ]
  scan = if scansSerpentine s then [ "serpentine" ] else []
  bayer = maybe [] (\side -> [ "bayer" <> show side ]) s.bayer
  -- `gamma1.5`, like `levels4`, but sRGB's curve as `srgb` alone (the
  -- user's choice); nothing for off.
  gamma = case s.gamma of
    GammaOff -> []
    Gamma1p2 -> [ "gamma1.2" ]
    Gamma1p5 -> [ "gamma1.5" ]
    Gamma1p8 -> [ "gamma1.8" ]
    GammaSrgb -> [ "srgb" ]
  gray = if s.gray then [ "gray" ] else []

-- | The name on a ZX Spectrum tape, by the CLI's rule, from the picture's
-- | name: without its extension, printable ASCII only (codes 32 to 126),
-- | the first 10 characters. `puregrain` when nothing printable is left
-- | (decision 21).
tapeName :: String -> String
tapeName name = if CodeUnits.length kept == 0 then "puregrain" else kept
  where
  kept = CodeUnits.take 10 (CodeUnits.fromCharArray (Array.filter printable (CodeUnits.toCharArray (stem name))))
  printable c = toCharCode c >= 32 && toCharCode c <= 126

-- | The name without its extension: what precedes its last dot, unless
-- | that dot starts the name, as the CLI's `splitFileName`.
stem :: String -> String
stem name = case CodeUnits.lastIndexOf (Pattern ".") name of
  Just i | i > 0 -> CodeUnits.take i name
  _ -> name

foreign import savePngImpl :: HTMLElement -> String -> Effect (Promise Boolean)

-- | Saves a canvas's pixels as a PNG file with this name: the browser's
-- | download. False when the browser couldn't make the PNG.
savePng :: HTMLElement -> String -> Aff Boolean
savePng canvas name = toAffE (savePngImpl canvas name)

-- | Saves bytes as a file with this name, a machine's file: the browser's
-- | download.
foreign import saveBytes :: Uint8Array -> String -> Effect Unit
