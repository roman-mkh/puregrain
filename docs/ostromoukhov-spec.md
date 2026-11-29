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
points, the [designs](#designs) P1–P7 and every [open decision](#open-decisions).
The lab's "Weights by tone" group gets Zhou–Fang as its second entry,
implemented right after Ostromoukhov and released with it in 0.4.0 (the
user, 2026-11-28); its design check is done ([P7](#p7-zhoufang-the-threshold-raise)), and
phase 0 of the [plan](#plan-draft) is next. No code yet; the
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
user's idea, and P7, Zhou–Fang's, on 2026-11-28.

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
-- ditherRowsBy alike; initDitheringBy gains Ring, Scalable and MapChannels,
-- initDithering and initDitheringWith gain Ring and Scalable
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
  pixel type needs a `MapChannels` instance. The stepper's three
  constructors, `initDitheringBy`, `initDithering` and `initDitheringWith`,
  also gain `Ring` and `Scalable` (so far only `ditherRow` needed them),
  since the compiled kernel, which the stepper's state holds, now depends
  on the pixel type: in phase 0 already (corrected 2026-11-28, the user's
  choice: the first draft named `initDitheringBy` only; the alternative,
  compiling the settings in `ditherRow` for every row, would rebuild a
  table by tone per row). Who breaks there: only code that creates a
  `Dithering a` while generic in `a` without these constraints; whoever
  then calls `ditherRow` has them anyway.
- **What doesn't:** callers with `Number`, `RGB` or `RGBA` (the CLI and
  the lab among them); `ditherImage`, `ditherRows` and their `…With`
  twins (a `Kernel` only, compiled with `fixed`; they had `Ring` and
  `Scalable` already); `ditherCellsBy` and `ditherBandsBy` (always
  `RGB`).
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

### P7. Zhou–Fang: the threshold raise

Proposed by Claude and agreed by the user, 2026-11-28 (the design check
of plan step 5). Zhou–Fang is Ostromoukhov's mechanism with other
weights and a random threshold, t = 128 + (r mod 128) · m(tone), where
r is noise and m the modulation strength (the paper's Eq. 1). **No
breaking change:** publicly it adds `zhouFang :: Diffusion`; the rest is
internal. (Revised in the implementation, 2026-11-28: one breaking
change after all, `zipChannels` in `MapChannels`, the user's choice; see
plan step 5, "Implemented".)

Each part lives where its information is:

| Part | Needs | Lives in |
| --- | --- | --- |
| the strength m(tone) | the tone and the method's table | `WeightsByTone`, a column `strength` |
| the noise r(x, y) | the position | the compiled diffusion, called in `step` |
| raising the threshold | the levels around the value | the quantizer |

```purescript
-- Puregrain.Internal.WeightsByTone
newtype WeightsByTone = WeightsByTone
  { offsets  :: Array { dx :: Int, dy :: Int, column :: Array Number }  -- per offset, 256 weights by tone
  , strength :: Array Number                                            -- 256, m(tone); 0 for Ostromoukhov
  }

-- Puregrain.Internal.Quantize: what a quantizer becomes once the driver has given it the
-- gamma's conversion (its targets converted to light once, before the first pixel)
type CompiledQuantize a =
  { quantize ::
         Context        -- the pixel's position in the image, { x, y } (Bayer maps and cells use it)
      -> a              -- thresholdRaise: per channel, how far the threshold moves up towards the
                        --   upper level, as a fraction of the interval between the two levels
                        --   (0 = the usual threshold; Zhou–Fang: (r mod 128) · m(tone) / 255,
                        --   so below one half); quantizers without a threshold (palettes,
                        --   ordered) ignore it
      -> a              -- the corrected value: the pixel plus its incoming error, in light
      -> a              -- the written level: one of the quantizer's levels or colors, in light
                        --   (the error is then corrected − written, outside the quantizer)
  , tone ::
         Context        -- the pixel's position (cells need it to find the pixel's cell)
      -> a              -- the original pixel, before any error: as it entered `step`, in light
      -> a              -- its tone per channel, 0..255 (P5)
  }

-- in step (sketch)
let tone      = q.tone ctx pixel                    -- the original pixel picks the rows ...
    raise     = compiled.thresholdRaise ctx tone    -- ... and the noise's strength
    corrected = pixel + incomingError
    written   = q.quantize ctx raise corrected
    outErr    = corrected - written                 -- as in the paper and the Bayer hybrid
```

- **Names:** `quantize` is today's quantizer step (`Quantizer a`),
  under the name the code uses; `thresholdRaise` says what moves and
  where to ("gain" was rejected: the value isn't amplified, the threshold
  moves); `strength` is the paper's "modulation strength".
- **No noise, no cost:** fixed kernels have no `WeightsByTone`, and
  Ostromoukhov's strength is 0 everywhere; compiling then picks a raise
  of zero without the hash, and `quantize ctx zero corrected` decides
  exactly as today's quantizer (a spec pins it for every constructor), so
  their outputs stay byte-identical.
- **Per quantizer:** `threshold` and `nearestLevel` move the threshold
  from its usual place towards the upper level by raise × the interval's
  width (black and white with `threshold 128`: 128 + r · m, Eq. 1
  exactly; the code's 127 where m is 0 is not copied: it only decides
  exact ties); `nearestInCell` the same along the cell's two colors.
  Palettes ignore the raise: a nearest color in 3D has no threshold to
  move, whatever the strength, so Zhou–Fang with a palette has its
  weights without its noise; the CLI and the lab allow it (the weights
  act, so it isn't an option that changes nothing) and the docs say so.
  `ordered` and `orderedInCell` ignore it too, as they modulate the
  threshold already; the CLI's `resolve` and the lab reject Zhou–Fang
  with `--bayer`.
- **With several levels** the raise is a fraction of the interval, so
  between two levels Zhou–Fang is its black-and-white self scaled down,
  as with the tone (P5); noise in gray steps would be four times too
  strong in the intervals of 5 levels. Rejected: shifting the value
  instead of the threshold (the same for black and white, but with
  several levels right only because a raise stays below half an
  interval, and cells would need geometry `step` lacks).
- **The noise:** a hash of the pixel's image position (x, y), not a
  sequence in scan order, so streaming, the stepper, the cells and
  serpentine scanning all get the same noise at a pixel; r is 0..127, as
  `rand() mod 128`; the paper lets any generator make it (its footnote 3).
  Exact on every engine, with one trap: PureScript's `Int` multiplication
  compiles to `a * b | 0`, which loses bits above 2^53, so it isn't
  JavaScript's 32-bit `Math.imul`; the hash uses xor, shifts, additions
  and products that stay exact, or builds its multiplications from 16-bit
  halves; specs pin a few values.
- **Per channel:** the raise has the pixel's type, one number per
  channel, and they differ through m, each channel's own tone (in
  (200, 30, 128), red and blue get strong noise, green little); r is
  shared by the channels. So one RGB pass still equals three gray passes
  (a gray pass can only know the shared r), the noise is in brightness
  rather than hue, and `mapChannels` needs no channel index. Independent
  r per channel: a later option, internal.
- **The seed: fixed, no setter** (start closed): the same results
  everywhere, byte-comparable checks, and no flicker between the frames
  of an animation. A `withSeed` later would only add.
- **The cost:** a few integer operations per pixel, against about
  1,900 ns.
- **When:** in the Zhou–Fang step, not in phase 0: internal, so adding it
  later breaks nothing, and phase 0 stays the refactoring alone.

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
     with, and "dynamic", which suggests change over time).
   - Zhou–Fang (agreed 2026-11-28): the library's `zhouFang :: Diffusion`,
     the CLI's `--kernel zhou-fang`, the lab's "Zhou-Fang", second in the
     "Weights by tone" group after "Ostromoukhov", on which it builds; the
     report line "Zhou-Fang", the download name `zhou-fang`. Both authors
     joined by a hyphen, as the CLI's `shiau-fan` (Jarvis–Judice–Ninke's
     is the abbreviation `jjn`; corrected 2026-11-28); an ASCII hyphen
     wherever users type or the code
     shows it (the dash rule), "Zhou–Fang" only in the `.md` docs.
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
| Jodoin–Ostromoukhov 2003, hexagonal grid | the same 3, on a hexagonal lattice | the 2001 method with a table tuned for hexagonal pixels; on square pixels it's worse ([measured](#the-hexagonal-table-on-square-pixels)); for clustered-dot screens, error diffusion between cells (Fan's dot-to-dot) |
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

### The hexagonal table on square pixels

2026-11-28, `scripts/spectra.mjs` and `scripts/patches.mjs` with
`scripts/hex-table.txt` (Table 6 of Jodoin and Ostromoukhov, "Halftoning
over a hexagonal grid", SPIE 5008, 2003; 128 rows summing to 10,000 ± 1,
symmetric like the 2001 tables). Its offsets are the same in index space,
but on the paper's sheared lattice (−1, 1) and (0, 1) are the two lower
neighbours, half a pixel left and right; on square pixels they become a
diagonal and straight down, a geometry the table wasn't tuned for. On
square pixels, black and white: *low* 0.97% in the median, but 5.78% for
90% of the levels (the C table 2.65%, Floyd–Steinberg 3.51%); direction
3.9 dB in the median (the C table 2.0). At 85 it makes vertical stripes
(`patches-hextable-2levels-fs-vs-ostro.png`). So it isn't a second entry:
real hexagonal output would need an image type on a hexagonal lattice,
resampling, and a serpentine mirror that isn't `dx → −dx` (on a sheared
lattice the mirror of (−1, 1) is (0, 1)), none of which our square-pixel
targets need.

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

   **Implemented** (2026-11-28): `Quantize a` wraps `Conversion a -> CompiledQuantize a`, the
   record `{ quantize, tone }`; the tone by `toneBetween` (multiplied
   first, so 2 levels give the value itself exactly), 0 below the lowest
   level and 255 above the highest, 0 with a single level; the cells'
   `CellPalette` and `cellTone` moved to `Puregrain.Internal.Cells`,
   re-exported opaquely (the user's choice, so the tone has specs of its
   own); the stepper's three constructors gain `Ring` and `Scalable` (P4,
   corrected). Checked: the strict build from scratch, the suites (13 new
   specs: the tone of every constructor against an independent reference,
   under every curve; the cells' tone; the weights equal to
   `scale w err` bit for bit), three mutations caught, the whole
   `npm run check` (`check:cli`, `check:npm`, `check:web`), and 25 CLI
   configurations byte-identical to `master`. Benchmarked against
   `master`, interleaved, all three default suites (`samples/bench/phase0.*`,
   recorded in phase 4): by the rounds' pairs ×0.98 at 1024², the steady
   configurations within ±2%; at 256² ×1.08, about 20 ms in several
   configurations, about as much at 512² and 1024², so a cost per run,
   not per pixel (V8's optimizing, probably; the serpentine comparison
   showed the same at 256²); websafe216 at 512² and RGB at 1024² looked
   like V8's two speeds, in both directions.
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

   **Implemented** (2026-11-28): `Puregrain.Internal.WeightsByTone`
   (`fromRows` with the kernel's shape rules, 256 rows, one finite weight
   per neighbour; `compileWeightsByTone`); `Puregrain.Internal.Ostromoukhov`
   (the C sample's 128 rows as printed, four integers each, generated from
   `varcoeffED.c`; `ostromoukhovWeights`, built per run); in
   `Internal.Params` `data Diffusion = FixedKernel Kernel | ByTone (Unit
   -> WeightsByTone)`, the table built when the params are compiled;
   `compileParams` forces serpentine for `ByTone`; `compileKernelParams`
   for the drivers that take a kernel only, so `ditherImage`,
   `ditherRows`, `initDithering` and the `…With` twins need no
   `MapChannels` (P4); `CompiledKernel` gains `needsTone`, so the step
   asks the quantizer for the tone only for a method by tone, and a
   kernel's path costs nothing more. The reference got a core taking each
   pixel's offsets from its original value (`referenceDitherByTone`).
   Checked: the strict build from scratch, 45 new specs (the table, the
   generic type and its lookup, every backend against the reference on
   random tables with four quantizers, random levels, the forced scan, a
   table of equal rows equal to its kernel bit for bit; Ostromoukhov in the
   drivers against the reference, in light under every curve, image = rows
   = stepper, RGB = three gray planes, three levels at v = black and white
   at 2v dot for dot, in cells), five mutations caught (the tone ignored,
   the tone of the corrected value, serpentine not forced, the table not
   mirrored, the tone floored), `check:cli`, and the 25 CLI configurations
   still byte-identical to `master`.
