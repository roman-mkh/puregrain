-- | Command-line options, parsed with optparse (a port of Haskell's
-- | optparse-applicative).
module Puregrain.Cli.Options
  ( KernelName(..)
  , PaletteName(..)
  , MachineName(..)
  , MachinePaletteName(..)
  , FormatName(..)
  , GammaName(..)
  , QuantizerChoice(..)
  , Background
  , white
  , backgroundHex
  , defaultTapeName
  , Options
  , Command(..)
  , allKernels
  , allPalettes
  , allMachines
  , allFormats
  , allGammas
  , kernelName
  , paletteName
  , machineName
  , machinePaletteName
  , allMachinePalettes
  , backgroundNames
  , formatName
  , gammaName
  , splitFileName
  , describeQuantizer
  , parseOptions
  , programName
  , version
  ) where

import Prelude

import Control.Alt ((<|>))
import Data.Array as Array
import Data.Char (toCharCode)
import Data.Either (Either(..))
import Data.Generic.Rep (class Generic)
import Data.Int (hexadecimal)
import Data.Int as Int
import Data.Maybe (Maybe(..), fromMaybe, isJust, maybe, optional)
import Data.Show.Generic (genericShow)
import Data.String (Pattern(..), Replacement(..), joinWith, replaceAll, split, toLower)
import Data.String.CodeUnits as CodeUnits
import Data.Tuple (Tuple(..), fst)
import Options.Applicative (ParseError(..), Parser, ParserInfo, ParserResult(..), ReadM, defaultPrefs, eitherReader, execParserPure, flag', fullDesc, header, help, helper, info, infoOption, long, metavar, number, option, parserFailure, progDesc, short, strArgument, strOption, switch, value, (<**>))

-- | `NoDiffusion` is the empty kernel: each pixel is quantized on its
-- | own, so `--bayer` with it gives pure ordered dithering (the default
-- | with `--bayer`, see `resolve`).
data KernelName
  = FloydSteinberg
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
  | NoDiffusion

derive instance Eq KernelName
derive instance Generic KernelName _
instance Show KernelName where
  show = genericShow

data PaletteName = BlackWhite | Websafe216 | Cga16 | Ansi16 | Ansi256 | C64 | ZxSpectrum | Msx1

derive instance Eq PaletteName
derive instance Generic PaletteName _
instance Show PaletteName where
  show = genericShow

-- | A machine's screen the image is dithered to, cell by cell: the ZX
-- | Spectrum's, the Commodore 64's hires or multicolor mode, or the MSX1's
-- | SCREEN 2. (The constructors are named for the screens: `ZxSpectrum`,
-- | `C64` and `Msx1` are the palettes', whose command-line names are
-- | "zx15", "c64" and "msx1".)
data MachineName = ZxSpectrumScreen | C64HiresScreen | C64MulticolorScreen | Msx1Screen2

derive instance Eq MachineName
derive instance Generic MachineName _
instance Show MachineName where
  show = genericShow

-- | Which of a machine's colors its cells may use, by the machine's own
-- | terms: on the ZX Spectrum, all of them, or normal brightness only, or
-- | BRIGHT only (with black).
data MachinePaletteName = FullPalette | NormalPalette | BrightPalette

derive instance Eq MachinePaletteName
derive instance Generic MachinePaletteName _
instance Show MachinePaletteName where
  show = genericShow

-- | The output file's format: a PNG; for `--machine zx-spectrum` the
-- | Spectrum's own screen file or a tape image that loads and shows it;
-- | for either C64 screen a C64 program that shows it; for `--machine
-- | c64-hires` an Art Studio picture file, and for `--machine
-- | c64-multicolor` a Koala Painter one; for `--machine msx1-screen2` the
-- | MSX's screen file, which Disk BASIC's `BLOAD` shows.
data FormatName = Png | Scr | Tap | Prg | Art | Koa | Sc2

derive instance Eq FormatName
derive instance Generic FormatName _
instance Show FormatName where
  show = genericShow

-- | How the stored values turn into light, which the dithering then
-- | keeps: the library's five presets, `gammaOff` to `gammaSrgb`.
data GammaName = GammaOff | Gamma1p2 | Gamma1p5 | Gamma1p8 | GammaSrgb

derive instance Eq GammaName
derive instance Generic GammaName _
instance Show GammaName where
  show = genericShow

-- | Which quantizer to build — and so, which kind of error diffusion
-- | runs: a threshold always works on gray; levels work per channel
-- | (scalarED) on color input; a palette picks the nearest palette color
-- | for the whole pixel (vectorED). See "scalarED / vectorED" in CLAUDE.md.
-- | `Bayer` is levels with ordered dithering: the side of the Bayer map,
-- | and the number of levels (2 unless `--levels` says otherwise).
-- | `Machine` dithers to a machine's screen, whose cells each allow only
-- | a few colors; the machine defines them all. With `bayer`, the side of
-- | a Bayer map, it's ordered dithering inside the cells. `background` is
-- | the color code of the screen's background, for a screen that has one
-- | (the C64's multicolor screen: black, 0, unless `--machine-background`
-- | says otherwise), and `Nothing` for the others.
data QuantizerChoice
  = Threshold Number
  | Levels Int
  | Palette PaletteName
  | Bayer { side :: Int, levels :: Int }
  | Machine { name :: MachineName, palette :: MachinePaletteName, background :: Maybe Int, bayer :: Maybe Int }

derive instance Eq QuantizerChoice
derive instance Generic QuantizerChoice _
instance Show QuantizerChoice where
  show = genericShow

-- | The color under a picture's transparent parts, and around a fitted
-- | picture that doesn't fill the screen: each channel 0 to 255.
type Background = { r :: Int, g :: Int, b :: Int }

-- | The default background, as in puregrain lab.
white :: Background
white = { r: 255, g: 255, b: 255 }

-- | As `--background` takes it: six hex digits, lowercase.
backgroundHex :: Background -> String
backgroundHex c = joinWith "" (map two [ c.r, c.g, c.b ])
  where
  two v = (if v < 16 then "0" else "") <> Int.toStringAs hexadecimal v

type Options =
  { input :: String
  , output :: String
  , kernel :: KernelName
  , serpentine :: Boolean
  , quantizer :: QuantizerChoice
  , format :: FormatName
  , gray :: Boolean
  , gamma :: GammaName
  , background :: Background
  , fit :: Boolean
  -- `--tape-name`, given only with a tape output (`resolve`); without it,
  -- the tape is named after the output file (`Pipeline.tapeNameOf`).
  , tapeName :: Maybe String
  }

-- | What a command line asks for: the engine's self-check, or dithering.
data Command = CheckEngine | Dither Options

-- | Every kernel and palette the CLI offers. Each command-line name lives
-- | only in `kernelName`/`paletteName`: the parse tables and the help
-- | texts are all derived from these lists, so they can't drift apart.
-- | (The compiler checks that the name functions cover every constructor;
-- | it can't check these lists, so a new constructor must be added here.)
allKernels :: Array KernelName
allKernels =
  [ FloydSteinberg, Atkinson, JarvisJudiceNinke, Stucki, Burkes, Sierra3, Sierra2, SierraLite, Fan, ShiauFan, ShiauFan2, Ostromoukhov, ZhouFang, NoDiffusion ]

allPalettes :: Array PaletteName
allPalettes = [ BlackWhite, Websafe216, Cga16, Ansi16, Ansi256, C64, ZxSpectrum, Msx1 ]

allMachines :: Array MachineName
allMachines = [ ZxSpectrumScreen, C64HiresScreen, C64MulticolorScreen, Msx1Screen2 ]

allMachinePalettes :: Array MachinePaletteName
allMachinePalettes = [ FullPalette, NormalPalette, BrightPalette ]

allFormats :: Array FormatName
allFormats = [ Png, Scr, Tap, Prg, Art, Koa, Sc2 ]

allGammas :: Array GammaName
allGammas = [ GammaOff, Gamma1p2, Gamma1p5, Gamma1p8, GammaSrgb ]

kernels :: Array (Tuple String KernelName)
kernels = map (\k -> Tuple (kernelName k) k) allKernels

palettes :: Array (Tuple String PaletteName)
palettes = map (\p -> Tuple (paletteName p) p) allPalettes

machines :: Array (Tuple String MachineName)
machines = map (\m -> Tuple (machineName m) m) allMachines

machinePalettes :: Array (Tuple String MachinePaletteName)
machinePalettes = map (\p -> Tuple (machinePaletteName p) p) allMachinePalettes

formats :: Array (Tuple String FormatName)
formats = map (\f -> Tuple (formatName f) f) allFormats

gammas :: Array (Tuple String GammaName)
gammas = map (\g -> Tuple (gammaName g) g) allGammas

-- | "a, b or c"
orList :: Array String -> String
orList = listWith "or"

-- | "a, b and c"
andList :: Array String -> String
andList = listWith "and"

listWith :: String -> Array String -> String
listWith word names = case Array.unsnoc names of
  Just { init, last } | not (Array.null init) -> joinWith ", " init <> " " <> word <> " " <> last
  _ -> joinWith "" names

kernelName :: KernelName -> String
kernelName = case _ of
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
  NoDiffusion -> "none"

paletteName :: PaletteName -> String
paletteName = case _ of
  BlackWhite -> "bw"
  Websafe216 -> "websafe216"
  Cga16 -> "cga16"
  Ansi16 -> "ansi16"
  Ansi256 -> "ansi256"
  C64 -> "c64"
  -- Named by its color count, like cga16 and ansi16, so "zx-spectrum"
  -- means only the machine's screen (`--machine zx-spectrum`).
  ZxSpectrum -> "zx15"
  Msx1 -> "msx1"

machineName :: MachineName -> String
machineName = case _ of
  ZxSpectrumScreen -> "zx-spectrum"
  C64HiresScreen -> "c64-hires"
  C64MulticolorScreen -> "c64-multicolor"
  -- The machine and its mode, as "c64-hires" names them: SCREEN 2 is MSX
  -- BASIC's number for the mode (see Puregrain.Machine.Msx).
  Msx1Screen2 -> "msx1-screen2"

-- | The palettes a machine offers, by its own terms; the first is the
-- | default. No wildcard: a new machine must list its own.
machinePalettesOf :: MachineName -> Array MachinePaletteName
machinePalettesOf = case _ of
  ZxSpectrumScreen -> [ FullPalette, NormalPalette, BrightPalette ]
  C64HiresScreen -> [ FullPalette ]
  C64MulticolorScreen -> [ FullPalette ]
  Msx1Screen2 -> [ FullPalette ]

-- | The names of the colors a machine's screen may have as its background,
-- | by color code, the default (code 0) first; none for a screen without a
-- | background of its own. The C64's are its own colors' names, as C64
-- | users know them (C64-Wiki: Color), with "grey" as the C64 spells it.
-- | No wildcard: a new machine must say whether it has one.
backgroundNames :: MachineName -> Array String
backgroundNames = case _ of
  C64MulticolorScreen ->
    [ "black", "white", "red", "cyan", "purple", "green", "blue", "yellow", "orange", "brown"
    , "light-red", "dark-grey", "grey", "light-green", "light-blue", "light-grey"
    ]
  ZxSpectrumScreen -> []
  C64HiresScreen -> []
  Msx1Screen2 -> []

-- | The Spectrum's own terms: normal and BRIGHT.
machinePaletteName :: MachinePaletteName -> String
machinePaletteName = case _ of
  FullPalette -> "full"
  NormalPalette -> "normal"
  BrightPalette -> "bright"

formatName :: FormatName -> String
formatName = case _ of
  Png -> "png"
  Scr -> "scr"
  Tap -> "tap"
  Prg -> "prg"
  Art -> "art"
  Koa -> "koa"
  Sc2 -> "sc2"

-- | The extensions that name a format, in any case: its name, and for a
-- | Koala Painter file `.kla` too, the other name its files go by.
extensionsOf :: FormatName -> Array String
extensionsOf = case _ of
  Koa -> [ "koa", "kla" ]
  f -> [ formatName f ]

-- | `off`, not "1.0": in color management, gamma 1.0 means the values
-- | already are light, so "--gamma 1.0" alone could be read as linear
-- | light, the opposite of what it does. "1.0" and "1" are accepted for it
-- | (see `gammaChoice`).
gammaName :: GammaName -> String
gammaName = case _ of
  GammaOff -> "off"
  Gamma1p2 -> "1.2"
  Gamma1p5 -> "1.5"
  Gamma1p8 -> "1.8"
  GammaSrgb -> "srgb"

describeQuantizer :: QuantizerChoice -> String
describeQuantizer = case _ of
  Threshold t -> "threshold " <> show t
  Levels n -> show n <> " levels"
  Palette p -> "palette " <> paletteName p
  Bayer { side, levels } -> "Bayer " <> show side <> "x" <> show side <> ", " <> show levels <> " levels"
  Machine { name, palette, background, bayer } ->
    machineName name
      <> (if palette == FullPalette then "" else " (" <> machinePaletteName palette <> ")")
      -- Named only when it isn't the default, as the palette is.
      <> (case background of
        Just code | code /= 0 -> " on " <> backgroundName name code
        _ -> "")
      <> maybe "" (\side -> ", Bayer " <> show side <> "x" <> show side) bayer

-- | A background's name by its code, or the code for one without a name.
backgroundName :: MachineName -> Int -> String
backgroundName name code = fromMaybe (show code) (Array.index (backgroundNames name) code)

-- | A reader for one of a fixed set of names, listing them on a mistake.
oneOf :: forall a. String -> Array (Tuple String a) -> ReadM a
oneOf what choices = eitherReader \s ->
  case Array.find (\(Tuple name _) -> name == s) choices of
    Just (Tuple _ a) -> Right a
    Nothing -> Left ("unknown " <> what <> " \"" <> s <> "\"; use one of: " <> joinWith ", " (map fst choices))

levelCount :: ReadM Int
levelCount = eitherReader \s ->
  case Int.fromString s of
    Just n | n >= 2 -> Right n
    _ -> Left ("levels must be a whole number >= 2, got \"" <> s <> "\"")

-- | The side of a Bayer map: a power of 2 from 2 to 16. (With 8-bit
-- | input, 16 × 16 already gives 256 thresholds, one per input level; the
-- | library itself takes any power of 2.)
bayerSide :: ReadM Int
bayerSide = eitherReader \s ->
  case Int.fromString s of
    Just n | Array.elem n [ 2, 4, 8, 16 ] -> Right n
    _ -> Left ("bayer must be a power of 2 from 2 to 16 (the matrix side), got \"" <> s <> "\"")

-- | A gamma's name, or "1.0" or "1" for `off`. A mistake lists the five
-- | names only.
gammaChoice :: ReadM GammaName
gammaChoice = eitherReader \s ->
  case Array.find (\(Tuple name _) -> name == s) (gammas <> [ Tuple "1.0" GammaOff, Tuple "1" GammaOff ]) of
    Just (Tuple _ g) -> Right g
    Nothing -> Left ("unknown gamma \"" <> s <> "\"; use one of: " <> joinWith ", " (map fst gammas))

-- | `--background`'s color: six hex digits, `RRGGBB`, in any case. Without
-- | a `#`, which a shell takes for a comment unless it's quoted; a quoted
-- | one is rejected with the advice to drop it.
backgroundColor :: ReadM Background
backgroundColor = eitherReader \s ->
  if CodeUnits.take 1 s == "#" then Left ("write the background without its #: --background " <> CodeUnits.drop 1 s)
  else case Array.all hexDigit (CodeUnits.toCharArray s), CodeUnits.length s == 6 of
    true, true -> case map (\i -> Int.fromStringAs hexadecimal (CodeUnits.slice i (i + 2) s)) [ 0, 2, 4 ] of
      [ Just r, Just g, Just b ] -> Right { r, g, b }
      _ -> wrong s
    _, _ -> wrong s
  where
  hexDigit c = CodeUnits.contains (Pattern (CodeUnits.singleton c)) "0123456789abcdefABCDEF"
  wrong s = Left ("the background must be six hex digits, RRGGBB (ffffff is white), got \"" <> s <> "\"")

-- | A tape's name when its output file's name leaves nothing printable
-- | (`фото.tap`), as puregrain lab names it (decision 21 in
-- | web/ROADMAP.md); the library would write 10 spaces.
defaultTapeName :: String
defaultTapeName = "puregrain"

-- | `--tape-name`'s name: 1 to 10 characters, printable ASCII (codes 32 to
-- | 126), what a Spectrum tape's header holds. Rejected rather than cut, as
-- | the name was typed on purpose; empty rejected too, most likely a
-- | script's empty variable.
tapeNameValue :: ReadM String
tapeNameValue = eitherReader \s ->
  let
    codes = map toCharCode (CodeUnits.toCharArray s)
  in
    if s == "" then Left "a tape name needs at least one character"
    else if Array.length codes > 10 then Left ("a tape name has at most 10 characters, \"" <> s <> "\" has " <> show (Array.length codes))
    else if Array.any (\c -> c < 32 || c > 126) codes then Left ("a tape name may hold only printable ASCII characters (codes 32 to 126), \"" <> s <> "\" has others")
    else Right s

-- | At most one of --threshold, --levels and --palette; none means the
-- | default, which depends on --bayer (see `resolve`).
quantizer :: Parser (Maybe QuantizerChoice)
quantizer = optional $
  (Threshold <$> option number
      (long "threshold" <> metavar "T" <> help "1-bit gray: below T black, else white (the default, with T = 128)"))
    <|> (Levels <$> option levelCount
      (long "levels" <> metavar "N" <> help "N evenly spaced levels per channel (scalarED on color input)"))
    <|> (Palette <$> option (oneOf "palette" palettes)
      ( long "palette" <> metavar "NAME"
          <> help ("nearest palette color, whole pixel (vectorED): " <> orList (map fst palettes))
      ))

-- | What optparse can check on its own. `--bayer` and `--machine` are
-- | separate options, and `resolve` checks how they combine with the
-- | others.
type RawOptions =
  { input :: String
  , output :: String
  , kernel :: Maybe KernelName
  , serpentine :: Boolean
  , quantizer :: Maybe QuantizerChoice
  , bayer :: Maybe Int
  , machine :: Maybe MachineName
  , machinePalette :: Maybe MachinePaletteName
  , machineBackground :: Maybe String
  , format :: Maybe FormatName
  , gray :: Boolean
  , gamma :: GammaName
  , background :: Background
  , fit :: Boolean
  , tapeName :: Maybe String
  }

rawOptions :: Parser RawOptions
rawOptions = ado
  input <- strArgument (metavar "INPUT.png" <> help "image to dither (any PNG; transparent parts are put onto --background)")
  output <- strArgument
    ( metavar "OUTPUT"
        <> help ("where to write the result; its extension, " <> orList (map ("." <> _) (Array.concatMap extensionsOf allFormats)) <> ", picks the format unless --format is given")
    )
  -- No `value` here: the default depends on --bayer (see `resolve`).
  kernel <- optional $ option (oneOf "kernel" kernels)
    ( long "kernel" <> short 'k' <> metavar "NAME"
        <> help
          ( "error-diffusion kernel (none: no diffusion; " <> kernelName Ostromoukhov <> ": weights by the pixel's tone, always serpentine; "
              <> kernelName ZhouFang <> ": weights by tone and a threshold raised by noise, always serpentine, not with --bayer): " <> orList (map fst kernels) <> " (default: "
              <> kernelName FloydSteinberg <> "; " <> kernelName NoDiffusion <> " with --bayer)"
          )
    )
  serpentine <- switch
    ( long "serpentine"
        <> help
          ( "serpentine scanning: every other row right to left, with the kernel mirrored there, against the patterns of rows all scanned one way; needs error diffusion, so not with --kernel "
              <> kernelName NoDiffusion <> " or --bayer alone"
          )
    )
  q <- quantizer
  bayer <- optional $ option bayerSide
    ( long "bayer" <> metavar "N"
        <> help "ordered dithering with the N x N Bayer map (N = 2, 4, 8 or 16), over --levels (default 2) or inside --machine's cells; no error diffusion unless --kernel is given"
    )
  machine <- optional $ option (oneOf "machine" machines)
    ( long "machine" <> metavar "NAME"
        <> help ("dither to a machine's screen, a few colors per cell: " <> orList (map fst machines))
    )
  machinePalette <- optional $ option (oneOf "machine palette" machinePalettes)
    ( long "machine-palette" <> metavar "NAME"
        <> help
          ( "which of the machine's colors the cells may use: " <> orList (map fst machinePalettes)
              <> " (default: " <> machinePaletteName FullPalette <> "); for " <> machineName ZxSpectrumScreen <> ", "
              <> machinePaletteName NormalPalette <> " is without BRIGHT, " <> machinePaletteName BrightPalette
              <> " BRIGHT only; " <> andList (map machineName onlyFull) <> " offer only " <> machinePaletteName FullPalette
          )
    )
  -- The name is checked in `resolve`, which knows the machine.
  machineBackground <- optional $ strOption
    ( long "machine-background" <> metavar "COLOR"
        <> help
          ( "the screen's background color, for --machine " <> machineName C64MulticolorScreen
              <> ", which every cell shares: a C64 color's name or code, "
              <> listWith "or" (Array.mapWithIndex (\code name -> name <> " (" <> show code <> ")") (backgroundNames C64MulticolorScreen))
              <> " (default: " <> backgroundName C64MulticolorScreen 0 <> ")"
          )
    )
  -- No `value` here: without --format, the output's extension decides (see `resolve`).
  format <- optional $ option (oneOf "format" formats)
    ( long "format" <> metavar "NAME"
        <> help
          ( "output file format: " <> orList (map fst formats) <> " (default: from OUTPUT's extension); " <> formatName Scr
              <> " is the ZX Spectrum's screen file, " <> formatName Tap
              <> " a tape image that loads and shows it, for --machine " <> machineName ZxSpectrumScreen
              <> " on a 256x192 image; " <> formatName Prg <> " a C64 program that shows it, for --machine "
              <> machineName C64HiresScreen <> " or " <> machineName C64MulticolorScreen <> ", "
              <> formatName Art <> " an Art Studio picture, for --machine " <> machineName C64HiresScreen <> ", and "
              <> formatName Koa <> " (also .kla) a Koala Painter picture, for --machine " <> machineName C64MulticolorScreen
              <> ", on a 320x200 image; " <> formatName Sc2 <> " the MSX screen file that BLOAD shows, for --machine "
              <> machineName Msx1Screen2 <> " on a 256x192 image"
          )
    )
  tapeName <- optional $ option tapeNameValue
    ( long "tape-name" <> metavar "NAME"
        <> help
          ( "the name on a tape (" <> formatName Tap
              <> " output), which the Spectrum shows while loading it: 1 to 10 printable ASCII characters (default: the output file's name without its directory and extension, printable ASCII only, cut to 10; "
              <> defaultTapeName
              <> " when nothing is left)"
          )
    )
  gray <- switch
    ( long "gray"
        <> help ("convert a color input to gray first: luma with --gamma " <> gammaName GammaOff <> ", else the gray that gives off as much light as the color")
    )
  gamma <- option gammaChoice
    ( long "gamma" <> metavar "NAME" <> value GammaOff
        <> help
          ( "how the stored values turn into light, which the dithering then keeps: " <> gammaName GammaOff
              <> " (the default, also 1.0), " <> orList (map gammaName (Array.drop 1 allGammas))
              <> " (linear light); it doesn't adjust the picture"
          )
    )
  background <- option backgroundColor
    ( long "background" <> metavar "RRGGBB" <> value white
        <> help "the color under transparent parts, and around a picture --fit leaves smaller than the screen: six hex digits, without # (default: ffffff, white); mixed in the light of --gamma"
    )
  fit <- switch
    ( long "fit"
        <> help "fit the picture to --machine's screen: scaled down, never up, to cover it, centered, cropped where it overflows, --background where it doesn't reach; by area averaging, in the light of --gamma"
    )
  in { input, output, kernel, serpentine, quantizer: q, bayer, machine, machinePalette, machineBackground, format, gray, gamma, background, fit, tapeName }
  where
  onlyFull = Array.filter (\m -> machinePalettesOf m == [ FullPalette ]) allMachines

-- | The engine's self-check, a mode of its own, or dithering.
data RawCommand = RawCheckEngine | RawDither RawOptions

rawCommand :: Parser RawCommand
rawCommand =
  flag' RawCheckEngine
    ( long "check-engine"
        <> help "check that this JavaScript engine computes the light curves (--gamma) exactly as the reference does, then exit: 0 if it does, 1 if not"
    )
    <|> (RawDither <$> rawOptions)

-- | The command's name, as users type it (the npm package's `bin`): the
-- | name the CLI gives itself in its help, its usage line and `--version`.
-- | Fixed rather than taken from the script's file name, which an npm link
-- | or Windows' wrapper would make `cli.mjs`. The workspace package stays
-- | `puregrain-cli`, a name for developers.
programName :: String
programName = "puregrain"

