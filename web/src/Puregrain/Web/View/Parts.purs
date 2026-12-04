-- | Small pieces the views share: a menu's option, the `inert` property,
-- | and the links to the project on GitHub.
module Puregrain.Web.View.Parts
  ( option
  , inert
  , repositoryUrl
  , helpUrl
  , engineCheckUrl
  , licenseUrl
  , logoTermsUrl
  , npmUrl
  , outLink
  ) where

import Prelude

import Halogen as H
import Halogen.HTML as HH
import Halogen.HTML.Properties as HP
import Puregrain.Web.Text (texts)

option :: forall w i. String -> String -> Boolean -> HH.HTML w i
option value label selected = HH.option [ HP.value value, HP.selected selected ] [ HH.text label ]

-- | Out of the user's reach, keyboard and screen readers included, while
-- | the phone's settings panel is over the page (decision 34).
inert :: forall r i. Boolean -> HP.IProp r i
inert = HP.prop (H.PropName "inert")

repositoryUrl :: String
repositoryUrl = "https://github.com/roman-mkh/puregrain"

-- | The web UI's user docs, from "Using it" on.
helpUrl :: String
helpUrl = repositoryUrl <> "/blob/master/web/README.md#using-it"

-- | The README's section on the engine check (v2.3).
engineCheckUrl :: String
engineCheckUrl = repositoryUrl <> "/blob/master/web/README.md#the-engine-check"

licenseUrl :: String
licenseUrl = repositoryUrl <> "/blob/master/LICENSE"

logoTermsUrl :: String
logoTermsUrl = repositoryUrl <> "/blob/master/logo/LICENSE.md"

-- | The npm package's page: the command-line tool, for the command line's
-- | box (v2.11).
npmUrl :: String
npmUrl = "https://www.npmjs.com/package/puregrain"

-- | A link that leaves the lab (v2.11): it opens in a new tab, so the
-- | picture, the settings and the result stay (they live only in the
-- | page), without letting the new page reach back (`noopener`); its name
-- | and tooltip say so. A click brings the new tab to the front; a middle
-- | click or Ctrl+click opens it behind, as the user asks.
outLink :: forall w i. { href :: String, name :: String, classes :: Array String } -> Array (HH.HTML w i) -> HH.HTML w i
outLink r content =
  HH.a
    [ HP.href r.href
    , HP.target "_blank"
    , HP.rel "noopener"
    , HP.classes (map H.ClassName r.classes)
    , HP.title (texts.newTab r.name)
    , HP.attr (H.AttrName "aria-label") (texts.newTab r.name)
    ]
    content
