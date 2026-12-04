-- | Small icons, inline SVG drawn in the text's color (decision 34): a
-- | character such as ☾ or ☼ would look different from system to system,
-- | and as emoji on some.
module Puregrain.Web.View.Icon (sun, moon, chevronsLeft, chevronsRight, leftRight, caretDown, sliders, cross, copy, check, help, code, engineChecking, enginePassed, engineFailed, github) where

import Prelude

import Halogen.HTML as HH
import Halogen.HTML.Properties as HP

-- | A sun: the light theme.
sun :: forall w i. HH.HTML w i
sun = icon
  [ "M8 4.5a3.5 3.5 0 1 1 0 7a3.5 3.5 0 1 1 0-7z"
  , "M7.25 0h1.5v2.5h-1.5zM7.25 13.5h1.5v2.5h-1.5zM0 7.25h2.5v1.5h-2.5zM13.5 7.25h2.5v1.5h-2.5z"
  , "M2.83 1.77L4.63 3.57L3.57 4.63L1.77 2.83zM13.17 1.77L14.23 2.83L12.43 4.63L11.37 3.57z"
  , "M2.83 14.23L1.77 13.17L3.57 11.37L4.63 12.43zM13.17 14.23L11.37 12.43L12.43 11.37L14.23 13.17z"
  ]

-- | A crescent moon: the dark theme.
moon :: forall w i. HH.HTML w i
moon = icon [ "M6.2 1.2A7 7 0 1 0 14.8 9.8A5.5 5.5 0 0 1 6.2 1.2z" ]

-- | « : the settings' column slides away to the left.
chevronsLeft :: forall w i. HH.HTML w i
chevronsLeft = icon [ "M7 3 2 8l5 5 1.4-1.4L4.8 8l3.6-3.6zM13 3 8 8l5 5 1.4-1.4L10.8 8l3.6-3.6z" ]

-- | » : the settings' column comes back.
chevronsRight :: forall w i. HH.HTML w i
chevronsRight = icon [ "M9 3l5 5-5 5-1.4-1.4L11.2 8 7.6 4.4zM3 3l5 5-5 5-1.4-1.4L5.2 8 1.6 4.4z" ]

-- | ◂ ▸ : the split handle's knob, dragged sideways.
leftRight :: forall w i. HH.HTML w i
leftRight = icon [ "M6 3.5 1 8l5 4.5zM10 3.5l5 4.5-5 4.5z" ]

-- | Three sliders: the settings (not ☰, which means navigation).
sliders :: forall w i. HH.HTML w i
sliders = icon
  [ "M1 2.5h14V4H1zM9 1h2v4.5H9z"
  , "M1 7.25h14v1.5H1zM4 5.75h2v4.5H4z"
  , "M1 12h14v1.5H1zM10 10.5h2v4.5h-2z"
  ]

-- | × : stops what's going on.
cross :: forall w i. HH.HTML w i
cross = icon [ "M3.4 2 8 6.6 12.6 2 14 3.4 9.4 8 14 12.6 12.6 14 8 9.4 3.4 14 2 12.6 6.6 8 2 3.4z" ]

-- | Two sheets, one over the other: copy (v2.11).
copy :: forall w i. HH.HTML w i
copy = icon
  [ "M5 5h9v9H5zM6.5 6.5v6h6v-6z"
  , "M2 2h9v2H9.5v-.5h-6v6H4V11H2z"
  ]

-- | ✓ : done (v2.11).
check :: forall w i. HH.HTML w i
check = icon [ "M6.2 10.6 2.9 7.3 1.5 8.7l4.7 4.7L14.5 5.1 13.1 3.7z" ]

-- | ? in a circle: help (v2.11). Drawn with lines, as `code`.
help :: forall w i. HH.HTML w i
help = stroked [ "M8 1.4a6.6 6.6 0 1 0 0 13.2a6.6 6.6 0 1 0 0-13.2z", "M6.1 6.2a2 2 0 1 1 2.9 1.8c-.6.3-1 .8-1 1.4v.5", "M8 11.6v.4" ]

-- | </> : source code (v2.11).
code :: forall w i. HH.HTML w i
code = stroked [ "M5 4 1.5 8 5 12M11 4l3.5 4L11 12M9.4 2.8 6.6 13.2" ]

-- | ▾ : a list opens from the button.
caretDown :: forall w i. HH.HTML w i
caretDown = icon [ "M3.5 6h9L8 11z" ]

-- | The engine check (v2.3): a disc while it runs, a disc
-- | with a check mark when it passed, a triangle with ! when it failed.
-- | The marks are cut out, so the background shows through them, and the
-- | shape takes the button's color, which says the state too.
engineChecking :: forall w i. HH.HTML w i
engineChecking = holed "M8 1a7 7 0 1 1 0 14a7 7 0 1 1 0-14z"

