-- | The command-line contract promised in cli/README.md (defaults, which
-- | options exist, what's rejected, exit codes), tested on the real parser.
-- | Not tested: help-text layout (optparse's job, and brittle).
module Test.Puregrain.Cli.OptionsSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..), isLeft)
import Data.Foldable (for_)
import Data.Maybe (Maybe(..))
import Data.String (Pattern(..), contains, split, stripPrefix)
import Effect.Class (liftEffect)
import Data.Tuple (Tuple(..), fst)
import ExitCodes (ExitCode)
import ExitCodes as ExitCode
import Node.Encoding (Encoding(..))
import Node.FS.Sync (readTextFile)
import Options.Applicative (ParserResult(..), renderFailure)
import Puregrain.Cli.Options (Command(..), FormatName(..), GammaName(..), KernelName(..), MachineName(..), MachinePaletteName(..), Options, PaletteName(..), QuantizerChoice(..), allFormats, allGammas, allKernels, allMachinePalettes, allMachines, allPalettes, backgroundHex, backgroundNames, describeQuantizer, formatName, gammaName, kernelName, machineName, machinePaletteName, paletteName, parseOptions, programName, version, white)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual, shouldSatisfy)

-- | Runs the real parser on an argument list, purely: no process argv and
-- | no exit. `Left` carries the text optparse would print for a failure.
parse :: Array String -> Either String Options
parse args = case parseOptions args of
  Success (Dither opts) -> Right opts
  Success CheckEngine -> Left "unexpected --check-engine"
  Failure failure -> Left (fst (renderFailure failure programName))
  CompletionInvoked _ -> Left "unexpected shell-completion request"

-- | The exit code optparse exits with for a command line it rejects, or
-- | answers itself (like --help). A command line that parses successfully
-- | has no such code, and is reported as a `Left`.
exitCodeOf :: Array String -> Either String ExitCode
exitCodeOf args = case parseOptions args of
  Failure failure -> let Tuple _ code = renderFailure failure programName in Right code
  _ -> Left "the command line parsed successfully"

-- | Whether a command line asks for the engine's self-check.
checksEngine :: Array String -> Boolean
checksEngine args = case parseOptions args of
  Success CheckEngine -> true
  _ -> false

-- | The text optparse prints for --help.
helpText :: String
helpText = case parseOptions [ "--help" ] of
  Failure failure -> fst (renderFailure failure programName)
  _ -> ""

-- | What optparse prints for a command line it answers itself.
answerTo :: Array String -> String
answerTo args = case parseOptions args of
  Failure failure -> fst (renderFailure failure programName)
  _ -> ""

failsWith :: String -> Either String Options -> Boolean
failsWith text = case _ of
  Left message -> contains (Pattern text) message
  Right _ -> false

defaults :: Options
defaults = { input: "in.png", output: "out.png", kernel: FloydSteinberg, serpentine: false, quantizer: Threshold 128.0, format: Png, gray: false, gamma: GammaOff, background: white, fit: false, tapeName: Nothing }

files :: Array String
files = [ "in.png", "out.png" ]

-- | The ZX Spectrum's screen, with or without a Bayer map's side.
zx :: Maybe Int -> QuantizerChoice
zx bayer = Machine { name: ZxSpectrumScreen, palette: FullPalette, background: Nothing, bayer }

-- | A machine's screen with a palette and a Bayer map's side or none, and
-- | its default background: black (0) for the C64's multicolor screen, the
-- | one with a background, none for the others.
machineOf :: MachineName -> MachinePaletteName -> Maybe Int -> QuantizerChoice
machineOf name palette bayer =
  Machine { name, palette, background: if name == C64MulticolorScreen then Just 0 else Nothing, bayer }

-- | The C64's multicolor screen on a background, by its code.
multicolorOn :: Int -> QuantizerChoice
multicolorOn code = Machine { name: C64MulticolorScreen, palette: FullPalette, background: Just code, bayer: Nothing }