-- | The CLI's version: the library's, since the CLI isn't released on its
-- | own (a release tag holds both). It must equal `package.publish.version`
-- | in the root `spago.yaml`, which `OptionsSpec` checks, so a release
-- | commit that forgets it fails `npm run check`. A constant rather than
-- | `spago.yaml` read at run time: a bundled CLI, on npm later, won't have
-- | that file.
version :: String
version = "0.7.0"

parserInfo :: ParserInfo RawCommand
parserInfo = info (rawCommand <**> versionOption <**> helper)
  ( fullDesc
      <> header (programName <> " - error-diffusion and ordered dithering of PNG images")
      <> progDesc
        ( "Dithers INPUT.png into OUTPUT, whose extension picks the format unless --format is given. "
            <> "Use at most one of --threshold, --levels, --palette; "
            <> "--bayer N gives ordered dithering, over --levels, black and white, or inside --machine's cells; without --kernel it passes no error on. "
            <> "Gray input (or --gray) gives a grayscale PNG; color input with --levels, --bayer "
            <> "or --palette gives an RGB PNG. --machine zx-spectrum dithers to the ZX Spectrum's "
            <> "screen, two colors per 8x8 cell; as .scr or .tap it writes the Spectrum's own screen file "
            <> "or a tape image. --machine c64-hires dithers to the Commodore 64's hires screen, also "
            <> "two colors per 8x8 cell; as .prg it writes a C64 program that shows it, as .art an "
            <> "Art Studio picture. --machine c64-multicolor dithers to its multicolor screen, pixels "
            <> "twice as wide, the background and up to three colors per cell; as .prg it writes a C64 "
            <> "program that shows it, as .koa (or .kla) a Koala Painter picture. --machine msx1-screen2 dithers to the MSX1's SCREEN 2, two colors per "
            <> "8x1 cell; as .sc2 it writes the screen file that MSX Disk BASIC loads with BLOAD. "
            <> "--fit fits a picture of any size to the machine's screen; a picture's transparent parts are put onto --background. --gamma keeps the light by a curve instead of the stored values' average; "
            <> "--check-engine checks the curves' arithmetic on this JavaScript engine."
        )
  )

