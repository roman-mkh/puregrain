-- | What the C64 specs share: the colors written out, grids, and a .prg's
-- | bytes and BASIC listing, read independently of the library.
module Test.Puregrain.C64Util where

import Prelude

import Data.Array as Array
import Data.Char (fromCharCode)
import Data.Either (Either(..))
import Data.Foldable (any, sum)
import Data.Int (fromString, toNumber)
import Data.Maybe (fromMaybe, isJust, maybe)
import Data.String (Pattern(..), contains, joinWith, split, stripPrefix, takeWhile)
import Data.String.CodeUnits as CodeUnits
import Data.String.CodePoints (codePointFromChar)
import Data.Traversable (traverse)
import Puregrain.Dither (DitherParams, defaults, withGamma, withKernel)
import Puregrain.Gamma (Gamma)
import Puregrain.Kernel (Kernel)
import Puregrain.Pixel (RGB(..))

-- | The 16 colors by code, written out independently of the preset:
-- | Colodore's values, as in VICE's data/C64/colodore.vpl.
colodore :: Array RGB
colodore = map hex
  [ 0x000000, 0xFFFFFF, 0x96282E, 0x5BD6CE, 0x9F2DAD, 0x41B936, 0x2724C4, 0xEFF347
  , 0x9F4815, 0x5E3500, 0xDA5F66, 0x474747, 0x787878, 0x91FF84, 0x6864FF, 0xAEAEAE
  ]
  where
  hex n = RGB { r: toNumber (n / 65536), g: toNumber ((n / 256) `mod` 256), b: toNumber (n `mod` 256) }

expectedColor :: Int -> RGB
expectedColor code = fromMaybe (RGB { r: -1.0, g: -1.0, b: -1.0 }) (Array.index colodore code)

luma :: RGB -> Number
luma (RGB p) = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b

-- | The squared distance between two colors, written out here.
distance :: RGB -> RGB -> Number
distance (RGB a) (RGB b) = sum (map (\d -> d * d) [ a.r - b.r, a.g - b.g, a.b - b.b ])

-- | A width × height grid from a function of the position (x, y).
grid :: forall a. Int -> Int -> (Int -> Int -> a) -> Array (Array a)
grid width height f = map (\y -> map (\x -> f x y) (Array.range 0 (width - 1))) (Array.range 0 (height - 1))

-- | The bytes other than `usual`, with their offsets: a short answer to
-- | compare, and a readable failure.
unusual :: Int -> Array Int -> Array { offset :: Int, value :: Int }
unusual usual bytes = Array.filter (\b -> b.value /= usual) (Array.mapWithIndex (\offset value -> { offset, value }) bytes)

-- | The bytes of a .prg that load from the address `from` up to `to`
-- | (exclusive): the file loads at 2049, after its two-byte load address.
region :: Int -> Int -> Array Int -> Array Int
region from to = Array.slice (from - 2049 + 2) (to - 2049 + 2)

-- | The byte a .prg loads at `address`, or 0 past its end.
loadedAt :: Array Int -> Int -> Int
loadedAt bytes address = fromMaybe 0 (Array.index bytes (address - 2049 + 2))

-- | The BASIC keywords the viewers use, with their one-byte tokens
-- | (C64-Wiki: BASIC token), written out independently of the library.
keywords :: Array { name :: String, token :: Int }
keywords =
  [ { name: "PEEK", token: 0xC2 }, { name: "POKE", token: 0x97 }, { name: "AND", token: 0xAF }
  , { name: "OR", token: 0xB0 }, { name: "GET", token: 0xA1 }, { name: "IF", token: 0x8B }
  , { name: "THEN", token: 0xA7 }, { name: "=", token: 0xB2 }, { name: "SYS", token: 0x9E }
  ]

-- | Lists the BASIC program of a .prg as LIST would, read independently of
-- | `toHiresPrg` and `toMulticolorPrg`: from 2049, line by line through
-- | each line's link, which must point just past the line's 0. `Left` for a wrong link, an unknown
-- | token, or a keyword stored as plain letters, which the C64 wouldn't
-- | run (the viewers quote nothing, so no keyword is meant as text).
listing :: Array Int -> Either String (Array String)
listing bytes = go 2049 []
  where
  go address lines =
    let
      link = loadedAt bytes address + 256 * loadedAt bytes (address + 1)
      number = loadedAt bytes (address + 2) + 256 * loadedAt bytes (address + 3)
      text = Array.takeWhile (_ /= 0) (Array.drop (address + 4 - 2049 + 2) bytes)
      next = address + 4 + Array.length text + 1
    in
      if link == 0 then Right lines
      else if link /= next then Left ("line " <> show number <> " links to " <> show link <> ", not to " <> show next)
      else do
        line <- detokenize text
        go link (Array.snoc lines (show number <> " " <> line))
  detokenize text = do
    parts <- traverse part text
    let plain = joinWith "" (map (\b -> if b >= 128 then "_" else character b) text)
    if any (\k -> contains (Pattern k.name) plain) keywords then Left ("a keyword stored as plain letters: " <> plain)
    else Right (joinWith "" parts)
  part b =
    if b >= 128 then maybe (Left ("unknown token " <> show b)) (Right <<< _.name) (Array.find (\k -> k.token == b) keywords)
    else Right (character b)
  character b = maybe "?" CodeUnits.singleton (fromCharCode b)

-- | The number that line `number` of the listing pokes into `address`:
-- | the number after `POKE address,`.
pokedAt :: Int -> Int -> Array Int -> Either String Int
pokedAt number address bytes = do
  lines <- listing bytes
  line <- maybe (Left ("no line " <> show number)) Right (Array.find (isJust <<< stripPrefix (Pattern (show number <> " "))) lines)
  after <- maybe (Left ("no POKE " <> show address <> " in " <> line)) Right (Array.index (split (Pattern ("POKE " <> show address <> ",")) line) 1)
  maybe (Left ("no number after POKE " <> show address <> ", in " <> line)) Right (fromString (takeWhile (\c -> c >= codePointFromChar '0' && c <= codePointFromChar '9') after))

-- | A gamma and a kernel, the two settings these specs vary.
paramsIn :: Gamma -> Kernel -> DitherParams
paramsIn gamma kernel = defaults # withKernel kernel # withGamma gamma
