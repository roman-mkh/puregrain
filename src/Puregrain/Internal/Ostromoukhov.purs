-- | Ostromoukhov's variable-coefficient error diffusion (SIGGRAPH 2001):
-- | its table, and the table by tone built from it. Internal: may change
-- | without notice; `Puregrain.Dither.ostromoukhov` is the public value.
-- |
-- | The table is the author's C sample's, `varcoeffED.c`, "version 1
-- | (August 2001), as described in the article"
-- | (http://www.iro.umontreal.ca/~ostrom/varcoeffED/varcoeffED.tar), which
-- | libdither uses too; it differs from the paper's Appendix I on rows
-- | 23–71, and looks better there (docs/weights-by-tone/ostromoukhov.md).
module Puregrain.Internal.Ostromoukhov
  ( coefficients
  , neighbours
  , ostromoukhovWeights
  ) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..))
import Data.Int (toNumber)
import Partial.Unsafe (unsafeCrashWith, unsafePartial)
import Puregrain.Internal.WeightsByTone (WeightsByTone, fromRows)

-- | The three neighbours, as the paper names them: right (its d10),
-- | down-left (d-11) and down (d01), in the order of each row below.
neighbours :: Array { dx :: Int, dy :: Int }
neighbours = [ { dx: 1, dy: 0 }, { dx: -1, dy: 1 }, { dx: 0, dy: 1 } ]

