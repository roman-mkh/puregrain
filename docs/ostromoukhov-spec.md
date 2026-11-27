# Spec: Ostromoukhov's variable-coefficient error diffusion

A working document (begun 2026-11-26, on the branch `ostromoukhov`), the
specification for Ostromoukhov's error diffusion in the library, the CLI
and the web UI. It's written so that anyone can implement it from here.
After the merge it's deleted: what lasts moves to the reference docs,
`CLAUDE.md` or `TODO.md`, and the spec stays in git history.

Read first: `CLAUDE.md` (the project's decisions and conventions, in
particular "`DitherParams`" and "Serpentine scanning") and
`CONTRIBUTING.md` (branches, checks, versions, releases).

**Status:** design settled (2026-11-27 and 28): the [agreed](#agreed)
points, the [designs](#designs) P1–P6 and every [open decision](#open-decisions).
Next is the [plan](#plan-draft), phase 0. A second entry for the lab's
"Weights by tone" group is still to be discussed. No code yet; the
method has been tried only in scratch JavaScript, whose results are
[below](#measured-so-far).

## The method

Victor Ostromoukhov, "A Simple and Efficient Error-Diffusion Algorithm",
SIGGRAPH 2001. Floyd–Steinberg's scheme with three changes:

- **Three neighbours instead of four:** right (`dx 1, dy 0`), down-left
  (`dx −1, dy 1`) and down (`dx 0, dy 1`); the paper's N10, N−11 and N01,
  in that order in its table. Chosen "to reduce the number of dimensions
  for the optimization … as well as to increase the algorithm's execution
  speed. Two coefficients would be even better; unfortunately, we did not
  find satisfactory solutions".
- **The weights depend on the pixel's input value:** one set of three per
  input level, 256 sets, optimized on large uniform patches "of constant
  input intensity" for a blue-noise-like spectrum. Symmetric: the set for
  level i is the set for 255 − i, so the paper prints 0–127.
- **A serpentine path:** "we use a serpentine processing path".

The paper on extensions: "Extension of the proposed algorithm to color
(separate color channels) and to multiple-level output are analogous to
that of the Floyd-Steinberg E-D algorithm", and it "may be combined with
the threshold modulation" of Eschbach and Knox.

## Agreed

With the user, 2026-11-26.

- **The row is chosen by the original pixel,** as it came in, not by the
  corrected value (the pixel plus incoming error). The paper doesn't say
  it in words; the author's C code does
  (`distribute_error(x, y, diff, dir, input)` with
  `input = input_image->data[…]`, while the threshold sees
  `corrected_level = input + carry_line_0[x]`), and so does libdither.
  It also follows from the tuning: in a uniform patch only the original
  value is constant. In `Puregrain.Internal.Step.step` that's `pixel`.
- **The index: rounded and clamped to 0–255.** `Data.Int.round` is total
  (NaN and infinities give 0), so the lookup can't fail.
- **The table is stored as the source prints it,** 128 rows of integers,
  so it can be checked against the source by eye and by script. The full
  256 rows of weights (each integer divided by its row's sum, the rows
  mirrored) are built once per run, where the drivers read the settings
  (`compileParams`), and dropped with the run: the user's idea. The
  divisions are correctly rounded IEEE operations, so the weights are
  the same on every engine.
- **The table: the author's C sample, not the paper's Appendix I**
  (2026-11-27). The two differ on rows 23–71 (and their mirrors); where
  that shows, around grays 26–34, the paper's puts the dots in rows and
  the C table scatters them ([measured](#the-papers-table-against-the-c-table)).
  The user, on `patches-2levels-paper-vs-c.png`: at gray 34 the paper's
  table "has a V-shaped artifact", the C table doesn't, the other patches
  look alike, and "C table looks better". Cited as the author's own code,
  published with the paper ("version 1 (August 2001), as described in the
  article"); libdither uses the same table. The docs mention the
  paper's version and where it differs.
- **Serpentine, forced** (2026-11-27): Ostromoukhov always scans
  serpentine, set in `compileParams`, whatever `withScan` says: a raster
  Ostromoukhov isn't the published method, and no table is tuned for it.
  Since [P6](#p6-weights-by-tone-a-general-internal-type) (2026-11-28),
  the rule covers every table by tone. In the CLI, `--serpentine` with Ostromoukhov changes nothing and is
  accepted, not rejected (it describes what happens anyway); the report
  line always names serpentine for Ostromoukhov.
- **Tones that aren't whole numbers: rounded** to the nearest row
  (2026-11-27; the user agreed that a ramp would settle it, and it did:
  [no steps](#tones-that-arent-whole-numbers)). With `--gamma off` and
  whole-number input every tone is whole anyway: under `evenRamp N`
  the position is (N − 1)(V − lo), whole for a whole V (for 3 levels,
  2V − 255 above 127.5). Fractions come from a gamma's light, levels of
  one's own and the cells' share.
- **Machine cells: allowed** (2026-11-27), as every kernel is; the cells'
  tone is defined (P5). Bayer stays the recommendation there.
- **No exact error sum** (2026-11-27). The author's C computes the third
  part as the error minus the other two, so the three always add up to
  the error exactly; with a weight per offset (P3) that can't be
  expressed. Each part is `weight * err`, the weight `i / sum`: both
  operations are correctly rounded in IEEE 754, which every JavaScript
  engine follows, and the order of the additions is fixed by our code,
  so the results are the same on every engine; the parts' sum may differ
  from the error in the last bit, as with the fixed kernels.
- **No public way to set the tone** for one's own quantizer (2026-11-27):
  out of scope until a user asks; adding it later breaks nothing.
- **A measurement script in the repository,** `scripts/measure-ostromoukhov.mjs`
  (2026-11-27, phase 4), from the scratch spectra script; why it's
  needed is written in the script itself (the user's wish): the docs'
  observations reproducible, as `scripts/measure-gamma.mjs` makes the
  gamma's.
- **No special case for input 0.** The author's C writes black to the
  file wherever the input is 0, even when the threshold chose white, after
  diffusing the error of white: the file and the error then disagree. It
  isn't in the paper, and there's no matching rule for 255. Here input 0
  is like every other value: row 0, the same threshold, and the file shows
  the threshold's decision.

## Designs

Proposed by Claude (2026-11-26 and 27), agreed by the user on
2026-11-27, P1 to P5 alike, and P4's names on the same day; P6, the
user's idea, on 2026-11-28.

### P1. Per channel, the same table

Each channel looks up its own row by its own value ("separate color
channels"): an RGB pixel (200, 30, 128) uses three rows. That keeps the
scalarED property that one RGB pass equals three gray passes
(`QuantizeSpec`). So a weight is no longer one `Number` per offset, but a
value of the pixel type, one weight per channel.

### P2. Under a gamma, nothing extra

Rows are converted to light before `step`, so `pixel` there is light on
the 0–255 scale, and that is the right index: error diffusion keeps the
average in the space it measures error in, so an input of light L gives
L / 255 white dots, and row i was tuned for the pattern with i / 255
white dots. Under `srgb`, a stored 128 is light 55 and gives 21.6% white
dots, the pattern row 55 is tuned for; the stored 128 would pick the 50%
row. With `off`, light is the stored value: the paper exactly. Reasoned,
not measured.

### P3. Weights as functions of the tone

The offsets' positions stay data; only the weight becomes a function:

```purescript
-- Puregrain.Internal.Kernel
type CompiledOffset a =
  { dx :: Int
  , dy :: Int
  , weightFor :: a -> a   -- the tone -> one weight per channel
  }

type CompiledKernel a =
  { currentOffsets :: Array (CompiledOffset a)
  , futureLayers :: Array (Array (CompiledOffset a))
  , maxDepth :: Int
  }

-- today's kernels: the same weight for every tone and channel, built once
fixed :: forall a. Semiring a => Scalable a => Offset -> CompiledOffset a
fixed { dx, dy, weight } = { dx, dy, weightFor: const (scale weight one) }

-- weights by tone (P6): the offset's own column of 256 weights, looked up per channel
byTone :: forall a. MapChannels a => Int -> Int -> Array Number -> CompiledOffset a
byTone dx dy column = { dx, dy, weightFor: mapChannels (entry column) }

-- Puregrain.Internal.Step, in place of enqueueWeighted
enqueueWeighted tone err offset fifo = enqueue fifo (offset.weightFor tone * err)
```

- **The shape is fixed by construction:** one list of offsets, so a tone
  can't change where the error goes, only how much. The two variants
  first discussed both lose something: a kernel per tone (`a -> CompiledKernel`)
  keeps one `Number` per offset, so it fits gray only, and its equal shape
  is a convention that breaks silently (`Array.zipWith` cuts to the
  shorter array; rows 0–4 and 64 have a zero weight, so a kernel built by
  dropping zeros would already lose a queue). One lookup per pixel giving
  a ready row of weights saves lookups only for gray: for RGB, three rows
  would have to be regrouped into three pixels of weights, a new class and
  more allocation.
- **Fixed kernels give the same bits as today:** `scale w one` is
  (w, w, w), and `w * e` per channel is the same floating-point
  multiplication as `scale w e`. To confirm on the 23 CLI configurations.
- `Row` and `State` only gain the type variable; `CompiledParams` becomes
  `CompiledParams a`; `step` needs `Ring a` only (the multiplication is
  `Semiring`'s; `RGB`'s honest `mul`, so far unused by diffusion, gets its
  use). `StepSpec` and `RowSpec` follow the type change.
- **Not a sum type** (`Const a | ByTone (a -> a)`): `Const w` and
  `ByTone (const w)` would be two ways to say the same thing, which every
  user of the type must handle; and the [micro-benchmark](#measured-so-far)
  shows no speed to gain.
- **Not `a -> a -> a`** (the tone and the error, giving the neighbour's
  part): the error was only a factor, so it's outside. Diffusion that isn't
  linear in the error (TODO.md, "Calmer error diffusion in cells") would
  need it, but nothing does now.
- **The name `weightFor`:** it returns the weights for a tone, and the
  code and docs already say "weight". Rejected: `weight` (the public
  `Offset.weight` is a `Number`), `coefficientFor` (the paper's term, not
  ours), `share` (fit only while it returned the error's part).

### P4. The public API

```purescript
-- new in Puregrain.Dither (and the facade), opaque like Scan
data Diffusion
fixedKernel   :: Kernel -> Diffusion
ostromoukhov  :: Diffusion
withDiffusion :: Diffusion -> DitherParams -> DitherParams
withKernel    :: Kernel -> DitherParams -> DitherParams   -- kept: withDiffusion (fixedKernel k)

-- one constraint more
ditherImageBy
  :: forall a. Ring a => Scalable a => MapChannels a => ColorChannels a
  => DitherParams -> Quantize a -> Array (Array a) -> Array (Array a)
-- ditherRowsBy alike; initDitheringBy gains Ring, Scalable and MapChannels
```

- **What each name is for:** `DitherParams` holds one field for how the
  error is spread, a `Kernel` today; Ostromoukhov isn't one, so the field
  becomes a `Diffusion`, either a fixed kernel or weights by tone
  ([P6](#p6-weights-by-tone-a-general-internal-type)), of which
  Ostromoukhov's table is the one published value.
  `fixedKernel` and `ostromoukhov` make the two kinds, `withDiffusion`
  sets the field, and `withKernel` stays as the shorthand. A client maps
  each of its names (the CLI's `--kernel`, the lab's menu) to one
  `Diffusion` value and calls one setter.
- **A description, compiled later:** `fixedKernel` only wraps the kernel
  (inside, `data Diffusion = FixedKernel Kernel | ByTone WeightsByTone`,
  and `ostromoukhov = ByTone ostromoukhovTable`); it computes nothing. `Diffusion` and `DitherParams` have no pixel type,
  and `weightFor :: a -> a` needs one, so the weights become functions
  where the drivers compile the params and `a` is known, as `Kernel`
  becomes `CompiledKernel` today:

  ```purescript
  -- Puregrain.Internal.Params (sketch)
  compileDiffusion
    :: forall a. Semiring a => Scalable a => MapChannels a
    => Diffusion -> CompiledKernel a
  compileDiffusion = case _ of
    FixedKernel k -> compileKernel (map fixed (offsets k))        -- each weight: const (scale w one)
    ByTone t      -> compileKernel (map (\o -> byTone o.dx o.dy o.column) (columns t))
  ```
- **Rejected shape:** no shared type, `withVariableWeights ::
  VariableWeights -> DitherParams -> DitherParams` next to an unchanged
  `withKernel`, both setting the field. It mirrors the lab's grouping,
  but every client would branch between the two setters.
- `withDiffusion ostromoukhov`, not TODO.md's argument-less
  `withOstromoukhov`: every setter takes a value (the rule set with
  `withScan`). `withKernel` and `withDiffusion` set the same field, so the
  last of them wins, as for every setter.
- **Ostromoukhov isn't a `Kernel`:** `offsets` couldn't read it back, and
  the plain drivers, which take a `Kernel`, would need the new constraint
  too. The CLI may still name it `--kernel ostromoukhov`
  ([open](#open-decisions)).
- **What breaks, and why:** `DitherParams` has no pixel type, so whether
  Ostromoukhov is chosen is known only at run time, while instances are
  chosen at compile time: every driver that takes `DitherParams` must hold
  `MapChannels a` for the case it's chosen. Code generic in `a` that calls a
  `…By` driver stops compiling until it adds the constraint, and a custom
  pixel type needs a `MapChannels` instance. `initDitheringBy` also gains
  `Ring` and `Scalable` (so far only `ditherRow` needed them), since the
  compiled kernel now depends on the pixel type.
- **What doesn't:** callers with `Number`, `RGB` or `RGBA` (the CLI and
  the lab among them); the plain drivers and the `…With` twins (a `Kernel`
  only, compiled with `fixed`); `ditherCellsBy` and `ditherBandsBy`
  (always `RGB`).
- **Rejected:** `ColorChannels` in place of `MapChannels` (it skips alpha,
  whose error needs weights too); `MapChannels` as a superclass of
  `ColorChannels` (as breaking); drivers of Ostromoukhov's own (not
  breaking, but they undo `DitherParams`'s one driver per shape); a
  `DitherParams a` (breaks more).
- So a breaking change: **0.4.0**.

### P5. The tone comes from the quantizer

The user, 2026-11-27: "your proposal with 'tone' looks quite good".

**The problem.** A row of the table is tuned for one pattern: a flat area
where a given share of the dots are white. With black and white the
value says which pattern comes out (64 gives 25% white dots: row 64).
With more levels it doesn't: under `--levels 3` (0, 127.5, 255) a flat
64 lies halfway between 0 and 127.5 and comes out as 50% dots of 127.5
on 0, but its value picks row 64, tuned for 25% (in the paper's table
11/10/0, nothing straight down). The fitting row is the **position**
between the two levels around the value,
t = (V − lo) / (hi − lo) × 255: here 128. With 2 levels at 0 and 255,
t = V, the paper exactly (a `--threshold` or a Bayer map keeps the
average, so it changes nothing). [Measured](#several-levels-by-value-or-by-position):
by position, every pattern is the black-and-white one dot for dot; by
value, the tones survive but the arrangement is untuned, from equal to
clearly worse (vertical stripes at 3 levels and 64).

The mechanics don't change: the error is computed as usual (step 4 of the
loop: error = corrected − written), and only the row the table is asked
for differs. The row is still chosen from the original value V (agreed
above); t uses the levels around V, not around the corrected value.

**The design.** Only the quantizer knows the levels. `Quantize` is
opaque, so it can carry one more function without breaking anyone:

```purescript
-- Puregrain.Internal.Quantize
newtype Quantize a = Quantize (Conversion a -> CompiledQuantize a)

type CompiledQuantize a =
  { decide :: Context -> a -> a   -- what it does today
  , tone   :: Context -> a -> a   -- the original pixel -> its position, per channel, 0..255
  }
```

| Quantizer | `tone` |
| --- | --- |
| `threshold`, 2 levels at 0 and 255 | the value itself, the paper exactly |
| `nearestLevel`, `ordered` | the position between the two levels around the value, in light |
| `perChannel` | each channel's own tone, the same way it lifts `decide` |
| `nearestColor` (palettes) | the value itself: a palette's colors have no order |
| custom `quantize`, `quantizeWith`, `quantizeInLight` | the value itself, the default |
| machine cells (`CellQuantizer`) | the share along the cell's two colors, the same in every channel; needs the `Context` for the cell |

- **A default, so nobody implements it:** users build quantizers only
  through the constructors, and the three for custom quantizers fill in
  the plain value, the paper's own index. No `Maybe`, no failure at run
  time. Ostromoukhov reads `tone` in `step`; fixed kernels ignore it.
- **Under a gamma, in light:** the levels are converted to light already
  (the quantizer gets the `Conversion` once per run), and `pixel` is light
  in `step` (P2), so the position is a share of light, as the dots are.
- **At a level, no jump:** the position is 0 from the interval above and
  255 from the one below, and the table is symmetric, so both give the
  same row.
- **Not `toLight`,** though alike in shape (a map per channel, `a -> a`):
  `toLight` maps the whole range by one curve, the same for every
  quantizer, and can be undone; `tone` maps each interval between levels
  onto 0..255, depends on the levels, and can't be undone. With 2 levels
  at 0 and 255 it's the identity. Names kept apart.

**Why the concept is needed:**

1. It's a fact about the output, not a tuning knob: a flat area V between
   two levels comes out as a mix with the share (V − lo) / (hi − lo) of
   hi, since diffusion keeps the average. A property of V and the levels
   together: only the quantizer can compute it.
2. It's what the table is indexed by: the paper tuned row g for the
   pattern whose "mean distance between black pixels" belongs to that
   intensity (its assumption A1), the share. With black and white the
   share equals the value, so the paper never had to tell them apart.
3. It reproduces the paper's tuned patterns exactly, for every level
   count ([measured](#several-levels-by-value-or-by-position)).
4. It is the paper's "multiple-level output … analogous to that of the
   Floyd-Steinberg E-D algorithm": Floyd–Steinberg with several levels is
   black and white inside each interval.
5. Other methods could use it (Zhou–Fang's threshold modulation,
   tone-dependent error diffusion), but today only Ostromoukhov does, so
   it stays internal.

**Rejected:**

- **Type classes** (the user's question, 2026-11-27: a capability of the
  quantizer, required when the kernel needs it). A class chooses by type,
  and every quantizer is a value of the one type `Quantize a`; it can't
  ask whether a value has levels. Each quantizer would need a type of its
  own, and `perChannel` and the drivers would have to accept them all.
- **Phantom types** (the check at compile time:
  `Quantize (cap :: Capability) a`, `Diffusion Positional`, a class
  `Satisfies need cap` on the drivers): possible in PureScript, but
  `DitherParams` and `Quantize` would gain type parameters (every
  signature naming them breaks, and the setters change the params' type);
  the CLI and the lab choose kernel and quantizer at run time, so they'd
  need wrappers or a branch per combination, the check back at run time;
  and with the plain value as the default there's nothing to forbid.
  Error messages like "No type class instance was found for `Satisfies
  Positional Plain`" would be the users' only gain. The project decided
  the same way before: no marker class for the cells' candidates, a
  distance as a function, not a class.
- **`ostromoukhov` taking the levels itself:** given twice, they can
  disagree; they'd need converting under a gamma; no palettes, no cells.
- **A parameter choosing value or position** (the user's idea,
  2026-11-27: one the default, the other for advanced use): by value is
  better only where the paper's table itself is weak
  ([measured](#several-levels-by-value-or-by-position)), and the remedy
  there is the table; a parameter doubles the test matrix and needs a
  constructor, a CLI option, the lab's menu and docs; and it can come
  later without breaking anyone, since `Quantize` is opaque. The scratch
  scripts compare both for experiments.

### P6. Weights by tone, a general internal type

The user's idea (2026-11-28, as "WeightsByToneKernel"): Ostromoukhov
isn't a case of its own, but one table of a general kind, a fixed shape
with weights by tone, so that nothing in the engine knows its name.

```purescript
-- Puregrain.Internal.WeightsByTone (sketch)
newtype WeightsByTone = WeightsByTone
  (Array { dx :: Int, dy :: Int, column :: Array Number })   -- per offset, its 256 weights by tone

data Diffusion = FixedKernel Kernel | ByTone WeightsByTone    -- Puregrain.Internal.Params
ostromoukhov = ByTone ostromoukhovTable                      -- the C table, as data
```

- **Why:**
  - the engine for weights by tone can be checked against the reference
    with *random* tables, as `DiffusionMechanicsSpec` checks random
    kernels (CLAUDE.md: random kernels caught real bugs that Floyd–Steinberg,
    Atkinson and JJN didn't), not on one table only;
  - a second entry in the lab's "Weights by tone" group is data, not code
    (Zhou–Fang's table has the same three neighbours; its threshold
    modulation would be the quantizer's part, so a table alone gives half
    of that method);
  - `compileDiffusion` has one case per kind, not per method.
- **Internal** (start closed): publicly only `ostromoukhov :: Diffusion`.
  A public builder would be a contract (the shape's checks as
  `fromOffsets` makes them, 256 weights per offset, finite weights, docs);
  opening it later is compatible, closing it isn't.
- **One column per offset, not rows:** N lookup tables of 256 weights,
  one per offset (Ostromoukhov: 3), not one table of rows of N; each
  offset's `weightFor` looks up its own column, per channel. The shape is
  fixed by construction, as in P3: no `zipWith` between rows and offsets
  can cut one off silently. The printed table is in rows: its integers
  become columns once, when the value is built, checked to have one
  weight per offset in every row. Dividing by the sums and mirroring the
  128 rows are Ostromoukhov's own steps, so the generic type needs no
  symmetry; the 256 rows are built per run, not at module load (agreed
  above). The cost: N lookups per channel instead of one row's, about
  28 ns per gray pixel more against about 1,900 ns
  ([measured](#speed)).
- **The scan:** serpentine for every table by tone, forced in
  `compileParams` (`ByTone _ -> serpentine`): Ostromoukhov, Zhou–Fang and
  structure-aware diffusion were all tuned on serpentine scans. A table
  tuned for raster could carry its scan later, an internal change; not
  before it's needed, since a scan isn't a property of a kernel (the
  user, phase 0 of serpentine).
- **Not further:** a fixed kernel is a table whose rows are all equal, so
  `Diffusion` could be `WeightsByTone` alone. Rejected: fixed kernels would
  pay a lookup per channel, offset and pixel, and build a weight pixel
  each time, where `const` shares one value; and the public `Kernel` and
  its `offsets` would lose their plain meaning. Two cases cost nothing.
- **The name:** `WeightsByTone`, as the lab's group, with the constructor
  `ByTone`; "Kernel" in the name would suggest the public `Kernel`, which
  it isn't.

## Open decisions

1. **Which table:** settled (2026-11-27), the author's C sample; see
   [Agreed](#agreed).
2. **The tone with more than two levels:** settled (2026-11-27), see
   [P5](#p5-the-tone-comes-from-the-quantizer). For palettes, the plain
   value per channel, marked in the docs as our own extension: no source
   covers color or palettes (libdither and dithr are gray only; dithr
   refuses RGB).
3. **Names:** settled (2026-11-27).
   - Library: `Diffusion`, `fixedKernel`, `ostromoukhov`, `withDiffusion`,
     and `withKernel` kept ([P4](#p4-the-public-api)); `fixedKernel` in
     place of the first draft's `byKernel`, which read less well.
     `Diffusion` over `Method`: every choice is a kind of error diffusion.
   - CLI: `--kernel ostromoukhov`: users see one more kernel, whatever the
     library's model.
   - Lab: a group of its own in the kernel's menu, **"Weights by tone"**,
     after "Like Floyd-Steinberg" and "Like Jarvis-Judice-Ninke", with one
     entry, "Ostromoukhov" (the user's idea, as "dynamic kernel"; the name
     Claude's, over "Variable weights", which doesn't say what they vary
     with, and "dynamic", which suggests change over time). Another entry
     is to be discussed.
4. **The scan:** settled (2026-11-27), see [Agreed](#agreed): forced.
5. **Tones that aren't whole numbers:** settled (2026-11-27) by
   [measurement](#tones-that-arent-whole-numbers), see [Agreed](#agreed):
   rounded.

## Research

### Variants with other neighbours

| Method | Neighbours | Notes |
| --- | --- | --- |
| Eschbach 1993, input-dependent weights | not checked | two weight sets, highlights and shadows against the rest |
| Ostromoukhov 2001 | 3 | the method here |
| Zhou–Fang 2003, threshold modulation | the same 3 (libdither) | another table, and a randomly modulated threshold (`rand_scale` in libdither) |
| Jodoin–Ostromoukhov 2002, midtones | the same 3 | reuses the sets for 0–96, new ones for 96–127, and a threshold array |
| Li–Allebach, tone-dependent (TDED) | Floyd–Steinberg's 4 | 4 weights per tone, and tone-dependent thresholds; Monga–Evans's color version trains filters per color plane, with input-dependent shapes ("four non-zero terms … variable locations") |
| Chang–Alain–Ostromoukhov 2009, structure-aware | 3 and 12 | blends Zhou–Fang's 3-weight filters with a 12-weight Gaussian one, by local frequency; needs image analysis |

A level-dependent shape fits [P3](#p3-weights-as-functions-of-the-tone)
as a fixed union of positions with zero weights.

### The two tables

Both are symmetric, each row's three integers sum to its stated divisor,
and each is an exact linear interpolation between 15 key levels (found by
script, 2026-11-25). Rows as right / down-left / down:

- **The paper's Appendix I:** 0 = 13/0/5, 1 = 13/0/5, 2 = 21/0/10,
  3 = 7/0/4, 4 = 8/0/5, 10 = 7/3/3, 22 = 3/2/1, **32 = 20/10/19**,
  **64 = 11/10/0**, 72 = 5/7/1, 77 = 4/1/1, 85 = 4/1/1, 95 = 5/3/2,
  107 = 5/3/2, 127 = 4/1/1.
- **The author's C sample** ("version 1 (August 2001), as described in
  the article"; libdither's table is the same on all 128 rows): the same
  key levels, except **36 = 5/3/3** in place of 32 and **64 = 1/1/0**.

So they differ on rows 23–71, by up to 0.145 in one weight (row 32: the
paper 20/10/19, the C code 108/67/56). Rows 0–4 and 64 have a zero
weight in both. The linearity gives a test: a typo in any row between key
levels breaks it. How they compare: [measured](#the-papers-table-against-the-c-table).

In floating point, 30 rows' weights don't sum to exactly 1 (as Stucki's
don't, by −1.1e-16): negligible, and the same on every engine.

### The author's C code

- Serpentine: even rows left to right (`TEST_EVEN(y)` gives `TO_RIGHT`;
  the comment on the other branch says "even lines", wrongly), as
  `withScan serpentine` does.
- Threshold 127.5, `<=` giving black.
- `double` arithmetic; each part computed as `i_r * diff / i_sum`, and the
  third as `diff − (term_r + term_dl)`, so the three parts sum to the error
  exactly. Ours would be `weight * err` with the weight divided once, which
  rounds differently, by an ulp; error isn't conserved exactly by our
  fixed kernels either.
- The sample: `input.pgm` (216 × 216) and `output.pgm` (512 × 512, the
  input scaled up by nearest neighbour). A comparison with ours would be a
  sanity check, not exact: the rounding above and the black-at-0 rule can
  each flip a pixel, and a flip spreads.

### Other implementations

libdither (C) and dithr (Rust) apply it to gray only.

## Measured so far

All in scratch JavaScript, not in the library. The scripts, the two
tables as text and the pictures are in `samples/ostromoukhov/`
(gitignored; `scripts/README.md` there says how to run them).

### Speed

Micro-benchmarks in hand-written JavaScript shaped like compiled
PureScript (curried calls through dictionaries, an RGB record per
operation), 1M pixels, the median of 15.

- **The lookups** (gray, 2026-11-25): one lookup of a ready row 17.0 ns per
  pixel, three lookups through curried functions 45.5 ns, fixed weights
  through the same interface 23.5 ns. About 28 ns more against about
  1,900 ns for a gray Floyd–Steinberg pixel, roughly 1.5%, and Ostromoukhov
  has 3 queues to Floyd–Steinberg's 4.
- **The weight's shape for fixed kernels** (RGB, Floyd–Steinberg's 4
  weights, 2026-11-26, two runs): today's `scale w err` 63.4 and 69.2 ns per
  pixel, `weightFor` as a function 67.3 and 73.3, a sum type 65.2 and 72.2.
  Against about 4,600 ns for a whole RGB pixel at 1024², under 0.1%.

The real check is the benchmark suite with fixed kernels against
`master`'s build, interleaved (`--builds samples/output-master,output`).

### The scratch engine

`scripts/ostro-levels.mjs` dithers per channel with serpentine scanning,
the row chosen from the original value as in the author's C code. Its
Floyd–Steinberg (serpentine, `--levels 5`) equals the CLI's output byte
for byte: 0 of 262,144 pixels differ on the gray composite (`--gray`), 0 of
829,440 on the sample picture in color (2026-11-27). So its Ostromoukhov
results can be trusted as far as its table and index go.

### Several levels: by value or by position

- **Flat patches, 3 levels against 2** (2026-11-26, `scripts/levels.mjs`,
  the paper's table, 256 × 64): 3 levels at v with rows by position are
  identical, dot for dot, to black and white at 2v (v = 10, 32, 64, 100):
  between two levels, error diffusion is the black-and-white case scaled
  down. With rows by value they differ, with the same share of dots
  (25.0% against 25.1%): the tone survives, the arrangement doesn't. At
  64, by value makes vertical stripes, by position the checkerboard the
  paper gives for 128.
- **Pictures at 5 levels** (2026-11-27, `scripts/ostro-levels.mjs`): the
  gray and color composites and the sample picture, gray and color, by
  value, by position and Floyd–Steinberg (`*-levels5-*.png`, enlarged
  crops `compare-*.png`). In the photo the three are hard to tell apart
  (the user: "all slightly different, but all are good"): a photo's tones
  change every few pixels, so no pattern has room to form, and 5 levels
  give each pattern a quarter of black and white's contrast. On the gray
  ramp, by value puts the first and last dots of each band in rows and
  grids, by position scatters them.
- **Spectra of flat patches** (2026-11-27, `scripts/spectra.mjs`), judged
  by the paper's criteria (its assumption A1 and the cost of its step 1:
  no energy at low frequencies, radial symmetry). Every gray from 1 to
  254, a 320² patch, measured on its inner 256²:
  - *low*: the share of the pattern's power below half its principal
    frequency, √(minority share) cycles per pixel: clumps, worms, lines.
    Lower is better.
  - *direction*: the variance of the power around each ring divided by
    its mean squared, averaged, in dB; one random pattern gives about
    0 dB, peaks (stripes, lattices) more. It can't tell a fine, even
    lattice from a flaw, so it's read with the pictures only.

  | Method (the paper's table) | low, median | low, 90% of levels below |
  | --- | ---: | ---: |
  | Floyd–Steinberg, 2 levels | 1.20% | 3.51% |
  | Ostromoukhov, 2 levels | 0.98% | 2.62% |
  | Ostromoukhov, 5 levels, by value | 1.37% | 2.81% |
  | Ostromoukhov, 5 levels, by position | 0.98% | 2.62% (as 2 levels) |

  Gray by gray at 5 levels, by value has more low-frequency power (by
  over 0.5 points) at 42 levels, less at 20; with the C table 38 and 20.
  At the paper's key levels, Floyd–Steinberg's direction is 8.5 dB at 1,
  6.5 at 4 and 8.9 at 64, Ostromoukhov's 2.2, 1.2 and 2.3; at 85 both
  are lattices (15.6 and 16.2 dB). The low measure even favours
  Floyd–Steinberg at 64 (0.57% against 1.87%), where the eye clearly
  favours Ostromoukhov: the numbers are a guide, the pictures decide.
- **The paper's test cases, by eye** (`patches-2levels-fs-vs-ostro.png`,
  Floyd–Steinberg left, Ostromoukhov right; grays 4, 64, 85, 245 and a
  highlight ramp from 255 to 215): at 64 Floyd–Steinberg's lattice shifts
  in waves, Ostromoukhov's dots are even; at 4, 245 and on the ramp
  Floyd–Steinberg lines its dots up in rows and diagonals, Ostromoukhov
  scatters them; at 85 both make a lattice. So the method's advantage
  shows in black and white, in flat areas and slow ramps.
- **By value against by position, by eye**
  (`patches-5levels-value-vs-position.png`, by value left; grays 17, 78,
  136, 149 and a ramp from 64 to 84): by value makes vertical worms at 78;
  by position makes horizontal rows at 136 (position 34) and waves at 149
  (position 86). Both are spots where the paper's table itself is weak:
  86 is next to 85, where the method keeps a lattice in black and white
  too, and 34 is in the rows where the two tables differ. With the C
  table (`patches-ctable-5levels-value-vs-position.png`), 136 is calm by
  position; 149's waves stay.

### The paper's table against the C table

2026-11-27, `scripts/spectra.mjs` and `scripts/patches-tables.mjs`, 2
levels, on the 98 grays whose rows differ (23–71 and 184–232):

- *low* doesn't tell them apart: medians 0.75% and 0.76%, no gray
  differing by over 0.5 points.
- *direction* does, at a few grays, all in the C table's favour: 34 (and
  221) 8.3 → 1.6 dB, 28 4.2 → 1.4, 26 4.7 → 2.1, 29 3.2 → 1.6; none the
  other way by over 3 dB.
- By eye (`patches-2levels-paper-vs-c.png`, the paper left; grays 28, 34,
  48, 64): at 34 the paper's table puts the dots in horizontal rows, the
  C table scatters them; 28 slightly so; 48 and 64 alike (64's rows,
  11/10/0 and 1/1/0, are nearly equal: 0.524/0.476/0 against 0.5/0.5/0).

So the two tables differ visibly only around 26–34, where the paper's key
level 32 (20/10/19) stands and the C code's 36 (5/3/3), and there the C
table is better. Which version is the later correction, the sources don't
say.

### Tones that aren't whole numbers

2026-11-27, `scripts/ramps-rounding.mjs`: slow horizontal ramps, 1024 ×
96, 2 levels, the C table, with the row rounded and with the weights
interpolated between the two rows around the tone
(`ramp-round-vs-interpolate-*.png`, rounding above). Neighbouring rows
differ by at most 0.074 in a weight (rows 72–77, between the key levels
72 and 77), so the ramp from 56 to 96 (about 25 pixels per whole tone)
crosses the largest changes; the others are 0–16 and 16–48. No seam
shows where the rounded row changes, in the whole strips or enlarged 3×
(`ramp-round-vs-interpolate-56-96-crop-3x.png`), and the two strips
look alike in character.

## Plan (draft)

Each phase ends with `npm run check:clean` and, where output could change,
the 23 CLI configurations compared with `master` byte for byte.

0. **The refactoring, fixed kernels only:** `CompiledOffset a` with
   `weightFor`, `CompiledKernel a`, `CompiledParams a`; and the `tone` in
   `CompiledQuantize` (P5), computed by every constructor but read by
   nobody yet, with its own specs. No new feature. Byte-identical outputs,
   and the benchmark against `master`.
1. **The library:** `WeightsByTone` (P6, internal) and Ostromoukhov's
   table as its value (in a module of its own, the integers as printed),
   `Diffusion` and `withDiffusion`, the scan rule, the constraints, `step`
   reading the tone. Specs: the table against the source (symmetry, the
   sums, the 15 key levels and the linearity, the rows turned into
   columns), every backend against the reference
   (`Test.Puregrain.Reference` with weights per pixel, written
   independently) on *random* tables by tone (a generator next to the
   random kernels') and on Ostromoukhov's, image = rows = stepper, per channel = three gray passes,
   per curve in light, the cells; mutation checks.
2. **The CLI:** the option, `resolve`'s rules, the report line, specs, and
   `check:cli`'s checks.
3. **The lab:** the menu entry, the worker's message, the download name,
   `RunSpec` and `check:web` against the CLI.
4. **Measurements and docs:** the benchmark (a kernels-suite entry),
   `scripts/measure-ostromoukhov.mjs` (the spectra of flat patches, with
   its purpose written in it), the looks on the test images (*seen
   here*), `docs/error-diffusion.md`.

## Docs to update at the end

`docs/error-diffusion.md` (a section of its own: the table, its sources,
the two versions), `cli/README.md`, `web/README.md` and `web/ROADMAP.md`,
`CHANGELOG.md` (0.4.0, the breaking constraint), `CLAUDE.md`
(`DitherParams`, the kernel's compiled form), `TODO.md` (the item done),
`docs/benchmarks-dithering.md` (a dated section).

## Sources

- V. Ostromoukhov, "A Simple and Efficient Error-Diffusion Algorithm",
  SIGGRAPH 2001: https://perso.liris.cnrs.fr/ostrom/publications/pdf/SIGGRAPH01_varcoeffED.pdf
- The author's C code and sample images:
  http://www.iro.umontreal.ca/~ostrom/varcoeffED/varcoeffED.tar
- libdither: https://github.com/robertkist/libdither
- dithr 0.3.0: https://docs.rs/crate/dithr/0.3.0
- Zhou and Fang, "Improving mid-tone quality of variable-coefficient error
  diffusion using threshold modulation", SIGGRAPH 2003:
  https://history.siggraph.org/?p=115885
- Jodoin and Ostromoukhov, midtones, SPIE 2002:
  https://perso.liris.cnrs.fr/victor.ostromoukhov/publications/pdf/SPIE02_midtones.pdf
- Chang, Alain and Ostromoukhov, "Structure-Aware Error Diffusion",
  SIGGRAPH Asia 2009: https://perso.liris.cnrs.fr/ostrom/publications/pdf/SIGGRAPH-ASIA09_saed.pdf
- Monga and Evans, color tone-dependent error diffusion, 2004:
  https://users.ece.utexas.edu/~bevans/papers/2004/colorDiffusion/ei2004colorTDED.pdf
- Li and Allebach, tone-dependent error diffusion (patent):
  https://patents.google.com/patent/US6563957
