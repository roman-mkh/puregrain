-- | All the texts the web UI shows, in one place, so that a translation
-- | could replace them later (decision 12 in web/ROADMAP.md).
module Puregrain.Web.Text (texts) where

import Prelude

import Data.Array as Array
import Data.Maybe (Maybe(..), fromMaybe, maybe)
import Data.String.CodeUnits as CodeUnits
import Data.String.Common (joinWith, replaceAll, toLower, toUpper)
import Data.String.Pattern (Pattern(..), Replacement(..))
import Puregrain.Web.Download (Format(..))
import Puregrain.Web.Estimate (TimeLeft)
import Puregrain.Web.Prepare (Placement, isCropped, isScaledDown, leavesBackground)
import Puregrain.Web.Settings (Colors(..), GammaName(..), KernelName(..), MachineName(..), MachinePaletteName(..), PaletteName(..), Settings, Target(..), scansSerpentine, screenBackgroundsOf, screenSizeOf)
import Puregrain.Web.Status (EngineCheck(..), LoadFailure(..))

texts
  :: { title :: String
     , labName :: String
     , tagline :: String
     , taglineShort :: String
     , help :: String
     , source :: String
     , helpTip :: String
     , sourceTip :: String
     , newTab :: String -> String
     , darkTheme :: String
     , toLightTheme :: String
     , toDarkTheme :: String
     , engineName :: EngineCheck -> String
     , engineStatus :: EngineCheck -> String
     , engineDetails :: String
     , linksLabel :: String
     , settingsLabel :: String
     , pictureLabel :: String
     , skipToSettings :: String
     , skipToPicture :: String
     , originalNamed :: String -> String
     , resultNamed :: Settings -> String
     , describe :: Settings -> String
     , versions :: String -> Array String
     , codeLicense :: String
     , logoLicense :: String
     , onGitHub :: String
     , picture :: String
     , chooseFirst :: String
     , chooseAnother :: String
     , dropHint :: { before :: String, paste :: String, afterPaste :: String, beforeSample :: String, sample :: String, after :: String }
     , pasteOne :: { before :: String, link :: String, after :: String }
     , pasteKeys :: Boolean -> String
     , pictureSize :: { width :: Int, height :: Int } -> String
     , targetLine :: Target -> String
     , palettesGroup :: String
     , kernelsLikeFloydSteinberg :: String
     , kernelsLikeJarvisJudiceNinke :: String
     , kernelsWeightsByTone :: String
     , fewerLevels :: String
     , moreLevels :: String
     , method :: String
     , useBayer2 :: String
     , hideSettings :: String
     , showSettings :: String
     , apply :: String
     , dropTitle :: String
     , dropOr :: String
     , formats :: String
     , trySample :: { before :: String, link :: String, after :: String }
     , description :: String
     , promises :: String
     , loading :: String -> String
     , loadFailure :: LoadFailure -> Boolean -> String
     , dropToLoad :: String
     , original :: String
     , result :: String
     , showWholeOriginal :: String
     , showWholeResult :: String
     , zoom :: String
     , zoomLevel :: Int -> String
     , target :: String
     , targetName :: Target -> String
     , colors :: String
     , colorsOriginal :: String
     , colorsThreshold :: String
     , colorsLevels :: String
     , palette :: PaletteName -> String
     , machinePalette :: MachineName -> MachinePaletteName -> String
     , screenBackground :: String
     , screenBackgroundNote :: String
     , screenBackgroundName :: MachineName -> Int -> String
     , screenBackgroundChosen :: String
     , sizeNote :: MachineName -> { width :: Int, height :: Int } -> String
     , fitChoice :: String
     , fitted :: MachineName -> { picture :: { width :: Int, height :: Int }, placement :: Placement } -> String
     , background :: String
     , transparentParts :: String
     , thresholdValue :: String
     , levelsValue :: String
     , kernel :: String
     , kernelName :: KernelName -> String
     , bayer :: String
     , bayerOff :: String
     , bayerSide :: Int -> String
     , bayerNeedsLevels :: String
     , bayerNotWithZhouFang :: String
     , gammaNoEffect :: String
     , gamma :: String
     , gammaName :: GammaName -> String
     , flatCells :: String
     , serpentine :: String
     , gray :: String
     , originalShown :: String
     , originalShownPhone :: String
     , loadedPicture :: { name :: String, width :: Int, height :: Int } -> String
     , ditheringNow :: String
     , done :: Settings -> String
     , dithering :: { done :: Int, total :: Int, left :: Maybe TimeLeft } -> String
     , ditheringLabel :: String
     , timeLeft :: TimeLeft -> String
     , cancel :: String
     , cancelled :: String
     , ditherFailed :: String -> String
     , outOfMemory :: String
     , nextHint :: String
     , split :: String
     , splitValue :: Int -> Int -> String
     , downloadAs :: Format -> String
     , formatName :: Format -> String
     , needsScreen :: { width :: Int, height :: Int } -> String
     , moreFormats :: String
     , saveFailed :: String
     , commandLine :: String
     , commandTip :: String
     , commandHeading :: { before :: String, after :: String }
     , commandFormat :: String
     , formatLabel :: Format -> String
     , tapeNote :: String
     , copyCommand :: String
     , copied :: String
     , commandCopied :: String
     , copyFailed :: Boolean -> String
     , commandNeeds :: { before :: String, link :: String, after :: String }
     , commandNotFitted :: String
     , commandNotTransparent :: String
     , commandNameNotQuotable :: String
     , withKeys :: String -> String -> String
     , chooseKeys :: String
     , downloadKeys :: String
     , cancelKeys :: String
     }
