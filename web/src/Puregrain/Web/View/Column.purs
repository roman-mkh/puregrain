-- | The settings' column (decisions 29 and 31): the numbered steps, 1
-- | Picture, 2 Target, 3 Colors, 4 Method, and 5 Background when the
-- | background shows. On the empty page the steps after the first are
-- | there, disabled (decision 30), so nothing jumps when a picture comes.
-- | On phones the column is a panel over the page, with Apply at its
-- | bottom; the stylesheet shows Apply there only.
-- |
-- | Each step's parts keep their places when notes come and go after
-- | them: Halogen matches unkeyed children by position, so a control with
-- | the focus must not move.
module Puregrain.Web.View.Column (column) where

import Prelude

import Data.Array as Array
import Data.Int (hexadecimal, round, toStringAs)
import Data.Maybe (Maybe(..), fromMaybe, isJust, isNothing, maybe)
import Data.String.CodeUnits as CodeUnits
import Halogen as H
import Halogen.HTML as HH
import Halogen.HTML.Events as HE
import Halogen.HTML.Properties as HP
import Puregrain (RGB(..))
import Puregrain.Web.Dither (screenBackgroundColors)
import Puregrain.Web.Picture (Picture)
import Puregrain.Web.Prepare (backgroundHex, backgroundShows)
import Puregrain.Web.Settings (Colors(..), KernelName, MachineName, Settings, Target(..), allGammas, allMachines, allPalettes, bayerAllowed, bayerSides, bayerTakesColors, flatCells, gammaActs, gammaId, kernelId, kernelMenu, machineId, machinePaletteId, machinePalettesOf, paletteId, scansSerpentine, screenBackgroundsOf, screenSizeOf, serpentineAllowed, serpentineFixed)
import Puregrain.Web.State (Action(..), Load(..), Prepared, State, chooserRef, screenBackgroundButtonRef, screenBackgroundRef, swatchRef, targetRef)
import Puregrain.Web.Text (texts)
import Puregrain.Web.View.Icon as Icon
import Puregrain.Web.View.Controls (cardMenu, fileButton, keysAfter, mainLink, note, segments, step, stepper, toggleSwitch)
import Puregrain.Web.View.Parts (option)

type Loaded = { picture :: Picture, prepared :: Prepared }

column :: forall w. State -> Array (HH.HTML w Action)
column state =
  -- The steps in a box of their own, so Apply keeps its place when the
  -- fifth comes and goes.
  [ HH.div [ HP.class_ (H.ClassName "steps") ]
      ( [ step 1 texts.picture false (pictureStep state.mac loaded)
        , step 2 texts.target off (targetStep s loaded state.fit)
        , step 3 texts.colors off (colorsStep state)
        , step 4 texts.method off (methodStep s gammaIdle)
        ]
          <> backgroundStep
      )
  , HH.div [ HP.class_ (H.ClassName "apply") ]
      [ HH.button [ HP.type_ HP.ButtonButton, HP.class_ (H.ClassName "primary"), HE.onClick (const PanelClosed) ] [ HH.text texts.apply ] ]
  ]
  where
  s = state.settings
  loaded = case state.load of
    Loaded l -> Just l
    _ -> Nothing
  off = isNothing loaded
  -- With a picture, whether the gamma can't change it now (`gammaActs`).
  gammaIdle = maybe false (\l -> not (gammaActs (l.picture.transparent || isJust l.prepared.fitted) s)) loaded
  -- Whenever the background shows in the result (decision 27).
  backgroundStep = case loaded of
    Just l | backgroundShows l.picture.transparent l.prepared.fitted ->
      let
        hex = "#" <> backgroundHex state.background
      in
        [ step 5 texts.background false
            ( [ HH.label [ HP.class_ (H.ClassName "color") ]
                  [ HH.input
                      [ HP.type_ HP.InputColor
                      , HP.value hex
                      , HP.attr (H.AttrName "aria-label") texts.background
                      , HE.onValueChange BackgroundChosen
                      ]
                  , HH.span [ HP.class_ (H.ClassName "hex") ] [ HH.text hex ]
                  ]
              ]
                <> (if l.picture.transparent then [ note [ HH.text texts.transparentParts ] ] else [])
            )
        ]
    _ -> []

