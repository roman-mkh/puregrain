module Test.Puregrain.Web.RunSpec (spec) where

import Prelude

import Data.Array ((..))
import Data.Array as Array
import Data.ArrayBuffer.Types (Uint8ClampedArray)
import Data.Either (Either(..), isLeft)
import Data.Foldable (all, for_)
import Data.Int (toNumber)
import Data.Int as Int
import Data.Maybe (Maybe(..))
import Data.Traversable (traverse)
import Effect (Effect)
import Effect.Class (liftEffect)
import Effect.Ref as Ref
import Puregrain (Diffusion, DitherParams, RGB(..), atkinson, burkes, defaults, ditherImageBy, fan, fixedKernel, floydSteinberg, jarvisJudiceNinke, noDiffusion, ostromoukhov, zhouFang, raster, serpentine, shiauFan, shiauFan2, sierra2, sierra3, sierraLite, stucki, toGray, withDiffusion, withGamma, withScan)
import Puregrain.Cells (ditherCellsBy)
import Puregrain.Machine.C64 as C64
import Puregrain.Machine.Msx as Msx
import Puregrain.Machine.ZxSpectrum as Zx
import Puregrain.Web.Dither (Pipeline(..), gammaOf, isNeutral, pipelineFor, toNeutral, zxModeOf)
import Puregrain.Web.Pixels (byteArray, newPixels, readRow, writeRgbRow)
import Puregrain.Web.Run (ditherPicture)
import Puregrain.Web.Settings (Colors(..), GammaName(..), KernelName(..), MachineName(..), MachinePaletteName(..), PaletteName(..), Settings, Target(..), chooseBayer, chooseColors, chooseGamma, chooseGray, chooseKernel, chooseScreenBackground, chooseSerpentine, chooseTarget, initial)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)

type Picture = { width :: Int, height :: Int, pixels :: Uint8ClampedArray }

-- | A picture from a function of the position.
pictureOf :: Int -> Int -> (Int -> Int -> RGB) -> Effect Picture
pictureOf width height f = do
  pixels <- newPixels (width * height * 4)
  for_ (0 .. (height - 1)) \y -> writeRgbRow pixels width y (map (\x -> f x y) (0 .. (width - 1)))
  pure { width, height, pixels }

rowsOf :: Picture -> Effect (Array (Array RGB))
rowsOf p = traverse (readRow p.pixels p.width) (0 .. (p.height - 1))

jobOf :: Settings -> Picture -> { settings :: Settings, width :: Int, height :: Int, pixels :: Uint8ClampedArray, tapeName :: String }
jobOf settings p = { settings, width: p.width, height: p.height, pixels: p.pixels, tapeName: "test" }

-- | The library's settings as the CLI builds them from its options, written
-- | here with the library's own functions, independently of the lab's
-- | `paramsOf`: the kernel, the gamma and the scan.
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

cliParams :: Settings -> DitherParams
cliParams settings =
  defaults
    # withDiffusion (libraryDiffusion settings.kernel)
    # withGamma (gammaOf settings.gamma)
    # withScan (if settings.serpentine then serpentine else raster)

-- | What the CLI makes of the picture, written independently of `Run`:
-- | the library's `ditherImageBy` with the settings on all the rows at
-- | once, gray (by `toGray`) or RGB as the CLI chooses, each channel
-- | rounded and clamped as the CLI writes PNGs (`Math.round`, which
-- | `Data.Int.round` uses).
cliResult :: Settings -> Picture -> Effect (Array (Array RGB))
cliResult settings p = do
  stored <- rowsOf p
  let
    gamma = gammaOf settings.gamma
    rows = if settings.gray then map (map (toNeutral gamma)) stored else stored
    grayPicture = settings.gray || all (all isNeutral) rows
    params = cliParams settings
    byte v = toNumber (clamp 0 255 (Int.round v))
  pure case pipelineFor settings grayPicture of
    Just (Gray q) -> map (map (\v -> let b = byte v in RGB { r: b, g: b, b: b })) (ditherImageBy params q (map (map (toGray gamma)) rows))
    Just (Color q) -> map (map (\(RGB c) -> RGB { r: byte c.r, g: byte c.g, b: byte c.b })) (ditherImageBy params q rows)
    _ -> []

