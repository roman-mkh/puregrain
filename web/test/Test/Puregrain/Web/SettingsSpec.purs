module Test.Puregrain.Web.SettingsSpec (spec) where

import Prelude

import Data.Array ((..))
import Data.Array as Array
import Data.Foldable (for_)
import Data.Maybe (Maybe(..))
import Puregrain.Web.Settings (Colors(..), GammaName(..), KernelName(..), MachineName(..), MachinePaletteName(..), PaletteName(..), Target(..), allGammas, allKernels, allMachines, allPalettes, bayerAllowed, bayerSides, chooseBayer, chooseColors, chooseGamma, chooseGray, chooseKernel, chooseSerpentine, chooseScreenBackground, chooseTarget, flatCells, fromMessage, gammaActs, gammaId, initial, isOriginal, kernelId, machineId, machinePaletteId, paletteId, kernelMenu, machinePalettesOf, scansSerpentine, screenBackgroundId, screenBackgroundsOf, serpentineAllowed, serpentineFixed, toMessage)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

spec :: Spec Unit
spec = describe "Puregrain.Web.Settings" do
  describe "the rules, as in the CLI" do
    it "starts with every setting at none: the original" do
      isOriginal initial `shouldEqual` true
      initial `shouldEqual` { target: AnyScreen, colors: Original, kernel: NoDiffusion, serpentine: false, bayer: Nothing, gray: false, gamma: GammaOff, screenBackground: 0 }

    it "gives a kernel chosen without colors the CLI's default colors, a gray threshold at 128" do
      (chooseKernel FloydSteinberg initial).colors `shouldEqual` Threshold 128

    it "gives a Bayer map chosen without colors 2 levels, like the CLI's --bayer alone" do
      chooseBayer (Just 8) initial `shouldEqual` initial { colors = Levels 2, bayer = Just 8 }

    it "doesn't choose colors for 'no Bayer map', for turning gray, or for a gamma, which aren't methods" do
      isOriginal (chooseBayer Nothing initial) `shouldEqual` true
      isOriginal (chooseGray true initial) `shouldEqual` true
      isOriginal (chooseGamma GammaSrgb initial) `shouldEqual` true

    -- The two states the user compared (2026-11-15): after loading, and
    -- after a Bayer map chosen and set back to none, which keeps the 2
    -- levels it chose. In both, the gamma can't change the picture.
    it "says the gamma acts only with a method, gray first, or a picture mixed while it's prepared" do
      let
        afterLoad = initial
        afterBayerAndBack = chooseBayer Nothing (chooseBayer (Just 2) initial)
      afterBayerAndBack.colors `shouldEqual` Levels 2
      map (gammaActs false) [ afterLoad, afterBayerAndBack ] `shouldEqual` [ false, false ]
      gammaActs false (chooseGray true afterBayerAndBack) `shouldEqual` true
      gammaActs false (chooseKernel Atkinson afterBayerAndBack) `shouldEqual` true
      gammaActs false (chooseBayer (Just 4) afterBayerAndBack) `shouldEqual` true
      -- Without colors nothing is dithered, a kernel or gray first or not.
      gammaActs false (chooseColors Original (chooseKernel FloydSteinberg initial)) `shouldEqual` false
      gammaActs false (chooseGray true afterLoad) `shouldEqual` false
      -- Put onto a background or fitted: mixed in the gamma's light.
      map (gammaActs true) [ afterLoad, afterBayerAndBack ] `shouldEqual` [ true, true ]
      -- A machine's flat cells: the nearer of each cell's colors.
      gammaActs false (chooseTarget (Machine ZxSpectrumScreen) initial) `shouldEqual` false

    it "takes any gamma with any settings, and changes nothing else" do
      let s = chooseKernel Atkinson (chooseBayer (Just 4) (chooseColors (Levels 4) initial))
      for_ allGammas \g -> chooseGamma g s `shouldEqual` s { gamma = g }
      for_ allGammas \g -> chooseGamma g (chooseTarget (Machine ZxSpectrumScreen) s) `shouldEqual` (chooseTarget (Machine ZxSpectrumScreen) s) { gamma = g }

    it "keeps a Bayer map with levels, and turns it off with a threshold or a palette" do
      let ordered = chooseBayer (Just 4) (chooseColors (Levels 6) initial)
      (chooseColors (Levels 3) ordered).bayer `shouldEqual` Just 4
      (chooseColors (Threshold 100) ordered).bayer `shouldEqual` Nothing
      (chooseColors (Palette Websafe216) ordered).bayer `shouldEqual` Nothing

    it "ignores a Bayer map with a threshold or a palette, which the page doesn't offer it with" do
      for_ [ Threshold 128, Palette C64 ] \colors -> do
        let s = chooseColors colors initial
        chooseBayer (Just 8) s `shouldEqual` s

    it "keeps a Bayer map through 'none', and then gives a kernel 2 levels, not a threshold" do
      let s = chooseColors Original (chooseBayer (Just 8) (chooseColors (Levels 4) initial))
      isOriginal s `shouldEqual` true
      chooseKernel Atkinson s `shouldEqual` { target: AnyScreen, colors: Levels 2, kernel: Atkinson, serpentine: false, bayer: Just 8, gray: false, gamma: GammaOff, screenBackground: 0 }

  describe "serpentine scanning (decision 36)" do
    let withAtkinson = chooseKernel Atkinson (chooseColors (Levels 4) initial)

    it "acts only with a kernel and colors to dither with" do
      serpentineAllowed initial `shouldEqual` false
      serpentineAllowed (chooseBayer (Just 4) initial) `shouldEqual` false
      serpentineAllowed withAtkinson `shouldEqual` true
      serpentineAllowed (chooseColors Original withAtkinson) `shouldEqual` false
      serpentineAllowed (chooseKernel FloydSteinberg (chooseTarget (Machine ZxSpectrumScreen) initial)) `shouldEqual` true
      serpentineAllowed (chooseBayer (Just 2) (chooseTarget (Machine ZxSpectrumScreen) initial)) `shouldEqual` false

    it "takes 'on' only where it acts, and 'off' anywhere" do
      chooseSerpentine true initial `shouldEqual` initial
      chooseSerpentine true (chooseColors Original withAtkinson) `shouldEqual` chooseColors Original withAtkinson
      (chooseSerpentine true withAtkinson).serpentine `shouldEqual` true
      chooseSerpentine false (chooseSerpentine true withAtkinson) `shouldEqual` withAtkinson

    it "turns off when the kernel or the colors become none, and doesn't come back by itself" do
      let on = chooseSerpentine true withAtkinson
      (chooseKernel NoDiffusion on).serpentine `shouldEqual` false
      (chooseKernel Atkinson (chooseKernel NoDiffusion on)).serpentine `shouldEqual` false
      (chooseColors Original on).serpentine `shouldEqual` false
      (chooseColors (Levels 4) (chooseColors Original on)).serpentine `shouldEqual` false
      -- any screen's colors start again at none
      (chooseTarget AnyScreen (chooseTarget (Machine ZxSpectrumScreen) on)).serpentine `shouldEqual` false

    it "stays on through the other settings, and onto a machine, whose colors come with it" do
      let on = chooseSerpentine true withAtkinson
      (chooseKernel FloydSteinberg on).serpentine `shouldEqual` true
      (chooseColors (Palette Cga16) on).serpentine `shouldEqual` true
      (chooseBayer (Just 8) on).serpentine `shouldEqual` true
      (chooseGamma GammaSrgb on).serpentine `shouldEqual` true
      (chooseGray true on).serpentine `shouldEqual` true
      (chooseTarget (Machine C64HiresScreen) on).serpentine `shouldEqual` true

    -- Ostromoukhov scans serpentine whatever the switch (decision 38):
    -- the switch shows it on and can't change it, and the user's own
    -- choice comes back with another kernel.
    it "is always on with Ostromoukhov, which keeps the user's own choice for the other kernels" do
      let ostro = chooseKernel Ostromoukhov withAtkinson
      { fixed: serpentineFixed ostro, scans: scansSerpentine ostro, stored: ostro.serpentine }
        `shouldEqual` { fixed: true, scans: true, stored: false }
      (chooseSerpentine true ostro).serpentine `shouldEqual` false
      scansSerpentine (chooseKernel Atkinson (chooseSerpentine true ostro)) `shouldEqual` false
      let chosenFirst = chooseKernel Ostromoukhov (chooseSerpentine true withAtkinson)
      (chooseSerpentine false chosenFirst).serpentine `shouldEqual` true
      scansSerpentine (chooseKernel Atkinson chosenFirst) `shouldEqual` true
      -- with the colors at none, nothing is dithered, nor scanned
      scansSerpentine (chooseColors Original ostro) `shouldEqual` false
      serpentineFixed withAtkinson `shouldEqual` false

  -- Zhou-Fang raises the threshold by noise, which a Bayer map would
  -- replace: never the two together, as the CLI rejects them (decision 39).
  describe "Zhou-Fang and a Bayer map" do
    it "turns the Bayer map off when Zhou-Fang is chosen, over levels and in a machine's cells" do
      (chooseKernel ZhouFang (chooseBayer (Just 4) (chooseColors (Levels 4) initial))).bayer `shouldEqual` Nothing
      (chooseKernel ZhouFang (chooseBayer (Just 2) (chooseTarget (Machine ZxSpectrumScreen) initial))).bayer `shouldEqual` Nothing
      -- a map chosen with the colors at none: Zhou-Fang gets the threshold
      chooseKernel ZhouFang (chooseBayer Nothing initial) `shouldEqual` (initial { colors = Threshold 128, kernel = ZhouFang })

    it "ignores a Bayer map while Zhou-Fang is the kernel, which the page doesn't offer it with" do
      let zf = chooseKernel ZhouFang (chooseColors (Levels 4) initial)
      bayerAllowed zf `shouldEqual` false
      chooseBayer (Just 8) zf `shouldEqual` zf
      -- with colors at none too: a map would give levels, but not with Zhou-Fang
      chooseBayer (Just 8) (zf { colors = Original }) `shouldEqual` zf { colors = Original }

    it "takes a Bayer map again with another kernel, and Ostromoukhov's keeps it" do
      let zf = chooseKernel ZhouFang (chooseColors (Levels 4) initial)
      (chooseBayer (Just 8) (chooseKernel Ostromoukhov zf)).bayer `shouldEqual` Just 8
      (chooseKernel Ostromoukhov (chooseBayer (Just 4) (chooseColors (Levels 4) initial))).bayer `shouldEqual` Just 4

    it "keeps Zhou-Fang with a palette, where its weights act alone" do
      (chooseColors (Palette Cga16) (chooseKernel ZhouFang initial)).kernel `shouldEqual` ZhouFang

    it "scans serpentine whatever the switch, as Ostromoukhov" do
      let zf = chooseKernel ZhouFang (chooseColors (Levels 4) initial)
      { fixed: serpentineFixed zf, scans: scansSerpentine zf, stored: zf.serpentine } `shouldEqual` { fixed: true, scans: true, stored: false }

  describe "a machine as the target" do
    let zx = chooseTarget (Machine ZxSpectrumScreen) initial

    it "starts with all the machine's colors, and any screen again with none" do
      zx.colors `shouldEqual` MachineColors FullPalette
      chooseTarget AnyScreen zx `shouldEqual` initial

    it "keeps the method across targets" do
      let s = chooseTarget (Machine C64HiresScreen) (chooseKernel Atkinson (chooseBayer (Just 4) (chooseColors (Levels 6) initial)))
      { kernel: s.kernel, bayer: s.bayer } `shouldEqual` { kernel: Atkinson, bayer: Just 4 }
      s.colors `shouldEqual` MachineColors FullPalette

    it "takes only the machine's own colors, and a machine's colors only with that machine" do
      chooseColors (Threshold 128) zx `shouldEqual` zx
      chooseColors (Palette Websafe216) zx `shouldEqual` zx
      (chooseColors (MachineColors BrightPalette) zx).colors `shouldEqual` MachineColors BrightPalette
      let c64 = chooseTarget (Machine C64HiresScreen) initial
      chooseColors (MachineColors NormalPalette) c64 `shouldEqual` c64
      chooseColors (MachineColors FullPalette) initial `shouldEqual` initial

    it "takes a Bayer map with the machine's colors: ordered dithering inside the cells" do
      (chooseBayer (Just 8) zx).bayer `shouldEqual` Just 8

    it "gives a method chosen without colors all the machine's colors" do
      let none = chooseColors Original zx
      isOriginal none `shouldEqual` true
      (chooseKernel FloydSteinberg none).colors `shouldEqual` MachineColors FullPalette
      (chooseBayer (Just 8) none).colors `shouldEqual` MachineColors FullPalette

    it "flags flat cells: a machine's colors with neither a kernel nor a Bayer map" do
      flatCells zx `shouldEqual` true
      flatCells (chooseKernel Atkinson zx) `shouldEqual` false
      flatCells (chooseBayer (Just 8) zx) `shouldEqual` false
      flatCells (chooseColors Original zx) `shouldEqual` false
      flatCells (chooseColors (Levels 4) initial) `shouldEqual` false

  describe "the screen's background (decision 41)" do
    let multicolor = chooseTarget (Machine C64MulticolorScreen) initial

    it "has one only on the C64's multicolor screen, its 16 colors, black first, by the CLI's names" do
      screenBackgroundsOf C64MulticolorScreen `shouldEqual`
        [ "black", "white", "red", "cyan", "purple", "green", "blue", "yellow", "orange", "brown", "light-red", "dark-grey", "grey", "light-green", "light-blue", "light-grey" ]
      for_ [ ZxSpectrumScreen, C64HiresScreen, Msx1Screen2 ] \m -> screenBackgroundsOf m `shouldEqual` []
      screenBackgroundId C64MulticolorScreen 11 `shouldEqual` "dark-grey"

    it "takes one of the screen's colors, and nothing else" do
      (chooseScreenBackground 11 multicolor).screenBackground `shouldEqual` 11
      (chooseScreenBackground 15 multicolor).screenBackground `shouldEqual` 15
      chooseScreenBackground 16 multicolor `shouldEqual` multicolor
      chooseScreenBackground (-1) multicolor `shouldEqual` multicolor
      -- not where the screen has none
      chooseScreenBackground 6 initial `shouldEqual` initial
      let hires = chooseTarget (Machine C64HiresScreen) initial
      chooseScreenBackground 6 hires `shouldEqual` hires

    it "keeps it when the target changes, like the fit, and changes nothing else" do
      let blue = chooseScreenBackground 6 (chooseBayer (Just 2) multicolor)
      blue `shouldEqual` (chooseBayer (Just 2) multicolor) { screenBackground = 6 }
      (chooseTarget (Machine C64HiresScreen) blue).screenBackground `shouldEqual` 6
      (chooseTarget (Machine C64MulticolorScreen) (chooseTarget AnyScreen blue)).screenBackground `shouldEqual` 6

  describe "messages to the worker" do
    -- The CLI's names, written out here: the web package doesn't depend on
    -- the CLI's. The menu shows the kernels in this order.
    it "names the kernels as the CLI does, in the CLI's order with none first" do
      map kernelId allKernels `shouldEqual`
        [ "none", "floyd-steinberg", "atkinson", "jjn", "stucki", "burkes", "sierra-3", "sierra-2", "sierra-lite", "fan", "shiau-fan", "shiau-fan-2", "ostromoukhov", "zhou-fang" ]

    -- The menu's structure (the user's choice, 2026-11-15), written out;
    -- and no kernel lost from it, or shown twice.
    it "shows None and the three originals first, then the others grouped by the original they derive from, then the weights by tone" do
      map kernelId kernelMenu.main `shouldEqual` [ "none", "floyd-steinberg", "atkinson", "jjn" ]
      map kernelId kernelMenu.likeFloydSteinberg `shouldEqual` [ "sierra-lite", "fan", "shiau-fan", "shiau-fan-2" ]
      map kernelId kernelMenu.likeJarvisJudiceNinke `shouldEqual` [ "stucki", "burkes", "sierra-3", "sierra-2" ]
      map kernelId kernelMenu.weightsByTone `shouldEqual` [ "ostromoukhov", "zhou-fang" ]
      Array.sort (map kernelId (kernelMenu.main <> kernelMenu.likeFloydSteinberg <> kernelMenu.likeJarvisJudiceNinke <> kernelMenu.weightsByTone))
        `shouldEqual` Array.sort (map kernelId allKernels)

    it "names the palettes, the machines and their palettes as the CLI does" do
      map paletteId allPalettes `shouldEqual` [ "bw", "websafe216", "cga16", "ansi16", "ansi256", "c64", "zx15", "msx1" ]
      map machineId allMachines `shouldEqual` [ "zx-spectrum", "c64-hires", "c64-multicolor", "msx1-screen2" ]
      map (map machinePaletteId <<< machinePalettesOf) allMachines `shouldEqual` [ [ "full", "normal", "bright" ], [ "full" ], [ "full" ], [ "full" ] ]

    it "names the gammas as the CLI's --gamma does, off first" do
      map gammaId allGammas `shouldEqual` [ "off", "1.2", "1.5", "1.8", "srgb" ]

    it "reads back every combination the page can send" do
      let
        everyColors = [ Original, Threshold 0, Threshold 128, Threshold 255, Levels 2, Levels 256 ] <> map Palette allPalettes
      for_ everyColors \colors -> for_ allKernels \kernel -> for_ [ false, true ] \serpentine -> for_ ([ Nothing ] <> map Just bayerSides) \bayer -> for_ [ false, true ] \gray -> for_ allGammas \gamma -> do
        let s = { target: AnyScreen, colors, kernel, serpentine, bayer, gray, gamma, screenBackground: 0 }
        -- Combinations the rules rule out aren't sent; the rest come back.
        when ((bayer == Nothing || ((colors == Original || isLevels colors) && kernel /= ZhouFang)) && (not serpentine || serpentineAllowed s)) do
          fromMessage (toMessage s) `shouldEqual` Just s
      for_ allMachines \machine -> for_ ([ Original ] <> map MachineColors (machinePalettesOf machine)) \colors ->
        for_ allKernels \kernel -> for_ [ false, true ] \serpentine -> for_ ([ Nothing ] <> map Just bayerSides) \bayer -> for_ [ false, true ] \gray -> for_ allGammas \gamma -> do
          let s = { target: Machine machine, colors, kernel, serpentine, bayer, gray, gamma, screenBackground: 0 }
          when ((bayer == Nothing || kernel /= ZhouFang) && (not serpentine || serpentineAllowed s)) do
            fromMessage (toMessage s) `shouldEqual` Just s
      -- A screen's background, kept across targets, so with any target.
      for_ (0 .. 15) \code -> for_ ([ AnyScreen ] <> map Machine allMachines) \target -> do
        let s = (chooseTarget target initial) { screenBackground = code }
        fromMessage (toMessage s) `shouldEqual` Just s

    it "rejects what the page wouldn't send" do
      let m = toMessage (chooseColors (Levels 4) initial)
      fromMessage (m { kernel = "sierra" }) `shouldEqual` Nothing
      fromMessage (m { colors = "nes" }) `shouldEqual` Nothing
      fromMessage (m { colors = "levels", amount = 1 }) `shouldEqual` Nothing
      fromMessage (m { colors = "threshold", amount = 256 }) `shouldEqual` Nothing
      fromMessage (m { bayer = 3 }) `shouldEqual` Nothing
      -- The page sends the five names only; "1.0" and "1" are the CLI's.
      fromMessage (m { gamma = "2.2" }) `shouldEqual` Nothing
      -- serpentine without a kernel, or without colors
      fromMessage (m { serpentine = true }) `shouldEqual` Nothing
      fromMessage ((toMessage (chooseKernel FloydSteinberg initial)) { colors = "original", amount = 0, serpentine = true }) `shouldEqual` Nothing
      fromMessage (m { gamma = "1.0" }) `shouldEqual` Nothing
      fromMessage (m { colors = "bw", bayer = 8 }) `shouldEqual` Nothing
      -- Zhou-Fang with a Bayer map, over levels and in cells (decision 39)
      fromMessage ((toMessage (chooseKernel ZhouFang (chooseColors (Levels 4) initial))) { bayer = 4 }) `shouldEqual` Nothing
      fromMessage ((toMessage (chooseKernel ZhouFang (chooseTarget (Machine C64HiresScreen) initial))) { bayer = 2 }) `shouldEqual` Nothing
      fromMessage (m { target = "msx" }) `shouldEqual` Nothing
      fromMessage (m { target = "zx-spectrum" }) `shouldEqual` Nothing
      fromMessage (m { colors = "full" }) `shouldEqual` Nothing
      fromMessage (m { target = "c64-hires", colors = "normal", amount = 0 }) `shouldEqual` Nothing
      fromMessage (m { background = 16 }) `shouldEqual` Nothing
      fromMessage (m { background = -1 }) `shouldEqual` Nothing
      fromMessage (m { target = "zx-spectrum", colors = "bright", amount = 0 }) `shouldEqual` Just ((chooseTarget (Machine ZxSpectrumScreen) initial) { colors = MachineColors BrightPalette })
  where
  isLevels = case _ of
    Levels _ -> true
    _ -> false
