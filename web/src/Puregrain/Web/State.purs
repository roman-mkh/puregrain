-- | The web UI's state and actions, shared by the component (`App`) and
-- | the modules that render its parts (`View.*`).
module Puregrain.Web.State
  ( Input
  , Load(..)
  , Prepared
  , State
  , Said
  , Action(..)
  , downloadName
  , CopyNote(..)
  , currentFormat
  , commandOf
  , cliButtonRef
  , commandBoxRef
  , copyRef
  , commandLineRef
  , originalRef
  , resultRef
  , layersRef
  , handleRef
  , chooserRef
  , downloadsRef
  , formatsRef
  , panelRef
  , settingsButtonRef
  , pictureRef
  , targetRef
  , screenBackgroundRef
  , screenBackgroundButtonRef
  , swatchRef
  , engineRef
  , engineButtonRef
  ) where

import Prelude

import Data.Maybe (Maybe(..), isJust)
import Foreign (Foreign)
import Graphics.Canvas (ImageData)
import Halogen as H
import Halogen.Subscription as HS
import Puregrain.Web.Command (Command(..), commandFor)
import Puregrain.Web.Download (Format, buttonFormat, extension, formatsFor)
import Puregrain.Web.Picture (Picture)
import Puregrain.Web.Prepare (Background, Placement, backgroundHex, backgroundShows, white)
import Puregrain.Web.Save (fileName)
import Puregrain.Web.Settings (Settings)
import Puregrain.Web.Status (EngineCheck, LoadFailure, NextHint, Run(..))
import Puregrain.Web.Theme (Theme)
import Web.Clipboard.ClipboardEvent (ClipboardEvent)
import Web.Event.Event (Event)
import Web.HTML.Event.DragEvent (DragEvent)
import Web.UIEvent.KeyboardEvent (KeyboardEvent)
import Web.UIEvent.MouseEvent (MouseEvent)
import Web.Worker.Worker (Worker)

-- | What the page knows before the app starts: the theme, from the
-- | system's setting, the library's version, and whether it's a Mac
-- | (`Puregrain.Web.Page`).
type Input = { theme :: Theme, libraryVersion :: String, mac :: Boolean }

-- | The picture: none yet, or loaded, with the picture as it's shown and
-- | dithered. One being loaded doesn't replace it until it has decoded
-- | (decision 30 C).
data Load
  = NoPicture
  | Loaded { picture :: Picture, prepared :: Prepared }

-- | The picture put onto the background, and for a machine's screen,
-- | when asked, fitted to it (decisions 22 and 27); `fitted` says where it
-- | went on the screen. This is what's shown as the original, and
-- | dithered.
type Prepared =
  { width :: Int
  , height :: Int
  , image :: ImageData
  , fitted :: Maybe { screen :: { width :: Int, height :: Int }, placement :: Placement }
  }