-- | The picture's name and size, the file chooser, which Ctrl+O opens,
-- | and "or paste one" (v2.6), whose key follows on a desktop; before the
-- | first picture, a hint to drop one, paste one or try the sample.
pictureStep :: forall w. Boolean -> Maybe Loaded -> Array (HH.HTML w Action)
pictureStep mac = case _ of
  Just { picture: p } ->
    [ HH.p [ HP.class_ (H.ClassName "picture-name") ] [ HH.text p.name ]
    , HH.p [ HP.class_ (H.ClassName "picture-size") ] [ HH.text (texts.pictureSize { width: p.width, height: p.height }) ]
    , fileButton { label: texts.chooseAnother, title: texts.withKeys texts.chooseAnother texts.chooseKeys, primary: false, ref: Just chooserRef, chosen: FileChosen }
    , HH.p [ HP.class_ (H.ClassName "hint") ]
        [ HH.text texts.pasteOne.before
        , mainLink texts.pasteOne.link PasteChosen
        , HH.text texts.pasteOne.after
        , keysAfter (texts.pasteKeys mac)
        ]
    ]
  Nothing ->
    [ fileButton { label: texts.chooseFirst, title: texts.withKeys texts.chooseFirst texts.chooseKeys, primary: true, ref: Just chooserRef, chosen: FileChosen }
    , HH.p [ HP.class_ (H.ClassName "hint") ]
        [ HH.text texts.dropHint.before
        , mainLink texts.dropHint.paste PasteChosen
        , HH.text texts.dropHint.afterPaste
        , keysAfter (texts.pasteKeys mac)
        , HH.text texts.dropHint.beforeSample
        , HH.button [ HP.type_ HP.ButtonButton, HP.class_ (H.ClassName "link"), HE.onClick (const SampleChosen) ] [ HH.text texts.dropHint.sample ]
        , HH.text texts.dropHint.after
        ]
    ]

-- | The target's menu, which looks like its card (decision 37); for a
-- | machine and a picture of another size, what happens to it, and the
-- | choice to fit it to the screen (decision 22).
targetStep :: forall w. Settings -> Maybe Loaded -> Boolean -> Array (HH.HTML w Action)
targetStep s loaded fit =
  [ cardMenu { name: "target", label: texts.target, selected: targetValue s.target, pick: TargetChosen, ref: Just targetRef }
      ( [ item AnyScreen "any" ]
          <> map (\m -> item (Machine m) (machineId m)) allMachines
      )
  ]
    <> fitting
  where
  item target value = { value, title: texts.targetName target, line: texts.targetLine target }
  targetValue = case _ of
    AnyScreen -> "any"
    Machine m -> machineId m
  fitting = case s.target, loaded of
    Machine m, Just l | screenSizeOf m /= size l.picture ->
      [ note
          [ HH.text case l.prepared.fitted of
              Just f -> texts.fitted m { picture: size l.picture, placement: f.placement }
              Nothing -> texts.sizeNote m (size l.picture)
          ]
      , HH.label [ HP.class_ (H.ClassName "check") ]
          [ HH.input [ HP.type_ HP.InputCheckbox, HP.checked fit, HE.onChecked FitChosen ]
          , HH.text texts.fitChoice
          ]
      ]
    _, _ -> []
  size p = { width: p.width, height: p.height }

-- | The colors' menu, the palettes grouped, then its value: the levels
-- | between − and +, or the threshold as a slider and a number. The slider
-- | shows its value while dragged and starts the run when released
-- | (`ThresholdDragged`, then `ThresholdTyped`). For a machine whose
-- | screen has a background, the background's picker.
colorsStep :: forall w. State -> Array (HH.HTML w Action)
colorsStep state =
  [ HH.select [ HP.attr (H.AttrName "aria-label") texts.colors, HE.onValueChange ColorsChosen ]
      ([ option "original" texts.colorsOriginal (s.colors == Original) ] <> options s.target)
  ]
    <> amount
    <> case s.target of
      Machine m | not (Array.null (screenBackgroundsOf m)) -> screenBackgroundPicker state m
      _ -> []
  where
  s = state.settings
  shownThreshold = state.typed.threshold
  options = case _ of
    AnyScreen ->
      [ option "threshold" texts.colorsThreshold (isThreshold s.colors)
      , option "levels" texts.colorsLevels (isLevels s.colors)
      , HH.optgroup [ HP.attr (H.AttrName "label") texts.palettesGroup ]
          (map (\p -> option (paletteId p) (texts.palette p) (s.colors == Palette p)) allPalettes)
      ]
    Machine m -> map (\p -> option (machinePaletteId p) (texts.machinePalette m p) (s.colors == MachineColors p)) (machinePalettesOf m)
  isThreshold = case _ of
    Threshold _ -> true
    _ -> false
  isLevels = case _ of
    Levels _ -> true
    _ -> false
  labelledBy id = HP.attr (H.AttrName "aria-labelledby") id
  amount = case s.colors of
    Threshold _ ->
      [ HH.div [ HP.class_ (H.ClassName "field") ]
          [ HH.span [ HP.id "threshold-label", HP.class_ (H.ClassName "label") ] [ HH.text texts.thresholdValue ]
          , HH.div [ HP.class_ (H.ClassName "row") ]
              [ HH.input
                  [ HP.type_ HP.InputRange
                  , HP.min 0.0
                  , HP.max 255.0
                  , HP.value (show shownThreshold)
                  , labelledBy "threshold-label"
                  , HE.onValueInput ThresholdDragged
                  , HE.onValueChange ThresholdTyped
                  ]
              , HH.input
                  [ HP.type_ HP.InputNumber
                  , HP.min 0.0
                  , HP.max 255.0
                  , HP.value (show shownThreshold)
                  , labelledBy "threshold-label"
                  , HE.onValueInput ThresholdTyped
                  ]
              ]
          ]
      ]
    Levels n ->
      [ HH.div [ HP.class_ (H.ClassName "field") ]
          [ HH.span [ HP.id "levels-label", HP.class_ (H.ClassName "label") ] [ HH.text texts.levelsValue ]
          , stepper { labelledBy: "levels-label", value: n, low: 2, high: 256, fewer: texts.fewerLevels, more: texts.moreLevels, set: LevelsTyped }
          ]
      ]
    _ -> []

