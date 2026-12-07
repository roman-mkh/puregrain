module Test.Puregrain.Web.DitherSpec (spec) where

import Prelude

import Data.Array ((..))
import Data.Array as Array
import Data.Array.NonEmpty as NEA
import Data.Tuple (Tuple(..))
import Data.Foldable (for_)
import Data.Int (toNumber)
import Data.Maybe (Maybe(..))
import Effect.Aff (Aff)
import Puregrain (Diffusion, Gamma, Quantize, defaults, ditherImage, ditherImageBy, fixedKernel, ostromoukhov, zhouFang, serpentine, withDiffusion, withGamma, withScan, RGB(..), gamma1p2, gamma1p5, gamma1p8, gammaOff, gammaSrgb, atkinson, bayer, burkes, evenRamp, fan, floydSteinberg, jarvisJudiceNinke, nearestColor, nearestLevel, noDiffusion, ordered, perChannel, runQuantize, shiauFan, shiauFan2, sierra2, sierra3, sierraLite, stucki, threshold, websafe216, ansi16, ansi256, blackWhite, c64, cga16, msx1, zxSpectrum)
import Puregrain.Cells (CellQuantizer, cellColors, ditherCells, modeCandidates, modePalette, modeSize, nearestInCell, orderedInCell)
import Puregrain.Machine.C64 as C64
import Puregrain.Machine.Msx as Msx
import Puregrain.Machine.ZxSpectrum as Zx
import Puregrain.Gamma (toLight)
import Puregrain.Web.Dither (Pipeline(..), diffusionOf, gammaOf, paletteOf, paramsOf, pipelineFor, screenBackgroundColors, toNeutral, zxModeOf)
import Puregrain.Web.Settings (Colors(..), GammaName(..), KernelName(..), allGammas, allKernels, allMachines, MachineName(..), MachinePaletteName(..), PaletteName(..), Target(..), chooseBayer, chooseColors, chooseScreenBackground, chooseTarget, initial, screenBackgroundsOf)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual, shouldNotEqual)

-- Quantizers can't be compared directly; they're compared by what they
-- make of probe values at probe positions.
grays :: Array Number
grays = map (\i -> toNumber (i * 15)) (0 .. 17)

colors :: Array RGB
colors = do
  r <- [ 0.0, 70.0, 140.0, 210.0, 255.0 ]
  g <- [ 0.0, 128.0, 255.0 ]
  b <- [ 30.0, 200.0 ]
  pure (RGB { r, g, b })

positions :: Array { x :: Int, y :: Int }
positions = do
  x <- 0 .. 7
  y <- 0 .. 7
  pure { x, y }

probe :: forall a. Quantize a -> Array a -> Array a
probe q values = do
  p <- positions
  v <- values
  pure (runQuantize q p v)

shouldBeGray :: Maybe Pipeline -> Quantize Number -> Aff Unit
shouldBeGray pipeline expected = case pipeline of
  Just (Gray q) -> probe q grays `shouldEqual` probe expected grays
  Just (Color _) -> fail "expected gray processing, got RGB"
  Just (Screen _) -> fail "expected gray processing, got a machine's screen"
  Nothing -> fail "expected gray processing, got nothing"

shouldBeColor :: Maybe Pipeline -> Quantize RGB -> Aff Unit
shouldBeColor pipeline expected = case pipeline of
  Just (Color q) -> probe q colors `shouldEqual` probe expected colors
  Just (Gray _) -> fail "expected RGB processing, got gray"
  Just (Screen _) -> fail "expected RGB processing, got a machine's screen"
  Nothing -> fail "expected RGB processing, got nothing"

-- | Two cells by two of varied colors: rules inside the cells are compared
-- | by what they make of it, without diffusion, so the rule alone
-- | decides, as in the CLI's spec.
screenProbe :: Array (Array RGB)
screenProbe = map (\y -> map (\x -> RGB { r: toNumber ((x * 37 + y * 11) `mod` 256), g: toNumber ((x * 13 + y * 29) `mod` 256), b: toNumber ((x * y * 7) `mod` 256) }) (0 .. 15)) (0 .. 15)