-- | What the CLI makes of the picture for a machine: `ditherCellsBy` on
-- | all the rows at once, as its `ditherScreen`, and the machine's files from
-- | that, as its writers make them (the tape named as the job names it).
-- | The machine's colors are whole numbers, so no rounding.
cliScreen :: Settings -> Picture -> Effect { image :: Array (Array RGB), files :: Array { format :: String, bytes :: Either String (Array Int) } }
cliScreen settings p = do
  stored <- rowsOf p
  let
    gamma = gammaOf settings.gamma
    rows = if settings.gray then map (map (toNeutral gamma)) stored else stored
    params = cliParams settings
  pure case pipelineFor settings false of
    Just (Screen s) -> case s.machine of
      ZxSpectrumScreen ->
        let
          d = ditherCellsBy params s.rule (zxModeOf s.palette) rows
        in
          { image: d.image, files: [ { format: "scr", bytes: Zx.toScr d }, { format: "tap", bytes: Zx.toTap "test" d } ] }
      C64HiresScreen ->
        let
          d = ditherCellsBy params s.rule C64.hiresScreen rows
        in
          { image: d.image, files: [ { format: "prg", bytes: C64.toHiresPrg d }, { format: "art", bytes: C64.toArtStudio d } ] }
      Msx1Screen2 ->
        let
          d = ditherCellsBy params s.rule Msx.screen2 rows
        in
          { image: d.image, files: [ { format: "sc2", bytes: Msx.toSc2 d } ] }
      C64MulticolorScreen -> case C64.multicolorScreenOn s.background of
        Just mode ->
          let
            d = ditherCellsBy params s.rule mode rows
          in
            { image: d.image, files: [ { format: "prg", bytes: C64.toMulticolorPrg d }, { format: "koa", bytes: C64.toKoala d } ] }
        Nothing -> { image: [], files: [] }
    _ -> { image: [], files: [] }

colorful :: Effect Picture
colorful = pictureOf 23 17 \x y -> RGB { r: toNumber (x * 11), g: toNumber (y * 15), b: toNumber ((x * y) `mod` 256) }

grayish :: Effect Picture
grayish = pictureOf 19 13 \x y -> let v = toNumber ((x * 13 + y * 7) `mod` 256) in RGB { r: v, g: v, b: v }

-- | Gradients with some texture, at a machine's screen size.
screenPicture :: Int -> Int -> Effect Picture
screenPicture width height = pictureOf width height \x y ->
  RGB { r: toNumber (x * 255 / (width - 1)), g: toNumber (y * 255 / (height - 1)), b: toNumber ((x * 7 + y * y) `mod` 256) }

settingsToCompare :: Array Settings
settingsToCompare =
  [ chooseKernel FloydSteinberg initial
  , chooseKernel Atkinson (chooseColors (Levels 4) initial)
  -- 3 levels: 127.5 tests the rounding.
  , chooseKernel FloydSteinberg (chooseColors (Levels 3) initial)
  , chooseKernel JarvisJudiceNinke (chooseColors (Palette Websafe216) initial)
  , chooseBayer (Just 4) (chooseColors (Levels 2) initial)
  , chooseKernel FloydSteinberg (chooseBayer (Just 8) (chooseColors (Levels 4) initial))
  , chooseGray true (chooseKernel Atkinson (chooseColors (Palette C64) initial))
  , chooseGray true (chooseColors (Levels 5) initial)
  -- under each curve
  , chooseGamma GammaSrgb (chooseKernel Atkinson (chooseColors (Levels 4) initial))
  , chooseGamma Gamma1p8 (chooseKernel FloydSteinberg initial)
  , chooseGamma Gamma1p2 (chooseBayer (Just 4) (chooseColors (Levels 3) initial))
  , chooseGamma Gamma1p5 (chooseGray true (chooseKernel Atkinson (chooseColors (Palette C64) initial)))
  , chooseGamma GammaSrgb (chooseKernel JarvisJudiceNinke (chooseColors (Palette Websafe216) initial))
  ]
    <> serpentineSettings
    <> ostromoukhovSettings
    <> zhouFangSettings