-- | The screen's background (decision 41): a button with the chosen
-- | color's swatch and name, and ▾, that shows the machine's colors as
-- | swatches under it, in a box over the page, eight to a row (four, and
-- | larger, on a phone, by the stylesheet). A line under them names the
-- | swatch under the pointer or the focus, else the chosen one. The
-- | swatches are buttons, one in the Tab order, the chosen one; the arrow
-- | keys move between them (`ScreenBackgroundKey`). A note says what the
-- | background is.
screenBackgroundPicker :: forall w. State -> MachineName -> Array (HH.HTML w Action)
screenBackgroundPicker state m =
  [ HH.div [ HP.class_ (H.ClassName "field") ]
      [ HH.span [ HP.id "screen-background-label", HP.class_ (H.ClassName "label") ] [ HH.text texts.screenBackground ]
      , HH.div [ HP.ref screenBackgroundRef, HP.class_ (H.ClassName "swatch-picker") ]
          [ HH.button
              [ HP.ref screenBackgroundButtonRef
              , HP.type_ HP.ButtonButton
              , HP.class_ (H.ClassName "swatch-button")
              , HP.attr (H.AttrName "aria-expanded") (if open then "true" else "false")
              , HP.attr (H.AttrName "aria-controls") "screen-backgrounds"
              , HP.attr (H.AttrName "aria-labelledby") "screen-background-label screen-background-name"
              , HE.onClick (const ScreenBackgroundToggled)
              ]
              [ swatchOf chosen
              , HH.span [ HP.id "screen-background-name", HP.class_ (H.ClassName "name") ] [ HH.text (nameOf chosen) ]
              , Icon.caretDown
              ]
          , HH.div [ HP.id "screen-backgrounds", HP.class_ (H.ClassName "swatches"), HP.prop (H.PropName "hidden") (not open) ]
              [ HH.div [ HP.class_ (H.ClassName "swatch-grid"), HP.attr (H.AttrName "role") "group", HP.attr (H.AttrName "aria-labelledby") "screen-background-label" ]
                  (Array.mapWithIndex swatchButton (screenBackgroundColors m))
              , HH.p [ HP.class_ (H.ClassName "swatch-shown"), HP.attr (H.AttrName "aria-hidden") "true" ]
                  ( [ HH.b_ [ HH.text (nameOf shown) ] ]
                      <> (if shown == chosen then [ HH.text texts.screenBackgroundChosen ] else [])
                  )
              ]
          ]
      ]
  , note [ HH.text texts.screenBackgroundNote ]
  ]
  where
  chosen = state.settings.screenBackground
  open = state.screenBackgroundOpen
  shown = fromMaybe chosen state.screenBackgroundPointed
  nameOf = texts.screenBackgroundName m
  colorOf code = fromMaybe "#000000" (hexOf <$> Array.index (screenBackgroundColors m) code)
  swatchOf code = HH.span [ HP.class_ (H.ClassName "swatch"), HP.style ("background: " <> colorOf code) ] []
  swatchButton code color =
    HH.button
      [ HP.ref (swatchRef code)
      , HP.type_ HP.ButtonButton
      , HP.style ("background: " <> hexOf color)
      , HP.attr (H.AttrName "aria-label") (nameOf code)
      , HP.attr (H.AttrName "aria-pressed") (if code == chosen then "true" else "false")
      , HP.title (nameOf code)
      , HP.tabIndex (if code == chosen then 0 else -1)
      , HE.onClick (const (ScreenBackgroundChosen code))
      , HE.onKeyDown (ScreenBackgroundKey code)
      , HE.onMouseEnter (const (ScreenBackgroundPointed (Just code)))
      , HE.onMouseLeave (const (ScreenBackgroundPointed Nothing))
      , HE.onFocus (const (ScreenBackgroundPointed (Just code)))
      , HE.onBlur (const (ScreenBackgroundPointed Nothing))
      ]
      []

