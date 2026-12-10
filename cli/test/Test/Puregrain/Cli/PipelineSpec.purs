module Test.Puregrain.Cli.PipelineSpec (spec) where

import Prelude

import Data.Array ((..))
import Data.Array as Array
import Data.Either (Either(..), isLeft)
import Data.Foldable (for_)
import Data.Int (toNumber)
import Data.Maybe (Maybe(..))
import Data.Ord (abs)
import Data.Tuple (Tuple(..))
import Puregrain (Context, Diffusion, Gamma, defaults, ditherImage, ditherImageBy, fixedKernel, ostromoukhov, zhouFang, serpentine, withDiffusion, withGamma, withKernel, withScan, Quantize, RGB(..), RGBA(..), ThresholdMap, ansi16, ansi256, atkinson, bayer, blackWhite, burkes, c64, cga16, evenRamp, fan, floydSteinberg, jarvisJudiceNinke, msx1, nearestColor, noDiffusion, nearestLevel, ordered, perChannel, runQuantize, shiauFan, shiauFan2, sierra2, sierra3, sierraLite, stucki, threshold, websafe216, zxSpectrum, gamma1p2, gamma1p5, gamma1p8, gammaOff, gammaSrgb)
import Effect.Aff (Aff)
import Puregrain.Gamma (toLight)
import Puregrain.Cells (CellQuantizer, ditherCells, nearestInCell, orderedInCell)
import Puregrain.Cli.Options (Background, FormatName(..), GammaName(..), KernelName(..), allGammas, allKernels, MachineName(..), MachinePaletteName(..), PaletteName(..), QuantizerChoice(..), white)
import Puregrain.Cli.Pipeline (DitheredScreen(..), Pipeline(..), ScreenChoice, diffusionOf, ditherScreen, gammaOf, isNeutral, koalaFile, paletteOf, paramsOf, pipelineFor, prepare, programFile, artStudioFile, sc2File, scansSerpentine, screenFile, screenSizeCheck, tapeFile, tapeName, tapeNameOf, toNeutral)
import Puregrain.Machine.C64 as C64
import Puregrain.Machine.Msx as Msx
import Puregrain.Machine.ZxSpectrum as Zx
import Puregrain.Preprocess as Preprocess
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual, shouldNotEqual, shouldSatisfy)

-- A Pipeline holds a function, which can't be compared directly; instead
-- the chosen quantizer and the expected one are run on the same probes —
-- values on, between and outside the levels involved, including the
-- out-of-range values diffusion produces.
-- | A picture for `prepare`: each pixel's colors from its position, its
-- | alpha from a function of the position.
pictureOf :: { width :: Int, height :: Int } -> (Int -> Int -> Number) -> Array (Array RGBA)
pictureOf size alpha = map row (0 .. (size.height - 1))
  where
  row y = map (\x -> RGBA { r: toNumber ((x * 37 + y * 11) `mod` 256), g: toNumber ((x * y * 13) `mod` 256), b: toNumber ((x + y * 7) `mod` 256), a: alpha x y }) (0 .. (size.width - 1))

opaqueOf :: Array (Array RGBA) -> Array (Array RGB)
opaqueOf = map (map (\(RGBA p) -> RGB { r: p.r, g: p.g, b: p.b }))

prepareWith :: GammaName -> Background -> Boolean -> QuantizerChoice -> Array (Array RGBA) -> { image :: Array (Array RGB), notes :: Array String }
prepareWith gamma background fit quantizer = prepare { gamma, background, fit, quantizer }

blue :: Background
blue = { r: 42, g: 90, b: 200 }

blueRgb :: RGB
blueRgb = RGB { r: 42.0, g: 90.0, b: 200.0 }

onScreen :: MachineName -> QuantizerChoice
onScreen name = Machine { name, palette: FullPalette, background: if name == C64MulticolorScreen then Just 0 else Nothing, bayer: Nothing }

grayProbes :: Array Number
grayProbes = [ -40.0, 0.0, 20.0, 42.5, 63.7, 85.0, 100.0, 127.4, 127.5, 128.0, 170.0, 200.1, 255.0, 300.0 ]

rgbProbes :: Array RGB
rgbProbes =
  [ RGB { r: 0.0, g: 0.0, b: 0.0 }
  , RGB { r: 255.0, g: 255.0, b: 255.0 }
  , RGB { r: 0.0, g: 255.0, b: 0.0 }
  , RGB { r: 128.0, g: 64.0, b: 200.0 }
  , RGB { r: 30.0, g: 220.0, b: 140.0 }
  , RGB { r: -20.0, g: 300.0, b: 127.5 }
  ]