-- | `loads` and `runs` count the loads and the runs started, so that a
-- | slow load's result, or an answer from a worker already ended, is
-- | dropped. `loading` is the name of the file being loaded, and
-- | `loadFailed` why the last picture asked for couldn't be loaded, until
-- | the next load or setting (decisions 30 A and C, and 35; v2.6).
-- | `typed` keeps the threshold and the number of levels last typed, for
-- | when those colors are chosen again. `split` is the picture's columns that show the
-- | original, left of the result; `splitDrag` the pointer dragging its
-- | handle, and where it took hold (`Puregrain.Web.Split`). `fit` and
-- | `background` prepare every picture loaded. `dragged` counts what a
-- | drag of files has entered (`Puregrain.Web.Drag`). `format` is the
-- | download's format chosen last, and `formatsOpen` whether the list of
-- | formats shows (`Puregrain.Web.Download`). `columnHidden` is the
-- | settings' column slid away (decision 29), and `panelOpen` the
-- | phone's settings panel open, which holds the runs until it closes.
-- | `screenBackgroundOpen` is the screen background's swatches shown, and
-- | `screenBackgroundPointed` the swatch under the pointer or the focus,
-- | whose name their line shows (decision 41).
-- | `engine` is the engine check's state, `engineOpen` whether its popup
-- | shows, and `engineWorker` the worker running it (linear light, step
-- | 4c). `resultLabel` names the result shown, for screen readers, and
-- | `status` and `alert` are what their two live regions say (decision
-- | 33): the run's milestones, and errors at once.
type State =
  { load :: Load
  , loads :: Int
  , loading :: Maybe String
  , loadFailed :: Maybe LoadFailure
  , zoom :: Int
  , pixelRatio :: Number
  , split :: Int
  , splitDrag :: Maybe { pointer :: Int, grab :: Number }
  , fit :: Boolean
  , background :: Background
  , settings :: Settings
  , typed :: { threshold :: Int, levels :: Int }
  , run :: Run
  , runs :: Int
  , worker :: Maybe Worker
  , workerScript :: String
  , listener :: Maybe (HS.Listener Action)
  , dragged :: Int
  , format :: Format
  , formatsOpen :: Boolean
  , commandOpen :: Boolean
  , commandPoint :: Number
  , copyNote :: Maybe CopyNote
  , copies :: Int
  , theme :: Theme
  , libraryVersion :: String
  , mac :: Boolean
  , columnHidden :: Boolean
  , panelOpen :: Boolean
  , screenBackgroundOpen :: Boolean
  , screenBackgroundPointed :: Maybe Int
  , nextHint :: NextHint
  , engine :: EngineCheck
  , engineOpen :: Boolean
  , engineWorker :: Maybe Worker
  , resultLabel :: String
  , status :: Said
  , alert :: Said
  }

-- | The toast after a copy of the command (v2.11): copied, or the
-- | browser refused.
data CopyNote = Copied | CopyFailed

derive instance Eq CopyNote

-- | What a live region says, and how many times it has spoken: the same
-- | words said again must still change the region, or screen readers
-- | don't repeat them.
type Said = { text :: String, times :: Int }

data Action
  = Initialize
  | Resized
  | ThemeToggled
  | ColumnToggled
  | PanelOpened
  | PanelClosed
  | HistoryPopped
  | SkippedToSettings MouseEvent
  | SkippedToPicture MouseEvent
  | PageKey KeyboardEvent
  | CommandToggled
  | CommandFormatChosen String
  | CopyCommand
  | CopyNoteExpired Int
  | PageClicked Event
  | FileChosen Event
  | SampleChosen
  | Pasted ClipboardEvent
  | PasteChosen
  | DragEntered DragEvent
  | DragLeft DragEvent
  | DragOver DragEvent
  | Dropped DragEvent
  | ZoomChosen String
  | ViewKey KeyboardEvent
  | TargetChosen String
  | FitChosen Boolean
  | BackgroundChosen String
  | ColorsChosen String
  | ThresholdTyped String
  | ThresholdDragged String
  | LevelsTyped String
  | KernelChosen String
  | BayerChosen String
  | SerpentineChosen Boolean
  | GrayChosen Boolean
  | GammaChosen String
  | ScreenBackgroundToggled
  | ScreenBackgroundChosen Int
  | ScreenBackgroundPointed (Maybe Int)
  | ScreenBackgroundKey Int KeyboardEvent
  | Cancel
  | FromWorker Int Foreign
  | WorkerFailed Int String
  | SplitPressed Event
  | SplitDragged Event
  | SplitReleased Event
  | SplitKey KeyboardEvent
  | SplitTo Int
  | DownloadClicked
  | FormatsToggled
  | FormatChosen Format
  | EngineToggled
  | EngineReplied Foreign
  | EngineCouldNotRun

-- | The format the download's button names for the picture as it's
-- | prepared: the one chosen last while it's possible, else PNG.
currentFormat :: State -> { picture :: Picture, prepared :: Prepared } -> Format
currentFormat s l = buttonFormat s.format (formatsFor s.settings.target { width: l.prepared.width, height: l.prepared.height })

