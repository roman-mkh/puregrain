// End-to-end checks of the web UI in real browsers, Chromium, Firefox and
// WebKit: the exact parts of the manual checklist (web/README.md,
// "Checking a change by hand"). For five settings, one for each kind of
// colors and one of the newer kernels, the downloaded PNG has the CLI's
// pixel values; for the
// machines, at their screens' sizes, the PNG too, and their files are the
// CLI's, byte for byte; the multicolor screen's background picker opens,
// moves and chooses by the keyboard and closes as a popup should; the split shows the original left of it and the
// result right of it, exact to the screen pixel, dragging its handle
// selects nothing, and a click on "Original" or "Result" moves it to its
// end; the target's menu is disabled before a picture, takes the focus
// with the first and shows each choice; a run works with worker.js
// blocked once the page has loaded; the
// sample picture loads from both its links, says so when it can't be
// fetched, and its result has the CLI's pixels.
//
// The browsers run in Playwright's Docker image, of the installed
// playwright-core's version. Inside the container,
// scripts/lib/check-web-container.mjs serves the page and starts
// Playwright's server, which this script drives from the host. Needs
// Docker, usable without sudo; the first run downloads the image (about
// 1 GB compressed). Build first (npm run build, npm run web:build).
// Outputs go to samples/check-web/ (gitignored). Runs every check, then
// exits non-zero if any failed, so one run shows every difference.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync, spawnSync } from 'node:child_process';
import { chromium, firefox, webkit } from 'playwright-core';
import { PNG } from 'pngjs';

process.chdir(path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..'));
const out = 'samples/check-web';
const pageUrl = 'http://localhost:8080/';
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

if (!fs.existsSync('web/dist/index.html')) {
  console.error('The page is not built yet. Run: npm run web:build');
  process.exit(1);
}
if (spawnSync('docker', ['version'], { stdio: 'ignore' }).status !== 0) {
  console.error('check:web needs Docker, running and usable without sudo.');
  process.exit(1);
}

// The pictures, and the CLI's results for them.
const SETTINGS = [
  { what: 'a threshold, Floyd-Steinberg', colors: 'threshold', kernel: 'floyd-steinberg',
    cli: ['--threshold', '128', '--kernel', 'floyd-steinberg'], name: 'threshold128-floyd-steinberg' },
  { what: '4 levels, Atkinson', colors: 'levels', levels: '4', kernel: 'atkinson',
    cli: ['--levels', '4', '--kernel', 'atkinson'], name: 'levels4-atkinson' },
  { what: 'the CGA palette, JJN', colors: 'cga16', kernel: 'jjn',
    cli: ['--palette', 'cga16', '--kernel', 'jjn'], name: 'cga16-jjn' },
  { what: '4 levels, Bayer 4', colors: 'levels', levels: '4', bayer: '4',
    cli: ['--levels', '4', '--bayer', '4'], name: 'levels4-bayer4' },
  // One of the kernels of the library's 0.2.1, the one of the most unusual
  // shape: it reaches three columns to the left (v2.2 in web/ROADMAP.md).
  { what: '4 levels, Shiau-Fan 2', colors: 'levels', levels: '4', kernel: 'shiau-fan-2',
    cli: ['--levels', '4', '--kernel', 'shiau-fan-2'], name: 'levels4-shiau-fan-2' },
  // Under a curve (docs/gamma.md): the page's gamma segments, and "gray
  // first", which turns a picture gray by the curve.
  { what: '4 levels, Atkinson, sRGB', colors: 'levels', levels: '4', kernel: 'atkinson', gamma: 'srgb',
    cli: ['--levels', '4', '--kernel', 'atkinson', '--gamma', 'srgb'], name: 'levels4-atkinson-srgb' },
  { what: 'the CGA palette, Floyd-Steinberg, gray first, gamma 1.5', colors: 'cga16', kernel: 'floyd-steinberg', gamma: '1.5', gray: true,
    cli: ['--palette', 'cga16', '--kernel', 'floyd-steinberg', '--gamma', '1.5', '--gray'], name: 'cga16-floyd-steinberg-gamma1.5-gray' },
  // Serpentine scanning (decision 36): its switch, disabled until a
  // kernel is chosen, as the CLI rejects --serpentine with none.
  { what: '4 levels, Floyd-Steinberg, serpentine', colors: 'levels', levels: '4', kernel: 'floyd-steinberg', serpentine: true,
    cli: ['--levels', '4', '--kernel', 'floyd-steinberg', '--serpentine'], name: 'levels4-floyd-steinberg-serpentine' },
  // Ostromoukhov (decision 38): always serpentine, so its switch shows on
  // and can't be changed, and the download's name says serpentine.
  { what: '4 levels, Ostromoukhov', colors: 'levels', levels: '4', kernel: 'ostromoukhov', fixedScan: true,
    cli: ['--levels', '4', '--kernel', 'ostromoukhov'], name: 'levels4-ostromoukhov-serpentine' },
  // Zhou-Fang (decision 39): always serpentine, and never with a Bayer map,
  // as the CLI rejects --bayer with it: chosen after a map, it turns the
  // map off, and the map's segments are disabled, with a note saying why.
  { what: '4 levels, Bayer 4, then Zhou-Fang', colors: 'levels', levels: '4', bayerFirst: '4', kernel: 'zhou-fang', fixedScan: true,
    cli: ['--levels', '4', '--kernel', 'zhou-fang'], name: 'levels4-zhou-fang-serpentine' },
];
// The page's two switches, by their names.
const GRAY_SWITCH = { name: 'Turn the picture gray first' };
const SERPENTINE_SWITCH = { name: 'Serpentine: every other row right to left' };
// The page's three menus, by their names: since the target became one
// (decision 37), the colors' and the kernel's places among the selects
// have moved.
const TARGET_MENU = { name: 'Target' };
const COLORS_MENU = { name: 'Colors' };
const KERNEL_MENU = { name: 'Error diffusion' };
// What the target's menu shows for each target: its name, and its line,
// which also describes the select to screen readers.
const TARGETS = [
  { value: 'zx-spectrum', title: 'ZX Spectrum', line: '256 × 192, 2 colors per 8×8 cell' },
  { value: 'c64-hires', title: 'Commodore 64, hires', line: '320 × 200, 2 colors per 8×8 cell' },
  { value: 'c64-multicolor', title: 'Commodore 64, multicolor', line: '320 × 200, wide pixels, 4 colors per cell' },
  { value: 'msx1-screen2', title: 'MSX1', line: '256 × 192, 2 colors per 8×1 cell' },
  { value: 'any', title: 'Any screen', line: 'any size, the colors you choose' },
];
// `dir` keeps each entry's CLI files apart; the names in it are the
// picture's, so that a tape's name is the page's. `background` is a
// screen background chosen in its picker, by its swatch's name.
const MACHINES = [
  { what: 'the ZX Spectrum, Bayer 8', picture: 'color-256x192', target: 'zx-spectrum', bayer: '8', formats: ['png', 'scr', 'tap'],
    dir: 'zx-spectrum', name: 'zx-spectrum-bayer8', cli: [] },
  { what: 'the C64, Bayer 8', picture: 'color-320x200', target: 'c64-hires', bayer: '8', formats: ['png', 'prg', 'art'],
    dir: 'c64-hires', name: 'c64-hires-bayer8', cli: [] },
  { what: 'the ZX Spectrum, Bayer 4, sRGB', picture: 'color-256x192', target: 'zx-spectrum', bayer: '4', gamma: 'srgb', formats: ['png', 'scr'],
    dir: 'zx-spectrum-srgb', name: 'zx-spectrum-bayer4-srgb', cli: ['--gamma', 'srgb'] },
  { what: 'the MSX1, Bayer 4', picture: 'color-256x192', target: 'msx1-screen2', bayer: '4', formats: ['png', 'sc2'],
    dir: 'msx1-screen2', name: 'msx1-screen2-bayer4', cli: [] },
  { what: 'the C64 multicolor on dark grey, Bayer 2', picture: 'color-320x200', target: 'c64-multicolor', bayer: '2',
    background: 'Dark grey', formats: ['png', 'prg', 'koa'],
    dir: 'c64-multicolor', name: 'c64-multicolor-on-dark-grey-bayer2', cli: ['--machine-background', 'dark-grey'] },
];
const PICTURE = 'color-320x200';
// The library's version, which the command line pins (v2.11).
const VERSION = /version:\s*(\S+)/.exec(fs.readFileSync('spago.yaml', 'utf8').split('publish:')[1])[1];
const LAUNCHER = path.resolve('cli/bin/puregrain-cli.mjs');
// A command line's words, double quotes kept together (the page quotes a
// name with spaces that way).
const words = (line) => [...line.matchAll(/"([^"]*)"|(\S+)/g)].map((m) => m[1] ?? m[2]);
// A picture fitted to a machine's screen, or put onto a background: the
// page's results must be the CLI's own, with --fit and --background (step 4
// of the road to 1.0; until then the reference was prepared in Node with the
// page's code), and each command line must give the download. With a gamma
// both mix in the curve's light (linear light's decision 6, CLAUDE.md). The
// transparent picture's channels are only 0 or 255, which come back exactly
// from a canvas too, should a browser here lack WebGL (web/CLAUDE.md,
// "Transparency"); black over white at every alpha still mixes in light.
// `background` is chosen in the page's picker, which shows only where the
// background does: the line names it then, and white never; the 512x512
// composite covers the screen, so the background doesn't show there.
const PREPARED = [
  { what: 'the 512x512 composite fitted to the ZX Spectrum, Bayer 4, sRGB', picture: 'color-512', target: 'zx-spectrum',
    fit: true, bayer: '4', gamma: 'srgb', formats: ['png', 'scr'], name: 'zx-spectrum-fit-bayer4-srgb',
    cli: ['--machine', 'zx-spectrum', '--fit', '--bayer', '4', '--gamma', 'srgb'] },
  { what: 'eight colors at every alpha on white, 4 levels, Atkinson, sRGB', picture: 'alpha-ramps',
    colors: 'levels', levels: '4', kernel: 'atkinson', gamma: 'srgb', formats: ['png'], name: 'levels4-atkinson-srgb',
    cli: ['--levels', '4', '--kernel', 'atkinson', '--gamma', 'srgb'] },
  { what: 'eight colors at every alpha on 2a5ac8, 4 levels, Atkinson', picture: 'alpha-ramps', background: '2a5ac8',
    colors: 'levels', levels: '4', kernel: 'atkinson', formats: ['png'], name: 'bg-2a5ac8-levels4-atkinson',
    cli: ['--levels', '4', '--kernel', 'atkinson', '--background', '2a5ac8'] },
  { what: 'a 160x120 picture fitted to the MSX1 on 2a5ac8, Bayer 2, sRGB', picture: 'color-160x120', target: 'msx1-screen2',
    fit: true, background: '2a5ac8', bayer: '2', gamma: 'srgb', formats: ['png', 'sc2'], name: 'msx1-screen2-fit-bg-2a5ac8-bayer2-srgb',
    cli: ['--machine', 'msx1-screen2', '--fit', '--background', '2a5ac8', '--bayer', '2', '--gamma', 'srgb'] },
];

fs.rmSync(out, { recursive: true, force: true });
// (zx.png, a short name, is made below from color-256x192.png: its tape's
// name differs from the download's, which a longer name would hide.)
for (const dir of ['downloads', 'prepared', ...MACHINES.map((m) => m.dir)]) fs.mkdirSync(`${out}/${dir}`, { recursive: true });
for (const size of ['320x200', '256x192', '512', '2048x1024', '160x120']) {
  execFileSync('node', ['scripts/generate-images.mjs', '--pattern', 'color', '--size', size, '--out', out]);
}
fs.copyFileSync(`${out}/color-256x192.png`, `${out}/zx.png`);
{
  // Eight colors of 0s and 255s, a band of 8 rows each, at alpha 0 to 255
  // from left to right.
  const png = new PNG({ width: 256, height: 64 });
  for (let y = 0; y < 64; y++) {
    for (let x = 0; x < 256; x++) {
      const c = y >> 3;
      png.data.set([c & 4 ? 255 : 0, c & 2 ? 255 : 0, c & 1 ? 255 : 0, x], (y * 256 + x) * 4);
    }
  }
  fs.writeFileSync(`${out}/alpha-ramps.png`, PNG.sync.write(png, { colorType: 6 }));
}
{
  // Every value at every alpha (v2's phase 2): red down the rows, alpha
  // across, green and blue other orders of the values.
  const png = new PNG({ width: 256, height: 256 });
  for (let y = 0; y < 256; y++) for (let x = 0; x < 256; x++) png.data.set([y, 255 - y, (y * 37) % 256, x], (y * 256 + x) * 4);
  fs.writeFileSync(`${out}/every-alpha.png`, PNG.sync.write(png, { colorType: 6 }));
}
const cli = (input, output, options) => execFileSync('node', ['cli/bin/puregrain-cli.mjs', input, output, ...options]);
for (const s of SETTINGS) cli(`${out}/${PICTURE}.png`, `${out}/cli-${s.name}.png`, s.cli);
// The sample picture (decision 35), the repository's file, which the build
// copies next to the page: a photo, dithered under the gamma that looks
// closest at 100% with this palette (pictures/README.md).
const SAMPLE = { file: 'pictures/macaw-and-toucan.png', name: 'macaw-and-toucan.png',
  download: 'macaw-and-toucan-cga16-floyd-steinberg-gamma1.8.png' };
cli(SAMPLE.file, `${out}/cli-sample.png`, ['--palette', 'cga16', '--kernel', 'floyd-steinberg', '--gamma', '1.8']);
// The tape's name comes from the output file's name: the picture's, as on the page.
for (const p of PREPARED) {
  for (const format of p.formats) cli(`${out}/${p.picture}.png`, `${out}/prepared/${p.name}.${format}`, p.cli);
}
// The file's own values put onto white by the CLI, with off and srgb: what
// the page must show as the original. --levels 256 --kernel none writes a
// picture of bytes back as it is (check:cli, check 23).
for (const gamma of ['off', 'srgb']) {
  cli(`${out}/every-alpha.png`, `${out}/prepared/every-alpha-${gamma}.png`, ['--levels', '256', '--kernel', 'none', '--gamma', gamma]);
  const flat = PNG.sync.read(fs.readFileSync(`${out}/prepared/every-alpha-${gamma}.png`)).data;
  fs.writeFileSync(`${out}/prepared/every-alpha-${gamma}.rgba`, flat);
}
for (const m of MACHINES) {
  for (const format of m.formats) {
    cli(`${out}/${m.picture}.png`, `${out}/${m.dir}/${m.picture}.${format}`, ['--machine', m.target, '--bayer', m.bayer, ...m.cli]);
  }
}

// The container: the image's version is playwright-core's.
const { version } = JSON.parse(fs.readFileSync('node_modules/playwright-core/package.json', 'utf8'));
const image = `mcr.microsoft.com/playwright:v${version}-noble`;
const container = `puregrain-check-web-${process.pid}`;
const removeContainer = () => spawnSync('docker', ['rm', '--force', container], { stdio: 'ignore' });
for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => {
    removeContainer();
    process.exit(130);
  });
}