-- | The table as the C sample prints it, levels 0 to 127: right,
-- | down-left, down, and their sum, which divides them. Levels 128 to 255
-- | are these mirrored (level i uses the row of 255 − i), as the paper
-- | says and the C sample's other 128 rows are.
coefficients :: Array (Array Int)
coefficients =
  [ [  13,   0,   5,  18 ]  --   0
  , [  13,   0,   5,  18 ]  --   1
  , [  21,   0,  10,  31 ]  --   2
  , [   7,   0,   4,  11 ]  --   3
  , [   8,   0,   5,  13 ]  --   4
  , [  47,   3,  28,  78 ]  --   5
  , [  23,   3,  13,  39 ]  --   6
  , [  15,   3,   8,  26 ]  --   7
  , [  22,   6,  11,  39 ]  --   8
  , [  43,  15,  20,  78 ]  --   9
  , [   7,   3,   3,  13 ]  --  10
  , [ 501, 224, 211, 936 ]  --  11
  , [ 249, 116, 103, 468 ]  --  12
  , [ 165,  80,  67, 312 ]  --  13
  , [ 123,  62,  49, 234 ]  --  14
  , [ 489, 256, 191, 936 ]  --  15
  , [  81,  44,  31, 156 ]  --  16
  , [ 483, 272, 181, 936 ]  --  17
  , [  60,  35,  22, 117 ]  --  18
  , [  53,  32,  19, 104 ]  --  19
  , [ 237, 148,  83, 468 ]  --  20
  , [ 471, 304, 161, 936 ]  --  21
  , [   3,   2,   1,   6 ]  --  22
  , [ 459, 304, 161, 924 ]  --  23
  , [  38,  25,  14,  77 ]  --  24
  , [ 453, 296, 175, 924 ]  --  25
  , [ 225, 146,  91, 462 ]  --  26
  , [ 149,  96,  63, 308 ]  --  27
  , [ 111,  71,  49, 231 ]  --  28
  , [  63,  40,  29, 132 ]  --  29
  , [  73,  46,  35, 154 ]  --  30
  , [ 435, 272, 217, 924 ]  --  31
  , [ 108,  67,  56, 231 ]  --  32
  , [  13,   8,   7,  28 ]  --  33
  , [ 213, 130, 119, 462 ]  --  34
  , [ 423, 256, 245, 924 ]  --  35
  , [   5,   3,   3,  11 ]  --  36
  , [ 281, 173, 162, 616 ]  --  37
  , [ 141,  89,  78, 308 ]  --  38
  , [ 283, 183, 150, 616 ]  --  39
  , [  71,  47,  36, 154 ]  --  40
  , [ 285, 193, 138, 616 ]  --  41
  , [  13,   9,   6,  28 ]  --  42
  , [  41,  29,  18,  88 ]  --  43
  , [  36,  26,  15,  77 ]  --  44
  , [ 289, 213, 114, 616 ]  --  45
  , [ 145, 109,  54, 308 ]  --  46
  , [ 291, 223, 102, 616 ]  --  47
  , [  73,  57,  24, 154 ]  --  48
  , [ 293, 233,  90, 616 ]  --  49
  , [  21,  17,   6,  44 ]  --  50
  , [ 295, 243,  78, 616 ]  --  51
  , [  37,  31,   9,  77 ]  --  52
  , [  27,  23,   6,  56 ]  --  53
  , [ 149, 129,  30, 308 ]  --  54
  , [ 299, 263,  54, 616 ]  --  55
  , [  75,  67,  12, 154 ]  --  56
  , [  43,  39,   6,  88 ]  --  57
  , [ 151, 139,  18, 308 ]  --  58
  , [ 303, 283,  30, 616 ]  --  59
  , [  38,  36,   3,  77 ]  --  60
  , [ 305, 293,  18, 616 ]  --  61
  , [ 153, 149,   6, 308 ]  --  62
  , [ 307, 303,   6, 616 ]  --  63
  , [   1,   1,   0,   2 ]  --  64
  , [ 101, 105,   2, 208 ]  --  65
  , [  49,  53,   2, 104 ]  --  66
  , [  95, 107,   6, 208 ]  --  67
  , [  23,  27,   2,  52 ]  --  68
  , [  89, 109,  10, 208 ]  --  69
  , [  43,  55,   6, 104 ]  --  70
  , [  83, 111,  14, 208 ]  --  71
  , [   5,   7,   1,  13 ]  --  72
  , [ 172, 181,  37, 390 ]  --  73
  , [  97,  76,  22, 195 ]  --  74
  , [  72,  41,  17, 130 ]  --  75
  , [ 119,  47,  29, 195 ]  --  76
  , [   4,   1,   1,   6 ]  --  77
  , [   4,   1,   1,   6 ]  --  78
  , [   4,   1,   1,   6 ]  --  79
  , [   4,   1,   1,   6 ]  --  80
  , [   4,   1,   1,   6 ]  --  81
  , [   4,   1,   1,   6 ]  --  82
  , [   4,   1,   1,   6 ]  --  83
  , [   4,   1,   1,   6 ]  --  84
  , [   4,   1,   1,   6 ]  --  85
  , [  65,  18,  17, 100 ]  --  86
  , [  95,  29,  26, 150 ]  --  87
  , [ 185,  62,  53, 300 ]  --  88
  , [  30,  11,   9,  50 ]  --  89
  , [  35,  14,  11,  60 ]  --  90
  , [  85,  37,  28, 150 ]  --  91
  , [  55,  26,  19, 100 ]  --  92
  , [  80,  41,  29, 150 ]  --  93
  , [ 155,  86,  59, 300 ]  --  94
  , [   5,   3,   2,  10 ]  --  95
  , [   5,   3,   2,  10 ]  --  96
  , [   5,   3,   2,  10 ]  --  97
  , [   5,   3,   2,  10 ]  --  98
  , [   5,   3,   2,  10 ]  --  99
  , [   5,   3,   2,  10 ]  -- 100
  , [   5,   3,   2,  10 ]  -- 101
  , [   5,   3,   2,  10 ]  -- 102
  , [   5,   3,   2,  10 ]  -- 103
  , [   5,   3,   2,  10 ]  -- 104
  , [   5,   3,   2,  10 ]  -- 105
  , [   5,   3,   2,  10 ]  -- 106
  , [   5,   3,   2,  10 ]  -- 107
  , [ 305, 176, 119, 600 ]  -- 108
  , [ 155,  86,  59, 300 ]  -- 109
  , [ 105,  56,  39, 200 ]  -- 110
  , [  80,  41,  29, 150 ]  -- 111
  , [  65,  32,  23, 120 ]  -- 112
  , [  55,  26,  19, 100 ]  -- 113
  , [ 335, 152, 113, 600 ]  -- 114
  , [  85,  37,  28, 150 ]  -- 115
  , [ 115,  48,  37, 200 ]  -- 116
  , [  35,  14,  11,  60 ]  -- 117
  , [ 355, 136, 109, 600 ]  -- 118
  , [  30,  11,   9,  50 ]  -- 119
  , [ 365, 128, 107, 600 ]  -- 120
  , [ 185,  62,  53, 300 ]  -- 121
  , [  25,   8,   7,  40 ]  -- 122
  , [  95,  29,  26, 150 ]  -- 123
  , [ 385, 112, 103, 600 ]  -- 124
  , [  65,  18,  17, 100 ]  -- 125
  , [ 395, 104, 101, 600 ]  -- 126
  , [   4,   1,   1,   6 ]  -- 127
  ]

-- | The table by tone: each row divided by its sum, and mirrored to 256
-- | rows. Built when called, once per run by the drivers, not when the
-- | module loads.
ostromoukhovWeights :: Unit -> WeightsByTone
ostromoukhovWeights _ =
  case fromRows neighbours (half <> Array.reverse half) of
    Right table -> table
    Left problem -> unsafeCrashWith ("Puregrain.Internal.Ostromoukhov: the table is broken - " <> problem)
  where
  half = map weights coefficients
  weights row =
    let
      at i = toNumber (unsafePartial (Array.unsafeIndex row i))
      sum = at 3
    in
      [ at 0 / sum, at 1 / sum, at 2 / sum ]
