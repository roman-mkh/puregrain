module Test.Puregrain.Web.KeysSpec (spec) where

import Prelude

import Data.Maybe (Maybe(..))
import Puregrain.Web.Keys (FocusAfterLoad(..), Shortcut(..), focusAfterLoad, gridStep, macPlatform, shortcut, zoomStep)
import Puregrain.Web.Text (texts)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

spec :: Spec Unit
spec = describe "Puregrain.Web.Keys" do
  let
    plain key code = { key, code, ctrl: false, meta: false, alt: false, shift: false }
    ctrl key code = (plain key code) { ctrl = true }
    cmd key code = (plain key code) { meta = true }

  it "takes Ctrl+O and Ctrl+S, and Cmd for Ctrl, on every system" do
    shortcut (ctrl "o" "KeyO") `shouldEqual` Just ChoosePicture
    shortcut (ctrl "s" "KeyS") `shouldEqual` Just DownloadNow
    shortcut (ctrl "c" "KeyC") `shouldEqual` Just CopyNow
    shortcut (cmd "c" "KeyC") `shouldEqual` Just CopyNow
    shortcut (cmd "o" "KeyO") `shouldEqual` Just ChoosePicture
    shortcut (cmd "s" "KeyS") `shouldEqual` Just DownloadNow
    -- With Caps Lock on
    shortcut (ctrl "O" "KeyO") `shouldEqual` Just ChoosePicture

  it "leaves them to the browser with Shift or Alt, and the letters alone" do
    shortcut ((ctrl "S" "KeyS") { shift = true }) `shouldEqual` Nothing
    -- Ctrl+Alt is AltGr on many keyboards.
    shortcut ((ctrl "o" "KeyO") { alt = true }) `shouldEqual` Nothing
    shortcut (plain "o" "KeyO") `shouldEqual` Nothing
    shortcut (plain "s" "KeyS") `shouldEqual` Nothing
    shortcut (ctrl "p" "KeyP") `shouldEqual` Nothing

  it "finds the letter by its place when the layout's isn't Latin, by its character when it is" do
    -- A Russian layout: Ctrl+щ is the key of O, Ctrl+ы the key of S.
    shortcut (ctrl "щ" "KeyO") `shouldEqual` Just ChoosePicture
    shortcut (ctrl "ы" "KeyS") `shouldEqual` Just DownloadNow
    -- Dvorak: O sits where QWERTY has S, and S where it has semicolon.
    shortcut (ctrl "o" "KeyS") `shouldEqual` Just ChoosePicture
    shortcut (ctrl "s" "Semicolon") `shouldEqual` Just DownloadNow

  it "takes Esc without Ctrl, Alt or Cmd" do
    shortcut (plain "Escape" "Escape") `shouldEqual` Just Escape
    shortcut ((plain "Escape" "Escape") { shift = true }) `shouldEqual` Just Escape
    shortcut (ctrl "Escape" "Escape") `shouldEqual` Nothing
    shortcut ((plain "Escape" "Escape") { alt = true }) `shouldEqual` Nothing

  it "zooms in with + and =, out with −, and leaves Ctrl, Alt and Cmd to the browser" do
    zoomStep (plain "+" "Equal") `shouldEqual` Just 1
    zoomStep (plain "=" "Equal") `shouldEqual` Just 1
    zoomStep (plain "+" "NumpadAdd") `shouldEqual` Just 1
    zoomStep (plain "-" "Minus") `shouldEqual` Just (-1)
    zoomStep (plain "-" "NumpadSubtract") `shouldEqual` Just (-1)
    zoomStep (ctrl "+" "Equal") `shouldEqual` Nothing
    zoomStep (cmd "-" "Minus") `shouldEqual` Nothing
    zoomStep ((plain "-" "Minus") { alt = true }) `shouldEqual` Nothing
    zoomStep (plain "a" "KeyA") `shouldEqual` Nothing

  -- The screen background's swatches (decision 41): 16, eight to a row
  -- on a desktop, four on a phone.
  it "moves the focus in a grid of swatches with the arrow keys, Home and End, and stops at its edges" do
    let
      key k = plain k k
      desktop at = { columns: 8, count: 16, at }
      phone at = { columns: 4, count: 16, at }
    map (\k -> gridStep (key k) (desktop 9)) [ "ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End" ]
      `shouldEqual` [ Just 8, Just 10, Just 1, Nothing, Just 0, Just 15 ]
    map (\k -> gridStep (key k) (phone 9)) [ "ArrowUp", "ArrowDown" ] `shouldEqual` [ Just 5, Just 13 ]
    -- along the rows: the end of one, the start of the next
    gridStep (key "ArrowRight") (desktop 7) `shouldEqual` Just 8
    gridStep (key "ArrowLeft") (desktop 8) `shouldEqual` Just 7
    -- the edges, and where the focus already is
    map (\k -> gridStep (key k) (desktop 0)) [ "ArrowLeft", "ArrowUp", "Home" ] `shouldEqual` [ Nothing, Nothing, Nothing ]
    map (\k -> gridStep (key k) (desktop 15)) [ "ArrowRight", "ArrowDown", "End" ] `shouldEqual` [ Nothing, Nothing, Nothing ]
    -- other keys, and arrows with Ctrl, Alt or Cmd, are the browser's
    gridStep (key "Enter") (desktop 9) `shouldEqual` Nothing
    gridStep ((key "ArrowLeft") { ctrl = true }) (desktop 9) `shouldEqual` Nothing
    gridStep ((key "ArrowLeft") { alt = true }) (desktop 9) `shouldEqual` Nothing
    gridStep ((key "ArrowLeft") { meta = true }) (desktop 9) `shouldEqual` Nothing

  it "sends the focus to the target after the first picture, to the settings' button on a phone, and nowhere after a later one" do
    focusAfterLoad { first: true, narrow: false } `shouldEqual` Just ToTarget
    focusAfterLoad { first: true, narrow: true } `shouldEqual` Just ToSettingsButton
    focusAfterLoad { first: false, narrow: false } `shouldEqual` Nothing
    focusAfterLoad { first: false, narrow: true } `shouldEqual` Nothing
    texts.loadedPicture { name: "plain.png", width: 320, height: 200 } `shouldEqual` "Loaded: plain.png, 320 × 200 pixels."

  it "tells a Mac by its platform's name, and names the paste key as it's pressed there" do
    map macPlatform [ "MacIntel", "MacPPC", "Win32", "Linux x86_64", "iPhone", "" ]
      `shouldEqual` [ true, true, false, false, false, false ]
    map texts.pasteKeys [ true, false ] `shouldEqual` [ "⌘V", "Ctrl+V" ]

  it "shows the keys in the tooltips, written the same way on every system" do
    texts.withKeys texts.chooseFirst texts.chooseKeys `shouldEqual` "Choose a picture… (Ctrl+O)"
    texts.withKeys "Download PNG" texts.downloadKeys `shouldEqual` "Download PNG (Ctrl+S)"
    texts.withKeys texts.cancel texts.cancelKeys `shouldEqual` "Cancel (Esc)"