-- | Where the probes are quantized. Ordered dithering (`--bayer`) answers
-- | differently at different positions, so every probe runs at several:
-- | together they'd tell apart Bayer maps of different sides. For the
-- | position-blind quantizers, the answers are simply the same at each.
positions :: Array Context
positions =
  [ { x: 0, y: 0 }, { x: 1, y: 0 }, { x: 2, y: 1 }, { x: 3, y: 3 }
  , { x: 5, y: 2 }, { x: 7, y: 6 }, { x: 9, y: 13 }, { x: 15, y: 15 }
  ]

probe :: forall a. Quantize a -> Array a -> Array a
probe q values = do
  position <- positions
  map (runQuantize q position) values

shouldBeGray :: Pipeline -> Quantize Number -> Aff Unit
shouldBeGray pipeline expected = case pipeline of
  Gray q -> probe q grayProbes `shouldEqual` probe expected grayProbes
  Color _ -> fail "expected gray processing, got RGB"
  Screen _ -> fail "expected gray processing, got a machine's screen"

shouldBeColor :: Pipeline -> Quantize RGB -> Aff Unit
shouldBeColor pipeline expected = case pipeline of
  Color q -> probe q rgbProbes `shouldEqual` probe expected rgbProbes
  Gray _ -> fail "expected RGB processing, got gray"
  Screen _ -> fail "expected RGB processing, got a machine's screen"

