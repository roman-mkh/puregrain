#!/usr/bin/env bash
# End-to-end checks of the dither CLI against the exact properties of the
# test images (docs/test-images.md, "Exact checks"). Each check runs the
# real CLI on generated images; exits non-zero on the first failure.
# Build first (npm run build). Outputs go to samples/check/ (gitignored).
set -euo pipefail

root=$(dirname -- "$(readlink -f -- "$BASH_SOURCE")")/..
cd "$root"
out=samples/check
cli="node cli/bin/puregrain-cli.mjs"
mkdir -p $out

node scripts/generate-images.mjs --pattern color --out $out >/dev/null
node scripts/generate-images.mjs --pattern color:palette-exact --out $out >/dev/null
node scripts/generate-images.mjs --pattern color:palette-exact --size 128 --out $out >/dev/null
node scripts/generate-images.mjs --pattern color:channel-ramps --out $out >/dev/null
node scripts/generate-images.mjs --pattern color:zx-cells --size 256x192 --out $out >/dev/null
node scripts/generate-images.mjs --pattern color:c64-cells --size 320x200 --out $out >/dev/null
node scripts/generate-images.mjs --pattern color:c64-multicolor-cells --size 320x200 --out $out >/dev/null
node scripts/generate-images.mjs --pattern color:msx1-cells --size 256x192 --out $out >/dev/null
node scripts/generate-images.mjs --pattern color --size 256x192 --out $out >/dev/null
node scripts/generate-images.mjs --pattern color --size 320x200 --out $out >/dev/null

pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; exit 1; }

