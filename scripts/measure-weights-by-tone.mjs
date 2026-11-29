// Flat grays through the real CLI, judged by their Fourier spectra: the
// source of the measurements in docs/weights-by-tone/ostromoukhov.md and
// zhou-fang.md. Writes a
// markdown report to stdout, and the patches to --out (default
// samples/ostromoukhov/measure, gitignored), for looking at.
//
//   npm run build
//   node scripts/measure-weights-by-tone.mjs [--out <dir>] [--json <file>]
//
// Why this script exists (the user's wish, 2026-11-27): Ostromoukhov's
// method was tuned on flat patches of every gray, for patterns without
// regular structure and without low frequencies (the paper's assumption A1
// and the cost of its step 1). Pictures show its advantage only in flat
// areas and slow ramps, where photos rarely give it room, so the docs'
// claims about it ("better than Floyd-Steinberg at the paper's key levels",
// "the same patterns between any two levels") rest on these measurements,
// and this script makes them again from the shipped code, rather than from
// the scratch engine they were first made with (the spec, 2026-11-27, in
// git history: git show 1642784:docs/ostromoukhov-spec.md).
//
// Method. Each gray from 1 to 254 is a flat 320 x 320 patch, dithered by
// the CLI, measured on its inner 256 x 256 (away from the edges and the
// first rows, where the patterns settle), as a 2-D power spectrum (FFT):
//
//   - low: the share of the pattern's power below half its principal
//     frequency, sqrt(minority share) cycles per pixel: clumps, worms and
//     lines; lower is better;
//   - direction: the variance of the power around each ring divided by its
//     mean squared, averaged over the rings, in dB; one random pattern gives
//     about 0 dB, peaks (stripes, lattices) more. It can't tell a fine, even
//     lattice from a flaw, so read it with the pictures.
//
// Methods: Floyd-Steinberg with serpentine scanning (the fair comparison:
// the methods by tone always scan so), Ostromoukhov and Zhou-Fang, all in
// black and white; and the two methods with 5 levels, whose patterns
// between two levels should be the black-and-white ones scaled down (the
// tone is the position between the levels, and Zhou-Fang's threshold is
// raised by a fraction of their interval). About 10 minutes. (Named
// measure-ostromoukhov.mjs until Zhou-Fang joined, 2026-11-29.)

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { parseArgs } from 'node:util';
import { PNG } from 'pngjs';

const root = path.resolve(import.meta.dirname, '..');
const cli = path.join(root, 'cli', 'bin', 'puregrain-cli.mjs');

const { values } = parseArgs({
  options: {
    out: { type: 'string', default: path.join(root, 'samples', 'ostromoukhov', 'measure') },
    json: { type: 'string' },
  },
});
const out = path.resolve(values.out);
fs.mkdirSync(out, { recursive: true });

const P = 320; // the patch's side
const M = 256; // the measured square's side
const OFF = 32; // its offset from the patch's corner

const METHODS = [
  { id: 'fs', label: 'Floyd-Steinberg, serpentine, 2 levels', options: ['--kernel', 'floyd-steinberg', '--serpentine', '--levels', '2'] },
  { id: 'ostro', label: 'Ostromoukhov, 2 levels', options: ['--kernel', 'ostromoukhov', '--levels', '2'] },
  { id: 'ostro5', label: 'Ostromoukhov, 5 levels', options: ['--kernel', 'ostromoukhov', '--levels', '5'] },
  { id: 'zf', label: 'Zhou-Fang, 2 levels', options: ['--kernel', 'zhou-fang', '--levels', '2'] },
  { id: 'zf5', label: 'Zhou-Fang, 5 levels', options: ['--kernel', 'zhou-fang', '--levels', '5'] },
];
// The levels of each method, for the measured patch's two levels around a gray.
const LEVELS = { fs: [0, 255], ostro: [0, 255], ostro5: [0, 64, 128, 191, 255], zf: [0, 255], zf5: [0, 64, 128, 191, 255] };
// The paper's key levels, where Floyd-Steinberg is worst (its assumption A3).
const KEY_LEVELS = [1, 4, 64, 85, 127];

// ---- The patches -------------------------------------------------------------

const flat = (file, v) => {
  const png = new PNG({ width: P, height: P });
  for (let i = 0; i < png.data.length; i += 4) png.data.set([v, v, v, 255], i);
  fs.writeFileSync(file, PNG.sync.write(png, { colorType: 0 }));
};

const ditherFlat = (v, method) => {
  const input = path.join(out, `flat-${v}.png`);
  if (!fs.existsSync(input)) flat(input, v);
  const output = path.join(out, `${method.id}-${v}.png`);
  execFileSync(process.execPath, [cli, input, output, ...method.options], { stdio: ['ignore', 'pipe', 'inherit'] });
  const png = PNG.sync.read(fs.readFileSync(output));
  return Float64Array.from({ length: P * P }, (_, i) => png.data[4 * i]);
};

// ---- The spectrum --------------------------------------------------------------