-- | Ostromoukhov (always serpentine): black and white, levels (its rows by
-- | the position between them), a palette, the hybrid with a Bayer map,
-- | gray first, and under a curve.
ostromoukhovSettings :: Array Settings
ostromoukhovSettings =
  [ chooseKernel Ostromoukhov initial
  , chooseKernel Ostromoukhov (chooseColors (Levels 4) initial)
  , chooseKernel Ostromoukhov (chooseColors (Palette Websafe216) initial)
  , chooseKernel Ostromoukhov (chooseBayer (Just 4) (chooseColors (Levels 3) initial))
  , chooseGray true (chooseKernel Ostromoukhov (chooseColors (Levels 5) initial))
  , chooseGamma GammaSrgb (chooseKernel Ostromoukhov (chooseColors (Levels 4) initial))
  ]

-- | Zhou-Fang (always serpentine, never with a Bayer map): black and
-- | white, levels (the threshold raised between two of them), per channel,
-- | a palette (its weights alone), gray first, and under a curve.
zhouFangSettings :: Array Settings
zhouFangSettings =
  [ chooseKernel ZhouFang initial
  , chooseKernel ZhouFang (chooseColors (Threshold 100) initial)
  , chooseKernel ZhouFang (chooseColors (Levels 4) initial)
  , chooseKernel ZhouFang (chooseColors (Palette Cga16) initial)
  , chooseGray true (chooseKernel ZhouFang (chooseColors (Levels 5) initial))
  , chooseGamma GammaSrgb (chooseKernel ZhouFang (chooseColors (Levels 4) initial))
  ]

-- | Serpentine scanning: a kernel reaching one row down, one reaching two
-- | (its queues reversed for the row below, not for the one after), the
-- | hybrid with a Bayer map, whose positions must stay the image's, and a
-- | palette under a curve.
serpentineSettings :: Array Settings
serpentineSettings =
  [ chooseSerpentine true (chooseKernel FloydSteinberg initial)
  , chooseSerpentine true (chooseKernel JarvisJudiceNinke (chooseColors (Levels 4) initial))
  , chooseSerpentine true (chooseKernel FloydSteinberg (chooseBayer (Just 8) (chooseColors (Levels 4) initial)))
  , chooseGamma GammaSrgb (chooseSerpentine true (chooseKernel Atkinson (chooseColors (Palette C64) initial)))
  ]

zx :: Settings
zx = chooseTarget (Machine ZxSpectrumScreen) initial

c64 :: Settings
c64 = chooseTarget (Machine C64HiresScreen) initial

msx :: Settings
msx = chooseTarget (Machine Msx1Screen2) initial

multicolor :: Settings
multicolor = chooseTarget (Machine C64MulticolorScreen) initial

machineSettingsToCompare :: Array Settings
machineSettingsToCompare =
  [ chooseBayer (Just 8) zx
  , chooseGray true (chooseKernel FloydSteinberg (chooseColors (MachineColors NormalPalette) zx))
  , chooseKernel Atkinson (chooseColors (MachineColors BrightPalette) zx)
  , zx
  , chooseBayer (Just 8) c64
  , chooseKernel Atkinson (chooseBayer (Just 4) c64)
  , chooseBayer (Just 4) msx
  , chooseKernel Atkinson msx
  -- the C64's multicolor screen, on its default background and on others
  , chooseBayer (Just 2) multicolor
  , chooseBayer (Just 2) (chooseScreenBackground 11 multicolor)
  , chooseKernel Atkinson (chooseScreenBackground 6 multicolor)
  -- under curves
  , chooseGamma GammaSrgb (chooseBayer (Just 4) zx)
  , chooseGamma Gamma1p5 (chooseGray true (chooseKernel FloydSteinberg (chooseColors (MachineColors NormalPalette) zx)))
  , chooseGamma Gamma1p8 (chooseKernel Atkinson c64)
  , chooseGamma GammaSrgb (chooseKernel FloydSteinberg (chooseBayer (Just 2) msx))
  , chooseGamma GammaSrgb (chooseBayer (Just 4) (chooseScreenBackground 14 multicolor))
  ]
    <> serpentineMachineSettings
    <> ostromoukhovMachineSettings
    <> zhouFangMachineSettings