-- | `--version`: prints the version and exits with 0, as `--help` does.
versionOption :: forall a. Parser (a -> a)
versionOption = infoOption (programName <> " " <> version)
  (long "version" <> help "Show the version (the puregrain library's) and exit")

-- | The checks across options that optparse can't express: `--bayer`
-- | works over levels or inside a machine's cells, so it combines with
-- | `--levels` or `--machine` and nothing else; `--machine` defines all
-- | the colors, so it combines with none of the quantizer options
-- | (`--kernel` and `--gray` work with everything); `--machine-palette`
-- | picks among the machine's colors, so it needs `--machine`, and
-- | `--machine-background` a machine whose screen has a background, the
-- | C64's multicolor one; a machine's file holds that machine's screen, so
-- | `scr` and `tap` output need `--machine zx-spectrum`, `prg` either
-- | C64 screen, `art` `--machine c64-hires`, `koa` `--machine
-- | c64-multicolor`, and `sc2` `--machine msx1-screen2`. Without `--format`, the output's
-- | extension picks the format, and an extension that names none is
-- | rejected with advice; an explicit `--format` always wins, so
-- | `--format png` writes a PNG under any name. Without `--kernel`, the kernel is
-- | Floyd–Steinberg, except with `--bayer`: there it's none, so `--bayer`
-- | alone is pure ordered dithering. With `--bayer` the kernel decides
-- | which method runs, pure or the hybrid, so that's the one mode with a
-- | default of its own. `--serpentine` changes the direction the error
-- | travels in, so it needs a kernel that passes some on: not `none`,
-- | which is also `--bayer`'s default; without one it would silently
-- | change nothing. Zhou-Fang raises the threshold by noise, which
-- | ordered dithering would ignore, since its map sets the threshold
-- | already: so not with `--bayer`, in levels or in cells. `--fit` fits
-- | the picture to a machine's screen, so it needs `--machine`.
-- | `--background` is accepted with every mode, also where it doesn't
-- | show (an opaque picture, not fitted): the CLI knows only after reading
-- | the picture, and a default that does nothing is normal. `--tape-name`
-- | names a tape, so it needs a `tap` output.
resolve :: RawOptions -> Either String Options
resolve raw = ado
  quantizer <- case raw.machine of
    Just m -> machineChoice m
    Nothing ->
      if isJust raw.machinePalette then Left "--machine-palette needs --machine: it picks among a machine's colors"
      else if isJust raw.machineBackground then Left ("--machine-background needs --machine " <> backgroundMachines <> ": it sets the background of a machine's screen")
      else quantizerChoice
  format <- formatOf raw.format raw.output >>= formatChoice
  serpentine <- serpentineChoice
  _ <- kernelChoice
  fit <- fitChoice
  tapeName <- tapeNameChoice
  in { input: raw.input, output: raw.output, kernel, serpentine, quantizer, format, gray: raw.gray, gamma: raw.gamma, background: raw.background, fit, tapeName }
  where
  defaultKernel = if isJust raw.bayer then NoDiffusion else FloydSteinberg
  kernel = fromMaybe defaultKernel raw.kernel
  kernelChoice
    | kernel == ZhouFang && isJust raw.bayer =
        Left ("--kernel " <> kernelName ZhouFang <> " can't be combined with --bayer: the Bayer map sets the threshold already, so Zhou-Fang's noise would be ignored; --kernel " <> kernelName Ostromoukhov <> " gives the hybrid with weights by tone")
    | otherwise = Right unit
  fitChoice
    | raw.fit && not (isJust raw.machine) = Left "--fit needs --machine: it fits the picture to a machine's screen"
    | otherwise = Right raw.fit
  tapeNameChoice = case raw.tapeName of
    Nothing -> Right Nothing
    Just name -> formatOf raw.format raw.output >>= \f ->
      if f == Tap then Right (Just name)
      else Left ("--tape-name needs a tape: a ." <> formatName Tap <> " output, or --format " <> formatName Tap <> "; only a tape has a name")
  serpentineChoice
    | not raw.serpentine || kernel /= NoDiffusion = Right raw.serpentine
    | isJust raw.kernel = Left ("--serpentine needs error diffusion: with --kernel " <> kernelName NoDiffusion <> ", no error is passed on, so the rows' direction changes nothing")
    | otherwise = Left "--serpentine needs error diffusion: --bayer alone passes no error on, so the rows' direction changes nothing; add --kernel NAME for the hybrid"
  machineChoice m = case raw.quantizer of
    Nothing -> ado
      palette <- paletteChoice m (fromMaybe FullPalette raw.machinePalette)
      background <- backgroundChoice m
      in Machine { name: m, palette, background, bayer: raw.bayer }
    Just _ -> Left "--machine can't be combined with --threshold, --levels or --palette: the machine defines the colors"
  backgroundMachines = orList (map machineName (Array.filter (not <<< Array.null <<< backgroundNames) allMachines))
  -- A name, or a code written as a number is (`show`), so "06" isn't one.
  backgroundChoice m = case raw.machineBackground, backgroundNames m of
    Nothing, [] -> Right Nothing
    Nothing, _ -> Right (Just 0)
    Just _, [] ->
      Left ("--machine-background works only with --machine " <> backgroundMachines <> ": " <> machineName m <> "'s screen has no background of its own")
    Just s, names -> case Array.findIndex (_ == s) names <|> Array.find (\code -> show code == s) (Array.range 0 (Array.length names - 1)) of
      Just code -> Right (Just code)
      Nothing -> Left
        ( "unknown machine background \"" <> s <> "\" for " <> machineName m <> "; use a color's name or code: "
            <> joinWith ", " (Array.mapWithIndex (\code name -> name <> " (" <> show code <> ")") names)
        )
  quantizerChoice = case raw.quantizer, raw.bayer of
    Nothing, Nothing -> Right (Threshold 128.0)
    Nothing, Just side -> Right (Bayer { side, levels: 2 })
    Just (Levels levels), Just side -> Right (Bayer { side, levels })
    Just (Palette _), Just _ ->
      Left "--bayer can't be combined with --palette: ordered dithering against a palette isn't supported (see docs/ordered-dithering.md)"
    -- --threshold, or anything else that isn't levels.
    Just _, Just _ ->
      Left "--bayer works over levels: use it alone (2 levels) or with --levels N, not with --threshold"
    Just q, Nothing -> Right q
  paletteChoice m p =
    if Array.elem p (machinePalettesOf m) then Right p
    else Left
      ( "--machine-palette " <> machinePaletteName p <> " isn't one of " <> machineName m
          <> "'s palettes; use one of: " <> joinWith ", " (map machinePaletteName (machinePalettesOf m))
      )
  formatChoice format = case fileOf format of
    Nothing -> Right format
    Just file
      | maybe false (\m -> Array.elem m file.machines) raw.machine -> Right format
      | otherwise -> Left (formatName format <> " output needs --machine " <> orList (map machineName file.machines) <> ": the file holds " <> file.holds)