// In place, radix 2.
function fft(re, im, n) {
  for (let i = 1, j = 0; i < n; i++) {
    let b = n >> 1;
    for (; j & b; b >>= 1) j ^= b;
    j ^= b;
    if (i < j) { [re[i], re[j]] = [re[j], re[i]]; [im[i], im[j]] = [im[j], im[i]]; }
  }
  for (let len = 2; len <= n; len <<= 1) {
    const a = (-2 * Math.PI) / len;
    for (let i = 0; i < n; i += len) {
      for (let k = 0; k < len / 2; k++) {
        const c = Math.cos(a * k), s = Math.sin(a * k), u = i + k, w = u + len / 2;
        const tr = re[w] * c - im[w] * s, ti = re[w] * s + im[w] * c;
        re[w] = re[u] - tr; im[w] = im[u] - ti; re[u] += tr; im[u] += ti;
      }
    }
  }
}

// The measured square as the share of the upper level (0 or 1 between the
// two levels around the gray), its spectrum, and the two measures; null
// where the minority's share is too small to measure.
function measure(pixels, lo, hi) {
  const re = new Float64Array(M * M), im = new Float64Array(M * M);
  let mean = 0;
  for (let y = 0; y < M; y++) {
    for (let x = 0; x < M; x++) {
      const b = (pixels[(y + OFF) * P + x + OFF] - lo) / (hi - lo);
      re[y * M + x] = b;
      mean += b;
    }
  }
  mean /= M * M;
  const g = Math.min(mean, 1 - mean);
  if (g < 1e-3) return null;
  for (let i = 0; i < M * M; i++) re[i] -= mean;
  const r = new Float64Array(M), c = new Float64Array(M);
  for (let y = 0; y < M; y++) { r.set(re.subarray(y * M, y * M + M)); c.fill(0); fft(r, c, M); re.set(r, y * M); im.set(c, y * M); }
  for (let x = 0; x < M; x++) {
    for (let y = 0; y < M; y++) { r[y] = re[y * M + x]; c[y] = im[y * M + x]; }
    fft(r, c, M);
    for (let y = 0; y < M; y++) { re[y * M + x] = r[y]; im[y * M + x] = c[y]; }
  }
  const fg = Math.sqrt(g), rings = new Map();
  let total = 0, low = 0;
  for (let y = 0; y < M; y++) {
    for (let x = 0; x < M; x++) {
      if (!x && !y) continue;
      const fy = (y < M / 2 ? y : y - M) / M, fx = (x < M / 2 ? x : x - M) / M, f = Math.hypot(fx, fy);
      const p = re[y * M + x] ** 2 + im[y * M + x] ** 2;
      total += p;
      if (f < fg / 2) low += p;
      if (f >= fg / 2) { const k = Math.round(f * M); const ring = rings.get(k) ?? []; ring.push(p); rings.set(k, ring); }
    }
  }
  let an = 0, n = 0;
  for (const ring of rings.values()) {
    if (ring.length < 8) continue;
    const m = ring.reduce((s, p) => s + p, 0) / ring.length;
    if (m <= 0) continue;
    an += ring.reduce((s, p) => s + (p - m) ** 2, 0) / ring.length / m ** 2;
    n++;
  }
  return { low: low / total, direction: 10 * Math.log10(an / n) };
}

// ---- The run ---------------------------------------------------------------------

const results = {};
for (const method of METHODS) {
  results[method.id] = [];
  for (let v = 1; v < 255; v++) {
    const levels = LEVELS[method.id];
    if (levels.includes(v)) continue;
    const pixels = ditherFlat(v, method);
    const k = levels.findLastIndex((l) => l <= v);
    const m = measure(pixels, levels[k], levels[k + 1]);
    if (m) results[method.id].push({ v, ...m });
  }
  process.stderr.write(`${method.label}: ${results[method.id].length} grays measured\n`);
}
if (values.json) fs.writeFileSync(values.json, JSON.stringify(results, null, 1));

const quantile = (a, p) => { const s = [...a].sort((x, y) => x - y); return s[Math.floor(p * (s.length - 1))]; };
const pct = (x) => `${(x * 100).toFixed(2)}%`;
const db = (x) => `${x.toFixed(1)} dB`;

const lines = [
  '| Method | grays | low, median | low, 90% of grays below | direction, median | direction, 90% |',
  '| --- | ---: | ---: | ---: | ---: | ---: |',
  ...METHODS.map((method) => {
    const r = results[method.id];
    const low = r.map((m) => m.low), dir = r.map((m) => m.direction);
    return `| ${method.label} | ${r.length} | ${pct(quantile(low, 0.5))} | ${pct(quantile(low, 0.9))} | ${db(quantile(dir, 0.5))} | ${db(quantile(dir, 0.9))} |`;
  }),
  '',
  "**The paper's key levels** (black and white; low, direction):",
  '',
  '| Gray | Floyd-Steinberg, serpentine | Ostromoukhov | Zhou-Fang |',
  '| ---: | ---: | ---: | ---: |',
  ...KEY_LEVELS.map((v) => {
    const at = (id) => { const m = results[id].find((x) => x.v === v); return m ? `${pct(m.low)}, ${db(m.direction)}` : 'too few dots'; };
    return `| ${v} | ${at('fs')} | ${at('ostro')} | ${at('zf')} |`;
  }),
];
console.log(lines.join('\n'));