2. **The CLI:** the option, `resolve`'s rules, the report line, specs, and
   `check:cli`'s checks.

   **Implemented** (2026-11-28): `KernelName` gains `Ostromoukhov`
   (`--kernel ostromoukhov`, in `allKernels` before `none`); `Pipeline`'s
   `kernelOf` became `diffusionOf :: KernelName -> Diffusion`; the report
   line names serpentine by `scansSerpentine` (with `--serpentine`, and
   always for Ostromoukhov); `resolve` unchanged (`--serpentine` with it
   accepted, `--bayer`, palettes and machines allowed); the help and
   `cli/README.md` (the options table, a row in the kernels table, the
   scan) name it; CHANGELOG. Checked: the specs (the names to the
   library's values by their results, `scansSerpentine`), `check:cli`'s
   new check 19 (the same bytes with and without `--serpentine`, the
   report line, a flat v with `--levels 3` equal to a flat 2v with
   `--levels 2`, scaled, in gray and per channel; mutation-checked), its
   checks 2 and 6 over every kernel, Ostromoukhov included; the CLI equal,
   byte for byte, to the scratch engine of the 2026-11-27 pictures (the C
   table, rows by position): the gray composite with 2 levels and the
   sample picture with 5 per channel; `npm run check` whole; the 25
   configurations still byte-identical to `master`.
3. **The lab:** the menu entry, the worker's message, the download name,
   `RunSpec` and `check:web` against the CLI.

   **Implemented** (2026-11-28; lab v2.7, decision 38 in
   `web/ROADMAP.md`): `KernelName`'s `Ostromoukhov` in the menu's new
   group "Weights by tone"; `Web.Dither.diffusionOf`; the serpentine
   switch on and disabled with it (the user's choice:
   `serpentineFixed`, `scansSerpentine` for the switch, the result's name
   and the download's; the setting keeps the user's own choice for the
   other kernels); `web/README.md`, `web/ROADMAP.md`, `web/CLAUDE.md`.
   Checked: the lab's suite (`RunSpec` with 6 settings and 3 machine
   settings with Ostromoukhov, against the library's own functions; the
   switch's rule), `check:web` (a run equal to the CLI's, its download's
   name, the switch on and disabled, in three engines), two mutations
   caught.