-- | 16 × 12 pixels, more than one 8 × 8 cell each way, in varied colors:
-- | a wrong cell size or rule would give a different result. (An image
-- | smaller than one cell can't tell cell sizes apart.)
screenProbe :: Array (Array RGB)
screenProbe = map (\y -> map (\x -> RGB { r: toNumber (x * 16), g: toNumber (y * 20), b: toNumber ((x + y) * 8) }) (0 .. 15)) (0 .. 11)

-- | The rule inside the cells can't be compared directly either: both
-- | rules dither the probe, without diffusion, so the rule alone decides
-- | each pixel.
shouldBeScreen :: Pipeline -> MachineName -> MachinePaletteName -> CellQuantizer -> Aff Unit
shouldBeScreen pipeline machine palette = shouldBeScreenOn pipeline machine palette Nothing

-- | `shouldBeScreen` for a screen with a background.
shouldBeScreenOn :: Pipeline -> MachineName -> MachinePaletteName -> Maybe Int -> CellQuantizer -> Aff Unit
shouldBeScreenOn pipeline machine palette background expected = case pipeline of
  Screen s -> do
    s.machine `shouldEqual` machine
    s.palette `shouldEqual` palette
    s.background `shouldEqual` background
    ditherScreen defaults s screenProbe
      `shouldEqual` ditherScreen defaults (s { rule = expected }) screenProbe
  Gray _ -> fail "expected a machine's screen, got gray processing"
  Color _ -> fail "expected a machine's screen, got RGB processing"

-- | `shouldBeScreen` for the ZX Spectrum's full palette, written infix.
shouldBeScreen' :: Pipeline -> CellQuantizer -> Aff Unit
shouldBeScreen' pipeline = shouldBeScreen pipeline ZxSpectrumScreen FullPalette

-- | A screen without a background.
screen :: MachineName -> MachinePaletteName -> CellQuantizer -> ScreenChoice
screen machine palette rule = { machine, palette, background: Nothing, rule }

-- | The C64's multicolor screen on a background.
multicolorOn :: Int -> CellQuantizer -> ScreenChoice
multicolorOn code rule = { machine: C64MulticolorScreen, palette: FullPalette, background: Just code, rule }

-- | A picture at 320 × 200, for the C64's files.
c64Picture :: Array (Array RGB)
c64Picture = map (\y -> map (\x -> RGB { r: toNumber (x * 4 / 5), g: toNumber (y + 32), b: toNumber ((x + y) / 2) }) (0 .. 319)) (0 .. 199)

-- | The library's Bayer map of a side the test knows is valid.
withBayer :: Int -> (ThresholdMap -> Aff Unit) -> Aff Unit
withBayer side check = case bayer side of
  Just m -> check m
  Nothing -> fail ("no Bayer map of side " <> show side)

approx :: Number -> Number -> Boolean
approx expected actual = abs (actual - expected) < 1.0e-9

-- | A small image whose results tell the kernels and the scans apart.
kernelProbe :: Array (Array Number)
kernelProbe = map (\y -> map (\x -> toNumber ((37 * x + 61 * y) `mod` 256)) (0 .. 11)) (0 .. 7)

-- | The library's value for each kernel name, written out here.
libraryValue :: KernelName -> Diffusion
libraryValue = case _ of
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
  NoDiffusion -> fixedKernel noDiffusion

spec :: Spec Unit
spec = describe "Puregrain.Cli.Pipeline" do

  -- The table "How the output is chosen" in cli/README.md. The second
  -- argument is true for an all-neutral input, and after --gray.
  describe "pipelineFor (the README's routing table)" do
    it "--threshold: gray, 1-bit - for gray and for color input" do
      for_ [ true, false ] \grayImage ->
        pipelineFor (Threshold 100.0) grayImage `shouldBeGray` threshold 100.0

    it "--levels on gray input: gray, N levels" do
      pipelineFor (Levels 4) true `shouldBeGray` nearestLevel (evenRamp 4)

    it "--levels on color input: each channel on its own (scalarED), RGB" do
      pipelineFor (Levels 4) false `shouldBeColor` perChannel (nearestLevel (evenRamp 4))

    it "--bayer on gray input: gray, ordered over N levels" do
      withBayer 4 \m -> pipelineFor (Bayer { side: 4, levels: 2 }) true `shouldBeGray` ordered m (evenRamp 2)
      withBayer 8 \m -> pipelineFor (Bayer { side: 8, levels: 3 }) true `shouldBeGray` ordered m (evenRamp 3)

    it "--bayer on color input: each channel on its own (scalarED), RGB" do
      withBayer 4 \m -> pipelineFor (Bayer { side: 4, levels: 4 }) false `shouldBeColor` perChannel (ordered m (evenRamp 4))

    it "--palette: whole pixel (vectorED), RGB - for gray and for color input" do
      for_ [ true, false ] \grayImage -> do
        pipelineFor (Palette BlackWhite) grayImage `shouldBeColor` nearestColor blackWhite
        pipelineFor (Palette Websafe216) grayImage `shouldBeColor` nearestColor websafe216

    it "--machine: the machine's screen, each pixel the nearer of its cell's colors, RGB - for gray and for color input" do
      for_ [ true, false ] \grayImage ->
        pipelineFor (Machine { name: ZxSpectrumScreen, palette: FullPalette, background: Nothing, bayer: Nothing }) grayImage `shouldBeScreen'` nearestInCell

    it "--machine with --bayer: ordered dithering inside the cells, with that map" do
      for_ [ 4, 8 ] \side -> withBayer side \m ->
        pipelineFor (Machine { name: ZxSpectrumScreen, palette: FullPalette, background: Nothing, bayer: Just side }) false `shouldBeScreen'` orderedInCell m

    it "--machine-palette: the machine's screen with that palette" do
      for_ [ NormalPalette, BrightPalette ] \palette ->
        shouldBeScreen (pipelineFor (Machine { name: ZxSpectrumScreen, palette, background: Nothing, bayer: Nothing }) false) ZxSpectrumScreen palette nearestInCell

    it "--machine c64-hires: the C64's hires screen, with or without --bayer" do
      shouldBeScreen (pipelineFor (Machine { name: C64HiresScreen, palette: FullPalette, background: Nothing, bayer: Nothing }) false) C64HiresScreen FullPalette nearestInCell
      withBayer 8 \m ->
        shouldBeScreen (pipelineFor (Machine { name: C64HiresScreen, palette: FullPalette, background: Nothing, bayer: Just 8 }) false) C64HiresScreen FullPalette (orderedInCell m)

    it "--machine c64-multicolor: the C64's multicolor screen on its background, with or without --bayer" do
      shouldBeScreenOn (pipelineFor (Machine { name: C64MulticolorScreen, palette: FullPalette, background: Just 0, bayer: Nothing }) false) C64MulticolorScreen FullPalette (Just 0) nearestInCell
      withBayer 2 \m ->
        shouldBeScreenOn (pipelineFor (Machine { name: C64MulticolorScreen, palette: FullPalette, background: Just 6, bayer: Just 2 }) false) C64MulticolorScreen FullPalette (Just 6) (orderedInCell m)

    it "--machine msx1-screen2: the MSX1's SCREEN 2, with or without --bayer" do
      shouldBeScreen (pipelineFor (Machine { name: Msx1Screen2, palette: FullPalette, background: Nothing, bayer: Nothing }) false) Msx1Screen2 FullPalette nearestInCell
      withBayer 4 \m ->
        shouldBeScreen (pipelineFor (Machine { name: Msx1Screen2, palette: FullPalette, background: Nothing, bayer: Just 4 }) false) Msx1Screen2 FullPalette (orderedInCell m)

  describe "screens" do
    it "zx-spectrum dithers with the library's ZX Spectrum screen mode, with the given kernel and rule" do
      ditherScreen (defaults # withKernel atkinson) (screen ZxSpectrumScreen FullPalette nearestInCell) screenProbe
        `shouldEqual` ZxDithered (ditherCells atkinson nearestInCell Zx.screen screenProbe)
      withBayer 8 \m ->
        ditherScreen (defaults # withKernel atkinson) (screen ZxSpectrumScreen FullPalette (orderedInCell m)) screenProbe
          `shouldEqual` ZxDithered (ditherCells atkinson (orderedInCell m) Zx.screen screenProbe)

    it "c64-hires dithers with the library's C64 hires screen mode, with the given kernel and rule" do
      ditherScreen (defaults # withKernel atkinson) (screen C64HiresScreen FullPalette nearestInCell) screenProbe
        `shouldEqual` C64HiresDithered (ditherCells atkinson nearestInCell C64.hiresScreen screenProbe)
      withBayer 8 \m ->
        ditherScreen (defaults # withKernel atkinson) (screen C64HiresScreen FullPalette (orderedInCell m)) screenProbe
          `shouldEqual` C64HiresDithered (ditherCells atkinson (orderedInCell m) C64.hiresScreen screenProbe)

    it "c64-multicolor dithers with the library's multicolor screen mode on the background, with the given kernel and rule" do
      ditherScreen (defaults # withKernel atkinson) (multicolorOn 0 nearestInCell) screenProbe
        `shouldEqual` C64MulticolorDithered (ditherCells atkinson nearestInCell C64.multicolorScreen screenProbe)
      for_ (C64.multicolorScreenOn 6) \mode -> withBayer 2 \m ->
        ditherScreen (defaults # withKernel atkinson) (multicolorOn 6 (orderedInCell m)) screenProbe
          `shouldEqual` C64MulticolorDithered (ditherCells atkinson (orderedInCell m) mode screenProbe)
      -- Another background gives other cells.
      ditherScreen defaults (multicolorOn 6 nearestInCell) screenProbe
        `shouldNotEqual` ditherScreen defaults (multicolorOn 0 nearestInCell) screenProbe

    it "msx1-screen2 dithers with the library's SCREEN 2 mode, with the given kernel and rule" do
      ditherScreen (defaults # withKernel atkinson) (screen Msx1Screen2 FullPalette nearestInCell) screenProbe
        `shouldEqual` Msx1Dithered (ditherCells atkinson nearestInCell Msx.screen2 screenProbe)
      withBayer 4 \m ->
        ditherScreen (defaults # withKernel atkinson) (screen Msx1Screen2 FullPalette (orderedInCell m)) screenProbe
          `shouldEqual` Msx1Dithered (ditherCells atkinson (orderedInCell m) Msx.screen2 screenProbe)

    it "zx-spectrum's normal and bright palettes are the library's normalScreen and brightScreen" do
      ditherScreen (defaults # withKernel atkinson) (screen ZxSpectrumScreen NormalPalette nearestInCell) screenProbe
        `shouldEqual` ZxDithered (ditherCells atkinson nearestInCell Zx.normalScreen screenProbe)
      ditherScreen (defaults # withKernel atkinson) (screen ZxSpectrumScreen BrightPalette nearestInCell) screenProbe
        `shouldEqual` ZxDithered (ditherCells atkinson nearestInCell Zx.brightScreen screenProbe)

    it "zx-spectrum's screen file is the library's .scr, 6912 bytes, and its tape the library's .tap" do
      let
        image = map (\y -> map (\x -> RGB { r: toNumber x, g: toNumber (y + 32), b: toNumber ((x + y) / 2) }) (0 .. 255)) (0 .. 191)
        out = ditherCells atkinson nearestInCell Zx.screen image
      screenFile (ZxDithered out) `shouldEqual` Zx.toScr out
      map Array.length (screenFile (ZxDithered out)) `shouldEqual` Right 6912
      tapeFile "picture" (ZxDithered out) `shouldEqual` Zx.toTap "picture" out
      map Array.length (tapeFile "picture" (ZxDithered out)) `shouldEqual` Right 6980
      -- A C64 screen has neither; the options never ask for them.
      let c64Screen = ditherScreen (defaults # withKernel atkinson) (screen C64HiresScreen FullPalette nearestInCell) screenProbe
      screenFile c64Screen `shouldSatisfy` isLeft
      tapeFile "picture" c64Screen `shouldSatisfy` isLeft

    it "c64-hires's program file is the library's .prg, 14,145 bytes; a ZX Spectrum screen has none" do
      let
        image = map (\y -> map (\x -> RGB { r: toNumber (x * 4 / 5), g: toNumber (y + 32), b: toNumber ((x + y) / 2) }) (0 .. 319)) (0 .. 199)
        out = ditherCells atkinson nearestInCell C64.hiresScreen image
      programFile (C64HiresDithered out) `shouldEqual` C64.toHiresPrg out
      map Array.length (programFile (C64HiresDithered out)) `shouldEqual` Right 14145
      -- The options never ask for it.
      programFile (ditherScreen (defaults # withKernel atkinson) (screen ZxSpectrumScreen FullPalette nearestInCell) screenProbe) `shouldSatisfy` isLeft

    it "c64-hires's Art Studio file is the library's .art, 9009 bytes; a ZX Spectrum screen has none" do
      let
        image = map (\y -> map (\x -> RGB { r: toNumber (x * 4 / 5), g: toNumber (y + 32), b: toNumber ((x + y) / 2) }) (0 .. 319)) (0 .. 199)
        out = ditherCells atkinson nearestInCell C64.hiresScreen image
      artStudioFile (C64HiresDithered out) `shouldEqual` C64.toArtStudio out
      map Array.length (artStudioFile (C64HiresDithered out)) `shouldEqual` Right 9009
      artStudioFile (ditherScreen (defaults # withKernel atkinson) (screen ZxSpectrumScreen FullPalette nearestInCell) screenProbe) `shouldSatisfy` isLeft

    it "c64-multicolor's program file is the library's multicolor .prg, and its Koala file the library's, 10,003 bytes; no other file" do
      for_ (C64.multicolorScreenOn 6) \mode -> do
        let out = ditherCells atkinson nearestInCell mode c64Picture
        programFile (C64MulticolorDithered out) `shouldEqual` C64.toMulticolorPrg out
        map Array.length (programFile (C64MulticolorDithered out)) `shouldEqual` Right 14145
        koalaFile (C64MulticolorDithered out) `shouldEqual` C64.toKoala out
        map Array.length (koalaFile (C64MulticolorDithered out)) `shouldEqual` Right 10003
        -- The background, the file's last byte.
        map Array.last (koalaFile (C64MulticolorDithered out)) `shouldEqual` Right (Just 6)
        for_ [ screenFile, tapeFile "picture", artStudioFile, sc2File ] \file ->
          file (C64MulticolorDithered out) `shouldSatisfy` isLeft
      -- The options never ask for a Koala file of another screen.
      for_ [ ZxSpectrumScreen, C64HiresScreen, Msx1Screen2 ] \m ->
        koalaFile (ditherScreen (defaults # withKernel atkinson) (screen m FullPalette nearestInCell) screenProbe) `shouldSatisfy` isLeft

    it "msx1-screen2's screen file is the library's .sc2, 14,343 bytes; other machines' screens have none" do
      let
        image = map (\y -> map (\x -> RGB { r: toNumber x, g: toNumber (y + 32), b: toNumber ((x + y) / 2) }) (0 .. 255)) (0 .. 191)
        out = ditherCells atkinson nearestInCell Msx.screen2 image
      sc2File (Msx1Dithered out) `shouldEqual` Msx.toSc2 out
      map Array.length (sc2File (Msx1Dithered out)) `shouldEqual` Right 14343
      -- The options never ask for it, nor for another machine's file from an MSX1's screen.
      sc2File (ditherScreen (defaults # withKernel atkinson) (screen ZxSpectrumScreen FullPalette nearestInCell) screenProbe) `shouldSatisfy` isLeft
      sc2File (ditherScreen (defaults # withKernel atkinson) (screen C64HiresScreen FullPalette nearestInCell) screenProbe) `shouldSatisfy` isLeft
      for_ [ screenFile, tapeFile "picture", programFile, artStudioFile ] \file ->
        file (Msx1Dithered out) `shouldSatisfy` isLeft

    it "names the tape after the output file: no directory or extension, printable ASCII only, at most 10" do
      tapeName "samples/zx-bayer8.tap" `shouldEqual` "zx-bayer8"
      tapeName "samples/output-zx-bayer8.tap" `shouldEqual` "output-zx-"
      tapeName "C:\\pictures\\sphere.tap" `shouldEqual` "sphere"
      tapeName "a.b.tap" `shouldEqual` "a.b"
      tapeName ".hidden" `shouldEqual` ".hidden"
      tapeName "pics/schön bild.tap" `shouldEqual` "schn bild"
      tapeName "noextension" `shouldEqual` "noextensio"

    it "names the tape puregrain when nothing printable is left, as puregrain lab does" do
      tapeName "pics/фото.tap" `shouldEqual` "puregrain"
      tapeName ".tap" `shouldEqual` ".tap"
      tapeName "日本.tap" `shouldEqual` "puregrain"

    it "takes --tape-name's name over the output file's" do
      tapeNameOf { output: "out/sunset-final.tap", tapeName: Just "acme" } `shouldEqual` "acme"
      tapeNameOf { output: "out/sunset-final.tap", tapeName: Nothing } `shouldEqual` "sunset-fin"

    it "says nothing about a 256x192 image; notes another size for a PNG, and rejects it for a screen file" do
      for_ [ Png, Scr, Tap ] \format -> screenSizeCheck format ZxSpectrumScreen 256 192 `shouldEqual` Right Nothing
      screenSizeCheck Png ZxSpectrumScreen 512 512
        `shouldEqual` Right (Just "Note: a ZX Spectrum screen is 256x192, this image is 512x512 (any size works for a PNG; --fit fits it to the screen)")
      screenSizeCheck Scr ZxSpectrumScreen 512 512 `shouldEqual` Left
        ( "--format scr needs a 256x192 image, a ZX Spectrum screen; this one is 512x512. "
            <> "Add --fit to fit it to the screen, resize it first (see \"Machine screens\" in cli/README.md), or write a PNG, which can have any size."
        )
      for_ [ { width: 256, height: 191 }, { width: 255, height: 192 } ] \{ width, height } ->
        for_ [ Scr, Tap ] \format -> screenSizeCheck format ZxSpectrumScreen width height `shouldSatisfy` isLeft

    it "knows the C64 hires screen's size: 320x200, other sizes noted for a PNG and rejected for a program file" do
      for_ [ Png, Prg, Art ] \format -> screenSizeCheck format C64HiresScreen 320 200 `shouldEqual` Right Nothing
      screenSizeCheck Png C64HiresScreen 256 192
        `shouldEqual` Right (Just "Note: a C64 hires screen is 320x200, this image is 256x192 (any size works for a PNG; --fit fits it to the screen)")
      screenSizeCheck Prg C64HiresScreen 256 192 `shouldEqual` Left
        ( "--format prg needs a 320x200 image, a C64 hires screen; this one is 256x192. "
            <> "Add --fit to fit it to the screen, resize it first (see \"Machine screens\" in cli/README.md), or write a PNG, which can have any size."
        )
      screenSizeCheck Art C64HiresScreen 320 199 `shouldSatisfy` isLeft

    it "knows the C64 multicolor screen's size: 320x200, other sizes noted for a PNG and rejected for its files" do
      for_ [ Png, Prg, Koa ] \format -> screenSizeCheck format C64MulticolorScreen 320 200 `shouldEqual` Right Nothing
      screenSizeCheck Png C64MulticolorScreen 160 200
        `shouldEqual` Right (Just "Note: a C64 multicolor screen is 320x200, this image is 160x200 (any size works for a PNG; --fit fits it to the screen)")
      screenSizeCheck Koa C64MulticolorScreen 160 200 `shouldEqual` Left
        ( "--format koa needs a 320x200 image, a C64 multicolor screen; this one is 160x200. "
            <> "Add --fit to fit it to the screen, resize it first (see \"Machine screens\" in cli/README.md), or write a PNG, which can have any size."
        )
      screenSizeCheck Prg C64MulticolorScreen 320 199 `shouldSatisfy` isLeft

    it "knows the MSX1 SCREEN 2's size: 256x192, other sizes noted for a PNG and rejected for an .sc2" do
      for_ [ Png, Sc2 ] \format -> screenSizeCheck format Msx1Screen2 256 192 `shouldEqual` Right Nothing
      screenSizeCheck Png Msx1Screen2 320 200
        `shouldEqual` Right (Just "Note: an MSX1 SCREEN 2 is 256x192, this image is 320x200 (any size works for a PNG; --fit fits it to the screen)")
      screenSizeCheck Sc2 Msx1Screen2 320 200 `shouldEqual` Left
        ( "--format sc2 needs a 256x192 image, an MSX1 SCREEN 2; this one is 320x200. "
            <> "Add --fit to fit it to the screen, resize it first (see \"Machine screens\" in cli/README.md), or write a PNG, which can have any size."
        )
      screenSizeCheck Sc2 Msx1Screen2 256 191 `shouldSatisfy` isLeft

  describe "preparing a picture (--background, --fit)" do
    it "leaves an opaque picture, not fitted, as it is, whatever the background, and says nothing" do
      let rows = pictureOf { width: 7, height: 5 } (\_ _ -> 255.0)
      for_ [ prepareWith GammaOff blue false (Threshold 128.0) rows, prepareWith GammaSrgb white true (Palette Cga16) rows ] \p -> do
        p.image `shouldEqual` opaqueOf rows
        p.notes `shouldEqual` []

    it "puts a picture with transparency onto the background by the library's flatten, in the gamma's light, and says so" do
      let rows = pictureOf { width: 7, height: 5 } (\x y -> toNumber ((x * 37 + y * 101) `mod` 256))
      for_ [ GammaOff, GammaSrgb ] \g -> do
        let p = prepareWith g blue false (Levels 4) rows
        p.image `shouldEqual` map (map (Preprocess.flatten (gammaOf g) blueRgb)) rows
        p.notes `shouldEqual` [ "Transparent parts put onto the background, 2a5ac8" ]

    it "fits a picture to the machine's screen by the library's fit, in the gamma's light, and says how" do
      let
        fitted g size machine = Preprocess.fit (gammaOf g) machine blueRgb (opaqueOf (pictureOf size (\_ _ -> 255.0)))
        zxScreen = { width: 256, height: 192 }
      for_ [ GammaOff, GammaSrgb ] \g -> do
        let large = prepareWith g blue true (onScreen ZxSpectrumScreen) (pictureOf { width: 512, height: 384 } (\_ _ -> 255.0))
        large.image `shouldEqual` fitted g { width: 512, height: 384 } zxScreen
        large.notes `shouldEqual` [ "Fitted to a ZX Spectrum screen, 256x192: scaled down from 512x384 to 256x192" ]
      (prepareWith GammaOff blue true (onScreen ZxSpectrumScreen) (pictureOf { width: 600, height: 384 } (\_ _ -> 255.0))).notes
        `shouldEqual` [ "Fitted to a ZX Spectrum screen, 256x192: scaled down from 600x384 to 300x192, cropped to the screen" ]
      (prepareWith GammaOff blue true (onScreen ZxSpectrumScreen) (pictureOf { width: 384, height: 1024 } (\_ _ -> 255.0))).notes
        `shouldEqual` [ "Fitted to a ZX Spectrum screen, 256x192: scaled down from 384x1024 to 256x683, cropped to the screen" ]
      (prepareWith GammaOff blue true (onScreen ZxSpectrumScreen) (pictureOf { width: 300, height: 100 } (\_ _ -> 255.0))).notes
        `shouldEqual` [ "Fitted to a ZX Spectrum screen, 256x192: not scaled, cropped to the screen, the background, 2a5ac8, around it" ]
      let small = prepareWith GammaOff blue true (onScreen C64MulticolorScreen) (pictureOf { width: 100, height: 80 } (\_ _ -> 255.0))
      small.image `shouldEqual` fitted GammaOff { width: 100, height: 80 } { width: 320, height: 200 }
      small.notes `shouldEqual` [ "Fitted to a C64 multicolor screen, 320x200: not scaled, the background, 2a5ac8, around it" ]
      (prepareWith GammaOff white true (onScreen Msx1Screen2) (pictureOf { width: 100, height: 80 } (\_ _ -> 255.0))).notes
        `shouldEqual` [ "Fitted to an MSX1 SCREEN 2, 256x192: not scaled, the background, ffffff, around it" ]

    it "puts a picture onto the background first, then fits it, as the lab does" do
      let
        rows = pictureOf { width: 40, height: 30 } (\x y -> toNumber ((x * 13 + y * 7) `mod` 256))
        p = prepareWith GammaSrgb blue true (onScreen C64HiresScreen) rows
      p.image `shouldEqual` Preprocess.fit gammaSrgb { width: 320, height: 200 } blueRgb (map (map (Preprocess.flatten gammaSrgb blueRgb)) rows)
      p.notes `shouldEqual`
        [ "Transparent parts put onto the background, 2a5ac8"
        , "Fitted to a C64 hires screen, 320x200: not scaled, the background, 2a5ac8, around it"
        ]

    it "fits nothing without --fit, or a picture of the screen's size" do
      let
        other = pictureOf { width: 512, height: 384 } (\_ _ -> 255.0)
        same = pictureOf { width: 256, height: 192 } (\_ _ -> 255.0)
      (prepareWith GammaOff blue false (onScreen ZxSpectrumScreen) other).image `shouldEqual` opaqueOf other
      for_ [ ZxSpectrumScreen, Msx1Screen2 ] \m -> do
        let p = prepareWith GammaOff blue true (onScreen m) same
        p.image `shouldEqual` opaqueOf same
        p.notes `shouldEqual` []

  describe "names -> library values" do
    -- A Diffusion can't be compared directly; what it dithers can.
    it "each kernel name maps to the library's diffusion" do
      for_ allKernels \k ->
        ditherImageBy (defaults # withDiffusion (diffusionOf k)) (threshold 128.0) kernelProbe
          `shouldEqual` ditherImageBy (defaults # withDiffusion (libraryValue k)) (threshold 128.0) kernelProbe
      -- the probe tells the kernels apart, so the lines above can't pass
      -- with every name mapped to one diffusion
      ditherImageBy (defaults # withDiffusion (diffusionOf Ostromoukhov)) (threshold 128.0) kernelProbe
        `shouldNotEqual` ditherImage floydSteinberg (threshold 128.0) kernelProbe
      ditherImageBy (defaults # withDiffusion (diffusionOf ZhouFang)) (threshold 128.0) kernelProbe
        `shouldNotEqual` ditherImageBy (defaults # withDiffusion ostromoukhov) (threshold 128.0) kernelProbe

    it "each palette name maps to the library's palette" do
      paletteOf BlackWhite `shouldEqual` blackWhite
      paletteOf Websafe216 `shouldEqual` websafe216
      paletteOf Cga16 `shouldEqual` cga16
      paletteOf Ansi16 `shouldEqual` ansi16
      paletteOf Ansi256 `shouldEqual` ansi256
      paletteOf C64 `shouldEqual` c64
      paletteOf ZxSpectrum `shouldEqual` zxSpectrum
      paletteOf Msx1 `shouldEqual` msx1

  describe "paramsOf" do
    -- DitherParams can't be compared directly; what they dither can.
    it "holds the options' kernel, gamma and scan" do
      let
        image = kernelProbe
        q = threshold 128.0
        settingsFor k g = defaults # withDiffusion (libraryValue k) # withGamma (gammaOf g)
      for_ allKernels \k -> for_ allGammas \g -> do
        ditherImageBy (paramsOf { kernel: k, gamma: g, serpentine: false }) q image
          `shouldEqual` ditherImageBy (settingsFor k g) q image
        ditherImageBy (paramsOf { kernel: k, gamma: g, serpentine: true }) q image
          `shouldEqual` ditherImageBy (settingsFor k g # withScan serpentine) q image
      -- The probe tells the two scans apart, so the lines above can't pass
      -- with the scan ignored.
      ditherImageBy (paramsOf { kernel: FloydSteinberg, gamma: GammaOff, serpentine: true }) q image
        `shouldNotEqual` ditherImageBy (defaults # withKernel floydSteinberg) q image

  describe "scansSerpentine (the report line's scan)" do
    it "with --serpentine, and always with ostromoukhov and zhou-fang, which scan so" do
      for_ allKernels \k -> do
        scansSerpentine { kernel: k, serpentine: true } `shouldEqual` true
        scansSerpentine { kernel: k, serpentine: false } `shouldEqual` (k == Ostromoukhov || k == ZhouFang)

  describe "gammaOf" do
    -- A Gamma can't be compared directly; its light on a few values can.
    it "gives the library's preset for each name" do
      let
        lightOf :: Gamma -> Array Number
        lightOf g = map (toLight g) [ 0.0, 37.5, 100.0, 128.0, 255.0 ]
      for_ [ Tuple GammaOff gammaOff, Tuple Gamma1p2 gamma1p2, Tuple Gamma1p5 gamma1p5, Tuple Gamma1p8 gamma1p8, Tuple GammaSrgb gammaSrgb ] \(Tuple name preset) ->
        lightOf (gammaOf name) `shouldEqual` lightOf preset

  describe "toNeutral (--gray)" do
    let grayOf g c = case toNeutral g c of RGB p -> p.r

    -- Regression test: with the Rec. 601 weights applied to r = g = b = v,
    -- 65 of the 256 levels (128 among them) come out one float step low —
    -- which is how the old JS CLI converted every pixel.
    it "keeps every neutral pixel exactly, all 256 levels, under every gamma" do
      let levels = map toNumber (0 .. 255)
      for_ [ gammaOff, gamma1p2, gamma1p5, gamma1p8, gammaSrgb ] \g ->
        map (\v -> toNeutral g (RGB { r: v, g: v, b: v })) levels `shouldEqual` map (\v -> RGB { r: v, g: v, b: v }) levels

    it "with gammaOff, is Rec. 601 luma (0.299 R + 0.587 G + 0.114 B) for colored pixels, as before" do
      grayOf gammaOff (RGB { r: 255.0, g: 0.0, b: 0.0 }) `shouldSatisfy` approx 76.245
      grayOf gammaOff (RGB { r: 0.0, g: 255.0, b: 0.0 }) `shouldSatisfy` approx 149.685
      grayOf gammaOff (RGB { r: 0.0, g: 0.0, b: 255.0 }) `shouldSatisfy` approx 29.07
      grayOf gammaOff (RGB { r: 128.0, g: 64.0, b: 200.0 }) `shouldSatisfy` approx 98.64

    it "with gammaSrgb, gives the gray with the color's light: pure blue about 76, not 29" do
      grayOf gammaSrgb (RGB { r: 0.0, g: 0.0, b: 255.0 }) `shouldSatisfy` approx 75.96269735836901

    it "gives a neutral pixel" do
      toNeutral gammaOff (RGB { r: 128.0, g: 64.0, b: 200.0 }) `shouldSatisfy` isNeutral
      toNeutral gammaSrgb (RGB { r: 128.0, g: 64.0, b: 200.0 }) `shouldSatisfy` isNeutral