-- | Serpentine scanning in the cells: each pixel must still find its own
-- | cell on the rows scanned right to left.
serpentineMachineSettings :: Array Settings
serpentineMachineSettings =
  [ chooseSerpentine true (chooseKernel FloydSteinberg zx)
  , chooseSerpentine true (chooseKernel Atkinson (chooseBayer (Just 4) c64))
  , chooseSerpentine true (chooseKernel FloydSteinberg msx)
  , chooseSerpentine true (chooseKernel FloydSteinberg (chooseScreenBackground 9 multicolor))
  , chooseGamma Gamma1p5 (chooseSerpentine true (chooseKernel FloydSteinberg (chooseColors (MachineColors BrightPalette) zx)))
  ]

-- | Ostromoukhov in the cells, whose tone is the share along the cell's
-- | two colors: on the Spectrum, the hybrid on the C64, and under a curve.
ostromoukhovMachineSettings :: Array Settings
ostromoukhovMachineSettings =
  [ chooseKernel Ostromoukhov zx
  , chooseKernel Ostromoukhov (chooseBayer (Just 4) c64)
  , chooseKernel Ostromoukhov msx
  , chooseKernel Ostromoukhov multicolor
  , chooseGamma GammaSrgb (chooseKernel Ostromoukhov (chooseColors (MachineColors NormalPalette) zx))
  ]

-- | Zhou-Fang in the cells, the threshold raised along the cell's two
-- | colors: on the Spectrum, the C64, and under a curve.
zhouFangMachineSettings :: Array Settings
zhouFangMachineSettings =
  [ chooseKernel ZhouFang zx
  , chooseKernel ZhouFang c64
  , chooseKernel ZhouFang msx
  , chooseKernel ZhouFang (chooseScreenBackground 12 multicolor)
  , chooseGamma GammaSrgb (chooseKernel ZhouFang (chooseColors (MachineColors NormalPalette) zx))
  ]

-- | The result's pixels, or the reason there are none.
resultOf :: Settings -> Picture -> Effect (Either String { rows :: Array (Array RGB), files :: Array { format :: String, bytes :: Array Int } })
resultOf settings p = do
  result <- ditherPicture (jobOf settings p) (const (pure unit))
  case result of
    Left reason -> pure (Left reason)
    Right out -> do
      rows <- rowsOf (p { pixels = out.pixels })
      files <- traverse (\f -> { format: f.format, bytes: _ } <$> byteArray f.bytes) out.files
      pure (Right { rows, files })

