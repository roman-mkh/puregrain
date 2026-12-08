-- | The web UI's component (web/ROADMAP.md): choose a picture or drop
-- | one, choose the settings, for any screen or a machine's, see the
-- | result, dithered in a worker with progress and cancelling, over the
-- | original at whole-number zoom, split by a handle, and save it as a
-- | PNG, or as the machine's own files. Its state and actions are in
-- | `Puregrain.Web.State`; its parts are drawn by `Puregrain.Web.View.*`.
module Puregrain.Web.App (component) where

import Prelude

import Control.Monad.Except (runExcept)
import Foreign (unsafeToForeign)
import Data.Array as Array
import Data.Either (Either(..))
import Data.Foldable (for_)
import Data.Int as Int
import Data.Maybe (Maybe(..), isJust, maybe)
import Data.MediaType (MediaType(..))
import Data.String.Common (joinWith)
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Effect.Aff (delay, message, try)
import Effect.Aff.Class (class MonadAff, liftAff)
import Effect.Class (liftEffect)
import Graphics.Canvas (imageDataBuffer)
import Halogen as H
import Halogen.HTML as HH
import Halogen.HTML.Events as HE
import Halogen.HTML.Properties as HP
import Halogen.Query.Event (eventListener)
import Halogen.Subscription as HS
import Puregrain.Preprocess (placement)
import Puregrain.Web.Download (Format(..), buttonFormat, extension, formatsFor)
import Puregrain.Web.Address (Carried, addressIn, nameOf, siteOf)
import Puregrain.Web.Drag (DragStep(..), counted, holdsPicture)
import Puregrain.Web.Estimate (clock, next)
import Puregrain.Web.Keys (FocusAfterLoad(..), Shortcut(..), focusAfterLoad, gridStep, shortcut, zoomStep)
import Puregrain.Web.Message (Reply(..), checkMessage, describe, errorEventMessage, jobMessage, readReply)
import Puregrain.Web.Command (Command(..))
import Puregrain.Web.Page (copyText, hasSelection, keptInMemory, narrowScreen, selectContents, setEngineCheck, setTheme, warnInConsole)
import Puregrain.Web.Picture (Picture)
import Puregrain.Web.Picture as Picture
import Puregrain.Web.Pixels (copyPixels, toImageData, transferable)
import Puregrain.Web.Pointer (across, capture, mainButton, pointerId, pressed)
import Puregrain.Web.Prepare (Background, backgroundFromHex, fitOnto, flatten, lightTables, screenToFit, white)
import Puregrain.Web.Save (pastedName, saveBytes, savePng, tapeName)
import Puregrain.Web.Screen (pixelRatio)
import Puregrain.Web.Settings (Colors(..), Settings, Target(..), allGammas, allKernels, allMachines, allPalettes, chooseBayer, chooseColors, chooseGamma, chooseGray, chooseKernel, chooseScreenBackground, chooseSerpentine, chooseTarget, gammaId, initial, isOriginal, kernelId, machineId, machinePaletteId, machinePalettesOf, paletteId, screenBackgroundsOf)
import Puregrain.Web.Split (columnAt, grabAt, keyed)
import Puregrain.Web.State (Action(..), CopyNote(..), Input, Load(..), Prepared, Said, State, chooserRef, cliButtonRef, commandBoxRef, commandLineRef, commandOf, copyRef, downloadName, downloadsRef, engineButtonRef, engineRef, formatsRef, handleRef, layersRef, originalRef, panelRef, pictureRef, resultRef, screenBackgroundButtonRef, screenBackgroundRef, settingsButtonRef, swatchRef, targetRef)
import Puregrain.Web.Status (EngineCheck(..), LoadFailure(..), NextHint(..), Run(..), engineCheckName, held, hintAfterLoad, outOfMemory, progressDelay, resultShows)
import Puregrain.Web.Text (texts)
import Puregrain.Web.Theme (themeName, toggled)
import Puregrain.Web.View.Column (column)
import Puregrain.Web.View.Footer (footer)
import Puregrain.Web.View.Header (header)
import Puregrain.Web.View.Icon as Icon
import Puregrain.Web.View.Parts (inert)
import Puregrain.Web.View.Stage (stage)
import Puregrain.Web.Zoom (stepped)
import Web.Clipboard.ClipboardEvent as ClipboardEvent
import Web.DOM.Element as Element
import Web.DOM.Node as Node
import Web.Event.Event (EventType(..))
import Web.Event.Event as Event
import Web.File.File (File)
import Web.File.File as File
import Web.File.FileList as FileList
import Web.HTML (window)
import Web.HTML.Event.DataTransfer as DataTransfer
import Web.HTML.Event.DragEvent as DragEvent
import Web.HTML.HTMLElement as HTMLElement
import Web.HTML.HTMLInputElement as HTMLInputElement
import Web.HTML.History as History
import Web.HTML.Location as Location
import Web.HTML.Window as Window
import Web.UIEvent.KeyboardEvent as KE
import Web.UIEvent.MouseEvent as ME
import Web.Worker.MessageEvent (data_)
import Web.Worker.Worker as Worker

component :: forall q o m. MonadAff m => H.Component q Input o m
component = H.mkComponent
  { initialState: \input ->
      { load: NoPicture
      , loads: 0
      , loading: Nothing
      , loadFailed: Nothing
      , zoom: 1
      , pixelRatio: 1.0
      , split: 0
      , splitDrag: Nothing
      , fit: false
      , background: white
      , settings: initial
      , typed: { threshold: 128, levels: 2 }
      , run: Idle
      , runs: 0
      , worker: Nothing
      , workerScript: "worker.js"
      , listener: Nothing
      , dragged: 0
      , format: Png
      , formatsOpen: false
      , commandOpen: false
      , commandPoint: 0.0
      , copyNote: Nothing
      , copies: 0
      , theme: input.theme
      , libraryVersion: input.libraryVersion
      , mac: input.mac
      , columnHidden: false
      , panelOpen: false
      , screenBackgroundOpen: false
      , screenBackgroundPointed: Nothing
      , nextHint: HintNotYet
      , engine: EngineChecking
      , engineOpen: false
      , engineWorker: Nothing
      , resultLabel: ""
      , status: { text: "", times: 0 }
      , alert: { text: "", times: 0 }
      }
  , render
  , eval: H.mkEval H.defaultEval { handleAction = handleAction, initialize = Just Initialize }
  }

