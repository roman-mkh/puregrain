module Test.Puregrain.Web.MessageSpec (spec) where

import Prelude

import Control.Monad.Except (runExcept)
import Data.Either (Either(..), isLeft)
import Data.Maybe (Maybe(..))
import Effect.Class (liftEffect)
import Foreign (unsafeToForeign)
import Puregrain (RGB(..))
import Puregrain.Web.Message (Reply(..), Request(..), checkMessage, doneMessage, engineMessage, errorEventMessage, errorMessage, jobMessage, progressMessage, readJob, readReply, readRequest)
import Puregrain.Web.Pixels (byteArray, bytesOf, newPixels, readRow, writeRgbRow)
import Puregrain.Web.Settings (Colors(..), GammaName(..), KernelName(..), MachineName(..), Target(..), chooseBayer, chooseColors, chooseGamma, chooseKernel, chooseSerpentine, chooseTarget, initial)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)
import Web.Worker.Types (unwrap)

spec :: Spec Unit
spec = describe "Puregrain.Web.Message" do
  it "reads back a job as the page sends it" do
    pixels <- liftEffect (newPixels (3 * 1 * 4))
    liftEffect (writeRgbRow pixels 3 0 [ RGB { r: 1.0, g: 2.0, b: 3.0 }, RGB { r: 4.0, g: 5.0, b: 6.0 }, RGB { r: 7.0, g: 8.0, b: 9.0 } ])
    let settings = chooseSerpentine true (chooseKernel Atkinson (chooseGamma GammaSrgb (chooseBayer (Just 4) (chooseColors (Levels 6) initial))))
    case runExcept (readJob (unsafeToForeign (unwrap (jobMessage { settings, width: 3, height: 1, pixels, tapeName: "photo" })))) of
      Left errors -> fail (show errors)
      Right job -> do
        job.settings `shouldEqual` settings
        { width: job.width, height: job.height, tapeName: job.tapeName } `shouldEqual` { width: 3, height: 1, tapeName: "photo" }
        row <- liftEffect (readRow job.pixels 3 0)
        row `shouldEqual` [ RGB { r: 1.0, g: 2.0, b: 3.0 }, RGB { r: 4.0, g: 5.0, b: 6.0 }, RGB { r: 7.0, g: 8.0, b: 9.0 } ]

  it "rejects a job with a missing field, settings the page wouldn't send, or pixels that aren't bytes" do
    pixels <- liftEffect (newPixels 4)
    let good = unwrap (jobMessage { settings: chooseColors (Levels 6) initial, width: 1, height: 1, pixels, tapeName: "photo" })
    -- (A job has no Show instance: its pixels are a typed array.)
    isLeft (runExcept (readJob (unsafeToForeign { settings: good.settings, width: 1, pixels }))) `shouldEqual` true
    isLeft (runExcept (readJob (unsafeToForeign (good { settings = good.settings { bayer = 3 } })))) `shouldEqual` true
    isLeft (runExcept (readJob (unsafeToForeign (good { settings = good.settings { gamma = "2.2" } })))) `shouldEqual` true
    isLeft (runExcept (readJob (unsafeToForeign (good { settings = good.settings { serpentine = true } })))) `shouldEqual` true
    isLeft (runExcept (readJob (unsafeToForeign { settings: good.settings, width: 1, height: 1, pixels: [ 1, 2, 3, 4 ], tapeName: "photo" }))) `shouldEqual` true

  it "reads back a machine's settings" do
    pixels <- liftEffect (newPixels 4)
    let settings = chooseBayer (Just 8) (chooseTarget (Machine ZxSpectrumScreen) initial)
    case runExcept (readJob (unsafeToForeign (unwrap (jobMessage { settings, width: 1, height: 1, pixels, tapeName: "photo" })))) of
      Left errors -> fail (show errors)
      Right job -> job.settings `shouldEqual` settings

  it "reads the page's request for the engine check, a job without a kind, and rejects another kind" do
    case runExcept (readRequest (unsafeToForeign (unwrap checkMessage))) of
      Right CheckEngine -> pure unit
      _ -> fail "expected the engine check"
    pixels <- liftEffect (newPixels 4)
    case runExcept (readRequest (unsafeToForeign (unwrap (jobMessage { settings: chooseColors (Levels 6) initial, width: 1, height: 1, pixels, tapeName: "photo" })))) of
      Right (DitherJob job) -> { width: job.width, tapeName: job.tapeName } `shouldEqual` { width: 1, tapeName: "photo" }
      _ -> fail "expected a job"
    case runExcept (readRequest (unsafeToForeign { kind: "chat" })) of
      Left _ -> pure unit
      Right _ -> fail "expected an unknown kind of request to be rejected"

  it "reads back the worker's progress, result and errors, and rejects an unknown reply" do
    pixels <- liftEffect (newPixels 4)
    case runExcept (readReply (unsafeToForeign (unwrap (progressMessage { done: 3, total: 10 })))) of
      Right (Progress p) -> p `shouldEqual` { done: 3, total: 10 }
      _ -> fail "expected progress"
    bytes <- liftEffect (bytesOf [ 0, 1, 254, 255 ])
    case runExcept (readReply (unsafeToForeign (unwrap (doneMessage { pixels, files: [ { format: "scr", bytes } ] })))) of
      Right (Done result) -> case result.files of
        [ file ] -> do
          file.format `shouldEqual` "scr"
          got <- liftEffect (byteArray file.bytes)
          got `shouldEqual` [ 0, 1, 254, 255 ]
        _ -> fail "expected one file"
      _ -> fail "expected the result"
    case runExcept (readReply (unsafeToForeign { kind: "done", pixels, files: [ { format: "scr", bytes: [ 0, 1 ] } ] })) of
      Left _ -> pure unit
      Right _ -> fail "expected a file that isn't bytes to be rejected"
    case runExcept (readReply (unsafeToForeign (unwrap (errorMessage "it broke")))) of
      Right (Failure reason) -> reason `shouldEqual` "it broke"
      _ -> fail "expected an error"
    case runExcept (readReply (unsafeToForeign { kind: "chat" })) of
      Left _ -> pure unit
      Right _ -> fail "expected an unknown reply to be rejected"
    case runExcept (readReply (unsafeToForeign (unwrap (engineMessage { passed: false, problems: [ "gammaSrgb, back: the results differ" ] })))) of
      Right (Engine r) -> r `shouldEqual` { passed: false, problems: [ "gammaSrgb, back: the results differ" ] }
      _ -> fail "expected the engine check's answer"
    case runExcept (readReply (unsafeToForeign { kind: "engine", passed: true, problems: [ 1 ] })) of
      Left _ -> pure unit
      Right _ -> fail "expected problems that aren't sentences to be rejected"

  -- A worker's error event (v2.10): its message, or a sentence of our own
  -- when it has none, as an event for a script that couldn't load.
  it "reads what a worker's error event says, or says the worker stopped" do
    errorEventMessage (unsafeToForeign { message: "Uncaught RangeError: Array buffer allocation failed" })
      `shouldEqual` "Uncaught RangeError: Array buffer allocation failed"
    map errorEventMessage [ unsafeToForeign { message: "" }, unsafeToForeign {}, unsafeToForeign { message: 3 } ]
      `shouldEqual` [ "the worker stopped with an error", "the worker stopped with an error", "the worker stopped with an error" ]