spec :: Spec Unit
spec = describe "Puregrain.Web.Run" do
  -- Turning serpentine on is ignored where it wouldn't act, so a slip in
  -- the lists above would quietly compare raster scans.
  it "compares settings that really have serpentine scanning on" do
    map _.serpentine (serpentineSettings <> serpentineMachineSettings) `shouldEqual` map (const true) (serpentineSettings <> serpentineMachineSettings)

  it "dithers as the CLI does, row by row: the same bytes as ditherImage on the whole picture" do
    for_ [ colorful, grayish ] \makePicture -> for_ settingsToCompare \settings -> do
      p <- liftEffect makePicture
      result <- liftEffect (resultOf settings p)
      want <- liftEffect (cliResult settings p)
      case result of
        Left reason -> fail reason
        Right got -> do
          when (got.rows /= want) (fail ("differs from the CLI's result for " <> show settings))
          got.files `shouldEqual` []

  it "dithers a machine's screen as the CLI does, band by band: the same pixels and files" do
    for_ machineSettingsToCompare \settings -> do
      p <- liftEffect case settings.target of
        Machine C64HiresScreen -> screenPicture 320 200
        Machine C64MulticolorScreen -> screenPicture 320 200
        _ -> screenPicture 256 192
      result <- liftEffect (resultOf settings p)
      want <- liftEffect (cliScreen settings p)
      case result of
        Left reason -> fail reason
        Right got -> do
          when (got.rows /= want.image) (fail ("the picture differs from the CLI's for " <> show settings))
          map (\f -> { format: f.format, bytes: Right f.bytes }) got.files `shouldEqual` want.files

  it "dithers a machine's colors at any size, without the machine's files then" do
    p <- liftEffect (screenPicture 37 21)
    let settings = chooseKernel FloydSteinberg (chooseBayer (Just 4) zx)
    result <- liftEffect (resultOf settings p)
    want <- liftEffect (cliScreen settings p)
    case result of
      Left reason -> fail reason
      Right got -> do
        when (got.rows /= want.image) (fail "the picture differs from the CLI's")
        got.files `shouldEqual` []

  -- The rows' loop runs in constant stack (v2.10): with `for_` over the
  -- rows, a phone's worker ran out of stack after 2560 of 4096 rows, and
  -- Node's own stack at 200,000. One pixel wide, so it's quick.
  it "dithers a picture of 200,000 rows without running out of stack" do
    pixels <- liftEffect (newPixels (200000 * 4))
    result <- liftEffect (ditherPicture (jobOf (chooseKernel FloydSteinberg (chooseColors (Levels 2) initial)) { width: 1, height: 200000, pixels }) (const (pure unit)))
    isLeft result `shouldEqual` false

  it "reports progress after every hundredth of the rows, ending with all of them" do
    p <- liftEffect (pictureOf 3 250 \x y -> RGB { r: toNumber x, g: toNumber y, b: 0.0 })
    reports <- liftEffect (Ref.new [])
    _ <- liftEffect (ditherPicture (jobOf (chooseColors (Levels 2) initial) p) \r -> Ref.modify_ (_ <> [ r ]) reports)
    seen <- liftEffect (Ref.read reports)
    Array.last seen `shouldEqual` Just { done: 250, total: 250 }
    -- every second row of 250, as 250 / 100 rounds down to 2
    Array.length seen `shouldEqual` 125
    (Array.zipWith (\a b -> a.done < b.done) seen (Array.drop 1 seen) == map (const true) (Array.drop 1 seen)) `shouldEqual` true

  it "reports progress after each band of a machine's cells, counting the rows the band brings" do
    p <- liftEffect (screenPicture 37 21)
    reports <- liftEffect (Ref.new [])
    _ <- liftEffect (ditherPicture (jobOf (chooseBayer (Just 8) zx) p) \r -> Ref.modify_ (_ <> [ r ]) reports)
    seen <- liftEffect (Ref.read reports)
    -- bands of 8, 8 and the last 5 rows
    seen `shouldEqual` [ { done: 8, total: 21 }, { done: 16, total: 21 }, { done: 21, total: 21 } ]
    -- the MSX1's cells are a row tall: a band per row
    msxReports <- liftEffect (Ref.new [])
    _ <- liftEffect (ditherPicture (jobOf (chooseBayer (Just 4) msx) p) \r -> Ref.modify_ (_ <> [ r ]) msxReports)
    msxSeen <- liftEffect (Ref.read msxReports)
    msxSeen `shouldEqual` map (\done -> { done, total: 21 }) (1 .. 21)

  it "has nothing to dither for the original" do
    p <- liftEffect grayish
    result <- liftEffect (ditherPicture (jobOf initial p) (const (pure unit)))
    isLeft result `shouldEqual` true