texts =
  { title: "puregrain"
  -- The header and the footer (decisions 29 and 32): the page is
  -- "puregrain lab", the library "puregrain".
  , labName: "lab"
  , tagline: "Exact classic and retro dithering in your browser. Your pictures are never uploaded."
  , taglineShort: "Your pictures are never uploaded."
  , help: "Help"
  , source: "Source"
  -- The header's icon links (v2.11), and every link that leaves the lab,
  -- which opens in a new tab so the picture stays: they say so.
  , helpTip: "Help: how to use the lab"
  , sourceTip: "Source code on GitHub"
  , newTab: \name -> name <> " (opens in a new tab)"
  , darkTheme: "Dark theme"
  -- The theme switch's tooltip, which says what a click does; its name
  -- for screen readers stays "Dark theme", pressed or not.
  , toLightTheme: "Switch to the light theme"
  , toDarkTheme: "Switch to the dark theme"
  -- The engine check (v2.3): the icon's name for screen
  -- readers, and its popup's sentence, also said once when it fails.
  , engineName: case _ of
      EngineChecking -> "Engine check: running"
      EnginePassed -> "Engine check: passed"
      EngineFailed _ -> "Engine check: failed"
      EngineNotRun -> "Engine check: couldn't run"
  , engineStatus: case _ of
      EngineChecking -> "Checking this browser's arithmetic…"
      EnginePassed -> "Engine check passed: with a gamma, the same results as the command-line tool."
      EngineFailed _ -> "Engine check failed: with a gamma, results here may differ from the command-line tool's."
      EngineNotRun -> "Engine check couldn't run."
  , engineDetails: "Details in Help"
  , linksLabel: "Links"
  , settingsLabel: "Settings"
  , pictureLabel: "The picture"
  -- Shown on the first Tab (decision 33).
  , skipToSettings: "Skip to the settings"
  , skipToPicture: "Skip to the picture"
  -- The pictures' names for screen readers, and the result's description
  -- in the menus' words: "4 levels, Atkinson".
  , originalNamed: \name -> "The original: " <> name
  , resultNamed: \settings -> "The result: " <> texts.describe settings
  , describe: \settings ->
      joinWith ", "
        ( ( case settings.target of
              AnyScreen -> []
              Machine machine -> [ describedMachine machine ]
          )
            <>
              ( case settings.colors of
                  Original -> []
                  Threshold t -> [ "threshold " <> show t ]
                  Levels n -> [ show n <> " levels" ]
                  Palette p -> [ texts.palette p ]
                  -- A screen's background named when it isn't the default, as
                  -- in the CLI's report: "16 colors on dark grey".
                  MachineColors p -> case settings.target of
                    Machine machine ->
                      [ texts.machinePalette machine p
                          <> (if settings.screenBackground /= 0 && not (Array.null (screenBackgroundsOf machine)) then " on " <> toLowerFirst (texts.screenBackgroundName machine settings.screenBackground) else "")
                      ]
                    AnyScreen -> []
              )
            <> (if settings.kernel == NoDiffusion then [] else [ texts.kernelName settings.kernel ])
            <> (if scansSerpentine settings then [ "serpentine" ] else [])
            <> maybe [] (\side -> [ "ordered dithering " <> texts.bayerSide side ]) settings.bayer
            <> (if settings.gamma == GammaOff then [] else [ "gamma " <> texts.gammaName settings.gamma ])
            <> (if settings.gray then [ "gray first" ] else [])
        )
  -- In parts that the footer keeps whole, so that a narrow screen breaks
  -- the line after the comma, not between "puregrain" and its version.
  , versions: \library -> if library == "" then [ "puregrain lab v2.13" ] else [ "puregrain lab v2.13,", "powered by puregrain " <> library ]
  , codeLicense: "The code: MIT"
  , logoLicense: "Logo terms"
  , onGitHub: "puregrain on GitHub"
  , picture: "Picture"
  -- The settings' column (decision 31): its numbered steps.
  , chooseFirst: "Choose a picture…"
  , chooseAnother: "Choose another…"
  -- Under the chooser before the first picture: dropping, pasting (v2.6)
  -- and the sample picture's link (decision 35), in parts around the
  -- links, so that a translation can place them; the paste key goes after
  -- `afterPaste`.
  , dropHint: { before: "Or drop one anywhere on this page, ", paste: "paste", afterPaste: " one", beforeSample: ", or ", sample: "try the sample picture", after: "." }
  -- Under "Choose a picture…" in the drop zone, and under "Choose
  -- another…" in step 1 (v2.6): "paste" reads the clipboard; the key
  -- follows, on a Mac Cmd+V, the only key its paste event comes with.
  , pasteOne: { before: "or ", link: "paste", after: " one" }
  , pasteKeys: \mac -> if mac then "⌘V" else "Ctrl+V"
  , pictureSize: \p -> show p.width <> " × " <> show p.height <> " pixels"
  , targetLine: case _ of
      AnyScreen -> "any size, the colors you choose"
      -- Its pixels twice as wide, its background shared by every cell.
      Machine C64MulticolorScreen -> "320 × 200, wide pixels, 4 colors per cell"
      Machine m ->
        let
          s = screenSizeOf m
        in
          show s.width <> " × " <> show s.height <> ", 2 colors per " <> cellOf m <> " cell"
  , palettesGroup: "Palettes"
  -- The kernel menu's groups, by the original each kernel derives from.
  , kernelsLikeFloydSteinberg: "Like Floyd-Steinberg"
  , kernelsLikeJarvisJudiceNinke: "Like Jarvis-Judice-Ninke"
  , kernelsWeightsByTone: "Weights by tone"
  , fewerLevels: "Fewer levels"
  , moreLevels: "More levels"
  , method: "Method"
  , useBayer2: "Use 2×2"
  , hideSettings: "Hide the settings"
  , showSettings: "Show the settings"
  -- The phone's settings panel closes with it, and dithers then.
  , apply: "Apply"
  -- The empty picture area (decisions 29 and 30): the drop zone, how to
  -- start, and the promises.
  , dropTitle: "Drop a picture here"
  , dropOr: "or"
  , formats: "PNG, JPEG, GIF, WebP or BMP."
  , trySample: { before: "Or ", link: "try the sample picture", after: "." }
  , description: "Choose a target, colors and a method in the settings: the result shows beside the original, to compare, and saves as a PNG, or as a ZX Spectrum's, a C64's or an MSX's own files."
  , promises: "Everything runs in your browser: your pictures are never uploaded. No ads, no registration, no tracking, and it's free."
  , loading: \name -> "Loading " <> name <> "…"
  -- Why a picture couldn't be loaded; `kept` when one is shown, which stays.
  , loadFailure: \failure kept -> case failure of
      NotAPicture name -> name <> (if kept then " isn't a picture; the current one stays." else " isn't a picture.")
      SampleFailed -> "The sample picture couldn't be loaded."
      NothingToPaste -> "There's no picture on the clipboard: copy one first, with \"Copy image\" on a web page, or take a screenshot."
      ClipboardRefused -> "The browser didn't let the page read the clipboard. If it shows a \"Paste\" button by the pointer, click that one."
      AddressFailed site ->
        (if site == "" then "The picture couldn't be read from its address" else "The picture couldn't be fetched from " <> site)
          <> ": the site doesn't let other pages read its pictures, or can't be reached. Copy the picture itself and paste it instead."
  , dropToLoad: "Drop to load the picture"
  -- Above the picture's corners, either side of the split.
  , original: "Original"
  , result: "Result"
  , showWholeOriginal: "Show the whole original"
  , showWholeResult: "Show the whole result"
  , zoom: "Zoom"
  , zoomLevel: \zoom -> show zoom <> "×"
  , target: "Target"
  , targetName: case _ of
      AnyScreen -> "Any screen"
      Machine ZxSpectrumScreen -> "ZX Spectrum"
      Machine C64HiresScreen -> "Commodore 64, hires"
      Machine C64MulticolorScreen -> "Commodore 64, multicolor"
      Machine Msx1Screen2 -> "MSX1"
  , colors: "Colors"
  , colorsOriginal: "None: the original"
  , colorsThreshold: "Gray, black and white at a threshold"
  , colorsLevels: "Levels per channel"
  -- Shown in the colors' menu under "Palettes".
  , palette: case _ of
      BlackWhite -> "Black and white"
      Websafe216 -> "Web-safe, 216 colors"
      Cga16 -> "CGA, EGA, VGA, 16 colors"
      Ansi16 -> "ANSI terminal, 16 colors"
      Ansi256 -> "xterm, 256 colors"
      C64 -> "Commodore 64, 16 colors"
      ZxSpectrum -> "ZX Spectrum, 15 colors"
      Msx1 -> "MSX1, 15 colors"
  , machinePalette: \machine palette -> case machine, palette of
      C64HiresScreen, _ -> "16 colors"
      C64MulticolorScreen, _ -> "16 colors"
      Msx1Screen2, _ -> "15 colors"
      ZxSpectrumScreen, FullPalette -> "15 colors, normal and bright"
      ZxSpectrumScreen, NormalPalette -> "8 colors, normal only"
      ZxSpectrumScreen, BrightPalette -> "8 colors, bright only"
  -- The multicolor screen's background (decision 41): under the colors'
  -- menu, a swatch and its name, which open the 16 colors.
  , screenBackground: "Screen background"
  , screenBackgroundNote: "Every cell may use it, besides 3 colors of its own; a picture's files show it as the border too."
  -- The C64's colors as C64 users know them (C64-Wiki: Color), "grey" as
  -- the C64 spells it: the CLI's names, capitalized, without hyphens.
  , screenBackgroundName: \machine code ->
      let
        id = replaceAll (Pattern "-") (Replacement " ") (fromMaybe (show code) (Array.index (screenBackgroundsOf machine) code))
      in
        toUpper (CodeUnits.take 1 id) <> CodeUnits.drop 1 id
  -- After the name of the swatch that's chosen, in the popup's line.
  , screenBackgroundChosen: ", chosen"
  , sizeNote: \machine picture ->
      let
        screen = screenSizeOf machine
      in
        "A " <> machineName machine <> " screen is " <> show screen.width <> " × " <> show screen.height
          <> "; this picture is " <> show picture.width <> " × " <> show picture.height
          <> ". Any size works for a PNG; the machine's own files need the screen's size."
  , fitChoice: "Fit the picture to the screen"
  , fitted: \machine f ->
      let
        screen = screenSizeOf machine
        done =
          (if isScaledDown f.picture f.placement then [ "scaled down from " <> size f.picture <> " to " <> size f.placement ] else [ "not scaled" ])
            <> (if isCropped screen f.placement then [ "cropped to the screen" ] else [])
            <> (if leavesBackground screen f.placement then [ "the background around it" ] else [])
      in
        "Fitted to the " <> machineName machine <> "'s screen, " <> size screen <> ": " <> joinWith ", " done <> "."
  , background: "Background"
  , transparentParts: "The picture's transparent parts are put onto the background color."
  , thresholdValue: "Threshold (0-255)"
  , levelsValue: "Levels (2-256)"
  , kernel: "Error diffusion"
  , kernelName: case _ of
      NoDiffusion -> "None"
      FloydSteinberg -> "Floyd-Steinberg"
      Atkinson -> "Atkinson"
      JarvisJudiceNinke -> "Jarvis-Judice-Ninke"
      Stucki -> "Stucki"
      Burkes -> "Burkes"
      Sierra3 -> "Sierra 3"
      Sierra2 -> "Sierra 2"
      SierraLite -> "Sierra Lite"
      Fan -> "Fan"
      ShiauFan -> "Shiau-Fan"
      ShiauFan2 -> "Shiau-Fan 2"
      Ostromoukhov -> "Ostromoukhov"
      ZhouFang -> "Zhou-Fang"
  , bayer: "Ordered dithering (Bayer map)"
  , bayerOff: "None"
  , bayerSide: \side -> show side <> "×" <> show side
  , bayerNeedsLevels: "Ordered dithering works over levels, not with a threshold or a palette. For black and white, choose 2 levels and \"Turn the picture gray first\"."
  -- Zhou-Fang with a Bayer map (decision 39): the map would set the threshold
  -- that Zhou-Fang raises by noise.
  , bayerNotWithZhouFang: "Zhou-Fang sets its own threshold, raised by noise, which a Bayer map would replace. For ordered dithering with weights by tone, choose Ostromoukhov."
  , gamma: "Gamma"
  -- Under the gamma, when it can't change anything (`gammaActs`).
  , gammaNoEffect: "Gamma changes the picture only when it's dithered with an error diffusion or a Bayer map."
  , gammaName: case _ of
      GammaOff -> "Off"
      Gamma1p2 -> "1.2"
      Gamma1p5 -> "1.5"
      Gamma1p8 -> "1.8"
      GammaSrgb -> "sRGB"
  , flatCells: "Each pixel takes the nearer of its cell's colors. Recommended: ordered dithering, 2×2, the look of the time; 4×4 for smoother tones."
  , serpentine: "Serpentine: every other row right to left"
  , gray: "Turn the picture gray first"
  , originalShown: "The original is shown. Choose colors or a method to dither it."
  -- On a phone the settings are behind the header's button.
  , originalShownPhone: "The original is shown. Open the settings to dither it."
  -- What screen readers hear of a picture loaded, and of a run: its
  -- start, once its progress shows, and its end (decision 33).
  , loadedPicture: \p -> "Loaded: " <> p.name <> ", " <> show p.width <> " × " <> show p.height <> " pixels."
  , ditheringNow: "Dithering…"
  , done: \settings -> "Done: " <> texts.describe settings <> "."
  -- The time left first, what matters most, and the rows after it, where
  -- their frequent changes push nothing.
  , dithering: \p ->
      let
        rows = show p.done <> "/" <> show p.total <> " rows"
      in
        "Dithering: " <> case p.left of
          Just t -> texts.timeLeft t <> " (" <> rows <> ")"
          Nothing -> rows
  , ditheringLabel: "Dithering"
  , timeLeft: \t ->
      if t.minutes == 0 && t.seconds == 0 then "a few seconds left"
      else
        "about "
          <> (if t.minutes > 0 then show t.minutes <> " min" else "")
          <> (if t.minutes > 0 && t.seconds > 0 then " " else "")
          <> (if t.seconds > 0 then show t.seconds <> " s" else "")
          <> " left"
  , cancel: "Cancel"
  , cancelled: "Cancelled; the original is shown."
  , ditherFailed: \reason -> "The dithering failed: " <> reason
  -- What the browser's memory allows depends on the device and the other
  -- tabs, so no size is named (v2.10).
  , outOfMemory: "The browser ran out of memory for this picture. Try a smaller one, or close other tabs and try again."
  -- The phone's hint under the settings button, after the first picture.
  , nextHint: "Next: choose how to dither"
  , split: "Split: the original on the left, the result on the right"
  , splitValue: \split width -> "column " <> show split <> " of " <> show width
  -- The download (decision 31): the button names its format, the list
  -- of formats says what each file is.
  , downloadAs: \format -> "Download " <> case format of
      Png -> "PNG"
      Scr -> "SCR"
      Tap -> "TAP"
      Prg -> "PRG"
      Art -> "ART"
      Koa -> "KOA"
      Sc2 -> "SC2"
  , formatName: case _ of
      Png -> "Picture"
      Scr -> "ZX Spectrum screen"
      Tap -> "ZX Spectrum tape, loads by itself"
      Prg -> "C64 program with a viewer"
      Art -> "Art Studio picture"
      Koa -> "Koala Painter picture"
      Sc2 -> "MSX screen, for BLOAD"
  , needsScreen: \screen -> "needs a " <> size screen <> " picture"
  , moreFormats: "More formats"
  , saveFailed: "The browser couldn't make the PNG."
  -- The command line (v2.11): the same result with the CLI.
  , commandLine: "Command line"
  , commandTip: "Command line: the same result with puregrain's command-line tool"
  , commandHeading: { before: "The same ", after: " on the command line:" }
  , commandFormat: "The command's file format"
  , formatLabel: \format -> case format of
      Png -> "PNG"
      Scr -> "SCR"
      Tap -> "TAP"
      Prg -> "PRG"
      Art -> "ART"
      Koa -> "KOA"
      Sc2 -> "SC2"
  , tapeNote: "The tape is written under the picture's name, as the page names it: the command-line tool names a tape after its file."
  , copyCommand: "Copy the command"
  , copied: "Copied"
  , commandCopied: "Command copied."
  , copyFailed: \mac -> "Couldn't copy: it's selected, press " <> (if mac then "⌘C" else "Ctrl+C")
  , commandNeeds: { before: "Needs ", link: "Node.js 22", after: " or later; run it in the picture's folder." }
  , commandNotFitted: "No command gives this result yet: the command-line tool can't fit a picture to a machine's screen."
  , commandNotTransparent: "No command gives this result yet: the command-line tool can't put a picture's transparent parts onto a background."
  , commandNameNotQuotable: "No command for this picture's name: it holds a character a command line would change (\" $ ` \\ ! %). Rename the file to get one."
  -- The shortcuts in the tooltips (decision 33), written the same way on
  -- every system: Ctrl works on a Mac too, as does Cmd.
  , withKeys: \label keys -> label <> " (" <> keys <> ")"
  , chooseKeys: "Ctrl+O"
  , downloadKeys: "Ctrl+S"
  , cancelKeys: "Esc"
  }
  where
  size :: forall r. { width :: Int, height :: Int | r } -> String
  size s = show s.width <> " × " <> show s.height
  -- The machine, in sentences: "Fitted to the Commodore 64's screen".
  machineName = case _ of
    ZxSpectrumScreen -> "ZX Spectrum"
    C64HiresScreen -> "Commodore 64"
    C64MulticolorScreen -> "Commodore 64"
    Msx1Screen2 -> "MSX1"
  -- The target, in the result's description, a list with commas: the
  -- menu's name without its own.
  describedMachine = case _ of
    C64HiresScreen -> "Commodore 64 hires"
    C64MulticolorScreen -> "Commodore 64 multicolor"
    m -> machineName m
  toLowerFirst t = toLower (CodeUnits.take 1 t) <> CodeUnits.drop 1 t
  -- A cell's size, in the target's line: the MSX1's are a pixel tall.
  cellOf = case _ of
    ZxSpectrumScreen -> "8×8"
    C64HiresScreen -> "8×8"
    C64MulticolorScreen -> "4×8"
    Msx1Screen2 -> "8×1"