let checks = 0;
let failures = 0;
const report = (good, text) => {
  checks++;
  if (!good) failures++;
  console.log(`${good ? 'PASS' : 'FAIL'}  ${text}`);
};

const pixelsOf = (bytes) => PNG.sync.read(bytes);
// How many pixels differ in their color, or why they can't be compared.
const differing = (got, want) => {
  if (got.width !== want.width || got.height !== want.height) {
    return `${got.width}×${got.height}, not ${want.width}×${want.height}`;
  }
  let count = 0;
  for (let i = 0; i < want.data.length; i += 4) {
    if (got.data[i] !== want.data[i] || got.data[i + 1] !== want.data[i + 1] || got.data[i + 2] !== want.data[i + 2]) count++;
  }
  return count;
};

// Each run of the page is a new worker: the check counts them, and notes
// when each has answered with its result (or an error). With
// `window.__workerFault` set, the next worker fails on purpose (v2.10):
// 'in-run', the page's own worker, in which allocating the result's pixels
// throws what Chromium throws when memory runs out; 'uncaught', a worker
// that throws that past everything; 'other', one that throws another
// error.
const recordRuns = () => {
  const Original = window.Worker;
  window.__runs = [];
  const scripts = {
    'in-run': (url) => `const Real = self.Uint8ClampedArray;
self.Uint8ClampedArray = new Proxy(Real, { construct(target, args) {
  if (typeof args[0] === 'number' && args[0] > 1000) throw new RangeError('Array buffer allocation failed');
  return new target(...args);
} });
importScripts(${JSON.stringify(url)});`,
    uncaught: () => "self.onmessage = () => { throw new RangeError('Array buffer allocation failed'); };",
    other: () => "self.onmessage = () => { throw new TypeError('boom from the check'); };",
  };
  window.Worker = function (...args) {
    const fault = window.__workerFault;
    if (fault) {
      window.__workerFault = null;
      args[0] = URL.createObjectURL(new Blob([scripts[fault](args[0])], { type: 'text/javascript' }));
    }
    const worker = new Original(...args);
    const run = { ended: false, by: null };
    window.__runs.push(run);
    worker.addEventListener('message', (event) => {
      if (event.data && event.data.kind !== 'progress') { run.ended = true; run.by = run.by || event.data.kind; }
    });
    worker.addEventListener('error', () => { run.ended = true; run.by = run.by || 'error event'; });
    return worker;
  };
};

