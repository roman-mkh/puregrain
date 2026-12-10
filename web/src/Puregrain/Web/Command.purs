-- | The result shown, as a command for the command-line tool (v2.11): the
-- | line the bar's `>_` button shows and copies. Pure, so specs test it.
-- |
-- | `npx puregrain@MAJOR.MINOR picture output options…`: the CLI pinned to
-- | the major and minor version of the library the page runs, so a later
-- | release with other defaults or other results can't change what the line
-- | gives, while its patches, which change neither options nor output
-- | (CONTRIBUTING.md, "Versions"), still serve it; the picture's own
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
-- | A ZX Spectrum tape's line ends with `--tape-name`: the page names the
-- | tape inside after the picture (`Save.tapeName`), the CLI after its
-- | output file unless told, so the line writes the download's own name
-- | and the very bytes of the download (until v2.14 it wrote
-- | `<picture>.tap` instead).
module Puregrain.Web.Command
  ( Command(..)
  , commandFor
  , argumentOf
  ) where

import Prelude

import Data.Array as Array
import Data.Generic.Rep (class Generic)
import Data.Maybe (Maybe(..))
import Data.Show.Generic (genericShow)
import Data.String (Pattern(..), contains, joinWith, split)
import Data.String.CodeUnits (toCharArray)
import Data.String.Regex (test)
import Data.String.Regex.Flags (noFlags)
import Data.String.Regex.Unsafe (unsafeRegex)
import Puregrain.Web.Download (Format(..), extension)
import Puregrain.Web.Save (tapeName)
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
  case colorOptions r.settings, argumentOf r.picture, argumentOf r.output, tape of
      Nothing, _, _, _ -> NothingDithered
      _, Nothing, _, _ -> NameNotQuotable
      _, _, Nothing, _ -> NameNotQuotable
      _, _, _, Just Nothing -> NameNotQuotable
      Just colors, Just picture, Just output, _ ->
        Line $
          [ "npx", if r.version == "" then "puregrain" else "puregrain@" <> majorMinor r.version, picture, output ]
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
            <> (case tape of
                  Just (Just name) -> [ "--tape-name", name ]
                  _ -> []
               )
  where
  -- A tape's name as an argument, for a tape only; a name is a part of the
  -- picture's, so it's quotable when the picture's is.
  tape = if r.format == Tap then Just (quoted (tapeName r.picture)) else Nothing

-- | The major and minor version, `0.7` of `0.7.0`: every patch of it
-- | takes the same options and gives the same results.
majorMinor :: String -> String
majorMinor version = joinWith "." (Array.take 2 (split (Pattern ".") version))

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
  | otherwise = quoted (if Array.head (toCharArray name) == Just '-' then "./" <> name else name)

-- | A value as one argument (an option's value, which may start with `-`):
-- | as it is, in double quotes, or none, as `argumentOf` says.
quoted :: String -> Maybe String
quoted value
  | Array.any (\c -> contains (Pattern c) value) [ "\"", "$", "`", "\\", "!", "%" ] = Nothing
  | Array.any (\c -> c < ' ') (toCharArray value) = Nothing
  | otherwise = Just (if test plain value then value else "\"" <> value <> "\"")
  where
  plain = unsafeRegex "^[A-Za-z0-9._+,@=:/-]+$" noFlags