enginePassed :: forall w i. HH.HTML w i
enginePassed = holed "M8 1a7 7 0 1 1 0 14a7 7 0 1 1 0-14zM3.9 8.4L5.2 7.1L7 8.9L10.8 5.1L12.1 6.4L7 11.5z"

engineFailed :: forall w i. HH.HTML w i
engineFailed = holed "M8 1.2L15.3 14.4H0.7zM7.15 5.6h1.7v4.6h-1.7zM7.15 11.2h1.7v1.7h-1.7z"

-- | GitHub's mark, for the link to the repository: `mark-github-16` from
-- | Octicons 19.42.0 (MIT, GitHub Inc.), whose path is copied here as it
-- | is. GitHub's logo guidelines allow the mark for linking to a page on
-- | GitHub.
github :: forall w i. HH.HTML w i
github = icon
  [ "M6.766 11.328c-2.063-.25-3.516-1.734-3.516-3.656 0-.781.281-1.625.75-2.188-.203-.515-.172-1.609.063-2.062.625-.078 1.468.25 1.968.703.594-.187 1.219-.281 1.985-.281.765 0 1.39.094 1.953.265.484-.437 1.344-.765 1.969-.687.218.422.25 1.515.046 2.047.5.593.766 1.39.766 2.203 0 1.922-1.453 3.375-3.547 3.64.531.344.89 1.094.89 1.954v1.625c0 .468.391.734.86.547C13.781 14.359 16 11.53 16 8.03 16 3.61 12.406 0 7.984 0 3.563 0 0 3.61 0 8.031a7.88 7.88 0 0 0 5.172 7.422c.422.156.828-.125.828-.547v-1.25c-.219.094-.5.156-.75.156-1.031 0-1.64-.562-2.078-1.609-.172-.422-.36-.672-.719-.719-.187-.015-.25-.093-.25-.187 0-.188.313-.328.625-.328.453 0 .844.281 1.25.86.313.452.64.655 1.031.655s.641-.14 1-.5c.266-.265.47-.5.657-.656" ]

-- | One shape with holes, in the text's color, as `icon` draws.
holed :: forall w i. String -> HH.HTML w i
holed d =
  HH.elementNS svg (HH.ElemName "svg")
    [ HP.attr (HH.AttrName "viewBox") "0 0 16 16"
    , HP.attr (HH.AttrName "width") "16"
    , HP.attr (HH.AttrName "height") "16"
    , HP.attr (HH.AttrName "aria-hidden") "true"
    , HP.attr (HH.AttrName "focusable") "false"
    ]
    [ HH.elementNS svg (HH.ElemName "path") [ HP.attr (HH.AttrName "d") d, HP.attr (HH.AttrName "fill") "currentColor", HP.attr (HH.AttrName "fill-rule") "evenodd" ] [] ]
  where
  svg = HH.Namespace "http://www.w3.org/2000/svg"

-- | 16 × 16, hidden from screen readers: the button it's in has a name.
icon :: forall w i. Array String -> HH.HTML w i
icon paths =
  HH.elementNS svg (HH.ElemName "svg")
    [ HP.attr (HH.AttrName "viewBox") "0 0 16 16"
    , HP.attr (HH.AttrName "width") "16"
    , HP.attr (HH.AttrName "height") "16"
    , HP.attr (HH.AttrName "aria-hidden") "true"
    , HP.attr (HH.AttrName "focusable") "false"
    ]
    (map path paths)
  where
  path d = HH.elementNS svg (HH.ElemName "path") [ HP.attr (HH.AttrName "d") d, HP.attr (HH.AttrName "fill") "currentColor" ] []
  svg = HH.Namespace "http://www.w3.org/2000/svg"

-- | As `icon`, drawn with lines of 1.5 pixels, rounded, in the text's
-- | color (v2.11).
stroked :: forall w i. Array String -> HH.HTML w i
stroked paths =
  HH.elementNS svg (HH.ElemName "svg")
    [ HP.attr (HH.AttrName "viewBox") "0 0 16 16"
    , HP.attr (HH.AttrName "width") "16"
    , HP.attr (HH.AttrName "height") "16"
    , HP.attr (HH.AttrName "aria-hidden") "true"
    , HP.attr (HH.AttrName "focusable") "false"
    , HP.attr (HH.AttrName "fill") "none"
    , HP.attr (HH.AttrName "stroke") "currentColor"
    , HP.attr (HH.AttrName "stroke-width") "1.5"
    , HP.attr (HH.AttrName "stroke-linecap") "round"
    , HP.attr (HH.AttrName "stroke-linejoin") "round"
    ]
    (map (\d -> HH.elementNS svg (HH.ElemName "path") [ HP.attr (HH.AttrName "d") d ] []) paths)
  where
  svg = HH.Namespace "http://www.w3.org/2000/svg"
