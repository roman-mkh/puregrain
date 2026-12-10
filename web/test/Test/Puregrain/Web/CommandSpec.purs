module Test.Puregrain.Web.CommandSpec (spec) where

import Prelude

import Data.Maybe (Maybe(..))
import Data.String.Common (joinWith)
import Puregrain.Web.Command (Command(..), argumentOf, commandFor)
import Puregrain.Web.Download (Format(..))
import Puregrain.Web.Settings (Colors(..), GammaName(..), KernelName(..), MachineName(..), MachinePaletteName(..), PaletteName(..), Target(..), initial)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

lineOf :: Command -> String
lineOf = case _ of
  Line words -> joinWith " " words
  other -> show other

spec :: Spec Unit
spec = describe "Puregrain.Web.Command" do
  let
    base = { version: "0.4.0", picture: "photo.png", output: "photo-levels4-atkinson.png", settings: initial, format: Png, fitted: false, background: Nothing }

  it "writes every setting out, the CLI's defaults included, pinned to the library's major and minor version" do
    lineOf (commandFor base { settings = initial { colors = Levels 4, kernel = Atkinson } })
      `shouldEqual` "npx puregrain@0.4 photo.png photo-levels4-atkinson.png --levels 4 --kernel atkinson --gamma off --format png"
    lineOf (commandFor base { output = "photo-threshold128.png", settings = initial { colors = Threshold 128 } })
      `shouldEqual` "npx puregrain@0.4 photo.png photo-threshold128.png --threshold 128 --kernel none --gamma off --format png"

  it "adds the switches and the Bayer map only when on, in the CLI's order" do
    lineOf (commandFor base { output = "o.png", settings = initial { colors = Palette Cga16, kernel = FloydSteinberg, serpentine = true, gray = true, gamma = Gamma1p5 } })
      `shouldEqual` "npx puregrain@0.4 photo.png o.png --palette cga16 --kernel floyd-steinberg --serpentine --gray --gamma 1.5 --format png"
    lineOf (commandFor base { output = "o.png", settings = initial { colors = Levels 2, bayer = Just 8, gamma = GammaSrgb } })
      `shouldEqual` "npx puregrain@0.4 photo.png o.png --levels 2 --kernel none --bayer 8 --gamma srgb --format png"

  it "names a machine and its palette, and the format chosen" do
    lineOf (commandFor base { output = "screen-zx-spectrum-bayer2.scr", format = Scr, settings = initial { target = Machine ZxSpectrumScreen, colors = MachineColors FullPalette, bayer = Just 2 } })
      `shouldEqual` "npx puregrain@0.4 photo.png screen-zx-spectrum-bayer2.scr --machine zx-spectrum --machine-palette full --kernel none --bayer 2 --gamma off --format scr"
    lineOf (commandFor base { output = "o.prg", format = Prg, settings = initial { target = Machine C64HiresScreen, colors = MachineColors FullPalette, kernel = Ostromoukhov } })
      `shouldEqual` "npx puregrain@0.4 photo.png o.prg --machine c64-hires --machine-palette full --kernel ostromoukhov --gamma off --format prg"
    lineOf (commandFor base { output = "o.sc2", format = Sc2, settings = initial { target = Machine Msx1Screen2, colors = MachineColors FullPalette, bayer = Just 4 } })
      `shouldEqual` "npx puregrain@0.4 photo.png o.sc2 --machine msx1-screen2 --machine-palette full --kernel none --bayer 4 --gamma off --format sc2"

  -- Written out always for a screen with a background, the default
  -- (black) included, as every other setting is.
  it "names a multicolor screen's background, the default included" do
    let multicolor = initial { target = Machine C64MulticolorScreen, colors = MachineColors FullPalette, bayer = Just 2 }
    lineOf (commandFor base { output = "o.koa", format = Koa, settings = multicolor })
      `shouldEqual` "npx puregrain@0.4 photo.png o.koa --machine c64-multicolor --machine-palette full --machine-background black --kernel none --bayer 2 --gamma off --format koa"
    lineOf (commandFor base { output = "o.prg", format = Prg, settings = multicolor { screenBackground = 11 } })
      `shouldEqual` "npx puregrain@0.4 photo.png o.prg --machine c64-multicolor --machine-palette full --machine-background dark-grey --kernel none --bayer 2 --gamma off --format prg"
    -- kept across targets, but only a screen with one names it
    lineOf (commandFor base { output = "o.prg", format = Prg, settings = multicolor { target = Machine C64HiresScreen, screenBackground = 11 } })
      `shouldEqual` "npx puregrain@0.4 photo.png o.prg --machine c64-hires --machine-palette full --kernel none --bayer 2 --gamma off --format prg"

  -- The CLI names a tape after its file unless told, the page after the
  -- picture: --tape-name gives the page's name, so the line writes the
  -- download's own name and bytes.
  it "names a tape as the page does, with --tape-name, under the download's own name" do
    let zx = initial { target = Machine ZxSpectrumScreen, colors = MachineColors FullPalette, bayer = Just 2 }
    lineOf (commandFor base { output = "photo-zx-spectrum-bayer2.tap", format = Tap, settings = zx })
      `shouldEqual` "npx puregrain@0.4 photo.png photo-zx-spectrum-bayer2.tap --machine zx-spectrum --machine-palette full --kernel none --bayer 2 --gamma off --format tap --tape-name photo"
    lineOf (commandFor base { picture = "my picture.jpeg", output = "my picture-zx-spectrum.tap", format = Tap, settings = initial { target = Machine ZxSpectrumScreen, colors = MachineColors NormalPalette } })
      `shouldEqual` "npx puregrain@0.4 \"my picture.jpeg\" \"my picture-zx-spectrum.tap\" --machine zx-spectrum --machine-palette normal --kernel none --gamma off --format tap --tape-name \"my picture\""
    -- Nothing printable left: the page's puregrain; a name starting with -
    -- is the option's value as it is, without ./
    map (\picture -> lineOf (commandFor base { picture = picture, output = "t.tap", format = Tap, settings = zx }))
      [ "фото.png", "-x.png" ]
      `shouldEqual`
        [ "npx puregrain@0.4 \"фото.png\" t.tap --machine zx-spectrum --machine-palette full --kernel none --bayer 2 --gamma off --format tap --tape-name puregrain"
        , "npx puregrain@0.4 ./-x.png t.tap --machine zx-spectrum --machine-palette full --kernel none --bayer 2 --gamma off --format tap --tape-name -x"
        ]
    -- no tape, no name
    lineOf (commandFor base { output = "o.scr", format = Scr, settings = zx })
      `shouldEqual` "npx puregrain@0.4 photo.png o.scr --machine zx-spectrum --machine-palette full --kernel none --bayer 2 --gamma off --format scr"

  -- --fit when the picture was fitted, --background when the background
  -- shows and isn't white (the state decides both, as for the download's
  -- name), after the colors.
  it "adds --fit for a fitted picture and --background for a background that shows and isn't white" do
    let zx = initial { target = Machine ZxSpectrumScreen, colors = MachineColors FullPalette, bayer = Just 4 }
    lineOf (commandFor base { output = "o.scr", format = Scr, fitted = true, settings = zx })
      `shouldEqual` "npx puregrain@0.4 photo.png o.scr --machine zx-spectrum --machine-palette full --fit --kernel none --bayer 4 --gamma off --format scr"
    lineOf (commandFor base { output = "o.png", fitted = true, background = Just "2a5ac8", settings = zx { gamma = GammaSrgb } })
      `shouldEqual` "npx puregrain@0.4 photo.png o.png --machine zx-spectrum --machine-palette full --fit --background 2a5ac8 --kernel none --bayer 4 --gamma srgb --format png"
    lineOf (commandFor base { output = "o.png", background = Just "000000", settings = initial { colors = Levels 4, kernel = Atkinson } })
      `shouldEqual` "npx puregrain@0.4 photo.png o.png --levels 4 --background 000000 --kernel atkinson --gamma off --format png"

  it "gives no line with nothing dithered" do
    commandFor base `shouldEqual` NothingDithered

  it "pins the major and minor version, which every patch shares" do
    map (\version -> lineOf (commandFor base { version = version, output = "o.png", settings = initial { colors = Levels 4 } }))
      [ "0.7.0", "0.7.3", "1.12.0" ]
      `shouldEqual`
        [ "npx puregrain@0.7 photo.png o.png --levels 4 --kernel none --gamma off --format png"
        , "npx puregrain@0.7 photo.png o.png --levels 4 --kernel none --gamma off --format png"
        , "npx puregrain@1.12 photo.png o.png --levels 4 --kernel none --gamma off --format png"
        ]

  it "leaves the version out when the page doesn't know it" do
    lineOf (commandFor base { version = "", output = "o.png", settings = initial { colors = Levels 4 } })
      `shouldEqual` "npx puregrain photo.png o.png --levels 4 --kernel none --gamma off --format png"

  it "quotes a file name only when it must, and refuses one no quoting carries through every shell" do
    map argumentOf [ "photo.png", "my photo (1).png", "Ölbild.png", "-dash.png", "a&b.png" ]
      `shouldEqual` [ Just "photo.png", Just "\"my photo (1).png\"", Just "\"Ölbild.png\"", Just "./-dash.png", Just "\"a&b.png\"" ]
    map argumentOf [ "cost$.png", "say\"hi\".png", "back\\slash.png", "100%.png", "wow!.png", "tick`.png", "" ]
      `shouldEqual` [ Nothing, Nothing, Nothing, Nothing, Nothing, Nothing, Nothing ]
    commandFor base { picture = "a$b.png", settings = initial { colors = Levels 4 } } `shouldEqual` NameNotQuotable