-- | The machines whose screens a format's file holds, and what to call such
-- | a screen; `Nothing` for a PNG, which holds any picture. No wildcard: a
-- | new format must name its machines.
fileOf :: FormatName -> Maybe { machines :: Array MachineName, holds :: String }
fileOf = case _ of
  Png -> Nothing
  Scr -> Just zx
  Tap -> Just zx
  Prg -> Just { machines: [ C64HiresScreen, C64MulticolorScreen ], holds: "a C64 screen" }
  Art -> Just { machines: [ C64HiresScreen ], holds: "a C64 hires screen" }
  Koa -> Just { machines: [ C64MulticolorScreen ], holds: "a C64 multicolor screen" }
  Sc2 -> Just { machines: [ Msx1Screen2 ], holds: "an MSX1 SCREEN 2" }
  where
  zx = { machines: [ ZxSpectrumScreen ], holds: "a ZX Spectrum screen" }

-- | The output format: `--format` if given, else the one the output
-- | file's extension names (`extensionsOf`), in any case. `Left` with
-- | advice when the extension names none.
formatOf :: Maybe FormatName -> String -> Either String FormatName
formatOf given output = case given of
  Just f -> Right f
  Nothing -> case Array.find (\f -> Array.elem (toLower (splitFileName output).extension) (extensionsOf f)) allFormats of
    Just f -> Right f
    Nothing -> Left
      ( "can't tell the output format from \"" <> output <> "\": name it "
          <> orList (map ("." <> _) (Array.concatMap extensionsOf allFormats)) <> ", or give --format "
          <> orList (map formatName allFormats)
      )

