-- | The result shown, as a command for the command-line tool (v2.11): the
-- | line the bar's `>_` button shows and copies. Pure, so specs test it.
-- |
-- | `npx puregrain@VERSION picture output options…`: the CLI pinned to the
-- | library version the page runs, so a later release with other defaults
-- | or other results can't change what the line gives; the picture's own
-- | name and the name the download gets, so that run in the picture's
-- | folder it writes the very file; and every setting written out, the
-- | CLI's defaults included (`--kernel none`, `--gamma off`,
-- | `--machine-palette full`, `--machine-background black` for a screen
-- | with a background, `--format png`), except the switches and the options
-- | with no value for "off": `--fit` (only when the picture was fitted),
-- | `--serpentine`, `--gray` and `--bayer N`, absent when off; and
-- | `--background RRGGBB`, written only when the background shows in the
-- | result and isn't white, as the download's name has it (step 4's Q6). The
-- | settings' ids are the CLI's names (`Puregrain.Web.Settings`), so the line
-- | can't drift from the options.
-- |
-- | A ZX Spectrum tape is the exception to "the download's name": the CLI
-- | names the tape inside after its output file, the page after the
-- | picture, so for a `.tap` the line writes `<picture>.tap`, whose tape
-- | holds the page's name and the very bytes of the download (the user's
-- | choice, 2026-12-04; a `--tape-name` option is a later idea, TODO.md).
module Puregrain.Web.Command
  ( Command(..)
  , commandFor
  , argumentOf
  , outputOf
  ) where

import Prelude

import Data.Array as Array
import Data.Generic.Rep (class Generic)
import Data.Maybe (Maybe(..))
import Data.Show.Generic (genericShow)
import Data.String (Pattern(..), contains)
import Data.String.CodeUnits (toCharArray)
import Data.String.Regex (test)
import Data.String.Regex.Flags (noFlags)
import Data.String.Regex.Unsafe (unsafeRegex)
import Puregrain.Web.Download (Format(..), extension)
import Puregrain.Web.Save (stem)
import Puregrain.Web.Settings (Colors(..), Settings, Target(..), gammaId, kernelId, machineId, machinePaletteId, paletteId, screenBackgroundId, screenBackgroundsOf)

-- | The line, as its words (shown with a space between them, so that the
-- | line breaks only there), or why there's none: a file name no quoting
-- | carries alike through bash, PowerShell and cmd; or nothing to dither.
data Command
  = Line (Array String)
  | NameNotQuotable
  | NothingDithered

derive instance Eq Command
derive instance Generic Command _
instance Show Command where
  show = genericShow

commandFor
  :: { version :: String
     , picture :: String
     , output :: String
     , settings :: Settings
     , format :: Format
     , fitted :: Boolean
     , background :: Maybe String
     }
  -> Command
commandFor r =
  case colorOptions r.settings, argumentOf r.picture, argumentOf (outputOf r) of
      Nothing, _, _ -> NothingDithered
      _, Nothing, _ -> NameNotQuotable
      _, _, Nothing -> NameNotQuotable
      Just colors, Just picture, Just output ->
        Line $
          [ "npx", if r.version == "" then "puregrain" else "puregrain@" <> r.version, picture, output ]
            <> colors
            <> (if r.fitted then [ "--fit" ] else [])
            <> (case r.background of
                  Just hex -> [ "--background", hex ]
                  Nothing -> []
               )
            <> [ "--kernel", kernelId r.settings.kernel ]
            <> (if r.settings.serpentine then [ "--serpentine" ] else [])
            <> (case r.settings.bayer of
                  Just side -> [ "--bayer", show side ]
                  Nothing -> []
               )
            <> (if r.settings.gray then [ "--gray" ] else [])
            <> [ "--gamma", gammaId r.settings.gamma, "--format", extension r.format ]

-- | The file the line writes: the download's name, except a tape's, which
-- | takes the picture's (see above).
outputOf :: forall r. { picture :: String, output :: String, format :: Format | r } -> String
outputOf r = if r.format == Tap then stem r.picture <> ".tap" else r.output

-- | The colors' options: for any screen a threshold, levels or a palette;
-- | for a machine its name, its palette, and its screen's background, if
-- | the screen has one. None for the original.
colorOptions :: Settings -> Maybe (Array String)
colorOptions s = case s.target, s.colors of
  Machine machine, MachineColors palette ->
    Just
      ( [ "--machine", machineId machine, "--machine-palette", machinePaletteId palette ]
          <> if Array.null (screenBackgroundsOf machine) then [] else [ "--machine-background", screenBackgroundId machine s.screenBackground ]
      )
  AnyScreen, Threshold t -> Just [ "--threshold", show t ]
  AnyScreen, Levels n -> Just [ "--levels", show n ]
  AnyScreen, Palette p -> Just [ "--palette", paletteId p ]
  _, _ -> Nothing

-- | A file name as one argument for bash, PowerShell and cmd alike: as it
-- | is when it holds only characters none of them treats specially; in
-- | double quotes when it holds others, such as spaces, that double
-- | quotes keep literal in all three; none when it holds a character one
-- | of them expands even inside double quotes (`"`, `$`, `` ` ``, `\`,
-- | `!`, `%`). A name starting with `-` gets `./` in front, so it isn't
-- | read as an option.
argumentOf :: String -> Maybe String
argumentOf name
  | name == "" = Nothing
  | Array.any (\c -> contains (Pattern c) name) [ "\"", "$", "`", "\\", "!", "%" ] = Nothing
  | Array.any (\c -> c < ' ') (toCharArray name) = Nothing
  | otherwise =
      let
        safe = if Array.head (toCharArray name) == Just '-' then "./" <> name else name
      in
        Just (if test plain safe then safe else "\"" <> safe <> "\"")
  where
  plain = unsafeRegex "^[A-Za-z0-9._+,@=:/-]+$" noFlags