shouldBeScreen :: Maybe Pipeline -> MachineName -> MachinePaletteName -> CellQuantizer -> Aff Unit
shouldBeScreen pipeline machine palette expected = shouldBeScreenOn pipeline machine palette 0 expected

-- | The same on a screen's background, by color code.
shouldBeScreenOn :: Maybe Pipeline -> MachineName -> MachinePaletteName -> Int -> CellQuantizer -> Aff Unit
shouldBeScreenOn pipeline machine palette background expected = case pipeline of
  Just (Screen s) -> do
    { machine: s.machine, palette: s.palette, background: s.background } `shouldEqual` { machine, palette, background }
    case machine of
      ZxSpectrumScreen ->
        ditherCells noDiffusion s.rule (zxModeOf palette) screenProbe `shouldEqual` ditherCells noDiffusion expected (zxModeOf palette) screenProbe
      C64HiresScreen ->
        ditherCells noDiffusion s.rule C64.hiresScreen screenProbe `shouldEqual` ditherCells noDiffusion expected C64.hiresScreen screenProbe
      Msx1Screen2 ->
        ditherCells noDiffusion s.rule Msx.screen2 screenProbe `shouldEqual` ditherCells noDiffusion expected Msx.screen2 screenProbe
      C64MulticolorScreen -> case C64.multicolorScreenOn background of
        Just mode -> ditherCells noDiffusion s.rule mode screenProbe `shouldEqual` ditherCells noDiffusion expected mode screenProbe
        Nothing -> fail ("no multicolor screen on " <> show background)
  Just _ -> fail "expected a machine's screen"
  Nothing -> fail "expected a machine's screen, got nothing"

-- | A small image whose results tell the kernels apart.
kernelProbe :: Array (Array Number)
kernelProbe = map (\y -> map (\x -> toNumber ((37 * x + 61 * y) `mod` 256)) (0 .. 11)) (0 .. 7)

-- | The library's diffusion for each kernel's name, written out here,
-- | independently of the lab's `diffusionOf`.
libraryDiffusion :: KernelName -> Diffusion
libraryDiffusion = case _ of
  NoDiffusion -> fixedKernel noDiffusion
  FloydSteinberg -> fixedKernel floydSteinberg
  Atkinson -> fixedKernel atkinson
  JarvisJudiceNinke -> fixedKernel jarvisJudiceNinke
  Stucki -> fixedKernel stucki
  Burkes -> fixedKernel burkes
  Sierra3 -> fixedKernel sierra3
  Sierra2 -> fixedKernel sierra2
  SierraLite -> fixedKernel sierraLite
  Fan -> fixedKernel fan
  ShiauFan -> fixedKernel shiauFan
  ShiauFan2 -> fixedKernel shiauFan2
  Ostromoukhov -> ostromoukhov
  ZhouFang -> zhouFang

