module Test.Puregrain.Web.TextSpec (spec) where

import Prelude

import Data.Maybe (Maybe(..))
import Puregrain.Web.Settings (Colors(..), GammaName(..), KernelName(..), MachineName(..), MachinePaletteName(..), PaletteName(..), Target(..), chooseBayer, chooseColors, chooseGamma, chooseGray, chooseKernel, chooseSerpentine, chooseTarget, initial)
import Puregrain.Web.Status (EngineCheck(..))
import Puregrain.Web.Text (texts)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

spec :: Spec Unit
spec = describe "Puregrain.Web.Text" do
  it "describes a result in the menus' words, in the settings' order" do
    texts.describe (initial { colors = Levels 4, kernel = Atkinson }) `shouldEqual` "4 levels, Atkinson"
    texts.describe (initial { colors = Threshold 128, kernel = FloydSteinberg }) `shouldEqual` "threshold 128, Floyd-Steinberg"
    texts.describe (chooseGray true (chooseKernel JarvisJudiceNinke (chooseColors (Palette Websafe216) initial)))
      `shouldEqual` "Web-safe, 216 colors, Jarvis-Judice-Ninke, gray first"
    texts.describe (chooseGray true (chooseBayer (Just 8) (chooseColors (Levels 2) initial)))
      `shouldEqual` "2 levels, ordered dithering 8×8, gray first"

  it "names a gamma other than off, after the Bayer map" do
    texts.describe (chooseGamma GammaSrgb (initial { colors = Levels 4, kernel = Atkinson })) `shouldEqual` "4 levels, Atkinson, gamma sRGB"
    texts.describe (chooseGamma Gamma1p5 (chooseGray true (chooseBayer (Just 8) (chooseColors (Levels 2) initial))))
      `shouldEqual` "2 levels, ordered dithering 8×8, gamma 1.5, gray first"
    texts.describe (chooseGamma GammaOff (initial { colors = Levels 4, kernel = Atkinson })) `shouldEqual` "4 levels, Atkinson"

  it "names serpentine scanning after the kernel" do
    texts.describe (chooseSerpentine true (initial { colors = Levels 4, kernel = Atkinson })) `shouldEqual` "4 levels, Atkinson, serpentine"
    -- Ostromoukhov scans so, switch or not
    texts.describe (initial { colors = Levels 4, kernel = Ostromoukhov }) `shouldEqual` "4 levels, Ostromoukhov, serpentine"
    texts.describe (initial { colors = Levels 4, kernel = ZhouFang }) `shouldEqual` "4 levels, Zhou-Fang, serpentine"
    texts.describe (chooseGray true (chooseGamma GammaSrgb (chooseSerpentine true (chooseKernel FloydSteinberg (chooseBayer (Just 8) (chooseColors (Levels 4) initial))))))
      `shouldEqual` "4 levels, Floyd-Steinberg, serpentine, ordered dithering 8×8, gamma sRGB, gray first"

  it "names the lab's version, and the library's that powers it when the build gives it" do
    texts.versions "0.2.1" `shouldEqual` [ "puregrain lab v2.12,", "powered by puregrain 0.2.1" ]
    texts.versions "" `shouldEqual` [ "puregrain lab v2.12" ]

  it "names the engine check's states for screen readers, and says each in a sentence" do
    map texts.engineName [ EngineChecking, EnginePassed, EngineFailed [ "x" ], EngineNotRun ]
      `shouldEqual` [ "Engine check: running", "Engine check: passed", "Engine check: failed", "Engine check: couldn't run" ]
    map texts.engineStatus [ EngineChecking, EnginePassed, EngineFailed [ "x" ], EngineNotRun ]
      `shouldEqual`
        [ "Checking this browser's arithmetic…"
        , "Engine check passed: with a gamma, the same results as the command-line tool."
        , "Engine check failed: with a gamma, results here may differ from the command-line tool's."
        , "Engine check couldn't run."
        ]

  it "names a machine and its colors" do
    let zx = chooseTarget (Machine ZxSpectrumScreen) initial
    texts.describe (chooseBayer (Just 8) zx) `shouldEqual` "ZX Spectrum, 15 colors, normal and bright, ordered dithering 8×8"
    texts.describe (chooseKernel Atkinson (chooseColors (MachineColors BrightPalette) zx))
      `shouldEqual` "ZX Spectrum, 8 colors, bright only, Atkinson"
    texts.describe (chooseBayer (Just 4) (chooseTarget (Machine C64HiresScreen) initial))
      `shouldEqual` "Commodore 64, 16 colors, ordered dithering 4×4"
    texts.describe (chooseKernel Atkinson (chooseTarget (Machine Msx1Screen2) initial))
      `shouldEqual` "MSX1, 15 colors, Atkinson"

  it "gives each target its screen's size and cells in the target menu's line" do
    texts.targetLine (Machine ZxSpectrumScreen) `shouldEqual` "256 × 192, 2 colors per 8×8 cell"
    texts.targetLine (Machine C64HiresScreen) `shouldEqual` "320 × 200, 2 colors per 8×8 cell"
    texts.targetLine (Machine Msx1Screen2) `shouldEqual` "256 × 192, 2 colors per 8×1 cell"

  it "says a run's time left first, its rows after it" do
    texts.dithering { done: 465, total: 1536, left: Just { minutes: 0, seconds: 10 } } `shouldEqual` "Dithering: about 10 s left (465/1536 rows)"
    texts.dithering { done: 1500, total: 1536, left: Just { minutes: 0, seconds: 0 } } `shouldEqual` "Dithering: a few seconds left (1500/1536 rows)"
    -- A run of a few seconds has no estimate (decision 23).
    texts.dithering { done: 465, total: 1536, left: Nothing } `shouldEqual` "Dithering: 465/1536 rows"

  it "names the pictures, and says when a result is done" do
    texts.originalNamed "plain.png" `shouldEqual` "The original: plain.png"
    texts.resultNamed (initial { colors = Levels 4, kernel = Atkinson }) `shouldEqual` "The result: 4 levels, Atkinson"
    texts.done (initial { colors = Levels 4, kernel = Atkinson }) `shouldEqual` "Done: 4 levels, Atkinson."
    texts.ditheringNow `shouldEqual` "Dithering…"