# Every kernel's name, from the CLI's own list (allKernels and kernelName
# in Puregrain.Cli.Options), so that a new kernel is checked without being
# named here too. For the checks that hold with any kernel (2 and 6).
kernels=$(node --input-type=module -e '
  const { allKernels, kernelName } = await import(`./${process.env.PUREGRAIN_OUTPUT || "output"}/Puregrain.Cli.Options/index.js`);
  console.log(allKernels.map(kernelName).join(" "));')
kernel_count=$(wc -w <<< "$kernels")

# 1. vectorED with the web-safe palette == scalarED with 6 levels per
#    channel (the cube's steps), byte for byte — proved as a property in
#    Test.Puregrain.PaletteSpec, checked here through the whole CLI.
$cli $out/color-512.png $out/websafe.png --palette websafe216 >/dev/null
$cli $out/color-512.png $out/levels6.png --levels 6 >/dev/null
cmp -s $out/websafe.png $out/levels6.png \
  && pass "color composite: --palette websafe216 == --levels 6 (byte-identical)" \
  || fail "color composite: --palette websafe216 != --levels 6"

# 2. An image made only of palette colors has zero error everywhere, so it
#    must come back unchanged — in both modes, with every kernel. At
#    128×128: the same 12 patches as at 512×512, in a sixteenth of the
#    time per run.
for mode in "--palette websafe216" "--levels 6"; do
  for kernel in $kernels; do
    $cli $out/color-palette-exact-128.png $out/exact.png $mode --kernel $kernel >/dev/null
    cmp -s $out/color-palette-exact-128.png $out/exact.png \
      || fail "color:palette-exact alone, $mode --kernel $kernel: output differs from input"
  done
  pass "color:palette-exact alone, $mode, with each of the $kernel_count kernels: output == input"
done

# 3. The gray stripe is the top quarter of color:channel-ramps. Rendered
#    alone, all three channels start with zero error and identical input,
#    so every pixel there must stay exactly neutral (r = g = b).
for mode in "--levels 4" "--palette websafe216"; do
  $cli $out/color-channel-ramps-512.png $out/ramps.png $mode >/dev/null
  colored=$(node -e '
    const fs = require("fs"); const { PNG } = require("pngjs");
    const p = PNG.sync.read(fs.readFileSync(process.argv[1]));
    let n = 0;
    for (let y = 0; y < p.height / 4; y++) for (let x = 0; x < p.width; x++) {
      const i = (y * p.width + x) * 4;
      if (p.data[i] !== p.data[i + 1] || p.data[i + 1] !== p.data[i + 2]) n++;
    }
    console.log(n);' $out/ramps.png)
  [ "$colored" -eq 0 ] \
    && pass "color:channel-ramps alone, $mode: gray stripe exactly neutral" \
    || fail "color:channel-ramps alone, $mode: $colored non-neutral pixels in the gray stripe"
done

# 4. Ordered dithering without diffusion passes no error between pixels,
#    and hands all three channels of a pixel the same value and the same
#    position: every neutral pixel of the whole color composite must stay
#    neutral (with error diffusion this only holds for a tile on its own).
$cli $out/color-512.png $out/bayer-none.png --bayer 4 --kernel none --levels 4 >/dev/null
counts=$(node -e '
  const fs = require("fs"); const { PNG } = require("pngjs");
  const a = PNG.sync.read(fs.readFileSync(process.argv[1]));
  const b = PNG.sync.read(fs.readFileSync(process.argv[2]));
  let neutral = 0, colored = 0;
  for (let i = 0; i < a.data.length; i += 4) {
    if (a.data[i] === a.data[i + 1] && a.data[i + 1] === a.data[i + 2]) {
      neutral++;
      if (b.data[i] !== b.data[i + 1] || b.data[i + 1] !== b.data[i + 2]) colored++;
    }
  }
  console.log(neutral + " " + colored);' $out/color-512.png $out/bayer-none.png)
set -- $counts
[ "$1" -gt 0 ] && [ "$2" -eq 0 ] \
  && pass "color composite, --bayer 4 --kernel none --levels 4: all $1 neutral pixels stay neutral" \
  || fail "color composite, --bayer 4 --kernel none --levels 4: $2 of $1 neutral pixels came out colored"

# 5. Ordered dithering keeps a value that is exactly a level, so an image
#    made only of web-safe colors (6 levels per channel) comes back
#    unchanged: without diffusion, and in the hybrid, where the error is
#    zero everywhere too.
for kernel in none floyd-steinberg; do
  $cli $out/color-palette-exact-512.png $out/exact-bayer.png --levels 6 --bayer 4 --kernel $kernel >/dev/null
  cmp -s $out/color-palette-exact-512.png $out/exact-bayer.png \
    && pass "color:palette-exact alone, --levels 6 --bayer 4 --kernel $kernel: output == input" \
    || fail "color:palette-exact alone, --levels 6 --bayer 4 --kernel $kernel: output differs from input"
done

# 6. An image made only of valid cells of a machine's screen (each cell
#    only the colors of one of its cells: a ZX Spectrum attribute's ink
#    and paper, a C64 hires cell's two colors, a C64 multicolor cell's
#    black background and up to three colors of its own, in wide pixels,
#    or an MSX1 SCREEN 2 cell's two, 8×1) fits the
#    machine's own cells exactly, so the error is zero everywhere and it
#    must come back unchanged: with every kernel, none included, and with
#    ordered dithering inside the cells, pure and combined with
#    Floyd-Steinberg (every threshold lies strictly between a cell's two
#    colors). A kernel only passes the error on, zero here, so one kernel
#    is enough for the combination. The CLI twin of the properties in
#    Test.Puregrain.ZxSpectrumSpec, Test.Puregrain.C64HiresSpec,
#    Test.Puregrain.C64MulticolorSpec and Test.Puregrain.MsxSpec.
modes=()
for kernel in $kernels; do modes+=("--kernel $kernel"); done
modes+=("--bayer 8" "--bayer 8 --kernel floyd-steinberg")
for screen in "zx-spectrum zx-cells 256x192" "c64-hires c64-cells 320x200" "c64-multicolor c64-multicolor-cells 320x200" "msx1-screen2 msx1-cells 256x192"; do
  set -- $screen
  for mode in "${modes[@]}"; do
    $cli $out/color-$2-$3.png $out/$1.png --machine $1 $mode >/dev/null
    cmp -s $out/color-$2-$3.png $out/$1.png \
      || fail "color:$2 alone, --machine $1 $mode: output differs from input"
  done
  pass "color:$2 alone, --machine $1, with each of the $kernel_count kernels, and with --bayer 8, pure and with floyd-steinberg: output == input"
done

# 7. A .scr file (--format scr) holds the same picture as the PNG of the
#    same run. It's decoded here independently: each pixel's byte by the
#    Spectrum's address formula, its bit (1 = ink), its cell's attribute,
#    and the colors from the code bits (0xD8 normal, 0xFF bright). It must
#    match the PNG pixel for pixel, be 6912 bytes long, and leave FLASH off.
$cli $out/color-256x192.png $out/zx-color.png --machine zx-spectrum --kernel atkinson >/dev/null
$cli $out/color-256x192.png $out/zx-color.scr --machine zx-spectrum --kernel atkinson --format scr >/dev/null
result=$(node -e '
  const fs = require("fs"); const { PNG } = require("pngjs");
  const scr = fs.readFileSync(process.argv[1]);
  const png = PNG.sync.read(fs.readFileSync(process.argv[2]));
  if (scr.length !== 6912) { console.log(scr.length + " bytes, not 6912"); process.exit(); }
  let wrong = 0, flash = 0;
  for (let i = 6144; i < 6912; i++) if (scr[i] & 128) flash++;
  for (let y = 0; y < 192; y++) for (let x = 0; x < 256; x++) {
    const address = ((y & 0xC0) << 5) | ((y & 7) << 8) | ((y & 0x38) << 2) | (x >> 3);
    const isInk = (scr[address] >> (7 - (x & 7))) & 1;
    const attribute = scr[6144 + (y >> 3) * 32 + (x >> 3)];
    const code = isInk ? attribute & 7 : (attribute >> 3) & 7;
    const level = attribute & 64 ? 255 : 216;
    const i = (y * 256 + x) * 4;
    if (png.data[i] !== (code & 2 ? level : 0) || png.data[i + 1] !== (code & 4 ? level : 0)
      || png.data[i + 2] !== (code & 1 ? level : 0)) wrong++;
  }
  console.log(wrong === 0 && flash === 0 ? "ok" : wrong + " pixels differ, " + flash + " cells with FLASH");' \
  $out/zx-color.scr $out/zx-color.png)
[ "$result" = ok ] \
  && pass "color composite at 256x192, --machine zx-spectrum --format scr: the .scr decodes to the PNG" \
  || fail "color composite at 256x192, --machine zx-spectrum --format scr: $result"

# 8. A .scr file, a tape, a .prg, an .art, a .koa or an .sc2 holds exactly
#    one screen (256×192, or 320×200 for the C64), so another size is
#    rejected before dithering:
#    exit code 1, an error naming the size, and no file written.
for target in "zx-spectrum scr 256x192" "zx-spectrum tap 256x192" "c64-hires prg 320x200" "c64-hires art 320x200" "c64-multicolor prg 320x200" "c64-multicolor koa 320x200" "msx1-screen2 sc2 256x192"; do
  set -- $target
  rm -f $out/wrong-size.$2
  code=0
  $cli $out/color-512.png $out/wrong-size.$2 --machine $1 --format $2 >/dev/null 2>$out/wrong-size.err || code=$?
  [ "$code" -eq 1 ] && [ ! -e $out/wrong-size.$2 ] && grep -q "needs a $3 image" $out/wrong-size.err \
    && pass "color composite at 512x512, --machine $1 --format $2: rejected (exit 1), no file written" \
    || fail "color composite at 512x512, --machine $1 --format $2: exit code $code (expected 1), file written: $([ -e $out/wrong-size.$2 ] && echo yes || echo no), error: $(cat $out/wrong-size.err)"
done

# 9. A tape (.tap; the format comes from the extension here, without
#    --format, so the CLI's inference is checked too) holds a BASIC loader,
#    then the screen: read here
#    independently, block by block (two-byte length, low byte first; flag;
#    bytes; checksum, so that all of a block's bytes XOR to 0). Program
#    header (type 0, autostart line 10, its length), the loader's bytes
#    (10 LOAD "" SCREEN$: PAUSE 0, as the Spectrum stores it), screen
#    header (type 3, 6912 bytes at 16384), both named after the output
#    file, and the screen's bytes equal to the .scr of the same run (7).
$cli $out/color-256x192.png $out/zx-color.tap --machine zx-spectrum --kernel atkinson >/dev/null
result=$(node -e '
  const fs = require("fs");
  const tap = fs.readFileSync(process.argv[1]);
  const scr = fs.readFileSync(process.argv[2]);
  const blocks = [];
  let at = 0, problem = "";
  while (at < tap.length && !problem) {
    const n = tap[at] | (tap[at + 1] << 8);
    const body = tap.subarray(at + 2, at + 2 + n);
    if (n < 2 || body.length !== n) problem = "the block at " + at + " is cut short";
    else if (body.reduce((x, b) => x ^ b, 0) !== 0) problem = "the block at " + at + " has a wrong checksum";
    else blocks.push({ flag: body[0], bytes: body.subarray(1, n - 1) });
    at += 2 + n;
  }
  const word = (b, i) => b[i] | (b[i + 1] << 8);
  const name = (b) => String.fromCharCode(...b.subarray(1, 11));
  const loader = [0, 10, 14, 0, 0xef, 0x22, 0x22, 0xaa, 0x3a, 0xf2, 0x30, 0x0e, 0, 0, 0, 0, 0, 0x0d];
  if (!problem) {
    const [ph, pd, sh, sd] = blocks;
    if (blocks.map((b) => b.flag).join() !== "0,255,0,255") problem = "flags " + blocks.map((b) => b.flag).join();
    else if (ph.bytes[0] !== 0 || word(ph.bytes, 13) !== 10 || word(ph.bytes, 11) !== pd.bytes.length
      || word(ph.bytes, 15) !== pd.bytes.length) problem = "the program header";
    else if (Buffer.compare(Buffer.from(loader), pd.bytes) !== 0) problem = "the loader: " + [...pd.bytes].join();
    else if (sh.bytes[0] !== 3 || word(sh.bytes, 11) !== 6912 || word(sh.bytes, 13) !== 16384) problem = "the screen header";
    else if (name(ph.bytes) !== "zx-color  " || name(sh.bytes) !== "zx-color  ") problem = "the names";
    else if (Buffer.compare(sd.bytes, scr) !== 0) problem = "the screen differs from the .scr";
  }
  console.log(problem || "ok");' $out/zx-color.tap $out/zx-color.scr)
[ "$result" = ok ] \
  && pass "color composite at 256x192, --machine zx-spectrum to a .tap: loader, then the .scr's screen" \
  || fail "color composite at 256x192, --machine zx-spectrum to a .tap: $result"

# 10. --machine-palette picks which of the Spectrum's colors the cells may
#     use: with normal, every channel of every pixel is 0 or 216 (0xD8);
#     with bright, 0 or 255 (black is the same either way).
for palette in "normal 216" "bright 255"; do
  set -- $palette
  $cli $out/color-256x192.png $out/zx-$1.png --machine zx-spectrum --machine-palette $1 --bayer 8 >/dev/null
  others=$(node -e '
    const fs = require("fs"); const { PNG } = require("pngjs");
    const p = PNG.sync.read(fs.readFileSync(process.argv[1])); const level = Number(process.argv[2]);
    let n = 0;
    for (let i = 0; i < p.data.length; i += 4) for (let c = 0; c < 3; c++) if (p.data[i + c] !== 0 && p.data[i + c] !== level) n++;
    console.log(n);' $out/zx-$1.png $2)
  [ "$others" -eq 0 ] \
    && pass "color composite at 256x192, --machine zx-spectrum --machine-palette $1: every channel 0 or $2" \
    || fail "color composite at 256x192, --machine zx-spectrum --machine-palette $1: $others channel values other than 0 and $2"
done

# 11. A .prg (the format from the extension) is a C64 program that shows
#     the picture of the PNG of the same run. It's read here
#     independently: the load address, 2049; the BASIC viewer, line by
#     line through each line's link, with the keywords' tokens written out
#     here, against its listing; the colors at 3072 (foreground × 16 +
#     background) and the bitmap at 8192 (each cell's 8 bytes in a row, 1
#     for the foreground), with Colodore's values written out here. It
#     must match the PNG pixel for pixel and be 14,145 bytes long. The
#     viewer's border (line 20's POKE 53280) must be the color most
#     frequent along the PNG's edge, the lowest code on a tie, worked out
#     here from the PNG.
$cli $out/color-320x200.png $out/c64-color.png --machine c64-hires --bayer 8 >/dev/null
$cli $out/color-320x200.png $out/c64-color.prg --machine c64-hires --bayer 8 >/dev/null
result=$(node -e '
  const fs = require("fs"); const { PNG } = require("pngjs");
  const prg = fs.readFileSync(process.argv[1]);
  const png = PNG.sync.read(fs.readFileSync(process.argv[2]));
  const at = (address) => prg[address - 2049 + 2] ?? 0;
  const problems = [];
  if (prg.length !== 14145) problems.push(prg.length + " bytes, not 14145");
  if (prg[0] + 256 * prg[1] !== 2049) problems.push("loads at " + (prg[0] + 256 * prg[1]) + ", not 2049");
  const tokens = { 0xC2: "PEEK", 0x97: "POKE", 0xAF: "AND", 0xB0: "OR", 0xA1: "GET", 0x8B: "IF", 0xA7: "THEN", 0xB2: "=" };
  const lines = [];
  for (let address = 2049; at(address) + at(address + 1) > 0 && lines.length < 100; ) {
    let end = address + 4;
    while (at(end) !== 0) end++;
    const link = at(address) + 256 * at(address + 1);
    if (link !== end + 1) { problems.push("a line links to " + link + ", not " + (end + 1)); break; }
    let text = "", plain = "";
    for (let a = address + 4; a < end; a++) {
      text += tokens[at(a)] ?? (at(a) < 128 ? String.fromCharCode(at(a)) : "{" + at(a) + "}");
      plain += tokens[at(a)] ? "_" : String.fromCharCode(at(a));
    }
    if (Object.values(tokens).some((k) => plain.includes(k))) problems.push("a keyword stored as letters: " + plain);
    lines.push((at(address + 2) + 256 * at(address + 3)) + " " + text);
    address = link;
  }
  const colors = [0x000000, 0xffffff, 0x96282e, 0x5bd6ce, 0x9f2dad, 0x41b936, 0x2724c4, 0xeff347,
    0x9f4815, 0x5e3500, 0xda5f66, 0x474747, 0x787878, 0x91ff84, 0x6864ff, 0xaeaeae];
  // The border: the edge pixels of the PNG, counted by color code.
  const counts = new Array(16).fill(0);
  for (let y = 0; y < 200; y++) for (let x = 0; x < 320; x++) {
    if (x !== 0 && x !== 319 && y !== 0 && y !== 199) continue;
    const i = (y * 320 + x) * 4;
    counts[colors.indexOf((png.data[i] << 16) | (png.data[i + 1] << 8) | png.data[i + 2])]++;
  }
  const border = counts.indexOf(Math.max(...counts));
  const expected = [
    "10 B=PEEK(53280):D=PEEK(53265):M=PEEK(53272)",
    "20 POKE 53265,D AND 239:POKE 53280," + border + ":POKE 53272,56:POKE 53265,D OR 32",
    "30 POKE 198,0",
    "40 GET K$:IF K$=\"\" THEN 40",
    "50 POKE 53265,D AND 239:POKE 53272,M:POKE 53280,B:POKE 53265,D",
  ];
  if (counts.reduce((a, b) => a + b) !== 1036) problems.push("the edge has " + counts.reduce((a, b) => a + b) + " pixels of the 16 colors, not 1036");
  if (lines.join("\n") !== expected.join("\n")) problems.push("the viewer lists as: " + lines.join(" / "));
  let wrong = 0;
  for (let y = 0; y < 200; y++) for (let x = 0; x < 320; x++) {
    const bit = (at(8192 + (y >> 3) * 320 + (x >> 3) * 8 + (y & 7)) >> (7 - (x & 7))) & 1;
    const c = at(3072 + (y >> 3) * 40 + (x >> 3));
    const rgb = colors[bit ? c >> 4 : c & 15];
    const i = (y * 320 + x) * 4;
    if (png.data[i] !== rgb >> 16 || png.data[i + 1] !== ((rgb >> 8) & 255) || png.data[i + 2] !== (rgb & 255)) wrong++;
  }
  if (wrong > 0) problems.push(wrong + " pixels differ");
  console.log(problems.length > 0 ? problems.join("; ") : "ok, border " + border);' \
  $out/c64-color.prg $out/c64-color.png)
[[ "$result" == "ok, border "* ]] \
  && pass "color composite at 320x200, --machine c64-hires to a .prg: the viewer (its border ${result#ok, border }, the edge's color), then the PNG's picture" \
  || fail "color composite at 320x200, --machine c64-hires to a .prg: $result"

# 12. An Art Studio file (.art) of the same picture, read here as RECOIL,
#     the library behind many C64 picture viewers, reads one (its
#     DecodeC64HiresFrame): the bitmap from offset 2, the colors from
#     offset 8002, a 0 bit the lower half of the cell's color byte and a 1
#     bit the upper, with Colodore's values written out here. It must match
#     the PNG of check 11's run pixel for pixel, be 9009 bytes long, load
#     at 8192, and hold the same bitmap and colors as that run's .prg.
$cli $out/color-320x200.png $out/c64-color.art --machine c64-hires --bayer 8 >/dev/null
result=$(node -e '
  const fs = require("fs"); const { PNG } = require("pngjs");
  const art = fs.readFileSync(process.argv[1]);
  const prg = fs.readFileSync(process.argv[2]);
  const png = PNG.sync.read(fs.readFileSync(process.argv[3]));
  const problems = [];
  if (art.length !== 9009) problems.push(art.length + " bytes, not 9009");
  if (art[0] + 256 * art[1] !== 8192) problems.push("loads at " + (art[0] + 256 * art[1]) + ", not 8192");
  const colors = [0x000000, 0xffffff, 0x96282e, 0x5bd6ce, 0x9f2dad, 0x41b936, 0x2724c4, 0xeff347,
    0x9f4815, 0x5e3500, 0xda5f66, 0x474747, 0x787878, 0x91ff84, 0x6864ff, 0xaeaeae];
  let wrong = 0;
  for (let y = 0; y < 200; y++) for (let x = 0; x < 320; x++) {
    const offset = (y & ~7) * 40 + (x & ~7) + (y & 7);
    const bit = (art[2 + offset] >> (~x & 7)) & 1;
    const v = art[8002 + (offset >> 3)];
    const rgb = colors[bit === 0 ? v & 15 : v >> 4];
    const i = (y * 320 + x) * 4;
    if (png.data[i] !== rgb >> 16 || png.data[i + 1] !== ((rgb >> 8) & 255) || png.data[i + 2] !== (rgb & 255)) wrong++;
  }
  if (wrong > 0) problems.push(wrong + " pixels differ");
  const prgAt = (address) => prg[address - 2049 + 2];
  for (let o = 0; o < 8000; o++) if (art[2 + o] !== prgAt(8192 + o)) { problems.push("its bitmap differs from the .prg, at offset " + o); break; }
  for (let o = 0; o < 1000; o++) if (art[8002 + o] !== prgAt(3072 + o)) { problems.push("its colors differ from the .prg, at offset " + o); break; }
  console.log(problems.length > 0 ? problems.join("; ") : "ok");' \
  $out/c64-color.art $out/c64-color.prg $out/c64-color.png)
[ "$result" = ok ] \
  && pass "color composite at 320x200, --machine c64-hires to an .art: read as RECOIL does, the PNG's picture" \
  || fail "color composite at 320x200, --machine c64-hires to an .art: $result"

# 13. --gamma off, 1.0 and 1 are the default, no conversion: the same bytes
#     as without --gamma, through the gray pipeline (--gray), per channel,
#     and to a machine's screen file.
gamma_default() {  # input, output extension, options
  local input=$1 ext=$2; shift 2
  $cli $input $out/gamma-default.$ext "$@" >/dev/null
  for gamma in off 1.0 1; do
    $cli $input $out/gamma-$gamma.$ext "$@" --gamma $gamma >/dev/null
    cmp -s $out/gamma-default.$ext $out/gamma-$gamma.$ext \
      || fail "$input, $* --gamma $gamma: differs from no --gamma"
  done
}
gamma_default $out/color-256x192.png png --gray
gamma_default $out/color-256x192.png png --levels 4 --kernel atkinson
gamma_default $out/color-256x192.png scr --machine zx-spectrum --bayer 2
gamma_default $out/color-256x192.png sc2 --machine msx1-screen2 --kernel atkinson
gamma_default $out/color-320x200.png koa --machine c64-multicolor --machine-background blue --bayer 2
pass "color composite, --gamma off, 1.0 and 1: the same bytes as no --gamma (--gray; --levels 4 with atkinson; a ZX Spectrum .scr; an MSX .sc2; a C64 Koala file)"

# 14. Checks 1, 2, 4 and 6 under each curve. The levels, the palettes'
#     colors and the machines' colors are bytes, which come back exactly
#     from their light (linear light's decisions 2, 3 and 5, CLAUDE.md):
#     a picture made only of them has zero error everywhere and comes back
#     unchanged, websafe216 and 6 levels still choose alike (both on stored
#     values), and ordered dithering without diffusion keeps neutral
#     pixels neutral. Two kernels each where the error is zero: the kernel
#     can't matter there, and the library's properties cover any kernel.
#     Check 1 on the 256x192 composite, for time.
for gamma in 1.2 1.5 1.8 srgb; do
  $cli $out/color-256x192.png $out/websafe.png --palette websafe216 --gamma $gamma >/dev/null
  $cli $out/color-256x192.png $out/levels6.png --levels 6 --gamma $gamma >/dev/null
  cmp -s $out/websafe.png $out/levels6.png \
    || fail "color composite at 256x192, --gamma $gamma: --palette websafe216 != --levels 6"
  for mode in "--palette websafe216" "--levels 6"; do
    for kernel in floyd-steinberg atkinson; do
      $cli $out/color-palette-exact-128.png $out/exact.png $mode --kernel $kernel --gamma $gamma >/dev/null
      cmp -s $out/color-palette-exact-128.png $out/exact.png \
        || fail "color:palette-exact alone, $mode --kernel $kernel --gamma $gamma: output differs from input"
    done
  done
  $cli $out/color-512.png $out/bayer-none.png --bayer 4 --kernel none --levels 4 --gamma $gamma >/dev/null
  colored=$(node -e '
    const fs = require("fs"); const { PNG } = require("pngjs");
    const a = PNG.sync.read(fs.readFileSync(process.argv[1]));
    const b = PNG.sync.read(fs.readFileSync(process.argv[2]));
    let colored = 0;
    for (let i = 0; i < a.data.length; i += 4)
      if (a.data[i] === a.data[i + 1] && a.data[i + 1] === a.data[i + 2]
          && (b.data[i] !== b.data[i + 1] || b.data[i + 1] !== b.data[i + 2])) colored++;
    console.log(colored);' $out/color-512.png $out/bayer-none.png)
  [ "$colored" -eq 0 ] \
    || fail "color composite, --bayer 4 --kernel none --levels 4 --gamma $gamma: $colored neutral pixels came out colored"
  for screen in "zx-spectrum zx-cells 256x192" "c64-hires c64-cells 320x200" "c64-multicolor c64-multicolor-cells 320x200" "msx1-screen2 msx1-cells 256x192"; do
    set -- $screen
    for mode in "--kernel floyd-steinberg" "--bayer 8"; do
      $cli $out/color-$2-$3.png $out/$1.png --machine $1 $mode --gamma $gamma >/dev/null
      cmp -s $out/color-$2-$3.png $out/$1.png \
        || fail "color:$2 alone, --machine $1 $mode --gamma $gamma: output differs from input"
    done
  done
  pass "--gamma $gamma: websafe216 == --levels 6; color:palette-exact unchanged; neutral pixels stay neutral; color:zx-cells, color:c64-cells, color:c64-multicolor-cells and color:msx1-cells unchanged"
done

# 15. With srgb, 128 has 21.6% of white's light, and pure ordered dithering
#     with the 8x8 Bayer map puts a dot where a pixel's share of the light
#     is above the map's threshold, (rank + 0.5) / 64. Exact counts per 64
#     pixels, through each of the CLI's three pipelines, so that each must
#     pass the gamma on:
#     - gray, a flat 128: white for ranks 0 to 13, 14 dots (32 without);
#     - per channel, a flat (128, 128, 0), a color: 14 dots of red (and
#       green) per 64;
#     - a ZX Spectrum screen, a flat 128 at 256x192: each cell black and
#       white (216), and 128 is 0.314 of the way in light, so 20 dots (38
#       without).
flat() {  # width, height, r, g, b, file
  node -e '
    const fs = require("fs"); const { PNG } = require("pngjs");
    const [w, h, r, g, b, file] = process.argv.slice(1);
    const png = new PNG({ width: +w, height: +h });
    for (let i = 0; i < png.data.length; i += 4) png.data.set([+r, +g, +b, 255], i);
    fs.writeFileSync(file, PNG.sync.write(png, { colorType: r === g && g === b ? 0 : 2 }));' "$@"
}
count_dots() {  # file, channel value: pixels whose red channel has it
  node -e '
    const fs = require("fs"); const { PNG } = require("pngjs");
    const p = PNG.sync.read(fs.readFileSync(process.argv[1]));
    let n = 0;
    for (let i = 0; i < p.data.length; i += 4) if (p.data[i] === +process.argv[2]) n++;
    console.log(n);' "$@"
}
flat 64 64 128 128 128 $out/flat-gray.png
flat 64 64 128 128 0 $out/flat-color.png
flat 256 192 128 128 128 $out/flat-zx.png
$cli $out/flat-gray.png $out/flat-gray-srgb.png --bayer 8 --gamma srgb >/dev/null
$cli $out/flat-color.png $out/flat-color-srgb.png --levels 2 --bayer 8 --gamma srgb >/dev/null
$cli $out/flat-zx.png $out/flat-zx-srgb.png --machine zx-spectrum --bayer 8 --gamma srgb >/dev/null
gray=$(count_dots $out/flat-gray-srgb.png 255)
color=$(count_dots $out/flat-color-srgb.png 255)
zx=$(count_dots $out/flat-zx-srgb.png 216)
[ "$gray" -eq $((14 * 64)) ] && [ "$color" -eq $((14 * 64)) ] && [ "$zx" -eq $((20 * 256 * 192 / 64)) ] \
  && pass "flat 128 with --bayer 8 --gamma srgb: 14 dots in 64 in gray and per channel, 20 on a ZX Spectrum screen" \
  || fail "flat 128 with --bayer 8 --gamma srgb: $gray gray, $color color, $zx ZX dots, not $((14 * 64)), $((14 * 64)), $((20 * 256 * 192 / 64))"

# 16. --check-engine: this Node computes the light curves exactly as the
#     reference does (Test.Puregrain.SelfCheckSpec checks the same in the
#     library's tests; here the CLI's mode and its exit code).
message=$($cli --check-engine) && [[ "$message" == "Engine check passed"* ]] \
  && pass "--check-engine: exit 0, \"$message\"" \
  || fail "--check-engine: \"$message\""

# 17. The CLI's own name and version, through the real launcher, whose file
#     name the CLI must not show: --version prints "puregrain" and the
#     library's version from the root spago.yaml (OptionsSpec checks the
#     constant against it too), with exit code 0; --help's usage line names
#     "puregrain", on standard output, with 0; a rejected command line exits
#     with 1, its usage on standard error and nothing on standard output.
expected="puregrain $(sed -n 's/^    version: //p' spago.yaml)"
message=$($cli --version) && [ "$message" = "$expected" ] \
  && pass "--version: exit 0, \"$message\"" \
  || fail "--version: \"$message\", not \"$expected\""
help=$($cli --help) && [[ "$help" == *$'\nUsage: puregrain ('* ]] \
  && pass "--help: exit 0, the usage line names \"puregrain\"" \
  || fail "--help: $(echo "$help" | grep -m1 '^Usage') (expected \"Usage: puregrain (...\")"
code=0
$cli --bogus >$out/rejected.out 2>$out/rejected.err || code=$?
[ "$code" -eq 1 ] && [ ! -s $out/rejected.out ] && grep -q '^Usage: puregrain (' $out/rejected.err \
  && pass "a rejected command line: exit 1, the usage on standard error, naming \"puregrain\"" \
  || fail "a rejected command line: exit code $code (expected 1), standard output: $(cat $out/rejected.out), standard error: $(head -3 $out/rejected.err)"

# 18. --serpentine (every other row right to left, the kernel mirrored
#     there). The library checks the result against its own reference
#     implementation (Test.Puregrain.DiffusionMechanicsSpec); here, that the
#     CLI passes it on in each pipeline and keeps the exact properties:
#     - in the gray pipeline, per channel and on a machine's screen, it
#       changes the result, and the report line names it;
#     - a picture of one row comes out as without it, since row 0 runs left
#       to right either way (a flat 128 at an even width: scanned from the
#       right, its alternating dots would come out the other way round);
#     - pictures with zero error everywhere still come back unchanged
#       (checks 2 and 6): palette colors, with two kernels, the second
#       reaching two rows down; and machine cells, where on the rows
#       scanned right to left each pixel must still find its own cell by
#       its column, with error diffusion and with --bayer 8 in the hybrid.
for mode in "--gray" "--levels 4" "--machine zx-spectrum"; do
  $cli $out/color-256x192.png $out/raster.png $mode >/dev/null
  report=$($cli $out/color-256x192.png $out/serpentine.png $mode --serpentine)
  if cmp -s $out/raster.png $out/serpentine.png; then
    fail "color composite at 256x192, $mode --serpentine: the same bytes as without it"
  fi
  [[ "$report" == *"(floyd-steinberg, serpentine, "* ]] \
    || fail "color composite at 256x192, $mode --serpentine: the report doesn't name it: $report"
done
flat 64 1 128 128 128 $out/flat-row.png
$cli $out/flat-row.png $out/row-raster.png >/dev/null
$cli $out/flat-row.png $out/row-serpentine.png --serpentine >/dev/null
cmp -s $out/row-raster.png $out/row-serpentine.png \
  || fail "a flat 128 of one row, --serpentine: differs from without it (row 0 must run left to right)"
for mode in "--palette websafe216" "--levels 6"; do
  for kernel in floyd-steinberg jjn; do
    $cli $out/color-palette-exact-128.png $out/exact.png $mode --kernel $kernel --serpentine >/dev/null
    cmp -s $out/color-palette-exact-128.png $out/exact.png \
      || fail "color:palette-exact alone, $mode --kernel $kernel --serpentine: output differs from input"
  done
done
for screen in "zx-spectrum zx-cells 256x192" "c64-hires c64-cells 320x200" "c64-multicolor c64-multicolor-cells 320x200" "msx1-screen2 msx1-cells 256x192"; do
  set -- $screen
  for mode in "--kernel floyd-steinberg" "--bayer 8 --kernel floyd-steinberg"; do
    $cli $out/color-$2-$3.png $out/$1.png --machine $1 $mode --serpentine >/dev/null
    cmp -s $out/color-$2-$3.png $out/$1.png \
      || fail "color:$2 alone, --machine $1 $mode --serpentine: output differs from input"
  done
done
pass "--serpentine: changes the result in the gray pipeline, per channel and on a ZX Spectrum screen, and the report names it; a row alone unchanged; color:palette-exact, color:zx-cells, color:c64-cells, color:c64-multicolor-cells and color:msx1-cells unchanged"

# 19. --kernel ostromoukhov: weights by the pixel's tone (the library's
#     ostromoukhov). The library checks it against its reference
#     (Test.Puregrain.OstromoukhovSpec); here, through the whole CLI:
#     - it always scans serpentine: the same bytes with --serpentine and
#       without, and the report line names the scan both times;
#     - the tone reaches the weights in the gray pipeline and per channel:
#       between two levels the method is its black-and-white self scaled
#       down, so a flat v up to 85 with four levels (0, 85, 170, 255)
#       comes out as a flat 3v with two, 85 for 255, dot for dot. Four,
#       since 85 is a third of 255 exactly (three levels' middle is 128).
report1=$($cli $out/color-256x192.png $out/ostro.png --kernel ostromoukhov)
report2=$($cli $out/color-256x192.png $out/ostro-serpentine.png --kernel ostromoukhov --serpentine)
cmp -s $out/ostro.png $out/ostro-serpentine.png \
  || fail "color composite at 256x192, --kernel ostromoukhov: --serpentine changes the result"
for report in "$report1" "$report2"; do
  [[ "$report" == *"(ostromoukhov, serpentine, "* ]] \
    || fail "--kernel ostromoukhov: the report doesn't name serpentine: $report"
done
same_scaled() {  # four-level result, two-level result: 85 counts as 255
  node -e '
    const fs = require("fs"); const { PNG } = require("pngjs");
    const [a, b] = process.argv.slice(1).map(f => PNG.sync.read(fs.readFileSync(f)).data);
    const scaled = v => (v === 85 ? 255 : v);
    process.exit(a.length === b.length && a.every((v, i) => scaled(v) === b[i]) ? 0 : 1);' "$@"
}
for colors in "10 10 10 30 30 30" "32 32 32 96 96 96" "64 64 64 192 192 192" "80 80 80 240 240 240" "10 32 80 30 96 240"; do
  set -- $colors
  flat 64 32 $1 $2 $3 $out/ostro-flat-v.png
  flat 64 32 $4 $5 $6 $out/ostro-flat-3v.png
  $cli $out/ostro-flat-v.png $out/ostro-levels4.png --kernel ostromoukhov --levels 4 >/dev/null
  $cli $out/ostro-flat-3v.png $out/ostro-levels2.png --kernel ostromoukhov --levels 2 >/dev/null
  same_scaled $out/ostro-levels4.png $out/ostro-levels2.png \
    || fail "--kernel ostromoukhov: a flat ($1, $2, $3) with --levels 4 isn't a flat ($4, $5, $6) with --levels 2, scaled"
done
pass "--kernel ostromoukhov: always serpentine, and the report says so; a flat v with 4 levels is a flat 3v with 2, scaled, in gray and per channel"

# 20. --kernel zhou-fang: Ostromoukhov's neighbours with weights of its
#     own, and a threshold raised by noise (the library's zhouFang; checked
#     against its reference in Test.Puregrain.ZhouFangSpec). Here, through
#     the whole CLI:
#     - it always scans serpentine, and the report line says so; and it
#       isn't Ostromoukhov's result;
#     - it's rejected with --bayer, over levels and in a machine's cells
#       (exit 1, the reason on standard error, no file): the map sets the
#       threshold already, so the noise would be ignored;
#     - the raise is a fraction of the interval between two levels, so a
#       flat v with four levels comes out as a flat 3v with two, scaled,
#       in gray and per channel, as for check 19.
#     Checks 2 and 6 run it too: an exact image stays exact, since the
#     raise only moves the threshold up from between two levels.
report1=$($cli $out/color-256x192.png $out/zf.png --kernel zhou-fang)
report2=$($cli $out/color-256x192.png $out/zf-serpentine.png --kernel zhou-fang --serpentine)
cmp -s $out/zf.png $out/zf-serpentine.png \
  || fail "color composite at 256x192, --kernel zhou-fang: --serpentine changes the result"
# check 19's ostro.png, from the same picture: the CLI must run Zhou-Fang's
# own method, not Ostromoukhov's
! cmp -s $out/zf.png $out/ostro.png \
  || fail "color composite at 256x192: --kernel zhou-fang gives --kernel ostromoukhov's result"
for report in "$report1" "$report2"; do
  [[ "$report" == *"(zhou-fang, serpentine, "* ]] \
    || fail "--kernel zhou-fang: the report doesn't name serpentine: $report"
done
for mode in "--bayer 4" "--bayer 8 --levels 4" "--machine zx-spectrum --bayer 2"; do
  rm -f $out/zf-bayer.png
  code=0
  $cli $out/color-256x192.png $out/zf-bayer.png --kernel zhou-fang $mode >/dev/null 2>$out/zf-bayer.err || code=$?
  [ "$code" -eq 1 ] && [ ! -e $out/zf-bayer.png ] && grep -q "can't be combined with --bayer" $out/zf-bayer.err \
    || fail "--kernel zhou-fang $mode: exit code $code (expected 1), or a file written, or no reason given: $(head -3 $out/zf-bayer.err)"
done
for colors in "10 10 10 30 30 30" "32 32 32 96 96 96" "64 64 64 192 192 192" "80 80 80 240 240 240" "10 32 80 30 96 240"; do
  set -- $colors
  flat 64 32 $1 $2 $3 $out/zf-flat-v.png
  flat 64 32 $4 $5 $6 $out/zf-flat-3v.png
  $cli $out/zf-flat-v.png $out/zf-levels4.png --kernel zhou-fang --levels 4 >/dev/null
  $cli $out/zf-flat-3v.png $out/zf-levels2.png --kernel zhou-fang --levels 2 >/dev/null
  same_scaled $out/zf-levels4.png $out/zf-levels2.png \
    || fail "--kernel zhou-fang: a flat ($1, $2, $3) with --levels 4 isn't a flat ($4, $5, $6) with --levels 2, scaled"
done
pass "--kernel zhou-fang: always serpentine, and the report says so; not Ostromoukhov's result; rejected with --bayer; a flat v with 4 levels is a flat 3v with 2, scaled, in gray and per channel"

# 21. An .sc2 (the format from the extension) is the MSX's video memory as
#     Disk BASIC's BSAVE saves it, read here as RECOIL, the library behind
#     many picture viewers, reads one (its DecodeSc2Sc4): the header (254,
#     then 0, 14335 and 0, low byte first), the pattern of a pixel through
#     the name table (each third of the screen its own 2048 bytes), its
#     color byte at the same offset plus 8192, a 1 bit the upper half (the
#     foreground) and a 0 bit the lower; with WebMSX's V9928 colors written
#     out here. It must match the PNG of the same run pixel for pixel, be
#     14,343 bytes long, hold the names 0 to 255 three times, and its 32
#     sprites must sit above the screen (Y 209), with zeros up to the colors.
$cli $out/color-256x192.png $out/msx1-color.png --machine msx1-screen2 --bayer 4 >/dev/null
$cli $out/color-256x192.png $out/msx1-color.sc2 --machine msx1-screen2 --bayer 4 >/dev/null
result=$(node -e '
  const fs = require("fs"); const { PNG } = require("pngjs");
  const sc2 = fs.readFileSync(process.argv[1]);
  const png = PNG.sync.read(fs.readFileSync(process.argv[2]));
  const problems = [];
  if (sc2.length !== 14343) problems.push(sc2.length + " bytes, not 14343");
  const word = (i) => sc2[i] | (sc2[i + 1] << 8);
  if (sc2[0] !== 254 || word(1) !== 0 || word(3) !== 0x37ff || word(5) !== 0) problems.push("the header: " + [...sc2.subarray(0, 7)].join());
  const vram = (address) => sc2[7 + address];
  for (let i = 0; i < 768; i++) if (vram(0x1800 + i) !== i % 256) { problems.push("the name table at " + i); break; }
  for (let i = 0; i < 128; i++) if (vram(0x1b00 + i) !== (i % 4 === 0 ? 209 : 0)) { problems.push("the sprites at " + i); break; }
  for (let a = 0x1b80; a < 0x2000; a++) if (vram(a) !== 0) { problems.push("not zero at " + a); break; }
  const colors = [null, 0x000000, 0x40b74a, 0x75cf7e, 0x5956d7, 0x8077ef, 0xb85f51, 0x66dbee, 0xd9665a,
    0xfd8a7e, 0xccc360, 0xded088, 0x3ba142, 0xb667b4, 0xcccccc, 0xffffff];
  let wrong = 0;
  for (let y = 0; y < 192; y++) for (let x = 0; x < 256; x++) {
    const offset = (y >> 6) * 2048 + vram(0x1800 + (y >> 3) * 32 + (x >> 3)) * 8 + (y & 7);
    const bit = (vram(offset) >> (7 - (x & 7))) & 1;
    const c = vram(0x2000 + offset);
    const rgb = colors[bit ? c >> 4 : c & 15];
    const i = (y * 256 + x) * 4;
    if (rgb == null || png.data[i] !== rgb >> 16 || png.data[i + 1] !== ((rgb >> 8) & 255) || png.data[i + 2] !== (rgb & 255)) wrong++;
  }
  if (wrong > 0) problems.push(wrong + " pixels differ");
  console.log(problems.length > 0 ? problems.join("; ") : "ok");' \
  $out/msx1-color.sc2 $out/msx1-color.png)
[ "$result" = ok ] \
  && pass "color composite at 256x192, --machine msx1-screen2 to an .sc2: read as RECOIL does, the PNG's picture" \
  || fail "color composite at 256x192, --machine msx1-screen2 to an .sc2: $result"

# 22. A Koala Painter file (.koa) of the color composite on a blue
#     background, read here as RECOIL, the library behind many C64 picture
#     viewers, reads one (its DecodeIpt and GetC64Multicolor): the bitmap
#     from offset 2, two bits a wide pixel, the leftmost in the highest
#     two; the screen memory from 8002, the color RAM's bytes from 9002,
#     the background at 10002; 00 the background, 01 the screen byte's
#     upper half, 10 its lower, 11 the color RAM's; with Colodore's values
#     written out here. It must match the PNG of the same run pixel for
#     pixel, be 10,003 bytes long, load at 24576 and hold the background 6.
#     The .kla of the same run is the same file. The .prg of the same run
#     (the viewer, then the screen memory at 3072, the color RAM's bytes at
#     4096, the swap routine at 5120 and the bitmap at 8192) must hold the
#     Koala file's parts, list as the multicolor viewer with the border and
#     the background 6 (line 30), and its routine must be the one written
#     out here from its listing.
$cli $out/color-320x200.png $out/c64mc-color.png --machine c64-multicolor --machine-background blue --bayer 2 >/dev/null
$cli $out/color-320x200.png $out/c64mc-color.koa --machine c64-multicolor --machine-background blue --bayer 2 >/dev/null
$cli $out/color-320x200.png $out/c64mc-color.kla --machine c64-multicolor --machine-background 6 --bayer 2 >/dev/null
$cli $out/color-320x200.png $out/c64mc-color.prg --machine c64-multicolor --machine-background blue --bayer 2 >/dev/null
cmp -s $out/c64mc-color.koa $out/c64mc-color.kla \
  || fail "color composite at 320x200, --machine c64-multicolor: the .kla differs from the .koa"
result=$(node -e '
  const fs = require("fs"); const { PNG } = require("pngjs");
  const koa = fs.readFileSync(process.argv[1]);
  const prg = fs.readFileSync(process.argv[2]);
  const png = PNG.sync.read(fs.readFileSync(process.argv[3]));
  const problems = [];
  if (koa.length !== 10003) problems.push(koa.length + " bytes, not 10003");
  if (koa[0] + 256 * koa[1] !== 24576) problems.push("loads at " + (koa[0] + 256 * koa[1]) + ", not 24576");
  if (koa[10002] !== 6) problems.push("the background is " + koa[10002] + ", not 6");
  const colors = [0x000000, 0xffffff, 0x96282e, 0x5bd6ce, 0x9f2dad, 0x41b936, 0x2724c4, 0xeff347,
    0x9f4815, 0x5e3500, 0xda5f66, 0x474747, 0x787878, 0x91ff84, 0x6864ff, 0xaeaeae];
  let wrong = 0;
  for (let y = 0; y < 200; y++) for (let x = 0; x < 320; x++) {
    const offset = (y & ~7) * 40 + (x & ~7) + (y & 7);
    const cell = offset >> 3;
    const pair = (koa[2 + offset] >> (~x & 6)) & 3;
    const code = [koa[10002], koa[8002 + cell] >> 4, koa[8002 + cell] & 15, koa[9002 + cell] & 15][pair];
    const rgb = colors[code];
    const i = (y * 320 + x) * 4;
    if (png.data[i] !== rgb >> 16 || png.data[i + 1] !== ((rgb >> 8) & 255) || png.data[i + 2] !== (rgb & 255)) wrong++;
  }
  if (wrong > 0) problems.push(wrong + " pixels differ");
  if (prg.length !== 14145) problems.push("the .prg has " + prg.length + " bytes, not 14145");
  if (prg[0] + 256 * prg[1] !== 2049) problems.push("the .prg loads at " + (prg[0] + 256 * prg[1]) + ", not 2049");
  const at = (address) => prg[address - 2049 + 2] ?? 0;
  const same = (what, from, koaFrom, n) => {
    for (let o = 0; o < n; o++) if (at(from + o) !== koa[koaFrom + o]) { problems.push("the .prg and the .koa differ in the " + what + ", at offset " + o); return; }
  };
  same("bitmap", 8192, 2, 8000);
  same("screen memory", 3072, 8002, 1000);
  same("color RAM", 4096, 9002, 1000);
  const routine = [0xa2, 0x00];
  for (let page = 0; page < 4; page++)
    routine.push(0xbd, 0x00, 0xd8 + page, 0xbc, 0x00, 0x10 + page, 0x9d, 0x00, 0x10 + page, 0x98, 0x9d, 0x00, 0xd8 + page);
  routine.push(0xe8, 0xd0, 0xc9, 0x60);
  for (let o = 0; o < routine.length; o++) if (at(5120 + o) !== routine[o]) { problems.push("the swap routine differs at " + (5120 + o)); break; }
  const tokens = { 0xC2: "PEEK", 0x97: "POKE", 0xAF: "AND", 0xB0: "OR", 0xA1: "GET", 0x8B: "IF", 0xA7: "THEN", 0xB2: "=", 0x9E: "SYS" };
  const lines = [];
  for (let address = 2049; at(address) + at(address + 1) > 0 && lines.length < 100; ) {
    let end = address + 4;
    while (at(end) !== 0) end++;
    const link = at(address) + 256 * at(address + 1);
    if (link !== end + 1) { problems.push("a line links to " + link + ", not " + (end + 1)); break; }
    let text = "", plain = "";
    for (let a = address + 4; a < end; a++) {
      text += tokens[at(a)] ?? (at(a) < 128 ? String.fromCharCode(at(a)) : "{" + at(a) + "}");
      plain += tokens[at(a)] ? "_" : String.fromCharCode(at(a));
    }
    if (Object.values(tokens).some((k) => plain.includes(k))) problems.push("a keyword stored as letters: " + plain);
    lines.push((at(address + 2) + 256 * at(address + 3)) + " " + text);
    address = link;
  }
  const expected = [
    "10 B=PEEK(53280):C=PEEK(53281):D=PEEK(53265):E=PEEK(53270):M=PEEK(53272)",
    "20 POKE 53265,D AND 239:SYS 5120",
    "30 POKE 53280,6:POKE 53281,6:POKE 53272,56:POKE 53270,E OR 16:POKE 53265,D OR 32",
    "40 POKE 198,0",
    "50 GET K$:IF K$=\"\" THEN 50",
    "60 POKE 53265,D AND 239:SYS 5120",
    "70 POKE 53272,M:POKE 53270,E:POKE 53281,C:POKE 53280,B:POKE 53265,D",
  ];
  if (lines.join("\n") !== expected.join("\n")) problems.push("the viewer lists as: " + lines.join(" / "));
  console.log(problems.length > 0 ? problems.join("; ") : "ok");' \
  $out/c64mc-color.koa $out/c64mc-color.prg $out/c64mc-color.png)
[ "$result" = ok ] \
  && pass "color composite at 320x200, --machine c64-multicolor on blue to a .koa (and .kla) and a .prg: read as RECOIL does, the PNG's picture; the .prg the same screen, its viewer and routine" \
  || fail "color composite at 320x200, --machine c64-multicolor on blue to a .koa and a .prg: $result"

# 23. --background: a picture with transparency is put onto the background
#     before it's dithered, each channel color × alpha + background ×
#     (1 − alpha), rounded, in the gamma's light under a curve. A picture of
#     every value at every alpha (x the alpha, y the value), through
#     --levels 256 --kernel none, which writes a picture of bytes back as it
#     is: with off against that mix in whole numbers, written out here (no
#     mix is exactly half-way); with srgb against the library's own
#     Puregrain.Preprocess.flatten, so the CLI's reading and order are what's
#     checked. White by default; an opaque picture is the same with any
#     background; a # is rejected with advice.
node --input-type=module -e '
  import { PNG } from "pngjs"; import fs from "node:fs";
  const png = new PNG({ width: 256, height: 256 });
  for (let y = 0; y < 256; y++) for (let x = 0; x < 256; x++) {
    const i = (y * 256 + x) * 4;
    png.data[i] = y; png.data[i + 1] = 255 - y; png.data[i + 2] = (y * 37) % 256; png.data[i + 3] = x;
  }
  fs.writeFileSync(process.argv[1], PNG.sync.write(png));' $out/every-alpha.png
for run in "off ffffff" "off 2a5ac8" "srgb ffffff" "srgb 2a5ac8"; do
  set -- $run
  background=(); [ "$2" = ffffff ] || background=(--background $2)
  $cli $out/every-alpha.png $out/every-alpha-$1-$2.png --levels 256 --kernel none --gamma $1 "${background[@]}" >$out/every-alpha.log
  grep -q "^Transparent parts put onto the background, $2$" $out/every-alpha.log \
    || fail "every value at every alpha onto $2 under $1: the report doesn't say so: $(cat $out/every-alpha.log)"
  result=$(node --input-type=module -e '
    import { PNG } from "pngjs"; import fs from "node:fs"; import path from "node:path";
    const [file, gammaName, hex] = process.argv.slice(1);
    const output = process.env.PUREGRAIN_OUTPUT || "output";
    const { flatten } = await import(path.resolve(output, "Puregrain.Preprocess/index.js"));
    const { gammaSrgb } = await import(path.resolve(output, "Puregrain.Gamma/index.js"));
    const bg = [0, 2, 4].map((i) => parseInt(hex.slice(i, i + 2), 16));
    const onto = flatten(gammaSrgb)({ r: bg[0], g: bg[1], b: bg[2] });
    const got = PNG.sync.read(fs.readFileSync(file)).data;
    let wrong = 0, first = "";
    for (let y = 0; y < 256; y++) for (let a = 0; a < 256; a++) {
      const c = [y, 255 - y, (y * 37) % 256];
      const want = gammaName === "off"
        ? c.map((v, k) => Math.floor((2 * (v * a + bg[k] * (255 - a)) + 255) / 510))
        : (({ r, g, b }) => [r, g, b])(onto({ r: c[0], g: c[1], b: c[2], a }));
      const i = (y * 256 + a) * 4;
      for (let k = 0; k < 3; k++) if (got[i + k] !== want[k]) { wrong++; if (!first) first = `value ${y}, alpha ${a}: ${got[i + k]}, not ${want[k]}`; }
    }
    console.log(wrong === 0 ? "ok" : wrong + " channels differ, the first at " + first);' \
    $out/every-alpha-$1-$2.png $1 $2)
  [ "$result" = ok ] \
    && pass "every value at every alpha onto $2 under $1: as the mix$([ $1 = srgb ] && echo " in light, by the library's flatten" || echo " in whole numbers")" \
    || fail "every value at every alpha onto $2 under $1: $result"
done
$cli $out/color-256x192.png $out/opaque-white.png --levels 4 >/dev/null
$cli $out/color-256x192.png $out/opaque-blue.png --levels 4 --background 2a5ac8 >$out/opaque-blue.log
cmp -s $out/opaque-white.png $out/opaque-blue.png && ! grep -q "Transparent" $out/opaque-blue.log \
  && pass "an opaque picture with --background 2a5ac8: the same bytes as without, nothing said" \
  || fail "an opaque picture with --background 2a5ac8 differs from the default, or the report names transparency"
code=0
$cli $out/color-256x192.png $out/hash.png --background '#2a5ac8' >/dev/null 2>$out/hash.err || code=$?
[ "$code" -eq 1 ] && grep -q "write the background without its #: --background 2a5ac8" $out/hash.err \
  && pass "--background '#2a5ac8': rejected (exit 1), advising to drop the #" \
  || fail "--background '#2a5ac8': exit code $code, error: $(cat $out/hash.err)"

# 24. --fit: a picture of another size is fitted to the machine's screen
#     (scaled down, never up, to cover it, centered, cropped, the background
#     where it doesn't reach), then dithered; so a machine's files work for
#     any size. Each run must give the same file, byte for byte, as the run
#     without --fit on the picture fitted here by the library's own
#     Puregrain.Preprocess.fit (its arithmetic is checked in its spec):
#     every machine's every file for a larger picture, and a PNG for a
#     smaller one and one wider than the screen, under off and srgb.
#     Without --machine, --fit is rejected.
node scripts/generate-images.mjs --pattern color --size 160x120 --out $out >/dev/null
node scripts/generate-images.mjs --pattern color --size 600x150 --out $out >/dev/null
prefit() { # input, width, height, gamma, background, output
  node --input-type=module -e '
    import { PNG } from "pngjs"; import fs from "node:fs"; import path from "node:path";
    const [input, width, height, gammaName, hex, output] = process.argv.slice(1);
    const lib = process.env.PUREGRAIN_OUTPUT || "output";
    const { fit } = await import(path.resolve(lib, "Puregrain.Preprocess/index.js"));
    const gammas = await import(path.resolve(lib, "Puregrain.Gamma/index.js"));
    const png = PNG.sync.read(fs.readFileSync(input));
    const rows = [];
    for (let y = 0; y < png.height; y++) {
      const row = [];
      for (let x = 0; x < png.width; x++) { const i = (y * png.width + x) * 4; row.push({ r: png.data[i], g: png.data[i + 1], b: png.data[i + 2] }); }
      rows.push(row);
    }
    const bg = [0, 2, 4].map((i) => parseInt(hex.slice(i, i + 2), 16));
    const fitted = fit(gammaName === "srgb" ? gammas.gammaSrgb : gammas.gammaOff)({ width: +width, height: +height })({ r: bg[0], g: bg[1], b: bg[2] })(rows);
    const out = new PNG({ width: +width, height: +height });
    fitted.forEach((row, y) => row.forEach((p, x) => { const i = (y * +width + x) * 4; out.data[i] = p.r; out.data[i + 1] = p.g; out.data[i + 2] = p.b; out.data[i + 3] = 255; }));
    fs.writeFileSync(output, PNG.sync.write(out, { colorType: 2 }));' "$@"
}
mkdir -p $out/fit/direct $out/fit/prefitted
for run in "zx-spectrum 256x192 color-512 off scr,tap,png" "c64-hires 320x200 color-512 off prg,art" "c64-multicolor 320x200 color-512 off prg,koa" "msx1-screen2 256x192 color-512 off sc2" \
           "zx-spectrum 256x192 color-160x120 srgb png" "c64-multicolor 320x200 color-160x120 srgb png" "c64-hires 320x200 color-600x150 off png" "msx1-screen2 256x192 color-600x150 srgb png"; do
  set -- $run
  machine=$1; screen=$2; picture=$3; gamma=$4
  prefit $out/$picture.png ${screen%x*} ${screen#*x} $gamma 2a5ac8 $out/fit/prefitted/$picture-$machine-$gamma.png
  for format in ${5//,/ }; do
    settings=(--machine $machine --bayer 4 --gamma $gamma --background 2a5ac8)
    $cli $out/$picture.png $out/fit/direct/pic.$format "${settings[@]}" --fit >$out/fit/direct.log
    $cli $out/fit/prefitted/$picture-$machine-$gamma.png $out/fit/prefitted/pic.$format "${settings[@]}" >/dev/null
    grep -q "^Fitted to .*, $screen: " $out/fit/direct.log \
      || fail "$picture with --fit --machine $machine: the report doesn't say it was fitted: $(cat $out/fit/direct.log)"
    cmp -s $out/fit/direct/pic.$format $out/fit/prefitted/pic.$format \
      || fail "$picture with --fit --machine $machine to a .$format under $gamma: differs from the picture fitted by the library"
  done
  pass "$picture with --fit --machine $machine under $gamma, onto 2a5ac8: ${5//,/, } the same as for the picture fitted by the library ($(sed -n 's/^Fitted to [^:]*: //p' $out/fit/direct.log))"
done
code=0
$cli $out/color-512.png $out/fit/none.png --fit >/dev/null 2>$out/fit/none.err || code=$?
[ "$code" -eq 1 ] && [ ! -e $out/fit/none.png ] && grep -q "\-\-fit needs --machine" $out/fit/none.err \
  && pass "--fit without --machine: rejected (exit 1), no file written" \
  || fail "--fit without --machine: exit code $code, error: $(cat $out/fit/none.err)"

# 25. --tape-name: both headers of the tape hold the name given, padded
#     with spaces to 10, and the tape is check 9's otherwise (the same run
#     with another name: only the two headers' names and checksums
#     differ); a name starting with "-" is taken as the name. Without it,
#     a file name with nothing printable left names the tape "puregrain",
#     as puregrain lab does. With any output but a tape, or a name the
#     header can't hold, it's rejected (exit 1, no file).
mkdir -p $out/tape
tapeNames() {
  node -e '
    const tap = require("fs").readFileSync(process.argv[1]);
    const names = [];
    for (let at = 0; at < tap.length; at += 2 + (tap[at] | (tap[at + 1] << 8)))
      if (tap[at + 2] === 0) names.push(JSON.stringify(String.fromCharCode(...tap.subarray(at + 4, at + 14))));
    console.log(names.join(" "));' "$1"
}
# The tape's bytes but for its headers' names and checksums (bytes 4-13 and
# the header block's last byte, at 20).
tapeBody() {
  node -e '
    const tap = require("fs").readFileSync(process.argv[1]);
    const kept = [];
    for (let at = 0; at < tap.length; ) {
      const n = tap[at] | (tap[at + 1] << 8);
      const block = Buffer.from(tap.subarray(at, at + 2 + n));
      if (block[2] === 0) { block.fill(0, 4, 14); block[2 + n - 1] = 0; }
      kept.push(block);
      at += 2 + n;
    }
    process.stdout.write(Buffer.concat(kept).toString("hex"));' "$1"
}
for named in "acme" "SUNSET 84" "-x"; do
  $cli $out/color-256x192.png $out/tape/named.tap --machine zx-spectrum --kernel atkinson --tape-name "$named" >/dev/null
  padded=$(printf '%-10s' "$named")
  [ "$(tapeNames $out/tape/named.tap)" = "\"$padded\" \"$padded\"" ] && [ "$(tapeBody $out/tape/named.tap)" = "$(tapeBody $out/zx-color.tap)" ] \
    && pass "--tape-name \"$named\": both headers named \"$padded\", the rest check 9's tape" \
    || fail "--tape-name \"$named\": the headers' names $(tapeNames $out/tape/named.tap), or the rest differs from check 9's tape"
done
cp $out/color-256x192.png "$out/tape/фото.png"
$cli "$out/tape/фото.png" "$out/tape/фото.tap" --machine zx-spectrum --bayer 2 >/dev/null
[ "$(tapeNames "$out/tape/фото.tap")" = '"puregrain " "puregrain "' ] \
  && pass "фото.tap, without --tape-name: the tape named \"puregrain\", nothing printable being left of the file's name" \
  || fail "фото.tap, without --tape-name: the headers' names $(tapeNames "$out/tape/фото.tap")"
for wrong in "out.png|acme|--tape-name needs a tape" "out.scr|acme|--tape-name needs a tape" "out.tap|abcdefghijk|at most 10 characters" "out.tap|schön|only printable ASCII" "out.tap||at least one character"; do
  IFS='|' read -r output named says <<<"$wrong"
  code=0
  $cli $out/color-256x192.png $out/tape/rejected-$output --machine zx-spectrum --tape-name "$named" >/dev/null 2>$out/tape/rejected.err || code=$?
  [ "$code" -eq 1 ] && [ ! -e $out/tape/rejected-$output ] && grep -q -- "$says" $out/tape/rejected.err \
    && pass "--tape-name \"$named\" with $output: rejected (exit 1), no file written: $says" \
    || fail "--tape-name \"$named\" with $output: exit code $code, error: $(cat $out/tape/rejected.err)"
done