-- | The page (decision 29): the header, the settings' column beside the
-- | picture and its bar, the footer. On phones the column is a panel over
-- | the page, opened by the header's settings button; while it's open,
-- | the rest of the page is `inert`, and the panel a modal dialog. Before
-- | them the skip links, which the first Tab shows; after them the live
-- | regions for screen readers, outside every part that can turn inert
-- | (decision 33).
render :: forall m. State -> H.ComponentHTML Action () m
render state =
  -- The whole page takes a dropped file, so that a drop beside the
  -- picture doesn't make the browser open the file instead; and it
  -- counts what a drag of files enters and leaves, for the overlay.
  HH.div
    [ HP.classes ([ H.ClassName "app" ] <> (if state.panelOpen then [ H.ClassName "panel-open" ] else []))
    , HE.onDragEnter DragEntered
    , HE.onDragLeave DragLeft
    , HE.onDragOver DragOver
    , HE.onDrop Dropped
    ]
    [ HH.div [ HP.class_ (H.ClassName "skips"), inert state.panelOpen ]
        [ HH.a
            [ HP.href "#settings"
            , HP.classes [ H.ClassName "skip", H.ClassName "to-settings" ]
            , HP.prop (H.PropName "hidden") state.columnHidden
            , HE.onClick SkippedToSettings
            ]
            [ HH.text texts.skipToSettings ]
        , HH.a [ HP.href "#picture", HP.class_ (H.ClassName "skip"), HE.onClick SkippedToPicture ] [ HH.text texts.skipToPicture ]
        ]
    , header { theme: state.theme, settings: loaded, panelOpen: state.panelOpen, hint: loaded && state.nextHint == HintShown, engine: state.engine, engineOpen: state.engineOpen }
    , HH.div [ HP.classes ([ H.ClassName "work" ] <> (if state.columnHidden then [ H.ClassName "column-hidden" ] else [])) ]
        -- The « / » tab on the column's edge (decision 29): it says
        -- whether the column is open, and which column it opens.
        [ HH.button
            [ HP.type_ HP.ButtonButton
            , HP.class_ (H.ClassName "column-tab")
            , HP.attr (H.AttrName "aria-expanded") (if state.columnHidden then "false" else "true")
            , HP.attr (H.AttrName "aria-controls") "settings"
            , HP.title (if state.columnHidden then texts.showSettings else texts.hideSettings)
            , HE.onClick (const ColumnToggled)
            , inert state.panelOpen
            ]
            [ if state.columnHidden then Icon.chevronsRight else Icon.chevronsLeft
            , HH.span [ HP.class_ (H.ClassName "sr-only") ] [ HH.text texts.settingsLabel ]
            ]
        -- What `aside` means, as a `div`, which unlike an `aside` may also be
        -- a dialog: the phone's panel, while it's open.
        , HH.div
            ( [ HP.ref panelRef
              , HP.id "settings"
              , HP.class_ (H.ClassName "column")
              , HP.attr (H.AttrName "aria-label") texts.settingsLabel
              , HP.tabIndex (-1)
              ]
                <>
                  if state.panelOpen then [ HP.attr (H.AttrName "role") "dialog", HP.attr (H.AttrName "aria-modal") "true" ]
                  else [ HP.attr (H.AttrName "role") "complementary" ]
            )
            (column state)
        , HH.main
            [ HP.ref pictureRef
            , HP.id "picture"
            , HP.class_ (H.ClassName "stage")
            , HP.attr (H.AttrName "aria-label") texts.pictureLabel
            , HP.tabIndex (-1)
            , inert state.panelOpen
            ]
            (stage state)
        ]
    , footer { libraryVersion: state.libraryVersion, panelOpen: state.panelOpen, engine: state.engine, engineOpen: state.engineOpen }
    , HH.div [ HP.class_ (H.ClassName "sr-only"), HP.attr (H.AttrName "role") "status" ] [ HH.text (spoken state.status) ]
    , HH.div [ HP.class_ (H.ClassName "sr-only"), HP.attr (H.AttrName "role") "alert" ] [ HH.text (spoken state.alert) ]
    ]
  where
  -- A no-break space every other time, unheard: the same words again
  -- still change the region.
  spoken said = said.text <> (if said.times `mod` 2 == 1 then "\x00A0" else "")
  loaded = case state.load of
    Loaded _ -> true
    NoPicture -> false