spec :: Spec Unit
spec = describe "Puregrain.Web.Dither" do
  describe "pipelineFor, as the CLI chooses" do
    it "has nothing to dither for the original" do
      case pipelineFor initial false of
        Nothing -> pure unit
        Just _ -> fail "expected nothing"

    it "always dithers a threshold on gray" do
      for_ [ false, true ] \grayPicture ->
        shouldBeGray (pipelineFor (chooseColors (Threshold 100) initial) grayPicture) (threshold 100.0)

    it "dithers levels on gray for a gray picture, per channel otherwise" do
      let s = chooseColors (Levels 4) initial
      shouldBeGray (pipelineFor s true) (nearestLevel (evenRamp 4))
      shouldBeColor (pipelineFor s false) (perChannel (nearestLevel (evenRamp 4)))

    it "dithers a Bayer map over the levels, on gray or per channel alike" do
      let s = chooseBayer (Just 8) (chooseColors (Levels 3) initial)
      case bayer 8 of
        Just m -> do
          shouldBeGray (pipelineFor s true) (ordered m (evenRamp 3))
          shouldBeColor (pipelineFor s false) (perChannel (ordered m (evenRamp 3)))
        Nothing -> fail "no 8x8 Bayer map"

    it "always dithers a palette on RGB, even for a gray picture" do
      for_ [ false, true ] \grayPicture ->
        shouldBeColor (pipelineFor (chooseColors (Palette Websafe216) initial) grayPicture) (nearestColor websafe216)

    it "dithers a machine's colors cell by cell: the nearer color, or with a Bayer map ordered inside the cells" do
      let zx = chooseTarget (Machine ZxSpectrumScreen) initial
      for_ [ false, true ] \grayPicture ->
        shouldBeScreen (pipelineFor zx grayPicture) ZxSpectrumScreen FullPalette nearestInCell
      for_ [ NormalPalette, BrightPalette ] \palette ->
        shouldBeScreen (pipelineFor (chooseColors (MachineColors palette) zx) false) ZxSpectrumScreen palette nearestInCell
      case bayer 8, bayer 4 of
        Just m8, Just m4 -> for_ (bayer 2) \m2 -> do
          shouldBeScreen (pipelineFor (chooseBayer (Just 8) zx) false) ZxSpectrumScreen FullPalette (orderedInCell m8)
          shouldBeScreen (pipelineFor (chooseBayer (Just 4) (chooseTarget (Machine C64HiresScreen) initial)) false) C64HiresScreen FullPalette (orderedInCell m4)
          shouldBeScreen (pipelineFor (chooseBayer (Just 4) (chooseTarget (Machine Msx1Screen2) initial)) false) Msx1Screen2 FullPalette (orderedInCell m4)
          shouldBeScreen (pipelineFor (chooseTarget (Machine Msx1Screen2) initial) false) Msx1Screen2 FullPalette nearestInCell
          -- The C64's multicolor screen on its background, black by default.
          let multicolor = chooseTarget (Machine C64MulticolorScreen) initial
          shouldBeScreen (pipelineFor multicolor false) C64MulticolorScreen FullPalette nearestInCell
          shouldBeScreenOn (pipelineFor (chooseBayer (Just 2) (chooseScreenBackground 11 multicolor)) false) C64MulticolorScreen FullPalette 11 (orderedInCell m2)
        _, _ -> fail "no Bayer maps"

    it "has nothing to dither for a machine's colors without the machine, which the rules rule out" do
      case pipelineFor (initial { colors = MachineColors FullPalette }) false of
        Nothing -> pure unit
        Just _ -> fail "expected nothing"

  describe "names -> library values" do
    -- A Diffusion can't be compared directly; what it dithers can.
    it "maps each kernel to the library's" do
      for_ allKernels \k ->
        ditherImageBy (defaults # withDiffusion (diffusionOf k)) (threshold 128.0) kernelProbe
          `shouldEqual` ditherImageBy (defaults # withDiffusion (libraryDiffusion k)) (threshold 128.0) kernelProbe
      -- the probe tells the kernels apart
      ditherImageBy (defaults # withDiffusion (diffusionOf Ostromoukhov)) (threshold 128.0) kernelProbe
        `shouldNotEqual` ditherImage floydSteinberg (threshold 128.0) kernelProbe
      ditherImageBy (defaults # withDiffusion (diffusionOf ZhouFang)) (threshold 128.0) kernelProbe
        `shouldNotEqual` ditherImageBy (defaults # withDiffusion ostromoukhov) (threshold 128.0) kernelProbe

    it "maps each of the Spectrum's palettes to the library's screen mode" do
      -- A mode holds a function, so it's compared by its cell size and candidates.
      let same mode expected = { size: (modeSize mode), candidates: (modeCandidates mode) } `shouldEqual` { size: (modeSize expected), candidates: (modeCandidates expected) }
      same (zxModeOf FullPalette) Zx.screen
      same (zxModeOf NormalPalette) Zx.normalScreen
      same (zxModeOf BrightPalette) Zx.brightScreen

    -- The swatches (decision 41) show the very color the screen's mode
    -- uses: its first candidate is the background alone.
    it "gives each screen background's swatch the color the library's mode puts in the cells" do
      for_ allMachines \machine ->
        Array.length (screenBackgroundColors machine) `shouldEqual` Array.length (screenBackgroundsOf machine)
      Array.length (screenBackgroundColors C64MulticolorScreen) `shouldEqual` 16
      for_ (Array.mapWithIndex Tuple (screenBackgroundColors C64MulticolorScreen)) \(Tuple code color) ->
        case C64.multicolorScreenOn code of
          Just mode -> cellColors (modePalette mode (NEA.head (modeCandidates mode))) `shouldEqual` NEA.singleton color
          Nothing -> fail ("no multicolor screen on " <> show code)

  describe "paramsOf" do
    -- DitherParams can't be compared directly; what they dither can.
    it "holds the settings' kernel, gamma and scan" do
      let
        image = map (\y -> map (\x -> toNumber ((37 * x + 61 * y) `mod` 256)) (0 .. 11)) (0 .. 7)
        q = threshold 128.0
        settingsFor k g = defaults # withDiffusion (libraryDiffusion k) # withGamma (gammaOf g)
      for_ allKernels \k -> for_ allGammas \g -> do
        ditherImageBy (paramsOf (initial { kernel = k, gamma = g })) q image
          `shouldEqual` ditherImageBy (settingsFor k g) q image
        ditherImageBy (paramsOf (initial { kernel = k, gamma = g, serpentine = true })) q image
          `shouldEqual` ditherImageBy (settingsFor k g # withScan serpentine) q image
      -- The probe tells the two scans apart, so the lines above can't pass
      -- with the scan ignored.
      ditherImageBy (paramsOf (initial { kernel = FloydSteinberg, serpentine = true })) q image
        `shouldNotEqual` ditherImage floydSteinberg q image

  describe "paletteOf" do
    it "gives the library's preset for each palette's name" do
      map paletteOf [ BlackWhite, Websafe216, Cga16, Ansi16, Ansi256, C64, ZxSpectrum, Msx1 ]
        `shouldEqual` [ blackWhite, websafe216, cga16, ansi16, ansi256, c64, zxSpectrum, msx1 ]

  describe "gammaOf" do
    -- A Gamma can't be compared directly; its light on a few values can.
    it "gives the library's preset for each name" do
      let
        lightOf :: Gamma -> Array Number
        lightOf g = map (toLight g) [ 0.0, 37.5, 100.0, 128.0, 255.0 ]
        presets = [ { name: GammaOff, gamma: gammaOff }, { name: Gamma1p2, gamma: gamma1p2 }, { name: Gamma1p5, gamma: gamma1p5 }, { name: Gamma1p8, gamma: gamma1p8 }, { name: GammaSrgb, gamma: gammaSrgb } ]
      for_ presets \p -> lightOf (gammaOf p.name) `shouldEqual` lightOf p.gamma

  describe "toNeutral, as the CLI's" do
    it "keeps every neutral pixel exactly, under every gamma" do
      for_ [ gammaOff, gamma1p2, gamma1p5, gamma1p8, gammaSrgb ] \g -> for_ (0 .. 255) \i -> do
        let v = toNumber i
        toNeutral g (RGB { r: v, g: v, b: v }) `shouldEqual` RGB { r: v, g: v, b: v }

    it "gives Rec. 601 luma's gray with gammaOff, as before" do
      toNeutral gammaOff (RGB { r: 0.0, g: 255.0, b: 0.0 }) `shouldEqual` RGB { r: 0.587 * 255.0, g: 0.587 * 255.0, b: 0.587 * 255.0 }
      toNeutral gammaOff (RGB { r: 100.0, g: 150.0, b: 200.0 }) `shouldEqual`
        let v = 0.299 * 100.0 + 0.587 * 150.0 + 0.114 * 200.0 in RGB { r: v, g: v, b: v }

    it "gives the gray with the color's light with gammaSrgb: pure blue 75.96, not 29.07" do
      toNeutral gammaSrgb (RGB { r: 0.0, g: 0.0, b: 255.0 }) `shouldEqual` RGB { r: 75.96269735836901, g: 75.96269735836901, b: 75.96269735836901 }