-- | The result shown as a command for the command-line tool (v2.11): for
-- | the file the download's button gives, under the name it gets; none
-- | without a finished result.
commandOf :: State -> Command
commandOf s = case s.load, s.run of
  Loaded l, Finished _ ->
    let
      format = currentFormat s l
    in
      commandFor
        { version: s.libraryVersion
        , picture: l.picture.name
        , output: downloadName s l format
        , settings: s.settings
        , format
        , fitted: isJust l.prepared.fitted
        , background: backgroundHex <$> shownBackground s l
        }
  _, _ -> NothingDithered

-- | The background, when it shows in the result and isn't white: what the
-- | download's name and the command line name.
shownBackground :: State -> { picture :: Picture, prepared :: Prepared } -> Maybe Background
shownBackground s l =
  if backgroundShows l.picture.transparent l.prepared.fitted && s.background /= white then Just s.background
  else Nothing

-- | A download's name (`Puregrain.Web.Save.fileName`): the picture's
-- | name and the settings; `fit` when the picture was fitted to a
-- | machine's screen, and the background when it shows in the result and
-- | isn't white; the format's extension.
downloadName :: State -> { picture :: Picture, prepared :: Prepared } -> Format -> String
downloadName s l format =
  fileName l.picture.name s.settings
    { fitted: isJust l.prepared.fitted
    , background: shownBackground s l
    }
    (extension format)

-- | The canvases of the original and of the result, the box holding
-- | them, and the split's handle.
originalRef :: H.RefLabel
originalRef = H.RefLabel "original"

resultRef :: H.RefLabel
resultRef = H.RefLabel "result"

layersRef :: H.RefLabel
layersRef = H.RefLabel "layers"

handleRef :: H.RefLabel
handleRef = H.RefLabel "handle"

-- | The settings' file chooser, which Ctrl+O opens.
chooserRef :: H.RefLabel
chooserRef = H.RefLabel "chooser"

-- | The download's box, and its ▾ button, which shows the list of formats.
downloadsRef :: H.RefLabel
downloadsRef = H.RefLabel "downloads"

formatsRef :: H.RefLabel
formatsRef = H.RefLabel "formats"

-- | The command line's `>_` button, its box, the box's copy button and
-- | the line itself (v2.11).
cliButtonRef :: H.RefLabel
cliButtonRef = H.RefLabel "cli-button"

commandBoxRef :: H.RefLabel
commandBoxRef = H.RefLabel "command-box"

copyRef :: H.RefLabel
copyRef = H.RefLabel "copy"

commandLineRef :: H.RefLabel
commandLineRef = H.RefLabel "command-line"

-- | The settings' column, which is the phone's panel, and the header's
-- | button that opens the panel.
panelRef :: H.RefLabel
panelRef = H.RefLabel "panel"

settingsButtonRef :: H.RefLabel
settingsButtonRef = H.RefLabel "settings-button"

-- | The picture area, where "Skip to the picture" goes.
pictureRef :: H.RefLabel
pictureRef = H.RefLabel "picture"

-- | The engine check's box and its icon's button, in the header
-- | (`"top"`) or in the footer (`"foot"`): the stylesheet shows the
-- | header's on a desktop, the footer's on a phone.
engineRef :: String -> H.RefLabel
engineRef place = H.RefLabel ("engine-" <> place)

engineButtonRef :: String -> H.RefLabel
engineButtonRef place = H.RefLabel ("engine-button-" <> place)

-- | The screen background's box, its button, which shows the swatches,
-- | and each swatch, by color code (decision 41).
screenBackgroundRef :: H.RefLabel
screenBackgroundRef = H.RefLabel "screen-background"

screenBackgroundButtonRef :: H.RefLabel
screenBackgroundButtonRef = H.RefLabel "screen-background-button"

swatchRef :: Int -> H.RefLabel
swatchRef code = H.RefLabel ("swatch-" <> show code)

-- | The target that's chosen, where the focus goes after the first
-- | picture.
targetRef :: H.RefLabel
targetRef = H.RefLabel "target"