4. **Measurements and docs:** the benchmark (a kernels-suite entry), and
   phase 0's run against `master` (`samples/bench/phase0.*`, 2026-11-28)
   as a dated section of `docs/benchmarks-dithering.md` (the user's
   choice, to be recorded with Ostromoukhov's cost),
   `scripts/measure-ostromoukhov.mjs` (the spectra of flat patches, with
   its purpose written in it), the looks on the test images (*seen
   here*), `docs/error-diffusion.md`.

   **Done** (2026-11-28): the kernels suite gained `ostromoukhov` (its
   table one column per kernel present, so older runs still render);
   `scripts/measure-ostromoukhov.mjs` through the real CLI, its figures
   those of the scratch measurements, Ostromoukhov at 5 levels measuring
   as in black and white; `docs/weights-by-tone/README.md` and
   `ostromoukhov.md` (seen here on the gray composite: Floyd–Steinberg's
   lattice in flat dark grays and its first dots in rows, Ostromoukhov's
   even texture; Ostromoukhov's short vertical bars in the mid-tones, the
   anomaly Zhou–Fang addresses); links from `docs/error-diffusion.md` and
   the root README; a dated section in `docs/benchmarks-dithering.md`
   with three runs: phase 0 against `master`, Ostromoukhov ×1.12 to ×1.23
   of Floyd–Steinberg, the modes against `master` after phases 1–3 within
   3% at 1024² except websafe216, whose two speeds leaned to the slow one
   on the branch (V8's, by the evidence; still open). `CLAUDE.md` and
   `TODO.md`: at the branch's end, after Zhou–Fang.
5. **Zhou–Fang** (the user, 2026-11-28): the second entry of the "Weights
   by tone" group, right after Ostromoukhov, released with it in 0.4.0, so
   that a breaking change its design may need lands in the same release.
   Zhou and Fang, "Improving Mid-tone Quality of Variable-Coefficient
   Error Diffusion Using Threshold Modulation", SIGGRAPH 2003 (ACM
   Transactions on Graphics 22(3), 437–444; a copy in
   `samples/ostromoukhov/docs/SIGGRAPH03_ZhouFang_ThresholdModulation.pdf`):
   the same three neighbours with a table of its own (its Table 1, 18 key
   levels, linearly interpolated, symmetric: data for `WeightsByTone`),
   and a random threshold whose strength depends on the tone (its Eq. 1,
   t(i) = 128 + (rand(x, y) mod 128) · m(i), with m(i) from its Table 2,
   9 key levels, linearly interpolated).

   **The paper against libdither** (2026-11-28; the paper's tables read
   from the PDF at 300 dpi, libdither's from `dither_varerrdiff_data.h`):
   - the one-sided threshold, from 128 upwards only, is the paper's own
     Eq. 1, not a libdither quirk (libdither: `128 + rand() % 128`);
   - libdither's coefficients equal Table 1 at 17 of its 18 key levels;
     at 102 it has 35132/36059/28807 where the paper prints
     35464/35049/29485 (the same sum, 99998);
   - between the key levels it interpolates linearly, as the paper says,
     but with one more key level, 40 (45959/24089/29950), which the paper
     doesn't list: rows 33–43 differ from the paper's interpolation, by up
     to 0.142 in one weight at row 40;
   - its strengths (`rand_scale[128]`, in percent) follow Table 2 within a
     point or two, except between 64 and 85: they reach 100 at 80 and
     stay there to 85, where Table 2's interpolation rises evenly
     (88 at 80).

   So, as with Ostromoukhov, the paper and the implementation in use
   differ. **The authors' code, looked for in the Wayback Machine**
   (2026-11-28): their page `http://pccms.pku.edu.cn/~cczbf/TMErrorD/`
   (paper footnote 4) was captured from June 2003 to June 2008; it offers
   the paper (`TMErrorD.pdf`), two slide decks (`S2003.ppt`,
   `FastForwardSiggraph2003.ppt`) and "its algorithm implementation",
   `tmed.zip`, which the archive never captured (queried by its exact
   address, in both spellings of `~`). The page's PDF is a later revision
   ("Revision 44-finalized-7", June 2003; the local copy is "-6", April
   2003) with Table 1 and Table 2 unchanged, read at 300 dpi. The slides'
   text has the method's narrative but none of the tables' numbers.
   libdither credits no source for its table, and a web search for its
   divisors (1799499, 313758) and its extra row (45959/24089/29950) found
   nothing. **The authors' code, found** (the user, 2026-11-28):
   `https://github.com/cczbf/TMED`, uploaded in 2017 by `cczbf` (Bingfeng
   Zhou's handle, as in his address `cczbf@pku.edu.cn`); `tmed.cpp` is
   dated 2003-04-25 and names both authors, and the repository's name
   matches the page's `tmed.zip`. Its 128 rows and 128 strengths equal
   libdither's exactly, so libdither's three differences are the authors'
   code against their paper, as with Ostromoukhov. The code also shows:
   integer arithmetic, the remainder of the error given to the pixel
   below; white when the pixel is above the threshold, 127 where m is 0;
   the row and m from the original value, folded; serpentine, even rows
   from the left; C's `rand()` after `srand(0)`, in scan order.

   **Measured** (2026-11-28, `scripts/zf-measure.mjs`, as the two
   Ostromoukhov tables were; black and white, both versions with the same
   noise, a seeded hash of the position): on the 84 levels where they
   differ, no level by more than 3 dB in direction, one by more than 0.5
   points in *low* (80: 4.44% for the paper, 4.94% for the code, where its
   strength is 1.00 against 0.88); by eye
   (`patches-zhoufang-paper-vs-code.png`, grays 36, 40, 75, 80, 100, 104)
   no difference. Zhou–Fang itself, against Ostromoukhov's C table: no
   direction left (0.1 dB in the median against 2.0: the noise breaks the
   regular patterns up), but more low-frequency power (*low* 1.69% in the
   median, 8.05% for 90% of the levels, against 1.02% and 2.65%), the
   grain that the noise brings.

   **Its design check, done before phase 0** (2026-11-28): see
   [P7](#p7-zhoufang-the-threshold-raise); no breaking change, and the
   raise comes in this step, not in phase 0. Also settled in it:
   - which values: **decided (2026-11-28), the authors' code's**
     (= libdither's): measured alike (above), so by source; the user: the
     code is what the authors executed, and libdither is the
     implementation people already use. Recorded with the sources in
     `docs/weights-by-tone/zhou-fang.md`, a page that stays after the
     merge (the user's wish);
   - the paper's random numbers: its footnote 3 lets "the program library
     supplied with any programming languages" generate them, so a seeded
     hash of the position is a faithful implementation, and no other
     implementation's exact output can be matched anyway (libdither uses
     C's `rand()`).

   **Implemented, the library** (2026-11-28), as P7, with three choices
   made on the way:
   - **`quantizeRaised`, a field of its own** in `CompiledQuantize`, next
     to `quantize`, rather than a raise argument of `quantize`: `step`
     calls `quantize` when the compiled diffusion has no raise
     (`thresholdRaise :: Maybe …`, `Nothing` for every kernel and for
     Ostromoukhov, whose strength is 0 everywhere), so their path is the
     old one, bit for bit (26 CLI configurations, Ostromoukhov's included,
     byte-identical to the phase 4 commit), and `runQuantize` is
     unchanged;
   - **`zipChannels` in `MapChannels`** (the user's choice over a class
     of its own and over an internal helper): `perChannel` pairs each
     channel's raise with its value. Breaking for a pixel type of one's
     own with a `MapChannels` instance, so in 0.4.0's CHANGELOG;
   - **quantizers of one's own ignore the raise** (`quantize`,
     `quantizeWith`, `quantizeInLight`), as palettes and ordered
     dithering do: they have no cut the library knows; a public way to
     take the raise would only add, later.

   The noise: `Puregrain.Internal.Noise`, MurmurHash3's finalizer over
   the position mixed with a fixed seed, `imul` from 16-bit halves, the
   result's low 7 bits; `NoiseSpec` pins `imul` against `Math.imul` and
   seven values. The tables: `Puregrain.Internal.ZhouFang`, generated
   from `tmed.cpp` (128 rows of three, 128 strengths in percent),
   mirrored to 256. Checked: the tables at the key levels against the
   code, written out in `ZhouFangSpec`; the drivers against the
   reference (`referenceDitherByToneRaised`, the raise by the library's
   noise, the decisions written in the test) for black and white and for
   levels, and random tables with random strengths (a stretch of zeros
   among them) across the four backends, a custom quantizer included;
   image = rows = stepper; RGB = three gray planes; in light under every
   curve; three levels as two, scaled; in cells, a gray picture in black
   and white cells as two levels, every pixel one of its cell's colors,
   streamed = in memory. Twelve mutations, each caught (the raise ignored
   in the step, by `perChannel` and in cells; the threshold's raise
   unscaled; the nearest level's by 255 instead of the interval; the cell's
   cut lowered; the noise's position swapped; the strength read at tone 0;
   the strengths not mirrored; the seed; `zipChannels` swapping two
   channels; Zhou–Fang not forced serpentine).

   **Implemented, the CLI** (2026-11-28): `--kernel zhou-fang`
   (`ZhouFang`, after `Ostromoukhov` in `allKernels`, so checks 2 and 6
   run it: exact images stay exact, since the raise only moves a cut up
   from between two levels). `resolve` rejects it with `--bayer`, over
   levels and in cells, pointing to `--kernel ostromoukhov` for the hybrid
   with weights by tone; allowed with `--palette` (its weights alone),
   `--threshold`, `--levels`, `--machine`, `--serpentine` (accepted, as
   for Ostromoukhov). `scansSerpentine` names the scan for both methods.
   `check:cli`'s check 20: serpentine and its report, not Ostromoukhov's
   result, the rejection (exit 1, the reason, no file), and a flat v at 3
   levels = a flat 2v at 2, scaled, in gray and per channel. Three
   mutations (no rejection, the report without the scan, `zhou-fang`
   mapped to Ostromoukhov), each caught by the CLI specs and check 20.

   **Implemented, the lab** (2026-11-29; lab v2.8, decision 39 in
   `web/ROADMAP.md`): "Zhou-Fang" second in "Weights by tone"; the
   serpentine switch on and disabled, as with Ostromoukhov; never with a
   Bayer map (P7 kept by the user on 2026-11-29, after asking why Zhou–Fang
   differs from the other kernels there: the map would replace the
   threshold its noise raises), kept apart as a Bayer map is from a
   palette: the map turned off when Zhou–Fang is chosen, its segments
   disabled with a note pointing to Ostromoukhov, the worker's message
   rejected. Checked: `RunSpec` (6 settings, 3 machine settings),
   `SettingsSpec`, `check:web` in three engines; five mutations caught.

   **P5 revised for palettes** (2026-11-29, the user's find, the mean the user's
   choice): with `--palette bw` on the sample picture, Ostromoukhov came
   out in long runs of black and white where Floyd–Steinberg looked good.
   The cause: per-channel tones gave each channel its own weights; a
   palette without colors never uses up the error's color part, which
   grew to about 100,000 per channel, and different weights per channel
   let it leak into the gray part that decides (up to about 26,000, where
   Floyd–Steinberg's stays within ±127). `cga16` showed it milder (streaks
   in the macaw's chest). Now a palette's tone is the pixel's mean, in
   every channel (`Puregrain.Palette.nearestColor`, `meanTone`): one set
   of weights per pixel, the color part moving along without deciding;
   with `bw` by `distance2`, the decision is by the mean, so the tone is
   the value decided on. Measured the same way, the gray part stays
   within 127, and both palettes look right with both methods. Found with
   the oracle, `Test.Puregrain.Reference`, extended for it: its core takes
   a weight per neighbour that is a pixel (`referenceDitherPixelWeighted`;
   a kernel's weight w as `scale w one`, the same numbers as before), and
   `referenceDitherByToneChannels` looks each channel's row up by its tone;
   Ostromoukhov's and Zhou–Fang's specs check colour images with random
   palettes against it, which none did before (the gray and per-channel
   paths were checked; the palette's coupled channels weren't). The
   sample picture with `bw`: the oracle and the CLI pixel for pixel alike.

   **Docs** (2026-11-29): `docs/weights-by-tone/zhou-fang.md` completed
   (where it is, "In puregrain": the threshold per mode, the noise, what
   isn't copied from the authors' code; "Measured" from the shipped code,
   with *seen here* on the gray composite and flat patches); the family's
   table in its README, the root README, `docs/error-diffusion.md`.
   `scripts/measure-ostromoukhov.mjs` renamed `measure-weights-by-tone.mjs`,
   with Zhou–Fang at 2 and 5 levels; its figures agree with the scratch
   ones (low 1.68% in the median, 8.02% for 90% of the grays; direction
   0.2 dB), and Ostromoukhov's and Floyd–Steinberg's came out as on
   2026-11-28. The cost: with the benchmark, next.

## Docs to update at the end

`docs/weights-by-tone/` (begun 2026-11-28 with `zhou-fang.md`, which
stays after the merge: a page per method, as in `docs/machine-screens/`;
`ostromoukhov.md` with its table, sources and the two versions, and a
`README.md` for what they share, the tone, several levels, the scan;
each completed with puregrain's implementation), a link from
`docs/error-diffusion.md`, `cli/README.md`, `web/README.md` and `web/ROADMAP.md`,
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
- Zhou and Fang, "Improving Mid-tone Quality of Variable-Coefficient Error
  Diffusion Using Threshold Modulation", SIGGRAPH 2003, ACM Transactions
  on Graphics 22(3), 437–444: https://history.siggraph.org/?p=115885
  (local copies: `samples/ostromoukhov/docs/SIGGRAPH03_ZhouFang_ThresholdModulation.pdf`,
  and `…_rev7.pdf`, the later revision from the authors' archived page)
- The authors' code, `tmed.cpp`: https://github.com/cczbf/TMED (local
  copy in `samples/ostromoukhov/docs/`); their page in the Wayback
  Machine: https://web.archive.org/web/20030618053525/http://pccms.pku.edu.cn:80/~cczbf/TMErrorD/
- Jodoin and Ostromoukhov, "Halftoning over a hexagonal grid", SPIE 5008,
  2003: https://perso.liris.cnrs.fr/victor.ostromoukhov/publications/pdf/SPIE03_Hexagonal.pdf
- Jodoin and Ostromoukhov, midtones, SPIE 2002:
  https://perso.liris.cnrs.fr/victor.ostromoukhov/publications/pdf/SPIE02_midtones.pdf
- Chang, Alain and Ostromoukhov, "Structure-Aware Error Diffusion",
  SIGGRAPH Asia 2009: https://perso.liris.cnrs.fr/ostrom/publications/pdf/SIGGRAPH-ASIA09_saed.pdf
- Monga and Evans, color tone-dependent error diffusion, 2004:
  https://users.ece.utexas.edu/~bevans/papers/2004/colorDiffusion/ei2004colorTDED.pdf
- Li and Allebach, tone-dependent error diffusion (patent):
  https://patents.google.com/patent/US6563957