handleAction :: forall o m. MonadAff m => Action -> H.HalogenM State Action () o m Unit
handleAction = case _ of
  Initialize -> do
    liftEffect (setEngineCheck (engineCheckName EngineChecking))
    { emitter, listener } <- liftEffect HS.create
    void (H.subscribe emitter)
    H.modify_ _ { listener = Just listener }
    readPixelRatio
    -- The browser's own zoom changes the pixel ratio, and fires "resize".
    win <- liftEffect window
    void (H.subscribe (eventListener (EventType "resize") (Window.toEventTarget win) (const (Just Resized))))
    -- The shortcuts work anywhere on the page, and a click outside the
    -- list of formats closes it.
    void (H.subscribe (eventListener (EventType "keydown") (Window.toEventTarget win) (map PageKey <<< KE.fromEvent)))
    void (H.subscribe (eventListener (EventType "click") (Window.toEventTarget win) (Just <<< PageClicked)))
    -- A picture pasted anywhere on the page loads (v2.6).
    void (H.subscribe (eventListener (EventType "paste") (Window.toEventTarget win) (map Pasted <<< ClipboardEvent.fromEvent)))
    -- Back, while the phone's panel is open, closes it (decision 34).
    void (H.subscribe (eventListener (EventType "popstate") (Window.toEventTarget win) (const (Just HistoryPopped))))
    -- The empty page's one thing to do, choosing a picture, has the focus
    -- from the start, so that Enter opens the file chooser; not on a
    -- phone, where the settings are hidden and the focus does nothing.
    narrow <- liftEffect narrowScreen
    unless narrow do
      chooser <- H.getHTMLElementRef chooserRef
      for_ chooser (liftEffect <<< HTMLElement.focus)
    -- The worker's script, fetched once and kept in memory, in the
    -- background: the runs' workers start from that copy (see `startRun`).
    -- Then the engine check, in a worker of its own from that copy, once
    -- (v2.3): it takes about half a second, apart from
    -- the page and from every run.
    void $ H.fork do
      script <- H.liftAff (keptInMemory "worker.js")
      H.modify_ _ { workerScript = script }
      startEngineCheck
  Resized -> do
    readPixelRatio
    showing <- H.gets _.commandOpen
    when showing placePoint
    -- A phone turned sideways, a window widened: no panel any more.
    narrow <- liftEffect narrowScreen
    open <- H.gets _.panelOpen
    when (open && not narrow) (closePanel false)
  ThemeToggled -> do
    theme <- H.gets (toggled <<< _.theme)
    liftEffect (setTheme (themeName theme))
    H.modify_ _ { theme = theme }
  ColumnToggled -> H.modify_ \s -> s { columnHidden = not s.columnHidden }
  -- The phone's settings panel (decisions 29 and 34): it takes the focus,
  -- and adds a step to the browser's history, so that the back gesture
  -- closes it instead of leaving the page.
  PanelOpened -> do
    H.modify_ _ { panelOpen = true, formatsOpen = false, engineOpen = false, nextHint = HintDone }
    liftEffect do
      win <- window
      href <- Location.href =<< Window.location win
      History.pushState (unsafeToForeign { panel: true }) (History.DocumentTitle "") (History.URL href) =<< Window.history win
    panel <- H.getHTMLElementRef panelRef
    for_ panel (liftEffect <<< HTMLElement.focus)
  PanelClosed -> closePanel false
  HistoryPopped -> do
    open <- H.gets _.panelOpen
    when open (closePanel true)
  -- The shortcuts (decision 33, `Puregrain.Web.Keys`): Ctrl+O and Ctrl+S
  -- are taken over from the browser, Ctrl+S even with nothing to
  -- download yet, so that "Save page as" doesn't open over the page.
  -- The skip links move the focus, without changing the page's address.
  SkippedToSettings event -> skipTo event panelRef
  SkippedToPicture event -> skipTo event pictureRef
  PageKey event -> for_ (shortcut (keyOf event)) case _ of
    ChoosePicture -> do
      liftEffect (Event.preventDefault (KE.toEvent event))
      chooser <- H.getHTMLElementRef chooserRef
      for_ chooser (liftEffect <<< HTMLElement.click)
    -- Ctrl+C copies the command while its box is open, unless other text
    -- is selected; otherwise the browser copies as always (v2.11).
    CopyNow -> do
      s <- H.get
      selected <- liftEffect hasSelection
      when (s.commandOpen && not selected) do
        liftEffect (Event.preventDefault (KE.toEvent event))
        copyCommand
    DownloadNow -> do
      liftEffect (Event.preventDefault (KE.toEvent event))
      H.modify_ _ { formatsOpen = false }
      s <- H.get
      download (buttonFormat s.format (choicesOf s))
    -- The screen background's swatches first, which may lie in the
    -- phone's panel, then the panel, then the list of formats, then the
    -- engine check's popup, then the run.
    Escape -> do
      s <- H.get
      if s.screenBackgroundOpen then do
        liftEffect (Event.preventDefault (KE.toEvent event))
        closeScreenBackground
      else if s.panelOpen then do
        liftEffect (Event.preventDefault (KE.toEvent event))
        closePanel false
      else if s.formatsOpen then do
        liftEffect (Event.preventDefault (KE.toEvent event))
        closeFormats
      else if s.commandOpen then do
        liftEffect (Event.preventDefault (KE.toEvent event))
        closeCommand
      else if s.engineOpen then do
        liftEffect (Event.preventDefault (KE.toEvent event))
        closeEngine
      else case s.run of
        Running _ -> do
          liftEffect (Event.preventDefault (KE.toEvent event))
          cancel
        _ -> pure unit
  PageClicked event -> do
    let
      target = Event.target event >>= Node.fromEventTarget
      within ref = do
        box <- H.getHTMLElementRef ref
        case box, target of
          Just b, Just node -> liftEffect (Node.contains (HTMLElement.toNode b) node)
          _, _ -> pure false
    s <- H.get
    when s.screenBackgroundOpen do
      inside <- within screenBackgroundRef
      unless inside (H.modify_ _ { screenBackgroundOpen = false, screenBackgroundPointed = Nothing })
    when s.formatsOpen do
      inside <- within downloadsRef
      unless inside (H.modify_ _ { formatsOpen = false })
    when s.commandOpen do
      onButton <- within cliButtonRef
      inBox <- within commandBoxRef
      unless (onButton || inBox) (H.modify_ _ { commandOpen = false })
    when s.engineOpen do
      top <- within (engineRef "top")
      foot <- within (engineRef "foot")
      unless (top || foot) (H.modify_ _ { engineOpen = false })
  FileChosen event ->
    for_ (Event.target event >>= HTMLInputElement.fromEventTarget) \input -> do
      files <- liftEffect (HTMLInputElement.files input)
      for_ (files >>= FileList.item 0) loadFile
  SampleChosen -> loadSample
  -- Ctrl+V (⌘V on a Mac) anywhere on the page (v2.6): a picture on the
  -- clipboard loads as a chosen file does, named `pasted.png`; a paste
  -- into a number field stays the field's; a picture's address ("Copy
  -- image address") is fetched; otherwise a note says there's no picture
  -- to paste. The clipboard's data is read before anything else, while
  -- the event lasts.
  Pasted event -> do
    let
      clipboard = ClipboardEvent.clipboardData event
      pastedFile = clipboard >>= DataTransfer.files >>= FileList.item 0
    case pastedFile of
      Just file -> do
        liftEffect (Event.preventDefault (ClipboardEvent.toEvent event))
        loadFile (Picture.named (pastedName (File.name file)) file)
      Nothing -> do
        typing <- liftEffect (inTextField (ClipboardEvent.toEvent event))
        unless typing do
          found <- liftEffect (maybe (pure Nothing) (map addressIn <<< carried) clipboard)
          case found of
            Just address -> do
              liftEffect (Event.preventDefault (ClipboardEvent.toEvent event))
              loadAddress address
            Nothing -> failLoad NothingToPaste
  -- "paste" (v2.6), for phones too, which have no Ctrl+V: the page reads
  -- the clipboard, once the browser lets it.
  PasteChosen -> do
    read <- liftAff (try Picture.readClipboard)
    case read of
      Right { file: Just file } -> loadFile (Picture.named (pastedName (File.name file)) file)
      Right { html, text } -> case addressIn { uriList: "", html, text } of
        Just address -> loadAddress address
        Nothing -> failLoad NothingToPaste
      -- The browser's reason, in the console, for whoever reports it.
      Left error -> do
        liftEffect (warnInConsole ("puregrain lab, reading the clipboard failed: " <> message error))
        failLoad ClipboardRefused
  DragEntered event -> dragStep event Enter
  DragLeft event -> dragStep event Leave
  DragOver event ->
    -- Without this, the browser doesn't let a file be dropped here.
    liftEffect (Event.preventDefault (DragEvent.toEvent event))
  -- A dropped file loads; a drop without one, as a picture or a link
  -- from another page (v2.6), brings an address, which is fetched. Its
  -- data is read before anything else, while the event lasts.
  Dropped event -> do
    liftEffect (Event.preventDefault (DragEvent.toEvent event))
    let
      transfer = DragEvent.dataTransfer event
    found <- liftEffect (addressIn <$> carried transfer)
    H.modify_ \s -> s { dragged = counted s.dragged Drop }
    case DataTransfer.files transfer >>= FileList.item 0, found of
      Just file, _ -> loadFile file
      Nothing, Just address -> loadAddress address
      Nothing, Nothing -> pure unit
  ZoomChosen value -> for_ (Int.fromString value) \zoom -> H.modify_ _ { zoom = zoom }
  ViewKey event -> for_ (zoomStep (keyOf event)) \step -> do
    liftEffect (Event.preventDefault (KE.toEvent event))
    H.modify_ \s -> s { zoom = stepped step s.zoom }
  TargetChosen value -> do
    let
      target =
        if value == "any" then Just AnyScreen
        else Machine <$> Array.find (\m -> machineId m == value) allMachines
    for_ target \t -> do
      H.modify_ _ { screenBackgroundOpen = false, screenBackgroundPointed = Nothing }
      change (chooseTarget t)
  FitChosen fit -> do
    old <- H.gets _.fit
    when (fit /= old) do
      H.modify_ _ { fit = fit }
      refresh
  BackgroundChosen value ->
    for_ (backgroundFromHex value) \c -> do
      old <- H.gets _.background
      when (c /= old) do
        H.modify_ _ { background = c }
        refresh
  ColorsChosen value -> do
    s <- H.get
    let
      colors = case value of
        "original" -> Just Original
        "threshold" -> Just (Threshold s.typed.threshold)
        "levels" -> Just (Levels s.typed.levels)
        name -> case s.settings.target of
          AnyScreen -> Palette <$> Array.find (\p -> paletteId p == name) allPalettes
          Machine m -> MachineColors <$> Array.find (\p -> machinePaletteId p == name) (machinePalettesOf m)
    for_ colors \c -> change (chooseColors c)
  ThresholdTyped value ->
    for_ (Int.fromString value) \t -> when (t >= 0 && t <= 255) do
      H.modify_ \s -> s { typed = s.typed { threshold = t } }
      change (chooseColors (Threshold t))
  -- While the slider is dragged its value shows, and only its release
  -- starts a run (decision 31).
  ThresholdDragged value ->
    for_ (Int.fromString value) \t -> when (t >= 0 && t <= 255) do
      H.modify_ \s -> s { typed = s.typed { threshold = t } }
  LevelsTyped value ->
    for_ (Int.fromString value) \n -> when (n >= 2 && n <= 256) do
      H.modify_ \s -> s { typed = s.typed { levels = n } }
      change (chooseColors (Levels n))
  KernelChosen value ->
    for_ (Array.find (\k -> kernelId k == value) allKernels) \k -> change (chooseKernel k)
  BayerChosen value ->
    if value == "none" then change (chooseBayer Nothing)
    else for_ (Int.fromString value) \side -> change (chooseBayer (Just side))
  SerpentineChosen on -> change (chooseSerpentine on)
  GrayChosen gray -> change (chooseGray gray)
  GammaChosen value ->
    for_ (Array.find (\g -> gammaId g == value) allGammas) \g -> change (chooseGamma g)
  -- The screen background (decision 41): its swatches open under its
  -- button, the focus on the chosen one; a click, Enter or Space chooses
  -- one and closes them, the focus back on the button; the arrow keys,
  -- Home and End move between them (`gridStep`), eight to a row, four on
  -- a phone.
  ScreenBackgroundToggled -> do
    s <- H.modify \now -> now { screenBackgroundOpen = not now.screenBackgroundOpen, screenBackgroundPointed = Nothing }
    when s.screenBackgroundOpen do
      swatch <- H.getHTMLElementRef (swatchRef s.settings.screenBackground)
      for_ swatch (liftEffect <<< HTMLElement.focus)
  ScreenBackgroundChosen code -> do
    closeScreenBackground
    change (chooseScreenBackground code)
  ScreenBackgroundPointed code -> H.modify_ _ { screenBackgroundPointed = code }
  ScreenBackgroundKey at event -> do
    s <- H.get
    narrow <- liftEffect narrowScreen
    let
      count = case s.settings.target of
        Machine m -> Array.length (screenBackgroundsOf m)
        AnyScreen -> 0
    for_ (gridStep (keyOf event) { columns: if narrow then 4 else 8, count, at }) \code -> do
      liftEffect (Event.preventDefault (KE.toEvent event))
      swatch <- H.getHTMLElementRef (swatchRef code)
      for_ swatch (liftEffect <<< HTMLElement.focus)
  Cancel -> cancel
  FromWorker id reply -> do
    s <- H.get
    when (id == s.runs) do
      case runExcept (readReply reply) of
        Left errors -> failed (describe errors)
        Right (Progress p) -> do
          t <- liftEffect clock
          H.modify_ \now -> case now.run of
            Running r -> now { run = Running r { done = p.done, total = p.total, left = next r.left { elapsed: t - r.started, done: p.done, total: p.total } } }
            _ -> now
        Right (Failure reason) -> failed reason
        -- A run's worker isn't asked for the engine check.
        Right (Engine _) -> pure unit
        Right (Done result) -> case s.load of
          Loaded { prepared } -> do
            image <- liftEffect (toImageData result.pixels prepared.width prepared.height)
            -- Drawn over the result before it, or while its canvas is
            -- still hidden, then shown.
            canvas <- H.getHTMLElementRef resultRef
            for_ canvas \element -> liftEffect (Picture.draw element image)
            finish (Finished { files: result.files, saveFailed: false })
            H.modify_ \now -> now { resultLabel = texts.resultNamed now.settings }
            say (texts.done s.settings)
          _ -> pure unit
  WorkerFailed id reason -> do
    s <- H.get
    when (id == s.runs) (failed reason)
  -- The handle (decision 31): it follows the pointer that took hold of
  -- it, captured, so also outside it, until the pointer is released.
  SplitPressed event -> when (mainButton event) do
    s <- H.get
    layers <- H.getHTMLElementRef layersRef
    handle <- H.getHTMLElementRef handleRef
    case s.load, layers, handle of
      Loaded { prepared }, Just box, Just h -> do
        at <- liftEffect (across event box)
        liftEffect (capture h (pointerId event))
        H.modify_ _ { splitDrag = Just { pointer: pointerId event, grab: grabAt at s.split prepared.width } }
      _, _, _ -> pure unit
  SplitDragged event -> do
    s <- H.get
    case s.splitDrag, s.load of
      Just drag, Loaded { prepared } | drag.pointer == pointerId event ->
        -- A drag whose release went elsewhere ends at the next move.
        if not (pressed event) then H.modify_ _ { splitDrag = Nothing }
        else do
          layers <- H.getHTMLElementRef layersRef
          for_ layers \box -> do
            at <- liftEffect (across event box)
            let split = columnAt (at - drag.grab) prepared.width
            when (split /= s.split) (H.modify_ _ { split = split })
      _, _ -> pure unit
  SplitReleased event -> do
    drag <- H.gets _.splitDrag
    for_ drag \d -> when (d.pointer == pointerId event) (H.modify_ _ { splitDrag = Nothing })
  SplitKey event -> do
    s <- H.get
    case s.load of
      Loaded { prepared } -> do
        let key = { key: KE.key event, shift: KE.shiftKey event, modified: KE.ctrlKey event || KE.altKey event || KE.metaKey event }
        for_ (keyed key s.split prepared.width) \split -> do
          -- The key moves the handle only, without scrolling the page.
          liftEffect (Event.preventDefault (KE.toEvent event))
          H.modify_ _ { split = split }
      _ -> pure unit
  -- A click on "Original" or "Result" above the picture shows the whole
  -- of it, as End and Home do on the handle.
  SplitTo split -> H.modify_ _ { split = split }
  -- The download (decision 31, `Puregrain.Web.Download`).
  DownloadClicked -> do
    s <- H.get
    download (buttonFormat s.format (choicesOf s))
  FormatsToggled -> H.modify_ \s -> s { formatsOpen = not s.formatsOpen, engineOpen = false, commandOpen = false }
  -- The command line's box (v2.11): opened, its point placed under the
  -- `>_` button and the focus on the copy button, so Enter copies.
  CommandToggled -> do
    s <- H.modify \now -> now { commandOpen = not now.commandOpen, formatsOpen = false, engineOpen = false }
    when s.commandOpen do
      placePoint
      copy <- H.getHTMLElementRef copyRef
      for_ copy (liftEffect <<< HTMLElement.focus)
  CopyCommand -> copyCommand
  -- A format chosen in the box's heading: the line's and the download
  -- button's, without downloading (v2.11).
  CommandFormatChosen value -> do
    s <- H.get
    for_ (Array.find (\c -> extension c.format == value && c.possible) (choicesOf s)) \c ->
      H.modify_ _ { format = c.format }
  CopyNoteExpired n -> do
    s <- H.get
    when (s.copies == n) (H.modify_ _ { copyNote = Nothing })
  -- The engine check (v2.3): its popup opens and closes
  -- as the list of formats does, one of them at a time; its worker's
  -- answer ends the worker and shows the result. A failure is said at
  -- once, and its problems go to the console, for a report.
  EngineToggled -> H.modify_ \s -> s { engineOpen = not s.engineOpen, formatsOpen = false }
  EngineReplied reply -> case runExcept (readReply reply) of
    Right (Engine r) -> engineChecked (if r.passed then EnginePassed else EngineFailed r.problems)
    _ -> engineChecked EngineNotRun
  EngineCouldNotRun -> engineChecked EngineNotRun
  -- A format from the list: downloaded, and the button's from now on;
  -- one that isn't possible does nothing.
  FormatChosen format -> do
    s <- H.get
    when (Array.any (\c -> c.format == format && c.possible) (choicesOf s)) do
      H.modify_ _ { format = format }
      closeFormats
      download format
  where
  keyOf event =
    { key: KE.key event
    , code: KE.code event
    , ctrl: KE.ctrlKey event
    , meta: KE.metaKey event
    , alt: KE.altKey event
    , shift: KE.shiftKey event
    }
  cancel = do
    stopWorker
    H.modify_ _ { run = Cancelled }
    say texts.cancelled
  failed reason = do
    finish (RunFailed reason)
    alarm (if outOfMemory reason then texts.outOfMemory else texts.ditherFailed reason)
  skipTo event ref = do
    liftEffect (Event.preventDefault (ME.toEvent event))
    target <- H.getHTMLElementRef ref
    for_ target (liftEffect <<< HTMLElement.focus)
  engineChecked check = do
    s <- H.get
    for_ s.engineWorker (liftEffect <<< Worker.terminate)
    H.modify_ _ { engine = check, engineWorker = Nothing }
    liftEffect (setEngineCheck (engineCheckName check))
    case check of
      EngineFailed found -> do
        alarm (texts.engineStatus check)
        liftEffect (warnInConsole ("puregrain lab, the engine check failed:\n" <> joinWith "\n" found))
      _ -> pure unit
  -- Closed, the focus goes back to the icon's button that's shown: the
  -- header's on a desktop, the footer's on a phone.
  closeEngine = do
    H.modify_ _ { engineOpen = false }
    narrow <- liftEffect narrowScreen
    button <- H.getHTMLElementRef (engineButtonRef (if narrow then "foot" else "top"))
    for_ button (liftEffect <<< HTMLElement.focus)
  -- Closed, the focus goes back to the ▾ that opened it.
  closeCommand = do
    H.modify_ _ { commandOpen = false }
    button <- H.getHTMLElementRef cliButtonRef
    for_ button (liftEffect <<< HTMLElement.focus)
  -- Closed, the focus goes back to the button that opened them.
  closeScreenBackground = do
    H.modify_ _ { screenBackgroundOpen = false, screenBackgroundPointed = Nothing }
    button <- H.getHTMLElementRef screenBackgroundButtonRef
    for_ button (liftEffect <<< HTMLElement.focus)
  closeFormats = do
    H.modify_ _ { formatsOpen = false }
    more <- H.getHTMLElementRef formatsRef
    for_ more (liftEffect <<< HTMLElement.focus)
  readPixelRatio = do
    ratio <- liftEffect pixelRatio
    H.modify_ _ { pixelRatio = ratio }
  finish run = do
    stopWorker
    H.modify_ _ { run = run }
  -- Only drags that hold files count (`Puregrain.Web.Drag`).
  dragStep event step =
    when (holdsPicture (DataTransfer.types (DragEvent.dataTransfer event))) do
      H.modify_ \s -> s { dragged = counted s.dragged step }

-- | The formats the download offers for the picture as it's dithered.
choicesOf :: State -> Array { format :: Format, possible :: Boolean }
choicesOf s = case s.load of
  Loaded l -> formatsFor s.settings.target { width: l.prepared.width, height: l.prepared.height }
  NoPicture -> []

-- | Downloads the result in a format: the PNG made from the result's
-- | canvas, or a machine's file as the worker made it. Nothing while
-- | there's no result.
download :: forall o m. MonadAff m => Format -> H.HalogenM State Action () o m Unit
download format = do
  s <- H.get
  case s.load, s.run of
    Loaded l, Finished r -> case format of
      Png -> do
        canvas <- H.getHTMLElementRef resultRef
        for_ canvas \element -> do
          saved <- liftAff (savePng element (downloadName s l Png))
          -- Unless another run has started meanwhile (`runs` counts on).
          H.modify_ \now -> case now.run of
            Finished done | now.runs == s.runs -> now { run = Finished done { saveFailed = not saved } }
            _ -> now
          unless saved (alarm texts.saveFailed)
      _ ->
        for_ (Array.find (\f -> f.format == extension format) r.files) \f ->
          liftEffect (saveBytes f.bytes (downloadName s l format))
    _, _ -> pure unit

-- | A change of the settings; a real change restarts the dithering, and
-- | a new target prepares the picture again, as it may fit it. So does a
-- | new gamma, for a picture it mixes while preparing it, put onto the
-- | background or fitted (linear light's decision 6, root CLAUDE.md); for
-- | any other picture the preparing doesn't change, and the result before
-- | stays on show during the run, as for the other settings.
change :: forall o m. MonadAff m => (Settings -> Settings) -> H.HalogenM State Action () o m Unit
change f = do
  s <- H.get
  let
    old = s.settings
    new = f old
    mixed = case s.load of
      Loaded l -> l.picture.transparent || isJust l.prepared.fitted
      _ -> false
  when (new /= old) do
    H.modify_ _ { settings = new }
    if new.target /= old.target || (new.gamma /= old.gamma && mixed) then refresh else restart

-- | The picture as it's shown and dithered (decisions 22 and 27): put
-- | onto the background, if it has transparency, and fitted to a
-- | machine's screen, if asked; both in the gamma's light (linear light's
-- | decision 6, root CLAUDE.md).
prepare :: Picture -> Settings -> Boolean -> Background -> Effect Prepared
prepare p settings fit background = do
  opaque <- if p.transparent then flatten tables p.pixels background else pure p.pixels
  case screenToFit settings.target fit size of
    Just screen -> do
      pixels <- fitOnto tables opaque size screen background
      image <- toImageData pixels screen.width screen.height
      pure { width: screen.width, height: screen.height, image, fitted: Just { screen, placement: placement screen size } }
    Nothing -> do
      image <- toImageData opaque p.width p.height
      pure { width: p.width, height: p.height, image, fitted: Nothing }
  where
  size = { width: p.width, height: p.height }
  tables = lightTables settings.gamma

-- | Prepares the loaded picture again, for a new target, gamma, fit or
-- | background: shows it as the original (the split back in the middle
-- | when its size changed), and dithers it afresh.
refresh :: forall o m. MonadAff m => H.HalogenM State Action () o m Unit
refresh = do
  s <- H.get
  case s.load of
    Loaded l -> do
      stopWorker
      prepared <- liftEffect (prepare l.picture s.settings s.fit s.background)
      let resized = prepared.width /= l.prepared.width || prepared.height /= l.prepared.height
      H.modify_ _ { load = Loaded { picture: l.picture, prepared }, split = if resized then prepared.width / 2 else s.split, splitDrag = Nothing, run = Idle }
      drawOriginal prepared
      restart
    _ -> pure unit

-- | Draws the prepared picture onto the original's canvas, once the state
-- | change has rendered it at its size.
drawOriginal :: forall o m. MonadAff m => Prepared -> H.HalogenM State Action () o m Unit
drawOriginal prepared = do
  canvas <- H.getHTMLElementRef originalRef
  for_ canvas \element -> liftEffect (Picture.draw element prepared.image)

-- | Closes the phone's settings panel, which applies its changes: a run
-- | held meanwhile starts. The focus goes back to the settings button.
-- | Unless the browser's back closed it (`fromHistory`), the step it
-- | added to the history goes too.
closePanel :: forall o m. MonadAff m => Boolean -> H.HalogenM State Action () o m Unit
closePanel fromHistory = do
  H.modify_ _ { panelOpen = false, screenBackgroundOpen = false, screenBackgroundPointed = Nothing }
  unless fromHistory (liftEffect (History.back =<< Window.history =<< window))
  s <- H.get
  case s.run of
    Held _ -> restart
    _ -> pure unit
  button <- H.getHTMLElementRef settingsButtonRef
  for_ button (liftEffect <<< HTMLElement.focus)

-- | Ends the run, if any, and starts a new one for the picture and the
-- | settings, unless there's nothing to dither. A note on a file that
-- | wasn't a picture, or on the sample picture that couldn't be fetched,
-- | goes: this is the next action (decisions 30 A and 35). The
-- | list of formats closes, as its download waits for the new result.
-- | While the phone's panel is open, the run is held until it closes
-- | (decision 29).
restart :: forall o m. MonadAff m => H.HalogenM State Action () o m Unit
restart = do
  stopWorker
  H.modify_ _ { loadFailed = Nothing, formatsOpen = false, commandOpen = false }
  s <- H.get
  case s.load of
    Loaded l | not (isOriginal s.settings) ->
      if s.panelOpen then H.modify_ _ { run = held s.run }
      else startRun l s.settings
    _ -> H.modify_ _ { run = Idle }

-- | The engine check's worker (v2.3): one more worker
-- | from the copy of worker.js in memory, asked for the check once. Its
-- | answer comes as `EngineReplied`; a worker that can't start, or fails,
-- | as `EngineCouldNotRun`, which isn't a failed check.
startEngineCheck :: forall o m. MonadAff m => H.HalogenM State Action () o m Unit
startEngineCheck = do
  s <- H.get
  for_ s.listener \listener -> do
    -- Aff's `try` also catches an exception thrown while it starts.
    started <- H.liftAff (try (liftEffect (Worker.new s.workerScript Worker.defaultWorkerOptions)))
    case started of
      Left _ -> liftEffect (HS.notify listener EngineCouldNotRun)
      Right worker -> do
        liftEffect do
          Worker.onMessage (\event -> HS.notify listener (EngineReplied (data_ event))) worker
          Worker.onError (\_ -> HS.notify listener EngineCouldNotRun) worker
          Worker.postMessage checkMessage worker
        H.modify_ _ { engineWorker = Just worker }

-- | A new worker, given the settings, the size and a copy of the prepared
-- | picture's pixels; its answers come back as `FromWorker`, with this
-- | run's number. The result before it stays on show, if it shows
-- | (`resultShows`); the progress shows after `progressDelay`, at once on
-- | a large picture, unless the run is over by then (decision 30 B).
-- |
-- | Each run needs a fresh worker, since cancelling a run ends its worker
-- | (decision 11). It starts from the copy of `worker.js` kept in memory
-- | (`workerScript`, fetched once by `Initialize`; the file itself until
-- | then, or if the fetch failed). Started from the file, every run would
-- | fetch it again: no run without a server (the dev server stopped, the
-- | network gone), and after a new version is published, an open page
-- | could get a newer worker than itself, which may not understand it.
startRun :: forall o m. MonadAff m => { picture :: Picture, prepared :: Prepared } -> Settings -> H.HalogenM State Action () o m Unit
startRun { picture: p, prepared } settings = do
  s <- H.get
  for_ s.listener \listener -> do
    let id = s.runs
    worker <- liftEffect (Worker.new s.workerScript Worker.defaultWorkerOptions)
    liftEffect (Worker.onMessage (\event -> HS.notify listener (FromWorker id (data_ event))) worker)
    -- What the worker throws past the run's own catch, and a message that
    -- can't be read, end the run with a failure, not a run that never
    -- ends (v2.10).
    liftEffect (Worker.onError (\event -> HS.notify listener (WorkerFailed id (errorEventMessage (unsafeToForeign event)))) worker)
    liftEffect (Worker.onMessageError (\_ -> HS.notify listener (WorkerFailed id "a message from the worker couldn't be read")) worker)
    copy <- liftEffect (copyPixels (imageDataBuffer prepared.image))
    let job = { settings, width: prepared.width, height: prepared.height, pixels: copy, tapeName: tapeName p.name }
    started <- liftEffect clock
    liftEffect (Worker.postMessage' (jobMessage job) [ transferable copy ] worker)
    H.modify_ _
      { worker = Just worker
      , run = Running { done: 0, total: prepared.height, started, left: Nothing, progressShown: false, keepsPrevious: resultShows s.run }
      }
    void $ H.fork do
      liftAff (delay (Milliseconds (progressDelay (prepared.width * prepared.height))))
      now <- H.get
      case now.run of
        Running r | now.runs == id -> do
          H.modify_ _ { run = Running r { progressShown = true } }
          say texts.ditheringNow
        _ -> pure unit

-- | Says a milestone of the run to screen readers, or an error, at once
-- | (decision 33). Said again, the same words are heard again.
say :: forall o m. MonadAff m => String -> H.HalogenM State Action () o m Unit
say text = H.modify_ \s -> s { status = again s.status text }

alarm :: forall o m. MonadAff m => String -> H.HalogenM State Action () o m Unit
alarm text = H.modify_ \s -> s { alert = again s.alert text }

again :: Said -> String -> Said
again said text = { text, times: said.times + 1 }

-- | A picture asked for couldn't be loaded: a note says why, in the bar,
-- | or above the drop zone before the first picture, until the next load
-- | or setting, and the alert region at once. The picture shown, if any,
-- | stays.
failLoad :: forall o m. MonadAff m => LoadFailure -> H.HalogenM State Action () o m Unit
failLoad failure = do
  s <- H.modify _ { loadFailed = Just failure }
  alarm $ texts.loadFailure failure case s.load of
    Loaded _ -> true
    NoPicture -> false

-- | What a drop or a paste carries besides files (`Puregrain.Web.Address`).
carried :: DataTransfer.DataTransfer -> Effect Carried
carried transfer = do
  uriList <- DataTransfer.getData (MediaType "text/uri-list") transfer
  html <- DataTransfer.getData (MediaType "text/html") transfer
  text <- DataTransfer.getData (MediaType "text/plain") transfer
  pure { uriList, html, text }

-- | Loads a picture from an address a drop or a paste brought (v2.6):
-- | fetched from its site, then loaded as a chosen file, named after the
-- | address. While it's fetched, the bar says it's loading; if the site
-- | refuses it or can't be reached, a note says so, and that pasting the
-- | picture itself works instead. A load started meanwhile wins, as in
-- | `loadFile`.
loadAddress :: forall o m. MonadAff m => String -> H.HalogenM State Action () o m Unit
loadAddress address = do
  let
    name = nameOf address
  started <- H.modify \s -> s { loading = Just name, loadFailed = Nothing, loads = s.loads + 1 }
  fetched <- liftAff (try (Picture.fetchAddress address name))
  latest <- H.gets _.loads
  when (latest == started.loads) case fetched of
    Left _ -> do
      H.modify_ _ { loading = Nothing }
      failLoad (AddressFailed (siteOf address))
    Right file -> loadFile file

-- | Whether an event happened in a field that takes text, where a paste
-- | stays the field's: on this page, the levels' and the threshold's
-- | numbers.
inTextField :: Event.Event -> Effect Boolean
inTextField event = case Event.target event >>= HTMLInputElement.fromEventTarget of
  Just input -> (\kind -> Array.elem kind [ "number", "text", "search", "url", "email", "tel", "password" ]) <$> HTMLInputElement.type_ input
  Nothing -> pure false

-- | Ends the running worker, if any. `runs` counts on, so that an answer
-- | it had already sent is dropped.
stopWorker :: forall o m. MonadAff m => H.HalogenM State Action () o m Unit
stopWorker = do
  s <- H.get
  for_ s.worker (liftEffect <<< Worker.terminate)
  H.modify_ _ { worker = Nothing, runs = s.runs + 1 }

-- | Loads the sample picture (decision 35): fetched from the page's own
-- | site, then loaded as a chosen file. If it can't be fetched, the empty
-- | page says so, until the next action. A load started meanwhile wins,
-- | as in `loadFile`.
loadSample :: forall o m. MonadAff m => H.HalogenM State Action () o m Unit
loadSample = do
  started <- H.modify \s -> s { loading = Just Picture.sampleName, loadFailed = Nothing, loads = s.loads + 1 }
  fetched <- liftAff (try Picture.fetchSample)
  latest <- H.gets _.loads
  when (latest == started.loads) do
    case fetched of
      Left _ -> do
        H.modify_ _ { loading = Nothing }
        failLoad SampleFailed
      Right file -> loadFile file

-- | Loads a file chosen or dropped. The picture shown and its run stay
-- | until the new one has decoded, and stay for good if it can't be
-- | (decision 30 C); then a note says so, until the next action.
loadFile :: forall o m. MonadAff m => File -> H.HalogenM State Action () o m Unit
loadFile file = do
  started <- H.modify \s -> s { loading = Just (File.name file), loadFailed = Nothing, loads = s.loads + 1 }
  result <- liftAff (try (Picture.load file))
  latest <- H.gets _.loads
  let
    first = case started.load of
      NoPicture -> true
      Loaded _ -> false
  when (latest == started.loads) do
    case result of
      Left _ -> do
        H.modify_ _ { loading = Nothing }
        failLoad (NotAPicture (File.name file))
      Right p -> do
        stopWorker
        s <- H.get
        prepared <- liftEffect (prepare p s.settings s.fit s.background)
        H.modify_ _ { load = Loaded { picture: p, prepared }, loading = Nothing, split = prepared.width / 2, splitDrag = Nothing, run = Idle }
        say (texts.loadedPicture { name: p.name, width: p.width, height: p.height })
        -- The first picture took away the button that had the focus: it
        -- goes on to the next step (`Puregrain.Web.Keys.focusAfterLoad`).
        narrow <- liftEffect narrowScreen
        -- On a phone, the first picture brings the hint to the settings.
        H.modify_ \now -> now { nextHint = hintAfterLoad { first, narrow } now.nextHint }
        for_ (focusAfterLoad { first, narrow }) \to -> do
          target <- H.getHTMLElementRef case to of
            ToTarget -> targetRef
            ToSettingsButton -> settingsButtonRef
          for_ target (liftEffect <<< HTMLElement.focus)
        -- The state change rendered the canvases; draw, and dither.
        drawOriginal prepared
        restart

-- | Puts the command line's box's point under the `>_` button's middle:
-- | the box keeps its right edge at the bar's end, so the point's distance
-- | from that edge is measured (v2.11).
placePoint :: forall o m. MonadAff m => H.HalogenM State Action () o m Unit
placePoint = do
  button <- H.getHTMLElementRef cliButtonRef
  box <- H.getHTMLElementRef commandBoxRef
  case button, box of
    Just b, Just x -> do
      br <- liftEffect (Element.getBoundingClientRect (HTMLElement.toElement b))
      xr <- liftEffect (Element.getBoundingClientRect (HTMLElement.toElement x))
      H.modify_ _ { commandPoint = xr.right - (br.left + br.width / 2.0) - 6.0 }
    _, _ -> pure unit

-- | Copies the command, then shows the toast for two seconds and says it;
-- | a refused copy selects the line, for Ctrl+C by hand (v2.11).
copyCommand :: forall o m. MonadAff m => H.HalogenM State Action () o m Unit
copyCommand = do
  s <- H.get
  case commandOf s of
    Line words -> do
      done <- liftAff (copyText (joinWith " " words))
      now <- H.modify \st -> st { copyNote = Just (if done then Copied else CopyFailed), copies = st.copies + 1 }
      if done then say texts.commandCopied
      else do
        line <- H.getHTMLElementRef commandLineRef
        for_ line (liftEffect <<< selectContents)
        alarm (texts.copyFailed now.mac)
      void $ H.fork do
        liftAff (delay (Milliseconds 2000.0))
        handleAction (CopyNoteExpired now.copies)
    _ -> pure unit