-- | A color as CSS writes it, `#rrggbb`.
hexOf :: RGB -> String
hexOf (RGB c) = "#" <> byte c.r <> byte c.g <> byte c.b
  where
  byte v = let digits = toStringAs hexadecimal (round v) in if CodeUnits.length digits < 2 then "0" <> digits else digits

-- | The error diffusion's menu (`kernelMenu`: the originals, then two
-- | groups, as the colors' menu has "Palettes") with serpentine scanning's
-- | switch under it, disabled where it wouldn't act (`serpentineAllowed`;
-- | decision 36), the Bayer map's segments with the notes
-- | on them, the gamma's segments with a note when it can't change the
-- | picture (`gammaIdle`), and "gray first" as a toggle switch.
methodStep :: forall w. Settings -> Boolean -> Array (HH.HTML w Action)
methodStep s gammaIdle =
  [ HH.label [ HP.class_ (H.ClassName "field") ]
      [ HH.span [ HP.class_ (H.ClassName "label") ] [ HH.text texts.kernel ]
      , HH.select [ HE.onValueChange KernelChosen ]
          ( map kernelOption kernelMenu.main
              <> [ kernelGroup texts.kernelsLikeFloydSteinberg kernelMenu.likeFloydSteinberg
                 , kernelGroup texts.kernelsLikeJarvisJudiceNinke kernelMenu.likeJarvisJudiceNinke
                 , kernelGroup texts.kernelsWeightsByTone kernelMenu.weightsByTone
                 ]
          )
      ]
  , toggleSwitch { label: texts.serpentine, checked: scansSerpentine s, disabled: not (serpentineAllowed s) || serpentineFixed s, toggle: SerpentineChosen }
  , HH.div [ HP.class_ (H.ClassName "field") ]
      [ HH.span [ HP.id "bayer-label", HP.class_ (H.ClassName "label") ] [ HH.text texts.bayer ]
      , segments
          { name: "bayer", labelledBy: "bayer-label", selected: maybe "none" show s.bayer, disabled: not (bayerAllowed s), pick: BayerChosen }
          ([ { value: "none", text: texts.bayerOff } ] <> map (\side -> { value: show side, text: texts.bayerSide side }) bayerSides)
      ]
  ]
    <> ( if not (bayerTakesColors s.colors) then [ note [ HH.text texts.bayerNeedsLevels ] ]
         else if not (bayerAllowed s) then [ note [ HH.text texts.bayerNotWithZhouFang ] ]
         else []
       )
    <>
      ( if flatCells s then
          [ note
              [ HH.text (texts.flatCells <> " ")
              , HH.button [ HP.type_ HP.ButtonButton, HP.class_ (H.ClassName "link"), HE.onClick (const (BayerChosen "2")) ] [ HH.text texts.useBayer2 ]
              ]
          ]
        else []
      )
    <>
      [ HH.div [ HP.class_ (H.ClassName "field") ]
          [ HH.span [ HP.id "gamma-label", HP.class_ (H.ClassName "label") ] [ HH.text texts.gamma ]
          , segments
              { name: "gamma", labelledBy: "gamma-label", selected: gammaId s.gamma, disabled: false, pick: GammaChosen }
              (map (\g -> { value: gammaId g, text: texts.gammaName g }) allGammas)
          ]
      ]
    <> (if gammaIdle then [ note [ HH.text texts.gammaNoEffect ] ] else [])
    <> [ toggleSwitch { label: texts.gray, checked: s.gray, disabled: false, toggle: GrayChosen } ]
  where
  kernelOption :: KernelName -> HH.HTML w Action
  kernelOption k = option (kernelId k) (texts.kernelName k) (k == s.kernel)
  kernelGroup label kernels = HH.optgroup [ HP.attr (H.AttrName "label") label ] (map kernelOption kernels)
