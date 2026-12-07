module Test.Puregrain.Web.SaveSpec (spec) where

import Prelude

import Data.Maybe (Maybe(..))
import Puregrain.Web.Save (fileName, pastedName, tapeName)
import Puregrain.Web.Settings (Colors(..), GammaName(..), KernelName(..), MachineName(..), MachinePaletteName(..), PaletteName(..), Target(..), chooseBayer, chooseColors, chooseGamma, chooseGray, chooseKernel, chooseScreenBackground, chooseSerpentine, chooseTarget, initial)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

-- | A picture neither fitted nor on a background that shows.
asIs :: { fitted :: Boolean, background :: Maybe { r :: Int, g :: Int, b :: Int } }
asIs = { fitted: false, background: Nothing }

spec :: Spec Unit
spec = describe "Puregrain.Web.Save" do
  it "names a picture pasted from the clipboard pasted.png, and keeps a pasted file's own name" do
    map pastedName [ "image.png", "Image.PNG", "", "photo.jpg", "image.jpg" ]
      `shouldEqual` [ "pasted.png", "pasted.png", "pasted.png", "photo.jpg", "image.jpg" ]

  describe "fileName" do
    it "names the settings in the form's order, with the CLI's names" do
      fileName "photo.jpg" (initial { colors = Levels 4, kernel = Atkinson, bayer = Just 8, gray = true }) asIs "png"
        `shouldEqual` "photo-levels4-atkinson-bayer8-gray.png"
      fileName "photo.jpg" (initial { colors = Palette Websafe216, kernel = JarvisJudiceNinke }) asIs "png"
        `shouldEqual` "photo-websafe216-jjn.png"
      fileName "photo.jpg" (initial { colors = Palette ZxSpectrum, kernel = FloydSteinberg }) asIs "png"
        `shouldEqual` "photo-zx15-floyd-steinberg.png"

    it "names a machine, its palette unless it's the full one, and the format's extension" do
      let zx = chooseTarget (Machine ZxSpectrumScreen) initial
      fileName "photo.jpg" (chooseBayer (Just 8) zx) asIs "scr" `shouldEqual` "photo-zx-spectrum-bayer8.scr"
      fileName "photo.jpg" (chooseKernel Atkinson (chooseColors (MachineColors BrightPalette) zx)) asIs "png"
        `shouldEqual` "photo-zx-spectrum-bright-atkinson.png"
      fileName "photo.jpg" (chooseGray true (chooseBayer (Just 8) (chooseTarget (Machine C64HiresScreen) initial))) asIs "prg"
        `shouldEqual` "photo-c64-hires-bayer8-gray.prg"
      fileName "photo.jpg" (chooseBayer (Just 4) (chooseTarget (Machine Msx1Screen2) initial)) asIs "sc2"
        `shouldEqual` "photo-msx1-screen2-bayer4.sc2"

    it "names a screen's background after the colors, unless it's the default, black" do
      let multicolor = chooseBayer (Just 2) (chooseTarget (Machine C64MulticolorScreen) initial)
      fileName "photo.jpg" multicolor { fitted: true, background: Nothing } "koa"
        `shouldEqual` "photo-c64-multicolor-fit-bayer2.koa"
      fileName "photo.jpg" (chooseScreenBackground 11 multicolor) { fitted: true, background: Nothing } "png"
        `shouldEqual` "photo-c64-multicolor-fit-on-dark-grey-bayer2.png"
      -- kept across targets, but only a screen with one names it
      fileName "photo.jpg" (chooseTarget (Machine C64HiresScreen) (chooseScreenBackground 11 multicolor)) asIs "prg"
        `shouldEqual` "photo-c64-hires-bayer2.prg"

    it "says when the picture was fitted, and names a background that shows and isn't white" do
      let zx = chooseTarget (Machine ZxSpectrumScreen) initial
      fileName "photo.jpg" (chooseBayer (Just 8) zx) { fitted: true, background: Nothing } "tap"
        `shouldEqual` "photo-zx-spectrum-fit-bayer8.tap"
      fileName "logo.png" (chooseColors (Levels 4) initial) { fitted: false, background: Just { r: 42, g: 90, b: 200 } } "png"
        `shouldEqual` "logo-bg-2a5ac8-levels4.png"
      fileName "icon.png" (chooseBayer (Just 8) zx) { fitted: true, background: Just { r: 0, g: 0, b: 0 } } "scr"
        `shouldEqual` "icon-zx-spectrum-fit-bg-000000-bayer8.scr"

    it "names a gamma after the Bayer map: gamma1.5, like levels4, but srgb alone; nothing for off" do
      let s = chooseGray true (chooseBayer (Just 4) (chooseColors (Levels 4) initial))
      fileName "photo.jpg" (chooseGamma Gamma1p2 s) asIs "png" `shouldEqual` "photo-levels4-bayer4-gamma1.2-gray.png"
      fileName "photo.jpg" (chooseGamma Gamma1p5 s) asIs "png" `shouldEqual` "photo-levels4-bayer4-gamma1.5-gray.png"
      fileName "photo.jpg" (chooseGamma Gamma1p8 s) asIs "png" `shouldEqual` "photo-levels4-bayer4-gamma1.8-gray.png"
      fileName "photo.jpg" (chooseGamma GammaSrgb s) asIs "png" `shouldEqual` "photo-levels4-bayer4-srgb-gray.png"
      fileName "photo.jpg" (chooseGamma GammaOff s) asIs "png" `shouldEqual` "photo-levels4-bayer4-gray.png"
      fileName "photo.jpg" (chooseGamma GammaSrgb (chooseBayer (Just 4) (chooseTarget (Machine ZxSpectrumScreen) initial))) asIs "scr"
        `shouldEqual` "photo-zx-spectrum-bayer4-srgb.scr"

    it "names serpentine scanning after the kernel" do
      fileName "photo.jpg" (chooseSerpentine true (initial { colors = Levels 4, kernel = Atkinson, bayer = Just 8 })) asIs "png"
        `shouldEqual` "photo-levels4-atkinson-serpentine-bayer8.png"
      fileName "photo.jpg" (chooseSerpentine true (chooseKernel FloydSteinberg (chooseTarget (Machine ZxSpectrumScreen) initial))) asIs "scr"
        `shouldEqual` "photo-zx-spectrum-floyd-steinberg-serpentine.scr"
      -- Ostromoukhov scans so, switch or not
      fileName "photo.jpg" (initial { colors = Levels 4, kernel = Ostromoukhov }) asIs "png"
        `shouldEqual` "photo-levels4-ostromoukhov-serpentine.png"
      fileName "photo.jpg" (initial { colors = Levels 4, kernel = ZhouFang }) asIs "png"
        `shouldEqual` "photo-levels4-zhou-fang-serpentine.png"

    it "leaves out the settings at none" do
      fileName "photo.jpg" (initial { colors = Threshold 128 }) asIs "png" `shouldEqual` "photo-threshold128.png"
      fileName "photo.jpg" (initial { colors = Levels 2, bayer = Just 4 }) asIs "png" `shouldEqual` "photo-levels2-bayer4.png"

    it "says 'original' for colors at none, though there's nothing to save then" do
      fileName "photo.jpg" initial asIs "png" `shouldEqual` "photo-original.png"

    it "drops only the last extension, and none from a name that starts with its only dot" do
      let settings = initial { colors = Threshold 128 }
      fileName "my.holiday.photo.png" settings asIs "png" `shouldEqual` "my.holiday.photo-threshold128.png"
      fileName "photo" settings asIs "png" `shouldEqual` "photo-threshold128.png"
      fileName ".png" settings asIs "png" `shouldEqual` ".png-threshold128.png"

  describe "tapeName, by the CLI's rule" do
    it "is the picture's name without its extension, the first 10 characters" do
      tapeName "photo.jpg" `shouldEqual` "photo"
      tapeName "my holiday photos.png" `shouldEqual` "my holiday"
      tapeName "my.photo.png" `shouldEqual` "my.photo"

    it "keeps printable ASCII only, and falls back to puregrain when none is left" do
      tapeName "café au lait.png" `shouldEqual` "caf au lai"
      tapeName "Фото.png" `shouldEqual` "puregrain"