spec :: Spec Unit
spec = describe "Puregrain.Cli.Options (the command-line contract in cli/README.md)" do

  describe "defaults" do
    it "INPUT and OUTPUT alone: Floyd-Steinberg, every row left to right, --threshold 128, a PNG, no --gray, --gamma off" do
      parse files `shouldEqual` Right defaults

  describe "every option" do
    -- Also the round trip between names and constructors: each name the
    -- CLI prints (kernelName) parses back to the same kernel.
    it "--kernel and -k accept every kernel's name" do
      for_ allKernels \k -> do
        parse (files <> [ "--kernel", kernelName k ]) `shouldEqual` Right (defaults { kernel = k })
        parse (files <> [ "-k", kernelName k ]) `shouldEqual` Right (defaults { kernel = k })

    it "--palette accepts every palette's name" do
      for_ allPalettes \p ->
        parse (files <> [ "--palette", paletteName p ]) `shouldEqual` Right (defaults { quantizer = Palette p })

    it "--machine accepts every machine's name" do
      for_ allMachines \m ->
        parse (files <> [ "--machine", machineName m ]) `shouldEqual` Right (defaults { quantizer = machineOf m FullPalette Nothing })

    it "--format accepts every format's name (with the machine its file needs)" do
      for_ allFormats \f -> do
        let machine = if f == Prg || f == Art then C64HiresScreen else if f == Koa then C64MulticolorScreen else if f == Sc2 then Msx1Screen2 else ZxSpectrumScreen
        parse (files <> [ "--machine", machineName machine, "--format", formatName f ])
          `shouldEqual` Right (defaults { quantizer = machineOf machine FullPalette Nothing, format = f })

    it "the documented kernel, palette, machine and format names are exactly the ones in the README" do
      map kernelName allKernels `shouldEqual`
        [ "floyd-steinberg", "atkinson", "jjn", "stucki", "burkes", "sierra-3", "sierra-2", "sierra-lite", "fan", "shiau-fan", "shiau-fan-2", "ostromoukhov", "zhou-fang", "none" ]
      map paletteName allPalettes `shouldEqual` [ "bw", "websafe216", "cga16", "ansi16", "ansi256", "c64", "zx15", "msx1" ]
      map machineName allMachines `shouldEqual` [ "zx-spectrum", "c64-hires", "c64-multicolor", "msx1-screen2" ]
      map formatName allFormats `shouldEqual` [ "png", "scr", "tap", "prg", "art", "koa", "sc2" ]
      map machinePaletteName allMachinePalettes `shouldEqual` [ "full", "normal", "bright" ]

    it "without --format, the output's extension picks the format, in any case" do
      parse [ "in.png", "out.PNG" ] `shouldEqual` Right (defaults { output = "out.PNG" })
      for_ [ Tuple "pic.scr" Scr, Tuple "pic.tap" Tap, Tuple "v1.2/PIC.TAP" Tap, Tuple "C:\\pics\\pic.Scr" Scr ] \(Tuple output format) ->
        parse [ "in.png", output, "--machine", "zx-spectrum" ]
          `shouldEqual` Right (defaults { output = output, quantizer = zx Nothing, format = format })
      for_ [ Tuple "pic.Prg" Prg, Tuple "PIC.ART" Art ] \(Tuple output format) ->
        parse [ "in.png", output, "--machine", "c64-hires" ]
          `shouldEqual` Right (defaults { output = output, quantizer = machineOf C64HiresScreen FullPalette Nothing, format = format })
      for_ [ Tuple "pic.prg" Prg, Tuple "pic.koa" Koa, Tuple "PIC.KLA" Koa, Tuple "pic.Kla" Koa ] \(Tuple output format) ->
        parse [ "in.png", output, "--machine", "c64-multicolor" ]
          `shouldEqual` Right (defaults { output = output, quantizer = multicolorOn 0, format = format })
      for_ [ "pic.sc2", "PIC.SC2" ] \output ->
        parse [ "in.png", output, "--machine", "msx1-screen2" ]
          `shouldEqual` Right (defaults { output = output, quantizer = machineOf Msx1Screen2 FullPalette Nothing, format = Sc2 })

    it "--format wins over the extension: --format png writes a PNG under any name" do
      parse [ "in.png", "out.jpg", "--format", "png" ] `shouldEqual` Right (defaults { output = "out.jpg" })
      parse [ "in.png", "screen.bin", "--machine", "zx-spectrum", "--format", "scr" ]
        `shouldEqual` Right (defaults { output = "screen.bin", quantizer = zx Nothing, format = Scr })
      parse [ "in.png", "pic.tap", "--format", "png" ] `shouldEqual` Right (defaults { output = "pic.tap" })

    it "--format png works with every mode" do
      parse (files <> [ "--format", "png" ]) `shouldEqual` Right defaults
      parse (files <> [ "--levels", "4", "--format", "png" ]) `shouldEqual` Right (defaults { quantizer = Levels 4 })

    it "--machine-palette full, normal or bright, with --machine, and with --bayer" do
      for_ allMachinePalettes \p -> do
        parse (files <> [ "--machine", "zx-spectrum", "--machine-palette", machinePaletteName p ])
          `shouldEqual` Right (defaults { quantizer = machineOf ZxSpectrumScreen p Nothing })
        parse (files <> [ "--machine-palette", machinePaletteName p, "--machine", "zx-spectrum", "--bayer", "8" ])
          `shouldEqual` Right (defaults { kernel = NoDiffusion, quantizer = machineOf ZxSpectrumScreen p (Just 8) })

    it "--machine c64-hires offers only --machine-palette full" do
      parse (files <> [ "--machine", "c64-hires", "--machine-palette", "full" ])
        `shouldEqual` Right (defaults { quantizer = machineOf C64HiresScreen FullPalette Nothing })

    it "--machine works with any kernel and with --gray" do
      for_ allMachines \m ->
        parse (files <> [ "--machine", machineName m, "-k", "atkinson", "--gray" ])
          `shouldEqual` Right (defaults { kernel = Atkinson, quantizer = machineOf m FullPalette Nothing, gray = true })

    it "--machine with --bayer N: ordered dithering inside the cells, pure unless --kernel is given" do
      parse (files <> [ "--machine", "zx-spectrum", "--bayer", "8" ])
        `shouldEqual` Right (defaults { kernel = NoDiffusion, quantizer = zx (Just 8) })
      parse (files <> [ "--bayer", "4", "--machine", "zx-spectrum", "-k", "atkinson", "--format", "scr" ])
        `shouldEqual` Right (defaults { kernel = Atkinson, quantizer = zx (Just 4), format = Scr })
      parse (files <> [ "--machine", "c64-hires", "--bayer", "8" ])
        `shouldEqual` Right (defaults { kernel = NoDiffusion, quantizer = machineOf C64HiresScreen FullPalette (Just 8) })

    it "--threshold takes a number, --levels a whole number" do
      parse (files <> [ "--threshold", "96.5" ]) `shouldEqual` Right (defaults { quantizer = Threshold 96.5 })
      parse (files <> [ "--levels", "4" ]) `shouldEqual` Right (defaults { quantizer = Levels 4 })

    it "--bayer N alone: pure ordered dithering (no kernel) over 2 levels; with --levels L, over L levels" do
      let pure' quantizer = Right (defaults { kernel = NoDiffusion, quantizer = quantizer })
      parse (files <> [ "--bayer", "8", "--levels", "6" ]) `shouldEqual` pure' (Bayer { side: 8, levels: 6 })
      parse (files <> [ "--levels", "6", "--bayer", "8" ]) `shouldEqual` pure' (Bayer { side: 8, levels: 6 })
      for_ [ 2, 4, 8, 16 ] \n ->
        parse (files <> [ "--bayer", show n ]) `shouldEqual` pure' (Bayer { side: n, levels: 2 })

    it "--bayer N with --kernel: combined with that kernel (the hybrid)" do
      for_ [ FloydSteinberg, Atkinson, JarvisJudiceNinke ] \k ->
        parse (files <> [ "--bayer", "4", "-k", kernelName k ])
          `shouldEqual` Right (defaults { kernel = k, quantizer = Bayer { side: 4, levels: 2 } })
      parse (files <> [ "--kernel", "floyd-steinberg", "--levels", "6", "--bayer", "8" ])
        `shouldEqual` Right (defaults { kernel = FloydSteinberg, quantizer = Bayer { side: 8, levels: 6 } })

    it "without --bayer, every mode defaults to Floyd-Steinberg" do
      for_ [ [], [ "--threshold", "100" ], [ "--levels", "4" ], [ "--palette", "bw" ], [ "--machine", "zx-spectrum" ], [ "--machine", "c64-hires" ] ] \extra ->
        map _.kernel (parse (files <> extra)) `shouldEqual` Right FloydSteinberg

    it "--gray turns gray conversion on" do
      parse (files <> [ "--gray" ]) `shouldEqual` Right (defaults { gray = true })

    it "options can come before, between or after the two files" do
      let expected = Right (defaults { kernel = Atkinson, quantizer = Levels 4, gray = true })
      parse [ "--gray", "-k", "atkinson", "in.png", "--levels", "4", "out.png" ] `shouldEqual` expected
      parse [ "in.png", "out.png", "--levels", "4", "--gray", "--kernel", "atkinson" ] `shouldEqual` expected

  describe "rejected command lines" do
    it "more than one of --threshold, --levels, --palette" do
      for_
        [ [ "--threshold", "100", "--levels", "4" ]
        , [ "--levels", "4", "--palette", "bw" ]
        , [ "--palette", "bw", "--threshold", "100" ]
        ]
        \extra -> parse (files <> extra) `shouldSatisfy` isLeft

    it "--levels below 2 or not a whole number, naming the rule" do
      for_ [ "1", "0", "2.5", "many" ] \n ->
        parse (files <> [ "--levels", n ]) `shouldSatisfy` failsWith "levels must be a whole number >= 2"

    it "an unknown kernel or palette, listing the valid names" do
      parse (files <> [ "--kernel", "sierra" ]) `shouldSatisfy` failsWith "use one of: floyd-steinberg, atkinson, jjn"
      parse (files <> [ "--palette", "nes" ]) `shouldSatisfy`
        failsWith "use one of: bw, websafe216, cga16, ansi16, ansi256, c64, zx15, msx1"

    it "--bayer that isn't a power of 2 from 2 to 16, naming the rule" do
      for_ [ "1", "3", "6", "32", "0", "-4", "four" ] \n ->
        parse (files <> [ "--bayer", n ]) `shouldSatisfy` failsWith "bayer must be a power of 2 from 2 to 16"

    it "--bayer with --threshold or --palette, saying why" do
      parse (files <> [ "--bayer", "4", "--threshold", "100" ]) `shouldSatisfy` failsWith "--bayer works over levels"
      parse (files <> [ "--palette", "bw", "--bayer", "4" ]) `shouldSatisfy`
        failsWith "ordered dithering against a palette isn't supported"

    it "--machine with --threshold, --levels or --palette, saying why" do
      for_ allMachines \m -> for_ [ [ "--threshold", "100" ], [ "--levels", "4" ], [ "--palette", "bw" ] ] \extra ->
        parse (files <> [ "--machine", machineName m ] <> extra) `shouldSatisfy` failsWith "the machine defines the colors"

    it "an unknown machine, listing the valid names" do
      parse (files <> [ "--machine", "c64" ]) `shouldSatisfy` failsWith "use one of: zx-spectrum, c64-hires, c64-multicolor, msx1-screen2"

    it "--machine-palette without --machine, saying why, and an unknown one, listing the valid names" do
      parse (files <> [ "--machine-palette", "normal" ]) `shouldSatisfy`
        failsWith "--machine-palette needs --machine: it picks among a machine's colors"
      parse (files <> [ "--machine", "zx-spectrum", "--machine-palette", "pastel" ]) `shouldSatisfy`
        failsWith "use one of: full, normal, bright"

    it "--machine-palette normal or bright with c64-hires, c64-multicolor or msx1-screen2, listing the machine's palettes" do
      for_ [ "c64-hires", "c64-multicolor", "msx1-screen2" ] \m -> for_ [ "normal", "bright" ] \p ->
        parse (files <> [ "--machine", m, "--machine-palette", p ]) `shouldSatisfy`
          failsWith ("--machine-palette " <> p <> " isn't one of " <> m <> "'s palettes; use one of: full")

    it "scr or tap output without --machine zx-spectrum, from --format or the extension, saying why" do
      for_ [ "scr", "tap" ] \format -> for_ [ [], [ "--levels", "4" ], [ "--palette", "zx15" ], [ "--machine", "c64-hires" ], [ "--machine", "c64-multicolor" ], [ "--machine", "msx1-screen2" ] ] \extra -> do
        parse (files <> [ "--format", format ] <> extra) `shouldSatisfy`
          failsWith (format <> " output needs --machine zx-spectrum: the file holds a ZX Spectrum screen")
        parse ([ "in.png", "out." <> format ] <> extra) `shouldSatisfy`
          failsWith (format <> " output needs --machine zx-spectrum: the file holds a ZX Spectrum screen")

    it "prg output without either C64 screen, art without --machine c64-hires, koa without --machine c64-multicolor, from --format or the extension, saying why" do
      for_ [ [], [ "--levels", "4" ], [ "--machine", "zx-spectrum" ], [ "--machine", "msx1-screen2" ] ] \extra -> do
        parse (files <> [ "--format", "prg" ] <> extra) `shouldSatisfy`
          failsWith "prg output needs --machine c64-hires or c64-multicolor: the file holds a C64 screen"
        parse ([ "in.png", "out.prg" ] <> extra) `shouldSatisfy`
          failsWith "prg output needs --machine c64-hires or c64-multicolor: the file holds a C64 screen"
      for_ [ [], [ "--levels", "4" ], [ "--machine", "zx-spectrum" ], [ "--machine", "c64-multicolor" ], [ "--machine", "msx1-screen2" ] ] \extra -> do
        parse (files <> [ "--format", "art" ] <> extra) `shouldSatisfy`
          failsWith "art output needs --machine c64-hires: the file holds a C64 hires screen"
        parse ([ "in.png", "out.art" ] <> extra) `shouldSatisfy`
          failsWith "art output needs --machine c64-hires: the file holds a C64 hires screen"
      for_ [ [], [ "--levels", "4" ], [ "--machine", "zx-spectrum" ], [ "--machine", "c64-hires" ], [ "--machine", "msx1-screen2" ] ] \extra -> do
        parse (files <> [ "--format", "koa" ] <> extra) `shouldSatisfy`
          failsWith "koa output needs --machine c64-multicolor: the file holds a C64 multicolor screen"
        for_ [ "out.koa", "out.kla" ] \output ->
          parse ([ "in.png", output ] <> extra) `shouldSatisfy`
            failsWith "koa output needs --machine c64-multicolor: the file holds a C64 multicolor screen"

    it "sc2 output without --machine msx1-screen2, from --format or the extension, saying why" do
      for_ [ [], [ "--palette", "msx1" ], [ "--machine", "zx-spectrum" ], [ "--machine", "c64-hires" ], [ "--machine", "c64-multicolor" ] ] \extra -> do
        parse (files <> [ "--format", "sc2" ] <> extra) `shouldSatisfy`
          failsWith "sc2 output needs --machine msx1-screen2: the file holds an MSX1 SCREEN 2"
        parse ([ "in.png", "out.sc2" ] <> extra) `shouldSatisfy`
          failsWith "sc2 output needs --machine msx1-screen2: the file holds an MSX1 SCREEN 2"

    it "an output whose extension names no format, without --format, with advice" do
      for_ [ "out.jpg", "out.pgn", "out", "out.", ".png", "v1.2/out" ] \output ->
        parse [ "in.png", output ] `shouldSatisfy`
          failsWith ("can't tell the output format from \"" <> output <> "\": name it .png, .scr, .tap, .prg, .art, .koa, .kla or .sc2, or give --format png, scr, tap, prg, art, koa or sc2")

    it "an unknown format, listing the valid names" do
      parse (files <> [ "--format", "gif" ]) `shouldSatisfy` failsWith "use one of: png, scr, tap, prg, art, koa, sc2"

    it "a threshold that isn't a number" do
      parse (files <> [ "--threshold", "half" ]) `shouldSatisfy` isLeft

    it "missing files, an extra file, an unknown option" do
      parse [] `shouldSatisfy` failsWith "Missing"
      parse [ "in.png" ] `shouldSatisfy` failsWith "Missing"
      parse [ "in.png", "out.png", "extra.png" ] `shouldSatisfy` isLeft
      parse (files <> [ "--bogus" ]) `shouldSatisfy` isLeft

  describe "--machine-background" do
    it "takes each C64 color's name, and its code, with --machine c64-multicolor" do
      for_ (Array.mapWithIndex Tuple (backgroundNames C64MulticolorScreen)) \(Tuple code name) -> do
        parse (files <> [ "--machine", "c64-multicolor", "--machine-background", name ]) `shouldEqual` Right (defaults { quantizer = multicolorOn code })
        parse (files <> [ "--machine-background", show code, "--machine", "c64-multicolor" ]) `shouldEqual` Right (defaults { quantizer = multicolorOn code })

    it "the documented names are exactly the ones in the README, by code, black the default; the other screens have none" do
      backgroundNames C64MulticolorScreen `shouldEqual`
        [ "black", "white", "red", "cyan", "purple", "green", "blue", "yellow", "orange", "brown", "light-red", "dark-grey", "grey", "light-green", "light-blue", "light-grey" ]
      parse (files <> [ "--machine", "c64-multicolor" ]) `shouldEqual` Right (defaults { quantizer = multicolorOn 0 })
      for_ [ ZxSpectrumScreen, C64HiresScreen, Msx1Screen2 ] \m -> backgroundNames m `shouldEqual` []

    it "works with --bayer, any kernel, --gray, --gamma and either C64 file" do
      parse (files <> [ "--machine", "c64-multicolor", "--machine-background", "blue", "--bayer", "2" ])
        `shouldEqual` Right (defaults { kernel = NoDiffusion, quantizer = Machine { name: C64MulticolorScreen, palette: FullPalette, background: Just 6, bayer: Just 2 } })
      parse [ "in.png", "out.kla", "--machine", "c64-multicolor", "--machine-background", "11", "-k", "atkinson", "--gray", "--gamma", "srgb" ]
        `shouldEqual` Right (defaults { output = "out.kla", kernel = Atkinson, quantizer = multicolorOn 11, format = Koa, gray = true, gamma = GammaSrgb })

    it "is rejected without --machine, and with a screen that has no background, saying why" do
      parse (files <> [ "--machine-background", "blue" ]) `shouldSatisfy`
        failsWith "--machine-background needs --machine c64-multicolor: it sets the background of a machine's screen"
      for_ [ "zx-spectrum", "c64-hires", "msx1-screen2" ] \m ->
        parse (files <> [ "--machine", m, "--machine-background", "black" ]) `shouldSatisfy`
          failsWith ("--machine-background works only with --machine c64-multicolor: " <> m <> "'s screen has no background of its own")

    it "rejects an unknown name or code, listing the names with their codes" do
      for_ [ "gray", "Blue", "16", "-1", "06", "lightblue", "" ] \color ->
        parse (files <> [ "--machine", "c64-multicolor", "--machine-background", color ]) `shouldSatisfy`
          failsWith ("unknown machine background \"" <> color <> "\" for c64-multicolor; use a color's name or code: black (0), white (1), red (2), cyan (3), purple (4), green (5), blue (6), yellow (7), orange (8), brown (9), light-red (10), dark-grey (11), grey (12), light-green (13), light-blue (14), light-grey (15)")

    it "is named in the report line when it isn't black" do
      describeQuantizer (multicolorOn 0) `shouldEqual` "c64-multicolor"
      describeQuantizer (Machine { name: C64MulticolorScreen, palette: FullPalette, background: Just 14, bayer: Just 4 }) `shouldEqual` "c64-multicolor on light-blue, Bayer 4x4"

    it "is in the help, with the names and their codes" do
      helpText `shouldSatisfy` contains (Pattern "--machine-background COLOR")
      helpText `shouldSatisfy` contains (Pattern "light-grey (15)")

  describe "--background" do
    it "takes six hex digits in any case, white by default, with every mode" do
      parse (files <> [ "--background", "2a5AC8" ]) `shouldEqual` Right (defaults { background = { r: 42, g: 90, b: 200 } })
      parse (files <> [ "--background", "000000", "--palette", "cga16" ]) `shouldEqual` Right (defaults { quantizer = Palette Cga16, background = { r: 0, g: 0, b: 0 } })
      parse (files <> [ "--machine", "zx-spectrum", "--background", "FFFFFF" ]) `shouldEqual` Right (defaults { quantizer = zx Nothing })
      backgroundHex white `shouldEqual` "ffffff"
      backgroundHex { r: 0, g: 5, b: 16 } `shouldEqual` "000510"

    it "rejects a color with a #, advising to drop it (unquoted, a shell takes it for a comment)" do
      parse (files <> [ "--background", "#2a5ac8" ]) `shouldSatisfy` failsWith "write the background without its #: --background 2a5ac8"

    it "rejects anything but six hex digits" do
      for_ [ "", "fff", "12345", "1234567", "zzzzzz", "12 456", "+12345", "-12345", "white", "0x1234" ] \color ->
        parse (files <> [ "--background", color ]) `shouldSatisfy`
          failsWith ("the background must be six hex digits, RRGGBB (ffffff is white), got \"" <> color <> "\"")

    it "is in the help" do
      helpText `shouldSatisfy` contains (Pattern "--background RRGGBB")

  describe "--fit" do
    it "fits to a machine's screen, with every machine and its files" do
      for_ allMachines \m ->
        parse (files <> [ "--machine", machineName m, "--fit" ]) `shouldEqual` Right (defaults { quantizer = machineOf m FullPalette Nothing, fit = true })
      parse [ "in.png", "out.scr", "--fit", "--machine", "zx-spectrum", "--background", "000000" ]
        `shouldEqual` Right (defaults { output = "out.scr", quantizer = zx Nothing, format = Scr, background = { r: 0, g: 0, b: 0 }, fit = true })

    it "is rejected without --machine, saying why" do
      for_ [ [], [ "--levels", "4" ], [ "--palette", "cga16" ], [ "--bayer", "4" ] ] \extra ->
        parse (files <> extra <> [ "--fit" ]) `shouldSatisfy` failsWith "--fit needs --machine: it fits the picture to a machine's screen"

    it "is in the help" do
      helpText `shouldSatisfy` contains (Pattern "--fit")

  describe "--tape-name" do
    it "names a tape, from its extension or --format tap, with names of 1 to 10 printable ASCII characters" do
      parse [ "in.png", "out.tap", "--machine", "zx-spectrum", "--tape-name", "acme" ]
        `shouldEqual` Right (defaults { output = "out.tap", quantizer = zx Nothing, format = Tap, tapeName = Just "acme" })
      for_ [ "a", "SUNSET 84", "~!@#$%^&*(", " x ", "-x", "0123456789" ] \name ->
        map _.tapeName (parse [ "in.png", "out", "--format", "tap", "--machine", "zx-spectrum", "--tape-name", name ]) `shouldEqual` Right (Just name)

    it "rejects an empty name, one longer than 10, and characters other than printable ASCII, saying why" do
      let tape extra = parse ([ "in.png", "out.tap", "--machine", "zx-spectrum", "--tape-name" ] <> extra)
      tape [ "" ] `shouldSatisfy` failsWith "a tape name needs at least one character"
      tape [ "abcdefghijk" ] `shouldSatisfy` failsWith "a tape name has at most 10 characters, \"abcdefghijk\" has 11"
      tape [ "schön" ] `shouldSatisfy` failsWith "a tape name may hold only printable ASCII characters (codes 32 to 126)"
      tape [ "tab\there" ] `shouldSatisfy` failsWith "a tape name may hold only printable ASCII characters"

    it "is rejected for any output but a tape, saying why" do
      for_ [ [ "out.png" ], [ "out.scr" ], [ "out.tap", "--format", "scr" ] ] \out ->
        parse ([ "in.png" ] <> out <> [ "--machine", "zx-spectrum", "--tape-name", "acme" ])
          `shouldSatisfy` failsWith "--tape-name needs a tape: a .tap output, or --format tap; only a tape has a name"

    it "is in the help, with the default" do
      helpText `shouldSatisfy` contains (Pattern "--tape-name")
      helpText `shouldSatisfy` contains (Pattern "puregrain when nothing is left")

  describe "--serpentine" do
    it "turns serpentine scanning on, with every kernel but none" do
      for_ (Array.filter (_ /= NoDiffusion) allKernels) \k ->
        parse (files <> [ "--serpentine", "-k", kernelName k ]) `shouldEqual` Right (defaults { kernel = k, serpentine = true })

    it "works with every mode that diffuses error: the default kernel, --bayer with --kernel, --machine, --gray, --gamma" do
      for_
        [ [ "--threshold", "100" ], [ "--levels", "4" ], [ "--palette", "cga16" ], [ "--bayer", "4", "-k", "atkinson" ]
        , [ "--machine", "zx-spectrum" ], [ "--machine", "c64-hires", "--bayer", "2", "-k", "floyd-steinberg" ], [ "--gray" ], [ "--gamma", "srgb" ]
        ]
        \mode -> map _.serpentine (parse (files <> mode <> [ "--serpentine" ])) `shouldEqual` Right true

    it "is rejected without error diffusion, saying why: --kernel none, or --bayer without --kernel" do
      parse (files <> [ "--serpentine", "--kernel", "none" ])
        `shouldSatisfy` failsWith "--serpentine needs error diffusion: with --kernel none, no error is passed on"
      parse (files <> [ "--machine", "c64-hires", "--kernel", "none", "--serpentine" ])
        `shouldSatisfy` failsWith "--serpentine needs error diffusion: with --kernel none"
      for_ [ [ "--bayer", "4" ], [ "--bayer", "8", "--levels", "4" ], [ "--machine", "zx-spectrum", "--bayer", "2" ] ] \mode ->
        parse (files <> mode <> [ "--serpentine" ])
          `shouldSatisfy` failsWith "--serpentine needs error diffusion: --bayer alone passes no error on, so the rows' direction changes nothing; add --kernel NAME for the hybrid"

    it "is in the help" do
      helpText `shouldSatisfy` contains (Pattern "--serpentine")

  describe "--kernel zhou-fang" do
    it "works with every mode without --bayer: the threshold, levels, palettes, machines, --gray, --gamma, --serpentine" do
      for_
        [ [ "--threshold", "100" ], [ "--levels", "4" ], [ "--palette", "cga16" ], [ "--machine", "zx-spectrum" ], [ "--machine", "c64-hires" ]
        , [ "--gray" ], [ "--gamma", "srgb" ], [ "--serpentine" ]
        ]
        \mode -> map _.kernel (parse (files <> [ "--kernel", "zhou-fang" ] <> mode)) `shouldEqual` Right ZhouFang

    it "is rejected with --bayer, over levels or in a machine's cells, saying why" do
      for_ [ [ "--bayer", "4" ], [ "--bayer", "8", "--levels", "4" ], [ "--machine", "zx-spectrum", "--bayer", "2" ], [ "--machine", "c64-hires", "--bayer", "4", "--serpentine" ] ] \mode ->
        parse (files <> mode <> [ "--kernel", "zhou-fang" ])
          `shouldSatisfy` failsWith "--kernel zhou-fang can't be combined with --bayer: the Bayer map sets the threshold already, so Zhou-Fang's noise would be ignored; --kernel ostromoukhov gives the hybrid with weights by tone"

    it "leaves every other kernel with --bayer as it was" do
      for_ (Array.filter (_ /= ZhouFang) allKernels) \k ->
        map _.kernel (parse (files <> [ "--bayer", "4", "--kernel", kernelName k ])) `shouldEqual` Right k

  describe "--gamma" do
    it "takes each gamma's name, and 1.0 and 1 for off" do
      for_ allGammas \g -> parse (files <> [ "--gamma", gammaName g ]) `shouldEqual` Right (defaults { gamma = g })
      map gammaName allGammas `shouldEqual` [ "off", "1.2", "1.5", "1.8", "srgb" ]
      parse (files <> [ "--gamma", "1.0" ]) `shouldEqual` Right defaults
      parse (files <> [ "--gamma", "1" ]) `shouldEqual` Right defaults

    it "works with every mode, --gray included" do
      for_ [ [ "--threshold", "100" ], [ "--levels", "4" ], [ "--palette", "cga16" ], [ "--bayer", "4" ], [ "--machine", "zx-spectrum" ], [ "--machine", "c64-hires", "--bayer", "2" ], [ "--gray" ] ] \mode ->
        map _.gamma (parse (files <> mode <> [ "--gamma", "srgb" ])) `shouldEqual` Right GammaSrgb

    it "rejects another value, listing the five names" do
      parse (files <> [ "--gamma", "2.2" ]) `shouldSatisfy` failsWith "use one of: off, 1.2, 1.5, 1.8, srgb"

    it "is in the help, with off as the default, also 1.0" do
      helpText `shouldSatisfy` contains (Pattern "--gamma NAME")
      helpText `shouldSatisfy` contains (Pattern "off (the default, also 1.0)")

  describe "--check-engine" do
    it "asks for the engine's self-check, alone" do
      checksEngine [ "--check-engine" ] `shouldEqual` true

    it "doesn't combine with a dithering's arguments" do
      checksEngine [ "--check-engine", "in.png", "out.png" ] `shouldEqual` false
      parse [ "--check-engine", "in.png", "out.png" ] `shouldSatisfy` isLeft

    it "is in the help" do
      helpText `shouldSatisfy` contains (Pattern "--check-engine")

  describe "the command's name" do
    it "is puregrain, as users type it, in the help's header and in --version" do
      programName `shouldEqual` "puregrain"
      helpText `shouldSatisfy` contains (Pattern "puregrain - error-diffusion and ordered dithering of PNG images")

  describe "--version" do
    it "prints the CLI's name and version" do
      answerTo [ "--version" ] `shouldEqual` ("puregrain " <> version)

    it "is the library's version, from the root spago.yaml" do
      -- spago runs the tests from the workspace's root.
      yaml <- liftEffect (readTextFile UTF8 "spago.yaml")
      Array.mapMaybe (stripPrefix (Pattern "    version: ")) (split (Pattern "\n") yaml) `shouldEqual` [ version ]

    it "is in the help" do
      helpText `shouldSatisfy` contains (Pattern "--version")

  describe "exit codes (the README's table)" do
    it "--help exits with 0" do
      case exitCodeOf [ "--help" ] of
        Right code -> code `shouldEqual` ExitCode.Success
        Left why -> fail why

    it "--version exits with 0" do
      case exitCodeOf [ "--version" ] of
        Right code -> code `shouldEqual` ExitCode.Success
        Left why -> fail why

    it "a rejected command line exits with 1" do
      for_ [ [], files <> [ "--levels", "1" ], files <> [ "--bogus" ], files <> [ "--bayer", "4", "--palette", "bw" ], files <> [ "--machine", "zx-spectrum", "--levels", "4" ], files <> [ "--format", "scr" ], [ "in.png", "out.jpg" ], files <> [ "--machine-palette", "normal" ], files <> [ "--gamma", "2.2" ], [ "--check-engine", "in.png", "out.png" ] ] \args ->
        case exitCodeOf args of
          Right code -> code `shouldEqual` ExitCode.Error
          Left why -> fail why