const checksIn = async (engine, page) => {
  const runs = () => page.evaluate(() => window.__runs.length);
  const targetMenu = page.getByRole('combobox', TARGET_MENU);
  const colorsMenu = page.getByRole('combobox', COLORS_MENU);
  const kernelMenu = page.getByRole('combobox', KERNEL_MENU);
  // Waits for a run started after `before` runs, the last one, to end,
  // and for the page to show its result.
  const finished = async (before, timeout = 120000) => {
    await page.waitForFunction((n) => window.__runs.length > n && window.__runs[window.__runs.length - 1].ended, before, { timeout });
    await page.waitForFunction(() => {
      const button = document.querySelector('.downloads button');
      return button !== null && !button.disabled && document.querySelector('.progress:not([hidden])') === null;
    });
  };
  const open = async (picture) => {
    await page.goto(pageUrl);
    await page.locator('input[type=file]').first().setInputFiles(`${out}/${picture}.png`);
    await page.waitForFunction((name) => document.querySelector('.picture-name')?.textContent === name, `${picture}.png`);
  };
  // The segments are radio buttons; one is picked once it's available.
  const pick = async (name, value) => {
    const selector = `input[name="${name}"][value="${value}"]`;
    await page.waitForFunction((s) => document.querySelector(s)?.disabled === false, selector);
    await page.locator(selector).evaluate((radio) => radio.click());
  };
  const download = async (click) => {
    const [file] = await Promise.all([page.waitForEvent('download'), click()]);
    const saved = `${out}/downloads/${engine}-${file.suggestedFilename()}`;
    await file.saveAs(saved);
    return { name: file.suggestedFilename(), bytes: fs.readFileSync(saved) };
  };
  // The command line's box (v2.11): its line, run with the CLI in a folder
  // holding the picture under its own name, must write the very file the
  // page downloaded (a PNG's pixels, a machine's file byte for byte).
  const commandGives = async (picture, file) => {
    await page.locator('.cli-button').click();
    const line = (await page.locator('.command-box code').textContent()).trim();
    await page.keyboard.press('Escape');
    const prefix = `npx puregrain@${VERSION} `;
    if (!line.startsWith(prefix)) return `a line not starting with "${prefix}": ${line}`;
    const args = words(line.slice(prefix.length));
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'puregrain-command-'));
    try {
      fs.copyFileSync(`${out}/${picture}.png`, path.join(dir, args[0]));
      execFileSync('node', [LAUNCHER, ...args], { cwd: dir, stdio: 'ignore' });
      const made = fs.readFileSync(path.join(dir, args[1]));
      const same = args[1].endsWith('.png') ? differing(pixelsOf(made), pixelsOf(file.bytes)) === 0 : made.equals(file.bytes);
      // A tape is written under the picture's name, so the CLI names the tape
      // inside as the page does; its bytes are the download's.
      const expectedName = file.name.endsWith('.tap') ? `${picture}.tap` : file.name;
      return same && args[1] === expectedName ? null : `"${line}" gives ${args[1]}, not the download ${file.name}${same ? '' : ' (other bytes)'}`;
    } catch (error) {
      return `"${line}" failed: ${error.message.split('\n')[0]}`;
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  };
  const fromList = (format) => async () => {
    if (await page.locator('.formats').isHidden()) await page.locator('.downloads button.more').click();
    await page.locator('.formats button', { has: page.locator('.ext', { hasText: `.${format}` }) }).click();
  };

  // The split set by the keys: Home, then Shift+→ for tens and → for ones.
  const checkSplit = async (original, result, split) => {
    await page.locator('.handle').focus();
    await page.keyboard.press('Home');
    for (let i = 0; i < Math.floor(split / 10); i++) await page.keyboard.press('Shift+ArrowRight');
    for (let i = 0; i < split % 10; i++) await page.keyboard.press('ArrowRight');
    // The handle's line and the labels hidden for the comparison.
    const style = await page.addStyleTag({ content: '.handle, .sides { visibility: hidden !important; }' });
    await sleep(100);
    const g = await page.evaluate(() => {
      const c = document.querySelector('canvas.result').getBoundingClientRect();
      const v = document.querySelector('.view').getBoundingClientRect();
      return { x: c.x, y: c.y, vx: v.x, vy: v.y, vw: v.width, vh: v.height, inner: window.innerWidth,
        now: Number(document.querySelector('.handle').getAttribute('aria-valuenow')) };
    });
    const shot = PNG.sync.read(await page.screenshot());
    await style.evaluate((element) => element.remove());
    const scale = shot.width / g.inner;
    const { width, height } = original;
    const x1 = Math.min(shot.width, Math.floor((g.vx + g.vw) * scale));
    const y1 = Math.min(shot.height, Math.floor((g.vy + g.vh) * scale));
    const top = Math.max(0, Math.ceil(g.vy * scale));
    // The canvas's corner may round either way to a screen pixel.
    let best = null;
    for (const ox of [-1, 0, 1]) {
      for (const oy of [-1, 0, 1]) {
        const x0 = Math.round(g.x * scale) + ox;
        const y0 = Math.round(g.y * scale) + oy;
        let compared = 0;
        let differ = 0;
        for (let sy = Math.max(y0, top); sy < Math.min(y0 + height, y1); sy++) {
          for (let sx = x0; sx < Math.min(x0 + width, x1); sx++) {
            const col = sx - x0;
            const want = col < split ? original : result;
            const i = ((sy - y0) * width + col) * 4;
            const j = (sy * shot.width + sx) * 4;
            compared++;
            if (want.data[i] !== shot.data[j] || want.data[i + 1] !== shot.data[j + 1] || want.data[i + 2] !== shot.data[j + 2]) differ++;
          }
        }
        if (best === null || differ < best.differ) best = { compared, differ };
      }
    }
    report(best.differ === 0 && best.compared === width * height && g.now === split,
      `${engine}: the split at column ${split} (the handle says ${g.now}): ${best.compared} screen pixels, ${best.differ} differ`);
  };

  // WebKit stretched a text selection from the pressed handle over the
  // pictures and the page's text while the handle was dragged (Safari 16.6,
  // 2026-11-02): a drag far out of the picture, three ways, selects nothing.
  const checkDragSelects = async () => {
    const found = [];
    for (const [where, x, y] of [['left', 5, null], ['left and down', 5, 1095], ['right and up', 1595, 5]]) {
      await page.evaluate(() => window.getSelection().removeAllRanges());
      const knob = await page.locator('.knob').boundingBox();
      const from = { x: knob.x + knob.width / 2, y: knob.y + knob.height / 2 };
      await page.mouse.move(from.x, from.y);
      await page.mouse.down();
      await page.mouse.move(x, y ?? from.y, { steps: 40 });
      const selection = await page.evaluate(() => ({ none: window.getSelection().isCollapsed, text: window.getSelection().toString() }));
      await page.mouse.up();
      if (!selection.none) found.push(`${where}: ${JSON.stringify(selection.text.trim().slice(0, 30))}`);
    }
    report(found.length === 0,
      `${engine}: dragging the split's handle far out of the picture selects nothing${found.length === 0 ? '' : ` (it selected, dragged ${found.join('; ')})`}`);
  };

  // The runs' workers start from the page's copy of worker.js in memory:
  // with the file blocked once the page has fetched it, a run still gives
  // the CLI's pixels (started from the file, no run worked without it).
  // The command line's box, on a result (v2.11): opening it puts the focus
  // on Copy; Copy by click, and Ctrl+C with nothing else selected, each
  // show the toast, "Copied" or, refused, "Couldn't copy" with the line
  // selected; Esc closes it, the focus back on the `>_` button; at a
  // phone's width there's no button.
  const checkCommandBox = async () => {
    const toastSays = async () => {
      const toast = page.locator('.command-box .toast');
      await toast.waitFor({ state: 'visible', timeout: 5000 });
      const text = (await toast.textContent()).trim();
      const failed = await toast.evaluate((t) => t.classList.contains('failed'));
      const selected = await page.evaluate(() => window.getSelection().toString().trim());
      const line = (await page.locator('.command-box code').textContent()).trim();
      return failed ? (text.startsWith("Couldn't copy") && selected === line ? 'refused, the line selected' : `refused, but "${text}", selected "${selected}"`) : (text === 'Copied' ? 'copied' : `"${text}"`);
    };
    await page.locator('.cli-button').click();
    const onCopy = await page.evaluate(() => document.activeElement?.classList.contains('copy'));
    await page.locator('.command-box .copy').click();
    const byClick = await toastSays();
    await page.locator('.command-box .toast').waitFor({ state: 'hidden', timeout: 5000 });
    await page.evaluate(() => window.getSelection().removeAllRanges());
    await page.keyboard.press('Control+c');
    const byKeys = await toastSays();
    await page.evaluate(() => window.getSelection().removeAllRanges());
    await page.keyboard.press('Escape');
    const closed = await page.locator('.command-box').isHidden();
    const onButton = await page.evaluate(() => document.activeElement?.classList.contains('cli-button'));
    const good = (r) => r === 'copied' || r === 'refused, the line selected';
    report(onCopy && good(byClick) && good(byKeys) && closed && onButton,
      `${engine}: the command line's box: the focus ${onCopy ? 'on Copy' : 'NOT on Copy'} when opened; Copy ${byClick}; Ctrl+C ${byKeys}; Esc ${closed ? 'closes it' : "DOESN'T close it"}, the focus ${onButton ? 'back on >_' : 'NOT back on >_'}`);
    // Every link that leaves the lab opens in a new tab, without letting the
    // new page reach back, and says so (v2.11): the picture lives only in
    // the page. The header's Help and source are icons with names.
    const links = await page.evaluate(() => [...document.querySelectorAll('a[href^="http"]')].map((a) => ({
      href: a.getAttribute('href'), target: a.getAttribute('target'), rel: a.getAttribute('rel') ?? '', name: a.getAttribute('aria-label') ?? '' })));
    const wrong = links.filter((l) => l.target !== '_blank' || !l.rel.split(' ').includes('noopener') || !l.name.endsWith('(opens in a new tab)'));
    const named = await page.evaluate(() => [...document.querySelectorAll('.top .links > a.icon-link')].map((a) => a.getAttribute('aria-label')));
    const wantNamed = ['Help: how to use the lab (opens in a new tab)', 'Source code on GitHub (opens in a new tab)'];
    report(links.length >= 6 && wrong.length === 0 && JSON.stringify(named) === JSON.stringify(wantNamed),
      `${engine}: ${links.length} links leave the lab, ${wrong.length === 0 ? 'each in a new tab, saying so' : `NOT in a new tab or saying so: ${wrong.map((l) => l.href).join(', ')}`}; the header's icons named ${JSON.stringify(named)}`);
    await page.setViewportSize({ width: 393, height: 760 });
    const onPhone = await page.locator('.cli-button').isVisible();
    await page.setViewportSize({ width: 1600, height: 1100 });
    report(!onPhone, `${engine}: at a phone's width ${onPhone ? 'the >_ button SHOWS' : 'no >_ button'}`);
  };

  const checkWorkerInMemory = async () => {
    const fetched = page.waitForResponse((r) => r.url().endsWith('/worker.js'), { timeout: 10000 }).catch(() => null);
    await page.goto(pageUrl);
    await fetched;
    await sleep(300);
    await page.context().route('**/worker.js', (route) => route.abort());
    try {
      await page.locator('input[type=file]').first().setInputFiles(`${out}/${PICTURE}.png`);
      await page.waitForFunction((name) => document.querySelector('.picture-name')?.textContent === name, `${PICTURE}.png`);
      const before = await runs();
      await colorsMenu.selectOption('levels');
      await page.locator('.stepper input[type=number]').fill('4');
      await kernelMenu.selectOption('atkinson');
      const done = await finished(before, 20000).then(() => true, () => false);
      const diff = done
        ? differing(pixelsOf((await download(() => page.locator('.downloads button').first().click())).bytes), pixelsOf(fs.readFileSync(`${out}/cli-levels4-atkinson.png`)))
        : null;
      report(done && diff === 0,
        `${engine}: with worker.js blocked after the page has loaded, a run ${done ? (diff === 0 ? "still gives the CLI's pixels" : `gives ${diff} pixels off`) : 'never finishes'}`);
    } finally {
      await page.context().unroute('**/worker.js');
    }
  };

  // A run whose worker throws ends with a message in the bar and in the
  // alert region, the progress gone (v2.10): running out of memory inside
  // the run (caught by the worker) and past it (the worker's error event)
  // say so in plain words; another error gives its own; and the next run
  // works. Before v2.10 such a run never ended.
  const checkWorkerFaults = async () => {
    const memory = 'The browser ran out of memory for this picture.';
    await open(PICTURE);
    await colorsMenu.selectOption('levels');
    await page.locator('.stepper input[type=number]').fill('4');
    // `by`: how the worker's end reached the page, the worker's own
    // reply of kind 'error' (its catch) or the worker's error event.
    const faults = [
      { mode: 'in-run', kernel: 'atkinson', says: memory, by: 'error', what: 'running out of memory inside the run' },
      { mode: 'uncaught', kernel: 'floyd-steinberg', says: memory, by: 'error event', what: 'running out of memory past the run' },
      { mode: 'other', kernel: 'jjn', says: 'The dithering failed:', also: 'boom from the check', by: 'error event', what: 'another error' },
    ];
    for (const fault of faults) {
      // The alert region keeps its last words; said again, they change (a
      // no-break space every other time), so a new alert shows as a change.
      const alertBefore = await page.locator('[role=alert]').textContent();
      await page.evaluate((mode) => { window.__workerFault = mode; }, fault.mode);
      await kernelMenu.selectOption(fault.kernel);
      const note = page.locator('.bar-run p.warning', { hasText: fault.says });
      const shown = await note.waitFor({ timeout: 20000 }).then(() => true, () => false);
      const text = shown ? await note.textContent() : '';
      const alertNow = await page.locator('[role=alert]').textContent();
      const alert = alertNow !== alertBefore ? alertNow : '';
      const progress = await page.locator('.progress:not([hidden])').count();
      const by = await page.evaluate(() => window.__runs[window.__runs.length - 1].by);
      report(shown && (!fault.also || text.includes(fault.also)) && alert.includes(fault.says) && progress === 0 && by === fault.by,
        `${engine}: a run whose worker fails with ${fault.what} ends (by ${by === 'error' ? "the worker's own reply" : by}), saying ${shown ? JSON.stringify(text.trim()) : 'nothing'} in the bar${alert.includes(fault.says) ? ' and the alert region' : ', not in the alert region'}${progress === 0 ? '' : ', the progress still shown'}`);
    }
    const before = await runs();
    await kernelMenu.selectOption('atkinson');
    const done = await finished(before, 20000).then(() => true, () => false);
    const diff = done
      ? differing(pixelsOf((await download(() => page.locator('.downloads button').first().click())).bytes), pixelsOf(fs.readFileSync(`${out}/cli-levels4-atkinson.png`)))
      : null;
    report(done && diff === 0, `${engine}: after the failed runs, the next run ${done ? (diff === 0 ? "gives the CLI's pixels" : `gives ${diff} pixels off`) : 'never finishes'}`);
  };

  // A click on "Result" shows the whole result, on "Original" the whole
  // original: the split goes to 0 and to the width.
  const checkLabels = async (width) => {
    const split = () => page.evaluate(() => Number(document.querySelector('.handle').getAttribute('aria-valuenow')));
    await page.locator('.sides span', { hasText: 'Result' }).click({ timeout: 5000 });
    const toResult = await split();
    await page.locator('.sides span', { hasText: 'Original' }).click({ timeout: 5000 });
    const toOriginal = await split();
    report(toResult === 0 && toOriginal === width,
      `${engine}: a click on "Result" moves the split to ${toResult}, on "Original" to ${toOriginal} (the width, ${width})`);
  };

  // The engine check (v2.3): this engine passes it, and
  // the icon left of Help says so, opens its sentence with a link to the
  // README's section, and Escape closes it, the focus back on the icon.
  {
    await page.goto(pageUrl);
    await page.waitForFunction(() => ['passed', 'failed', 'not-run'].includes(document.documentElement.dataset.engineCheck), null, { timeout: 30000 });
    const state = await page.evaluate(() => document.documentElement.dataset.engineCheck);
    const button = page.locator('.top .engine-button');
    const name = (await button.textContent()).trim();
    await button.click();
    const box = page.locator('.top .engine-box');
    const shown = await box.isVisible();
    const sentence = shown ? (await box.locator('p').textContent()).trim() : '';
    const link = await box.locator('a').getAttribute('href');
    await page.keyboard.press('Escape');
    const closed = await box.isHidden();
    const focused = await page.evaluate(() => document.activeElement?.classList.contains('engine-button') ?? false);
    // Opened again, a click elsewhere on the page closes it too.
    await button.click();
    const reopened = await box.isVisible();
    await page.mouse.click(20, 400);
    const clickedAway = await box.isHidden();
    report(state === 'passed' && name === 'Engine check: passed' && shown && sentence.startsWith('Engine check passed:')
      && link.endsWith('/web/README.md#the-engine-check') && closed && focused && reopened && clickedAway,
      `${engine}: the engine check ${state}; its icon, "${name}", opens "${sentence}" with a link to Help${closed && focused ? ', and Escape closes it, the focus back on the icon' : ', but Escape doesn\'t close it, or the focus is lost'}${reopened && clickedAway ? ', as does a click elsewhere' : ', but a click elsewhere doesn\'t close it'}`);
  }

  // The target, a menu that looks like its card (decision 37): disabled
  // before a picture, it takes the focus with the first one; after each
  // choice, its face shows the chosen target's name and line, and the
  // line describes the select (the face itself is hidden from screen
  // readers).
  {
    await page.goto(pageUrl);
    const disabledFirst = await targetMenu.isDisabled();
    await page.locator('input[type=file]').first().setInputFiles(`${out}/${PICTURE}.png`);
    const focused = await page.waitForFunction(() => document.activeElement?.matches('.card-menu select') ?? false, null, { timeout: 5000 })
      .then(() => true, () => false);
    const wrong = [];
    for (const t of TARGETS) {
      await targetMenu.selectOption(t.value);
      const shows = await page.waitForFunction((want) => {
        const select = document.querySelector('.card-menu select');
        const face = document.querySelector('.card-menu .face');
        const description = document.getElementById(select?.getAttribute('aria-describedby') ?? '')?.textContent;
        return select?.value === want.value && face?.querySelector('b')?.textContent === want.title
          && face?.querySelector('small')?.textContent === want.line && description === want.line;
      }, t, { timeout: 5000 }).then(() => true, () => false);
      if (!shows) {
        const now = await page.evaluate(() => {
          const select = document.querySelector('.card-menu select');
          const description = document.getElementById(select?.getAttribute('aria-describedby') ?? '')?.textContent;
          return `${select?.value} shows "${document.querySelector('.card-menu .face b')?.textContent}", ` +
            `"${document.querySelector('.card-menu .face small')?.textContent}", described as "${description}"`;
        });
        wrong.push(`${t.value}: ${now}`);
      }
    }
    report(disabledFirst && focused && wrong.length === 0,
      `${engine}: the target's menu is ${disabledFirst ? 'disabled' : 'NOT disabled'} before a picture and ${focused ? 'takes' : "DOESN'T take"} the focus with the first; ` +
      (wrong.length === 0
        ? `its face and description follow the choice (${TARGETS.map((t) => t.title).join(', ')})`
        : `its face or description doesn't follow the choice: ${wrong.join('; ')}`));
  }

  // Pasting (v2.6). Ctrl+V as the browser sends it, a paste event: a
  // picture loads, named pasted.png, and dithers to the CLI's pixels; a
  // paste with no picture says so, one into a number field stays the
  // field's. The drop zone's line names the key, ⌘V on a Mac (a page told
  // it's one). Firefox empties the clipboard of a paste event a page
  // sends, and headless, its own clipboard holds no pictures (a picture
  // written to it pasted none), so there the picture's part is left to the
  // manual checklist. In Chromium, which lets the check allow reading the
  // clipboard, "paste" reads it: a picture loads, none says so; Firefox
  // and WebKit ask the user, so a note says it's left to the checklist.
  {
    const b64 = fs.readFileSync(`${out}/${PICTURE}.png`).toString('base64');
    const pasteEvent = (args) => page.evaluate(({ picture, text, into }) => {
      const data = new DataTransfer();
      if (picture !== null) data.items.add(new File([Uint8Array.from(atob(picture), (c) => c.charCodeAt(0))], 'image.png', { type: 'image/png' }));
      if (text !== null) data.setData('text/plain', text);
      const target = into === null ? document.body : document.querySelector(into);
      target.dispatchEvent(new ClipboardEvent('paste', { clipboardData: data, bubbles: true, cancelable: true }));
    }, args);
    const named = (name) => page.waitForFunction((n) => document.querySelector('.picture-name')?.textContent === n, name, { timeout: 10000 })
      .then(() => true, () => false);
    const barNote = () => page.evaluate(() => {
      const box = document.querySelector('.bar-file');
      return box === null || box.hidden ? null : box.textContent.trim();
    });
    const nothing = "There's no picture on the clipboard: copy one first, with \"Copy image\" on a web page, or take a screenshot.";

    await page.goto(pageUrl);
    const line = (await page.locator('.drop-paste').textContent()).trim();
    const pictureChecked = engine !== 'Firefox';
    let loaded = false;
    let file = { name: '(none)' };
    let diff = 'not run';
    if (pictureChecked) {
      const before = await runs();
      await pasteEvent({ picture: b64, text: null, into: null });
      loaded = await named('pasted.png');
      if (loaded) {
        await colorsMenu.selectOption('levels');
        await page.locator('.stepper input[type=number]').fill('4');
        await kernelMenu.selectOption('atkinson');
        await finished(before);
        file = await download(() => page.locator('.downloads button').first().click());
        diff = differing(pixelsOf(file.bytes), pixelsOf(fs.readFileSync(`${out}/cli-levels4-atkinson.png`)));
      }
    } else {
      console.log(`NOTE  ${engine}: a pasted picture isn't checked here: Firefox empties a page's own paste event, and its headless clipboard holds no pictures; it's on the manual checklist`);
    }
    // Without a pasted picture, one opened, for the levels' field.
    if (!loaded) {
      await open(PICTURE);
      await colorsMenu.selectOption('levels');
    }
    await pasteEvent({ picture: null, text: '7', into: '.stepper input[type=number]' });
    await sleep(300);
    const fieldQuiet = (await barNote()) === null;
    await pasteEvent({ picture: null, text: 'hello', into: null });
    await sleep(300);
    const saysNothing = (await barNote()) === nothing;
    const macPage = await page.context().newPage();
    await macPage.addInitScript(() => Object.defineProperty(Navigator.prototype, 'platform', { get: () => 'MacIntel' }));
    await macPage.goto(pageUrl);
    const macLine = (await macPage.locator('.drop-paste').textContent()).trim();
    await macPage.close();
    const expected = 'pasted-levels4-atkinson.png';
    const pictureOk = !pictureChecked || (loaded && file.name === expected && diff === 0);
    report(line === 'or paste one (Ctrl+V)' && macLine === 'or paste one (⌘V)' && pictureOk && fieldQuiet && saysNothing,
      `${engine}: pasting: the drop zone says "${line}", on a Mac "${macLine}"; ` +
      (pictureChecked
        ? `a pasted picture ${loaded ? 'loads as pasted.png' : "DOESN'T load as pasted.png"}, ` +
          `${file.name}${file.name === expected ? '' : ` (not ${expected})`}, ${diff === 0 ? "the CLI's pixels" : typeof diff === 'number' ? `${diff} pixels differ from the CLI's` : diff}; `
        : 'the pasted picture not checked here (see the note); ') +
      `a paste into a number field ${fieldQuiet ? 'stays the field\'s' : 'gives a note'}, one with no picture ${saysNothing ? 'says so' : "DOESN'T say so"}`);

    if (engine === 'Chromium') {
      await page.context().grantPermissions(['clipboard-read', 'clipboard-write'], { origin: pageUrl });
      await page.goto(pageUrl);
      await page.evaluate(async (picture) => {
        const bytes = Uint8Array.from(atob(picture), (c) => c.charCodeAt(0));
        await navigator.clipboard.write([new ClipboardItem({ 'image/png': new Blob([bytes], { type: 'image/png' }) })]);
      }, b64);
      await page.locator('.drop-paste .link').click();
      const fromLink = await named('pasted.png');
      await page.evaluate(() => navigator.clipboard.writeText('hello'));
      await page.locator('.steps .hint .link.main').click();
      await sleep(500);
      const linkSaysNothing = (await barNote()) === nothing;
      await page.context().clearPermissions();
      report(fromLink && linkSaysNothing,
        `${engine}: "paste" reads the clipboard: a picture ${fromLink ? 'loads as pasted.png' : "DOESN'T load"}, and with none ${linkSaysNothing ? 'it says so' : "it DOESN'T say so"}`);
    } else {
      console.log(`NOTE  ${engine}: "paste" (reading the clipboard) isn't checked here: the browser asks the user first; it's on the manual checklist`);
    }
  }

  // Addresses (v2.6): a drop without a file, as a picture or a link from
  // another page brings, has an address, which the page fetches. The
  // page's own server serves the sample picture; the same server as
  // 127.0.0.1 is another site, which doesn't let other pages read its
  // pictures. A drag holding an address lights the drop zone; a refused
  // address says so; a picture inside a link loads by its own address,
  // exactly the file (the CLI's pixels after dithering), named after it.
  // A pasted address loads the same way where the check's paste event
  // keeps its text (not in Firefox, see "Pasting").
  {
    const here = `${pageUrl}${SAMPLE.file}`;
    const elsewhere = here.replace('localhost', '127.0.0.1');
    const dragEvent = (type, data) => page.evaluate(({ type, data }) => {
      const transfer = new DataTransfer();
      for (const [kind, value] of Object.entries(data)) transfer.setData(kind, value);
      document.querySelector('.drop').dispatchEvent(new DragEvent(type, { dataTransfer: transfer, bubbles: true, cancelable: true }));
    }, { type, data });
    const startNote = () => page.evaluate(() => document.querySelector('.start-note')?.textContent.trim() ?? '');
    const refused = "The picture couldn't be fetched from 127.0.0.1:8080: the site doesn't let other pages read its pictures, or can't be reached. Copy the picture itself and paste it instead.";

    await page.goto(pageUrl);
    await dragEvent('dragenter', { 'text/uri-list': here });
    const lit = await page.locator('.drop.lit').count() === 1;
    await dragEvent('drop', { 'text/uri-list': elsewhere });
    const saysRefused = await page.waitForFunction((text) => document.querySelector('.start-note')?.textContent.trim() === text, refused, { timeout: 10000 })
      .then(() => true, async () => { console.log(`   (the empty page says: ${await startNote()})`); return false; });
    const before = await runs();
    await dragEvent('drop', { 'text/uri-list': `${pageUrl}elsewhere.html`, 'text/html': `<a href="${pageUrl}elsewhere.html"><img alt="birds" src="${here}"></a>` });
    const loaded = await page.waitForFunction((name) => document.querySelector('.picture-name')?.textContent === name, SAMPLE.name, { timeout: 15000 })
      .then(() => true, () => false);
    let file = { name: '(none)' };
    let diff = 'not run';
    if (loaded) {
      await colorsMenu.selectOption('cga16');
      await kernelMenu.selectOption('floyd-steinberg');
      await pick('gamma', '1.8');
      await finished(before);
      file = await download(() => page.locator('.downloads button').first().click());
      diff = differing(pixelsOf(file.bytes), pixelsOf(fs.readFileSync(`${out}/cli-sample.png`)));
    }
    let pasted = 'not checked here';
    if (engine !== 'Firefox') {
      await page.evaluate((address) => {
        const data = new DataTransfer();
        data.setData('text/plain', address);
        document.body.dispatchEvent(new ClipboardEvent('paste', { clipboardData: data, bubbles: true, cancelable: true }));
      }, `${pageUrl}logo/zx/lockup.png`);
      pasted = await page.waitForFunction(() => document.querySelector('.picture-name')?.textContent === 'lockup.png', null, { timeout: 15000 })
        .then(() => 'loads lockup.png', () => "DOESN'T load lockup.png");
    }
    report(lit && saysRefused && loaded && file.name === SAMPLE.download && diff === 0 && pasted !== "DOESN'T load lockup.png",
      `${engine}: addresses: a drag holding one ${lit ? 'lights' : "DOESN'T light"} the drop zone; one from a site that refuses ${saysRefused ? 'says so' : "DOESN'T say so"}; ` +
      `a picture in a link ${loaded ? 'loads by its own address' : "DOESN'T load"}, ${file.name}${file.name === SAMPLE.download ? '' : ` (not ${SAMPLE.download})`}, ` +
      `${diff === 0 ? "the CLI's pixels" : typeof diff === 'number' ? `${diff} pixels differ from the CLI's` : diff}; a pasted address: ${pasted}`);
  }

  // The theme switch: a toggle named "Dark theme", pressed or not, whose
  // tooltip says what a click does, "Switch to the dark theme" or "…light
  // theme"; the name stays the same.
  {
    await page.goto(pageUrl);
    const button = page.locator('.top .theme');
    const read = () => button.evaluate((b) => ({ pressed: b.getAttribute('aria-pressed'), title: b.title, name: b.textContent.trim() }));
    const states = [await read()];
    await button.click();
    states.push(await read());
    await button.click();
    states.push(await read());
    const right = (s) => s.name === 'Dark theme'
      && s.title === (s.pressed === 'true' ? 'Switch to the light theme' : 'Switch to the dark theme');
    report(states.every(right) && states[0].pressed !== states[1].pressed && states[1].pressed !== states[2].pressed,
      `${engine}: the theme switch, toggled twice: ${states.map((s) => `pressed ${s.pressed}, "${s.title}"`).join('; ')}; named "${states[0].name}"`);
  }

  // A long run, on 2 megapixels (2026-11-15): its progress shows at once,
  // and the picture's frame is marked as working while it goes. A gamma
  // changed after it, on this opaque picture, keeps the result before on
  // show during the next run (not the original); Escape cancels, and the
  // mark goes.
  {
    await open('color-2048x1024');
    let before = await runs();
    const t0 = Date.now();
    await kernelMenu.selectOption('floyd-steinberg');
    const progressAt = await page.waitForFunction(() => document.querySelector('.progress:not([hidden])') !== null, null, { timeout: 5000 })
      .then(() => Date.now() - t0, () => null);
    const working = await page.locator('.layers.working').count() === 1;
    await finished(before);
    const doneUnmarked = await page.locator('.layers.working').count() === 0;
    before = await runs();
    await pick('gamma', 'srgb');
    await page.waitForFunction((n) => window.__runs.length > n, before);
    const keptResult = await page.evaluate(() => document.querySelector('canvas.result')?.hidden === false && document.querySelector('.layers.working') !== null);
    await page.keyboard.press('Escape');
    const cancelledUnmarked = await page.waitForFunction(() => document.querySelector('.layers.working') === null, null, { timeout: 5000 }).then(() => true, () => false);
    report(progressAt !== null && progressAt < 700 && working && doneUnmarked && keptResult && cancelledUnmarked,
      `${engine}: on 2 megapixels, a run's progress shows at once (${progressAt} ms) and its frame is marked while it goes${doneUnmarked ? '' : ' (still marked when done)'}; ` +
      `a new gamma keeps the result before on show${keptResult ? '' : ' (NOT: the original shows)'}; Escape cancels${cancelledUnmarked ? '' : ' (the mark stays)'}`);
  }

  // Under the gamma, a note while it can't change the picture: after
  // loading (no colors, no method), and gone once a kernel dithers.
  {
    await open(PICTURE);
    const note = page.locator('.note', { hasText: 'Gamma changes the picture only' });
    const shown = await note.isVisible();
    await kernelMenu.selectOption('floyd-steinberg');
    await page.waitForFunction(() => ![...document.querySelectorAll('.note')].some((n) => n.textContent.startsWith('Gamma changes')), null, { timeout: 5000 }).catch(() => {});
    const gone = await note.count() === 0;
    report(shown && gone, `${engine}: the note under the gamma ${shown ? 'shows after loading' : "doesn't show after loading"} and ${gone ? 'goes once a kernel dithers' : 'stays with a kernel'}`);
  }

  // The sample picture (decision 35), offered before the first picture in
  // the drop zone and in step 1's hint: blocked, the empty page says it
  // couldn't be loaded; from either link it loads; dithered, its download
  // has the CLI's pixels for the repository's file.
  {
    const loaded = () => page.waitForFunction((name) => document.querySelector('.picture-name')?.textContent === name, SAMPLE.name, { timeout: 30000 })
      .then(() => true, () => false);
    await page.goto(pageUrl);
    await page.context().route(`**/pictures/${SAMPLE.name}`, (route) => route.abort());
    let blockedSays = false;
    try {
      await page.locator('.drop .sample button.link').click();
      blockedSays = await page.locator('.start-note .warning', { hasText: "The sample picture couldn't be loaded." })
        .waitFor({ timeout: 5000 }).then(() => true, () => false);
    } finally {
      await page.context().unroute(`**/pictures/${SAMPLE.name}`);
    }
    await page.goto(pageUrl);
    await page.locator('.steps .hint button.link', { hasText: 'try the sample picture' }).click();
    const fromStep1 = await loaded();
    await page.goto(pageUrl);
    await page.locator('.drop .sample button.link').click();
    const fromZone = await loaded();
    let file = { name: '(none)' };
    let diff = 'not run';
    if (fromZone) {
      const before = await runs();
      await colorsMenu.selectOption('cga16');
      await kernelMenu.selectOption('floyd-steinberg');
      await pick('gamma', '1.8');
      await finished(before);
      file = await download(() => page.locator('.downloads button').first().click());
      diff = differing(pixelsOf(file.bytes), pixelsOf(fs.readFileSync(`${out}/cli-sample.png`)));
    }
    report(blockedSays && fromStep1 && fromZone && file.name === SAMPLE.download && diff === 0,
      `${engine}: the sample picture: blocked, the empty page ${blockedSays ? 'says so' : "DOESN'T say so"}; ` +
      `it loads from step 1's hint${fromStep1 ? '' : ' (NOT)'} and from the drop zone${fromZone ? '' : ' (NOT)'}; ` +
      `the IBM PC colors, Floyd-Steinberg, gamma 1.8: ${file.name}${file.name === SAMPLE.download ? '' : ` (not ${SAMPLE.download})`}, ` +
      `${diff === 0 ? "the CLI's pixels" : typeof diff === 'number' ? `${diff} pixels differ from the CLI's` : diff}`);
  }

  for (const s of SETTINGS) {
    await open(PICTURE);
    const before = await runs();
    await colorsMenu.selectOption(s.colors);
    if (s.levels) await page.locator('.stepper input[type=number]').fill(s.levels);
    // With colors but no kernel yet, serpentine scanning can't act.
    const serpentineFirst = s.serpentine ? await page.getByRole('switch', SERPENTINE_SWITCH).isDisabled() : true;
    if (s.bayerFirst) await pick('bayer', s.bayerFirst);
    if (s.kernel) await kernelMenu.selectOption(s.kernel);
    // A kernel that a Bayer map doesn't go with: the map off, its segments
    // disabled, and the note.
    const bayerOff = s.bayerFirst
      ? (await page.locator('input[name="bayer"][value="none"]').isChecked())
        && (await page.locator(`input[name="bayer"][value="${s.bayerFirst}"]`).isDisabled())
        && (await page.getByText('Zhou-Fang sets its own threshold').isVisible())
      : true;
    if (s.serpentine) await page.getByRole('switch', SERPENTINE_SWITCH).evaluate((toggle) => toggle.click());
    // A method that scans serpentine itself: the switch on, and disabled.
    const fixedScan = s.fixedScan
      ? (await page.getByRole('switch', SERPENTINE_SWITCH).isChecked()) && (await page.getByRole('switch', SERPENTINE_SWITCH).isDisabled())
      : true;
    if (s.bayer) await pick('bayer', s.bayer);
    if (s.gamma) await pick('gamma', s.gamma);
    if (s.gray) await page.getByRole('switch', GRAY_SWITCH).evaluate((toggle) => toggle.click());
    await finished(before);
    const expected = `${PICTURE}-${s.name}.png`;
    const file = await download(() => page.locator('.downloads button').first().click());
    const diff = differing(pixelsOf(file.bytes), pixelsOf(fs.readFileSync(`${out}/cli-${s.name}.png`)));
    const commandFault = await commandGives(PICTURE, file);
    report(commandFault === null, `${engine}: ${s.what}: the command line's line gives the downloaded file${commandFault ? `: ${commandFault}` : ''}`);
    if (s.name === 'levels4-atkinson') await checkCommandBox();
    report(file.name === expected && diff === 0 && serpentineFirst && fixedScan && bayerOff,
      `${engine}: ${s.what}: ${file.name}${file.name === expected ? '' : ` (not ${expected})`}, ${diff === 0 ? "the CLI's pixels" : `${diff} pixels differ from the CLI's`}` +
      (s.serpentine ? `; its switch ${serpentineFirst ? 'disabled' : 'NOT disabled'} until a kernel` : '') +
      (s.fixedScan ? `; the serpentine switch ${fixedScan ? 'on and disabled' : 'NOT on and disabled'}` : '') +
      (s.bayerFirst ? `; the Bayer map ${bayerOff ? 'off, disabled, with the note' : 'NOT off, disabled, with the note'}` : ''));
    if (s.name === 'levels4-atkinson') {
      const original = pixelsOf(fs.readFileSync(`${out}/${PICTURE}.png`));
      const result = pixelsOf(fs.readFileSync(`${out}/cli-${s.name}.png`));
      for (const split of [160, 0, 320, 1, 37, 319]) await checkSplit(original, result, split);
      await checkDragSelects();
      await checkLabels(original.width);
    }
  }

  for (const m of MACHINES) {
    await open(m.picture);
    const before = await runs();
    await targetMenu.selectOption(m.target);
    await pick('bayer', m.bayer);
    if (m.gamma) await pick('gamma', m.gamma);
    if (m.background) {
      await page.locator('.swatch-button').click();
      await page.locator('.swatch-grid').getByRole('button', { name: m.background, exact: true }).click();
    }
    await finished(before);
    for (const format of m.formats) {
      const expected = `${m.picture}-${m.name}.${format}`;
      const file = await download(fromList(format));
      const reference = fs.readFileSync(`${out}/${m.dir}/${m.picture}.${format}`);
      const diff = format === 'png' ? differing(pixelsOf(file.bytes), pixelsOf(reference)) : null;
      const same = format === 'png' ? diff === 0 : file.bytes.equals(reference);
      const how = format === 'png'
        ? (diff === 0 ? "the CLI's pixels" : `${diff} pixels differ from the CLI's`)
        : (same ? "the CLI's file, byte for byte" : `not the CLI's file (${file.bytes.length} bytes, the CLI's ${reference.length})`);
      report(file.name === expected && same, `${engine}: ${m.what}: ${file.name}${file.name === expected ? '' : ` (not ${expected})`}, ${how}`);
      const commandFault = await commandGives(m.picture, file);
      report(commandFault === null, `${engine}: ${m.what}: the command line's line gives ${file.name}${commandFault ? `: ${commandFault}` : ''}`);
    }
  }

  // The multicolor screen's background (decision 41): a button that shows
  // the 16 swatches; opened, the focus on the chosen one, eight to a row,
  // the arrow keys move between them, the line names the one with the
  // focus, Enter chooses it, closes, puts the focus back on the button and
  // dithers anew; Escape and a click outside close without choosing. At a
  // phone's width, in the settings' panel, four to a row: ↓ moves by four,
  // Escape closes the swatches before the panel.
  {
    await open(PICTURE);
    let before = await runs();
    await targetMenu.selectOption('c64-multicolor');
    await pick('bayer', '2');
    await finished(before);
    const button = page.locator('.swatch-button');
    const state = () => page.evaluate(() => ({
      expanded: document.querySelector('.swatch-button')?.getAttribute('aria-expanded'),
      shown: !document.getElementById('screen-backgrounds')?.hidden,
      focus: document.activeElement?.getAttribute('aria-label') ?? document.activeElement?.className ?? '',
      line: document.querySelector('.swatch-shown')?.textContent ?? '',
      name: document.getElementById('screen-background-name')?.textContent ?? '',
      columns: getComputedStyle(document.querySelector('.swatch-grid')).gridTemplateColumns.split(' ').length,
      panel: document.querySelector('.app')?.classList.contains('panel-open') ?? false,
    }));
    const faults = [];
    const expect = (what, got, want) => {
      if (JSON.stringify(got) !== JSON.stringify(want)) faults.push(`${what}: ${JSON.stringify(got)}, not ${JSON.stringify(want)}`);
    };
    let now = await state();
    expect('closed at first', now.shown, false);
    expect('its name', now.name, 'Black');
    await button.click();
    now = await state();
    expect('opened', [now.expanded, now.shown, now.focus, now.columns], ['true', true, 'Black', 8]);
    for (const key of ['ArrowRight', 'ArrowRight', 'ArrowRight', 'ArrowDown']) await page.keyboard.press(key);
    now = await state();
    expect('moved by the arrows', [now.focus, now.line], ['Dark grey', 'Dark grey']);
    before = await runs();
    await page.keyboard.press('Enter');
    await finished(before);
    now = await state();
    expect('chosen by Enter', [now.expanded, now.shown, now.focus, now.name], ['false', false, 'swatch-button', 'Dark grey']);
    const result = await page.locator('.layers canvas').last().getAttribute('aria-label');
    expect("the result's name", result, 'The result: Commodore 64 multicolor, 16 colors on dark grey, ordered dithering 2×2');
    await button.click();
    now = await state();
    expect('reopened on the chosen one', [now.focus, now.line], ['Dark grey', 'Dark grey, chosen']);
    await page.keyboard.press('Escape');
    now = await state();
    expect('closed by Escape', [now.shown, now.focus, now.name], [false, 'swatch-button', 'Dark grey']);
    await button.click();
    await page.locator('.picture-name').click();
    now = await state();
    expect('closed by a click outside', [now.shown, now.name], [false, 'Dark grey']);
    // A phone's width: the panel, four to a row.
    await page.setViewportSize({ width: 393, height: 852 });
    await page.getByRole('button', { name: 'Settings' }).click();
    await page.waitForFunction(() => document.querySelector('.app')?.classList.contains('panel-open'));
    await button.click();
    now = await state();
    expect('on a phone, opened', [now.shown, now.focus, now.columns], [true, 'Dark grey', 4]);
    await page.keyboard.press('ArrowUp');
    now = await state();
    expect('on a phone, up by four', now.focus, 'Yellow');
    await page.keyboard.press('Escape');
    now = await state();
    expect('on a phone, Escape closes the swatches first', [now.shown, now.panel], [false, true]);
    await page.keyboard.press('Escape');
    await page.setViewportSize({ width: 1600, height: 1100 });
    report(faults.length === 0, `${engine}: the screen background's picker ${faults.length === 0
      ? 'opens on the chosen swatch, moves by the arrows (8 to a row, 4 on a phone), chooses by Enter, and closes by Escape and a click outside'
      : 'misbehaves: ' + faults.join('; ')}`);
  }

  // The format in the command line's box (v2.11), on a ZX Spectrum screen
  // named zx.png: choosing TAP there changes the line and the download's
  // button and downloads nothing, the tape's note shows; the line's tape,
  // written as zx.tap, holds the name "zx" as the page's does, and is the
  // download byte for byte. With the download's name the CLI would store
  // "zx-zx-spec".
  {
    await open('zx');
    const before = await runs();
    await targetMenu.selectOption('zx-spectrum');
    await pick('bayer', '8');
    await finished(before);
    let downloaded = 0;
    const count = () => { downloaded++; };
    page.on('download', count);
    await page.locator('.cli-button').click();
    await page.locator('.command-box select.inline-format').selectOption('tap');
    await sleep(1000);
    page.off('download', count);
    const line = (await page.locator('.command-box code').textContent()).trim();
    const button = (await page.locator('.downloads button').first().textContent()).trim();
    const note = await page.getByText('The tape is written under the picture').isVisible();
    await page.keyboard.press('Escape');
    const file = await download(() => page.locator('.downloads button').first().click());
    const fault = await commandGives('zx', file);
    report(downloaded === 0 && line.includes(' zx.png zx.tap ') && line.endsWith('--format tap') && button === 'Download TAP' && note && fault === null,
      `${engine}: TAP chosen in the command line's box: ${downloaded === 0 ? 'nothing downloaded' : `${downloaded} DOWNLOADED`}, the button "${button}", the note ${note ? 'shown' : 'NOT shown'}; the line's tape ${fault === null ? 'is the download, byte for byte' : fault}`);
  }

  for (const p of PREPARED) {
    await open(p.picture);
    const before = await runs();
    if (p.target) await targetMenu.selectOption(p.target);
    if (p.fit) await page.locator('label.check input[type=checkbox]').setChecked(true);
    if (p.colors) await colorsMenu.selectOption(p.colors);
    if (p.levels) await page.locator('.stepper input[type=number]').fill(p.levels);
    if (p.kernel) await kernelMenu.selectOption(p.kernel);
    if (p.bayer) await pick('bayer', p.bayer);
    if (p.gamma) await pick('gamma', p.gamma);
    if (p.background) await page.locator('label.color input[type=color]').fill(`#${p.background}`);
    await finished(before);
    for (const format of p.formats) {
      const expected = `${p.picture}-${p.name}.${format}`;
      const file = await download(p.target ? fromList(format) : () => page.locator('.downloads button').first().click());
      const reference = fs.readFileSync(`${out}/prepared/${p.name}.${format}`);
      const diff = format === 'png' ? differing(pixelsOf(file.bytes), pixelsOf(reference)) : null;
      const same = format === 'png' ? diff === 0 : file.bytes.equals(reference);
      const how = format === 'png'
        ? (diff === 0 ? "the CLI's pixels" : `${diff} pixels differ from the CLI's`)
        : (same ? "the CLI's file, byte for byte" : `not the CLI's file (${file.bytes.length} bytes, the CLI's ${reference.length})`);
      report(file.name === expected && same, `${engine}: ${p.what}: ${file.name}${file.name === expected ? '' : ` (not ${expected})`}, ${how}`);
      // The line has --fit for a fitted picture, and --background only where
      // the background shows and isn't white: a line with --background
      // ffffff, or with a background that doesn't show, gives the same file.
      await page.locator('.cli-button').click();
      const line = (await page.locator('.command-box code').textContent()).replace(/\s+/g, ' ').trim();
      await page.keyboard.press('Escape');
      const options = words(line).filter((w, i, all) => w === '--fit' || all[i - 1] === '--background' || w === '--background').join(' ');
      const wanted = [p.fit ? '--fit' : null, p.background ? `--background ${p.background}` : null].filter((o) => o !== null).join(' ');
      const commandFault = await commandGives(p.picture, file);
      report(commandFault === null && options === wanted,
        `${engine}: ${p.what}: the command line's line, with ${options === '' ? 'neither --fit nor --background' : options}${options === wanted ? '' : ` (NOT ${wanted || 'neither'})`}, gives ${file.name}${commandFault ? `: ${commandFault}` : ''}`);
    }
  }

  // A picture with transparency is read exactly, through an <img> and
  // WebGL (see Puregrain.Web.Picture): the original the page shows, put onto
  // white with off and with srgb, is the file's own values put onto white by
  // the CLI. Without WebGL, the page reads the canvas's rounded values, by
  // design not exact: then the line says so instead of failing.
  {
    // The original as drawn, read in the page: whether it's drawn (opaque),
    // a hash of its bytes, to see it drawn again, and how many values
    // differ from the expected ones when they're given (sent once, at the
    // end, rather than the canvas copied out at every look).
    const shown = (b64) => page.evaluate((expected) => {
      const c = document.querySelector('canvas.picture:not(.result)');
      const got = c.getContext('2d').getImageData(0, 0, c.width, c.height).data;
      const want = expected === null ? null : Uint8Array.from(atob(expected), (ch) => ch.charCodeAt(0));
      let hash = 0;
      let differ = 0;
      for (let i = 0; i < got.length; i++) {
        hash = (hash * 31 + got[i]) >>> 0;
        if (want !== null && got[i] !== want[i]) differ++;
      }
      return { drawn: got[3] === 255, hash, differ };
    }, b64);
    const webgl = await page.evaluate(() => document.createElement('canvas').getContext('webgl') !== null);
    await open('every-alpha');
    const results = [];
    let before = null;
    for (const gamma of ['off', 'srgb']) {
      if (gamma !== 'off') await pick('gamma', gamma);
      // Drawn, and with another gamma drawn again: until then, or 5 s.
      let now = await shown(null);
      for (let waited = 0; waited < 5000 && (!now.drawn || now.hash === before); waited += 100) {
        await sleep(100);
        now = await shown(null);
      }
      before = now.hash;
      const { differ } = await shown(fs.readFileSync(`${out}/prepared/every-alpha-${gamma}.rgba`).toString('base64'));
      results.push(`${gamma} ${differ === 0 ? 'exact' : `${differ} values off`}`);
    }
    const exact = results.every((r) => r.endsWith('exact'));
    if (webgl || exact) {
      report(exact, `${engine}: every value at every alpha, put onto white: the shown original is the file's values put onto white by the CLI (${results.join(', ')})`);
    } else {
      console.log(`NOTE  ${engine}: no WebGL here, so a picture with transparency is read from the canvas, rounded by design (${results.join(', ')})`);
    }
  }

  await checkWorkerInMemory();
  await checkWorkerFaults();
};

// The hint to the settings after a phone's first picture (v2.10), at a
// phone's width, 393 pixels: none before a picture; after the first one,
// under the settings button, its right edge at the theme switch's, its
// point under the button's middle; a tap on it opens the settings and
// it's gone, not back for the next picture; the settings button ends it
// too. At a desktop's width there's none.
const checkNextHint = async (engine, browser) => {
  const phone = await browser.newContext({ viewport: { width: 393, height: 760 }, deviceScaleFactor: 1 });
  try {
    const page = await phone.newPage();
    const hint = page.locator('.next-hint');
    const load = async (file, name) => {
      await page.locator('input[type=file]').first().setInputFiles(file);
      await page.waitForFunction((n) => document.querySelector('.picture-name')?.textContent === n, name);
      await page.waitForSelector('.settings-button:not([hidden])');
    };
    await page.goto(pageUrl);
    const before = await hint.isVisible();
    await load(`${out}/${PICTURE}.png`, `${PICTURE}.png`);
    const shown = await hint.isVisible();
    const place = await page.evaluate(() => {
      const box = (s) => document.querySelector(s).getBoundingClientRect();
      const h = box('.next-hint'), b = box('.top .settings-button'), t = box('.top .theme'), top = box('header.top');
      const point = getComputedStyle(document.querySelector('.next-hint'), '::before');
      const pointMiddle = h.right - parseFloat(point.right) - parseFloat(point.width) / 2;
      return { below: h.top >= top.bottom, rightEdge: Math.abs(h.right - t.right), point: Math.abs(pointMiddle - (b.left + b.width / 2)), text: document.querySelector('.next-hint').textContent };
    });
    report(!before && shown && place.below && place.rightEdge <= 1 && place.point <= 1 && place.text === 'Next: choose how to dither',
      `${engine}, at a phone's width: no hint before a picture, then ${shown ? `"${place.text}" under the header (${place.below ? 'below it' : 'not below it'}), its right edge ${place.rightEdge.toFixed(1)} px from the theme switch's, its point ${place.point.toFixed(1)} px from the settings button's middle` : 'no hint after the first picture'}`);
    await hint.click();
    const opened = await page.waitForSelector('.app.panel-open', { timeout: 5000 }).then(() => true, () => false);
    const goneOnOpen = !(await hint.isVisible());
    await page.keyboard.press('Escape');
    await page.waitForSelector('.app:not(.panel-open)');
    await load('pictures/macaw-and-toucan.png', 'macaw-and-toucan.png');
    const notBack = !(await hint.isVisible());
    report(opened && goneOnOpen && notBack,
      `${engine}, at a phone's width: a tap on the hint ${opened ? 'opens the settings' : "doesn't open the settings"}${goneOnOpen ? ' and it goes' : ', and it stays'}; the next picture ${notBack ? "doesn't bring it back" : 'brings it back'}`);
    await page.goto(pageUrl);
    await load(`${out}/${PICTURE}.png`, `${PICTURE}.png`);
    await page.locator('.top .settings-button').click();
    await page.waitForSelector('.app.panel-open');
    const goneByButton = !(await hint.isVisible());
    report(goneByButton, `${engine}, at a phone's width: the settings button ${goneByButton ? 'ends the hint too' : 'leaves the hint shown'}`);
  } finally {
    await phone.close();
  }
  const desktop = await browser.newContext({ viewport: { width: 1600, height: 1100 }, deviceScaleFactor: 1 });
  try {
    const page = await desktop.newPage();
    await page.goto(pageUrl);
    await page.locator('input[type=file]').first().setInputFiles(`${out}/${PICTURE}.png`);
    await page.waitForFunction((n) => document.querySelector('.picture-name')?.textContent === n, `${PICTURE}.png`);
    await sleep(300);
    const none = !(await page.locator('.next-hint').isVisible());
    report(none, `${engine}, at a desktop's width: ${none ? 'no hint after the first picture' : 'the hint shows'}`);
  } finally {
    await desktop.close();
  }
};

const started = Date.now();
try {
  if (spawnSync('docker', ['image', 'inspect', image], { stdio: 'ignore' }).status !== 0) {
    console.log(`Downloading ${image}, once for each version of Playwright…`);
    execFileSync('docker', ['pull', image], { stdio: 'inherit' });
  }
  const mount = (from, to) => ['--volume', `${path.resolve(from)}:${to}:ro`];
  execFileSync('docker', ['run', '--detach', '--init', '--ipc=host', '--name', container,
    '--user', 'pwuser', '--workdir', '/home/pwuser', '--publish', '127.0.0.1::3000',
    ...mount('node_modules/playwright-core', '/opt/playwright-core'),
    ...mount('web/dist', '/opt/site'),
    ...mount('scripts/lib/check-web-container.mjs', '/opt/check-web-container.mjs'),
    image, 'node', '/opt/check-web-container.mjs'], { stdio: 'ignore' });
  const port = /:(\d+)\s*$/m.exec(execFileSync('docker', ['port', container, '3000/tcp'], { encoding: 'utf8' }))[1];
  const logs = () => {
    const { stdout, stderr } = spawnSync('docker', ['logs', container], { encoding: 'utf8' });
    return `${stdout}${stderr}`;
  };
  for (let waited = 0; !/Listening on/.test(logs()); waited += 200) {
    if (waited > 60000) throw new Error(`Playwright's server didn't start:\n${logs()}`);
    await sleep(200);
  }
  const endpoint = `ws://127.0.0.1:${port}/`;

  for (const [engine, type] of [['Chromium', chromium], ['Firefox', firefox], ['WebKit', webkit]]) {
    const begun = Date.now();
    const browser = await type.connect(endpoint, { timeout: 60000 });
    console.log(`== ${engine} ${browser.version()}`);
    try {
      const context = await browser.newContext({ viewport: { width: 1600, height: 1100 }, deviceScaleFactor: 1, acceptDownloads: true });
      await context.addInitScript(recordRuns);
      await checksIn(engine, await context.newPage());
      await checkNextHint(engine, browser);
    } catch (error) {
      report(false, `${engine}: the checks stopped: ${error.message.split('\n')[0]}`);
    } finally {
      await browser.close();
    }
    console.log(`   (${((Date.now() - begun) / 1000).toFixed(1)} s)`);
  }
} finally {
  removeContainer();
}

console.log(failures === 0
  ? `check:web: all ${checks} checks passed (${((Date.now() - started) / 1000).toFixed(0)} s)`
  : `check:web: ${failures} of ${checks} checks failed`);
process.exit(failures === 0 ? 0 : 1);