-- | A path's file name, without its directory, split into the stem and
-- | the extension: what follows the last dot, without it, or "" for none.
-- | A leading dot starts a hidden file's name, not an extension. Both `/`
-- | and `\` separate directories.
splitFileName :: String -> { stem :: String, extension :: String }
splitFileName path = case CodeUnits.lastIndexOf (Pattern ".") file of
  Just i | i > 0 -> { stem: CodeUnits.take i file, extension: CodeUnits.drop (i + 1) file }
  _ -> { stem: file, extension: "" }
  where
  file = fromMaybe path (Array.last (split (Pattern "/") (replaceAll (Pattern "\\") (Replacement "/") path)))

-- | Parses a command line (without the program name): optparse's own
-- | checks, then `resolve` for dithering. A rejection by `resolve` becomes
-- | an ordinary optparse failure, so it's reported, and exits, like any
-- | other.
parseOptions :: Array String -> ParserResult Command
parseOptions args = case execParserPure defaultPrefs parserInfo args of
  Success RawCheckEngine -> Success CheckEngine
  Success (RawDither raw) -> case resolve raw of
    Right opts -> Success (Dither opts)
    Left message -> Failure (parserFailure defaultPrefs parserInfo (ErrorMsg message) [])
  Failure failure -> Failure failure
  CompletionInvoked completion -> CompletionInvoked completion
