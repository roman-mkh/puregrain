// The READMEs' showcase picture, showcase.png: the macaw's head from the
// sample picture three times, as it is, dithered to the PC's 16 colors
// and to black and white, each with a ring on the eye and the eye
// magnified 7 times in a disc below, so that the single pixels show.
//
// Run after npm run build: npm run showcase. The picture is written only
// when its pixels changed (zlib may compress the same pixels to other
// bytes on another version of Node).
//
// The whole sample picture is dithered, then cropped, so that the READMEs'
// commands give exactly the pixels shown. Those commands leave the
// defaults out; the script runs them as printed and with every setting
// given, and stops if the two differ: then a default changed, and the
// READMEs' commands or this picture must follow.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { PNG } from 'pngjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const cli = path.join(here, '..', 'cli', 'bin', 'puregrain-cli.mjs');
const sample = path.join(here, 'macaw-and-toucan.png');
const target = path.join(here, 'showcase.png');

// The two dithered versions: the options as the READMEs print them, and
// the same with every setting given.
const versions = [
  { name: 'cga16', printed: ['--palette', 'cga16'], full: ['--palette', 'cga16', '--kernel', 'floyd-steinberg', '--gamma', 'off'] },
  { name: 'bw', printed: ['--palette', 'bw'], full: ['--palette', 'bw', '--kernel', 'floyd-steinberg', '--gamma', 'off'] },
];

const CROP = { x: 302, y: 112, w: 256, h: 256 }; // the macaw's head
const EYE = { x: 455, y: 191 };                   // the magnified spot, in the picture
const Z = 7;                                      // magnification
const R = 98;                                     // the disc's radius
const rs = R / Z;                                 // the ring's radius, the disc's area in the crop
const GAP = 28, M = 10, SS = 4;                   // gap between columns, margin, supersampling

// ---- Dithering -----------------------------------------------------------

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'puregrain-showcase-'));
process.on('exit', () => fs.rmSync(work, { recursive: true, force: true }));
const dither = (name, options) => {
  const output = path.join(work, `${name}.png`);
  try {
    execFileSync(process.execPath, [cli, sample, output, ...options], { stdio: 'pipe' });
  } catch (err) {
    process.stderr.write(err.stderr?.length ? err.stderr : `${err.message}\n`);
    process.exit(1);
  }
  return PNG.sync.read(fs.readFileSync(output));
};

const original = PNG.sync.read(fs.readFileSync(sample));
const dithered = versions.map((v) => {
  const printed = dither(`${v.name}-printed`, v.printed), full = dither(`${v.name}-full`, v.full);
  if (!printed.data.equals(full.data)) {
    console.error(`${v.printed.join(' ')} no longer gives what ${v.full.join(' ')} gives: a default changed.`);
    process.exit(1);
  }
  return full;
});

// ---- Drawing -------------------------------------------------------------

// Each column: the crop, and the disc's centre below it, overlapping it.
const ex = EYE.x - CROP.x, ey = EYE.y - CROP.y;
const off = { x: CROP.w / 2 - ex, y: CROP.h + R - 40 - ey };
const colW = CROP.w;
const cols = [original, ...dithered].map((img, i) => {
  const ox = M + i * (colW + GAP), oy = M;
  return { img, ox, oy, cx: ox + ex + off.x, cy: oy + ey + off.y };
});
const W = 2 * M + 3 * colW + 2 * GAP;
const H = Math.ceil(M + ey + off.y + R + 3 + M);

const px = (img, x, y) => {
  const i = (y * img.width + x) * 4;
  return [img.data[i], img.data[i + 1], img.data[i + 2], 255];
};
const WHITE = [255, 255, 255, 255], DARK = [30, 30, 30, 255];
const segDist = (p, a, b) => {
  const vx = b.x - a.x, vy = b.y - a.y;
  const t = Math.max(0, Math.min(1, ((p.x - a.x) * vx + (p.y - a.y) * vy) / (vx * vx + vy * vy)));
  return Math.hypot(p.x - a.x - t * vx, p.y - a.y - t * vy);
};
const inTriangle = (p, a, b, c) => {
  const s = (p1, p2, p3) => (p1.x - p3.x) * (p2.y - p3.y) - (p2.x - p3.x) * (p1.y - p3.y);
  const d1 = s(p, a, b), d2 = s(p, b, c), d3 = s(p, c, a);
  return !((d1 < 0 || d2 < 0 || d3 < 0) && (d1 > 0 || d2 > 0 || d3 > 0));
};
// A line or a ring: a white core with a dark edge, seen on light and dark pages.
const stroke = (d, core) => (d <= core ? WHITE : d <= core + 1.2 ? DARK : null);

// The color at a point, in canvas coordinates; transparent outside.
const sample1 = (p) => {
  let c = null;
  for (const col of cols) {
    const e = { x: col.ox + ex, y: col.oy + ey }, C = { x: col.cx, y: col.cy };
    const L = Math.hypot(C.x - e.x, C.y - e.y), ux = (C.x - e.x) / L, uy = (C.y - e.y) / L;
    const start = { x: e.x + ux * (rs + 3), y: e.y + uy * (rs + 3) };
    const tip = { x: C.x - ux * (R + 4), y: C.y - uy * (R + 4) };
    const base = { x: tip.x - ux * 13, y: tip.y - uy * 13 };
    const h1 = { x: base.x - uy * 6.5, y: base.y + ux * 6.5 }, h2 = { x: base.x + uy * 6.5, y: base.y - ux * 6.5 };

    const lx = p.x - col.ox, ly = p.y - col.oy;
    if (lx >= 0 && ly >= 0 && lx < CROP.w && ly < CROP.h) c = px(col.img, CROP.x + Math.floor(lx), CROP.y + Math.floor(ly));
    c = stroke(Math.abs(Math.hypot(p.x - e.x, p.y - e.y) - rs), 1.0) ?? c;  // the ring
    c = stroke(segDist(p, start, base), 1.1) ?? c;                           // the arrow's shaft
    if (inTriangle(p, tip, h1, h2)) c = WHITE;                               // its head
    else if (Math.min(segDist(p, tip, h1), segDist(p, tip, h2), segDist(p, h1, h2)) < 1.2) c = DARK;
    // the disc: the spot magnified, its pixels on the picture's own grid
    const dc = Math.hypot(p.x - C.x, p.y - C.y);
    if (dc <= R) c = px(col.img, Math.floor(EYE.x + (p.x - C.x) / Z), Math.floor(EYE.y + (p.y - C.y) / Z));
    c = stroke(Math.abs(dc - R), 1.5) ?? c;
  }
  return c ?? [0, 0, 0, 0];
};

// SS × SS samples per pixel, averaged with their alpha: smooth rings and
// arrows, while the pictures' pixels, aligned with the canvas's, stay exact.
const png = new PNG({ width: W, height: H });
for (let y = 0; y < H; y++)
  for (let x = 0; x < W; x++) {
    let r = 0, g = 0, b = 0, a = 0;
    for (let j = 0; j < SS; j++)
      for (let i = 0; i < SS; i++) {
        const c = sample1({ x: x + (i + 0.5) / SS, y: y + (j + 0.5) / SS });
        r += c[0] * c[3]; g += c[1] * c[3]; b += c[2] * c[3]; a += c[3];
      }
    const k = (y * W + x) * 4;
    png.data[k] = a ? Math.round(r / a) : 0;
    png.data[k + 1] = a ? Math.round(g / a) : 0;
    png.data[k + 2] = a ? Math.round(b / a) : 0;
    png.data[k + 3] = Math.round(a / (SS * SS));
  }

// ---- Writing -------------------------------------------------------------

let same = false;
if (fs.existsSync(target)) {
  const was = PNG.sync.read(fs.readFileSync(target));
  same = was.width === W && was.height === H && was.data.equals(png.data);
}
const bytes = PNG.sync.write(png, { colorType: 6 });
if (!same) fs.writeFileSync(target, bytes);
console.log(`${same ? 'unchanged' : 'written  '} pictures/showcase.png (${W} × ${H}, ${(bytes.length / 1024).toFixed(1)} KB)`);
