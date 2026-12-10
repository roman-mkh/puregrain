# Web UI: roadmap

The working document of the web UI: the vision, decisions, open
questions, versions, phases and progress. It lives with its package in
`web/`. v1 and v2 were developed on the long-lived branch `web-ui`
(decision 13), merged into `master` at the end of v2. The file stays
after the merge (decided 2026-11-01, instead of moving the decisions to
`web/CLAUDE.md` as first planned): the work goes on with v3, which
builds on these decisions, and `web/CLAUDE.md`, which Claude Code reads
every time it works in `web/`, keeps only the architecture and the
gotchas. The user docs are in `README.md`.

## Goal

A web UI for the library: its second real client, after the CLI. It
should be useful on its own, and it should shape and verify the library's
PureScript API from a new side: in a browser, interactive, row by row
with progress and cancelling. (The JavaScript/TypeScript API for npm
users is a separate task, see TODO.md.)

### The long-term vision (theses)

- **Input:** choose a picture, by upload or drag and drop.
- **Settings:** the dithering method and its parameters and presets.
- **Retro:** the machines (`zx-spectrum`, `c64-hires`) and their
  properties.
- **Viewing and comparing:** the result and the original side by side, or
  in one box with a vertical split slider; magnified with sharp pixels,
  pan synchronized between the views. Keep several results (5 to 10) and
  compare them with each other the same way.
- **Output:** save as an image, and as the machine's own file when a
  machine was chosen.
- **Long runs:** a progress indicator and cancelling.

## Versions

- **v1, the spike:** set up the web project; load a picture; basic
  settings; one picture with its result; progress and cancelling; PNG
  download. Functional, not yet styled. Detailed below. Done on
  2026-10-21; its user docs are in `README.md`.
- **v2:** the machines, with their files as downloads; fitting a picture
  to the machine's screen; an estimate of the time left; the project's
  logo (decision 28); the design, the look and feel; at its end the
  merge into `master`, then the hosting and the checks on phones and in
  Safari and Chrome (decision 13). Planned on 2026-10-22: decisions 20
  to 26, and the phases below. Done: merged on 2026-11-02, then checked
  on devices.
- **v2.1** (2026-11-03), after the first checks on devices: no text
  selection while the split's handle is dragged (Safari); the footer's
  versions on the left, "built on", its links on the right; for both
  machines, 2×2 recommended for the look of the time and 4×4 for smooth
  tones, from a count of real loading screens; "Original" and "Result"
  clickable; the worker's script kept in memory, so that runs need no
  server once the page has loaded. Made on a short-lived branch,
  `web-v2.1`, merged by one squashed pull request (the user's choice,
  for this release). Improvements published between the roadmap's
  versions count up after the dot.
- **v2.2** (2026-11-05): the eight kernels of the library's 0.2.1 in the
  kernel menu (grouped since 2026-11-15, see below). The menu stays one
  flat list, of 12 entries, in the CLI's order with None first: None,
  Floyd-Steinberg, Atkinson,
  Jarvis-Judice-Ninke, Stucki, Burkes, Sierra 3, Sierra 2, Sierra Lite,
  Fan, Shiau-Fan, Shiau-Fan 2 (the user's choice: a group like the colors
  menu's "Palettes" saves no room, its heading even adds a row, and
  groups by the kernels' shapes would be names of our own). The downloads
  are named with the CLI's names. No note on the chosen kernel: v3's (i)
  will describe it. `check:web` compares one new kernel with the CLI:
  Shiau-Fan 2, with 4 levels, the most unusual shape (it reaches three
  columns to the left); 60 checks, three of them new, and one of
  Shiau-Fan 2's weights changed in the built worker failed exactly those
  three. On a short-lived branch, `web-v2.2`, as v2.1. The kernels'
  specification, `docs/kernels-spec.md` (Phase A, the library's 0.2.1;
  Phase B, this), was deleted at the end, as planned: its content lives
  on in `docs/error-diffusion.md`, here, and in the pull requests.
- **A run you can see at once** (2026-11-15, on the branch `linear-light`;
  the user's ideas, from using the page): during the run's first second,
  before the progress shows (decision 30 B), nothing said that a run was
  going. Now the picture's frame turns to the accent while a run goes,
  from 0.3 s on, so instant runs show nothing; and on a picture of 2
  megapixels or more the progress
  shows at once, since no setting dithers it in under a second. A toast
  over the picture was considered and left out: it would cover what's
  awaited, and flash on short runs. The frame first breathed, and the
  user measured a run about a quarter slower with it (21 s against 17 s,
  Firefox, animations on and off); marching ants would cost the same, as
  any animation repainted on every frame does, so it's steady. With it, a fix: a new gamma prepared
  every picture again (step 4b), so the original showed during the run;
  now only a picture the gamma mixes while preparing it, put onto the
  background or fitted, is prepared again.
- **The kernel menu grouped** (2026-11-15, on the branch `linear-light`;
  the user's choice, revising v2.2's flat list): None and the three
  originals, Floyd-Steinberg, Atkinson and Jarvis-Judice-Ninke, first;
  then two groups, "Like Floyd-Steinberg" (Sierra Lite, Fan, Shiau-Fan,
  Shiau-Fan 2) and "Like Jarvis-Judice-Ninke" (Stucki, Burkes, Sierra 3,
  Sierra 2), by the original each derives from as its sources say
  (`docs/error-diffusion.md`). Why now: a newcomer faced 12 names with
  no hint where to start. v2.2's second reason no longer holds, since
  the groups aren't names of our own but the sources' lineage; its
  first still does, the two headings add two rows to the open list.
  "Main" means history and lineage, not quality measured here (TODO.md,
  "The eight kernels of 0.2.1, measured and compared").
- **v2.3, linear light** (2026-11-06 to 16, on the branch `linear-light`,
  merged into `master` with a merge commit, with the library's 0.2.2):
  the "Gamma" setting, Off, 1.2, 1.5, 1.8 and sRGB, as the CLI's
  `--gamma`, off by default (on 2026-11-12 it replaced "the default,
  with a switch to turn it off"), with a note while it can't change the
  picture; a picture prepared in the curve's light, fitted or put onto
  its background; the engine check's icon; transparency read exactly in
  WebKit; the footer's link to the repository as GitHub's mark, after the
  versions behind a thin line, with "puregrain on GitHub" as its name and
  tooltip, to save room on phones (the user's idea, 2026-11-16); and the two entries above, the kernel
  menu grouped and a run you can see at once. Its spec, `docs/linear-light-spec.md`, was
  deleted at the end: its decisions live on in the root `CLAUDE.md`
  ("Linear light"), `docs/gamma.md` and `docs/exact-arithmetic.md`, its
  full record in git history.
- **v2.4, the sample picture** (2026-11-21, on `master`; decision 35):
  before the first picture, "Or try the sample picture." under the drop
  zone's formats, and "or try the sample picture" in step 1's hint, load
  the repository's `pictures/macaw-and-toucan.png`, shipped with the
  page. `check:web` loads it from both links, and blocked, and compares a
  run with the CLI's.
- **v2.5, serpentine scanning, and the target as a menu** (2026-11-23,
  on the branch `serpentine`, with the library's 0.3.1 and the CLI's
  `--serpentine`; decisions 36 and 37): "Serpentine: every other row
  right to left", a switch under the kernel's menu, on only where it
  acts; "serpentine" after the kernel in the result's name and the
  download's. `check:web` compares a run with the CLI's, and the switch
  disabled until a kernel. Took the number planned for the pictures from
  other web pages, now v2.6 (the user's choice). And the target, three
  cards until then, became one menu the size of a card, which shows the
  chosen target's name and line (decision 37); `check:web` checks that
  it's disabled before a picture, takes the focus with the first, and
  shows each choice.
- **v2.6, pictures from other web pages** (2026-11-24, the user's ideas
  of 2026-11-19; planned as v2.5 before serpentine scanning took that
  number): a picture pasted, by Ctrl+V or "paste", and a picture's
  address, dropped or pasted, fetched from its site; and the theme
  switch's tooltip. Checked by `check:web` in three engines (in Firefox
  without a pasted picture, which headless Firefox can't carry), and by
  hand (the README's checklist, item 1):
  - **The theme switch's tooltip** (2026-11-23, the user's find, done):
    "Switch to the light theme" or "…dark theme", what a click does,
    where it always said "Dark theme"; its name for screen readers stays
    "Dark theme", pressed or not (a toggle's name must not change).
    `check:web` toggles it twice in each engine.
  - **Pasting a picture, Ctrl+V** (⌘V on a Mac; done 2026-11-24): "Copy image" on any
    web page, or a screenshot, then pasted into the lab. The browser puts
    the picture itself on the clipboard, so the other site's permission
    doesn't matter, and every current browser supports it (the `paste`
    event). A `paste` listener feeding the existing loading path, named
    `pasted.png` for the downloads; a paste into a number field stays
    the field's. And "or **paste** one (Ctrl+V)" under the drop zone's
    "Choose a picture…", and in step 1 (2026-11-24, the user's design):
    "paste" a button that looks like a link, as "try the sample picture"
    is, but in the accent color, since pasting is a main way in, not a
    side door; it reads the clipboard (`navigator.clipboard.read()`:
    Chrome 76, Firefox 127, Safari 13.1, browser-compat-data 8.1.10), so
    phones, which have no Ctrl+V, can paste too. The browser asks first
    (Chrome its permission, Firefox and Safari a "Paste" button of their
    own). The key shows as ⌘V on a Mac, where the paste event comes with
    Cmd+V only (our own Ctrl+O and Ctrl+S take Ctrl there too), read
    from `navigator.platform`, which every Mac browser reports as
    "MacIntel"; phones show no key. A clipboard without a picture, or
    one the browser wouldn't let the page read, gets a note, as a file
    that isn't a picture does. The browser re-encodes a copied picture,
    so its colors may differ slightly from the original file's: a
    sentence in the README.
  - **Dragging a picture from another web page** (done 2026-11-24; checked with
    real mouse drags in Chromium and Firefox, from the lab's own page,
    since Playwright can't drag between pages; WebKit's didn't drag):
    the page cancels every drop, so nothing makes the browser leave it;
    but a dragged picture brings only its address, never a file (Firefox
    lists picture types too, which become a file only on the desktop),
    and the drop was swallowed silently. So the lab fetches the address
    itself (the user, 2026-11-24): it works where the site lets other
    pages read its pictures (CORS), as image hosts often do (of eight
    addresses tried: Wikimedia Commons, GitHub's files and avatars,
    Unsplash and Imgur did; Google's logo, Stack Overflow's CDN and
    python.org didn't), and loads the file exactly as it is, named after
    the address; where the site doesn't, the bar says so, and that
    copying the picture and pasting it works instead. A picture inside a
    link brings the link's address: its own comes from the drop's HTML.
    A pasted address ("Copy image address") is fetched the same way.
  - **Not a URL field** (decided with the user): `file://` addresses
    are closed to web pages by the browsers, and a server fetching
    pictures for the page would break the lab's promise that pictures
    never leave the computer. Fetching a dropped or pasted address is
    the user's own request, from the browser itself, and the README's
    "Privacy" says so: the site sees the request, and that it comes from
    puregrain lab.
- **v2.7, weights by tone** (2026-11-28, on the branch `ostromoukhov`,
  with the library's `ostromoukhov` and the CLI's `--kernel
  ostromoukhov`; decision 38): Ostromoukhov's variable-coefficient error
  diffusion, in a new group of the kernel's menu, "Weights by tone";
  Zhou–Fang is to join it. `check:web` compares a run with the CLI's, and
  the serpentine switch on and disabled.
- **v2.8, Zhou–Fang** (2026-11-29, on the branch `ostromoukhov`, with the
  library's `zhouFang` and the CLI's `--kernel zhou-fang`; decision 39):
  Zhou and Fang's error diffusion with threshold modulation, second in
  "Weights by tone"; never with a Bayer map. `check:web` compares a run
  with the CLI's, the map turned off and disabled with a note.
- **v2.9, the tagline** (2026-11-29, on `master`): the header's tagline
  from the project's one-liner, "Exact classic and retro dithering in your
  browser. Your pictures are never uploaded."; on a phone's width only
  the second sentence. Taken out of v3, where it was planned (below).
- **v2.10, a failed run ends** (2026-11-30, on `master`; the user's
  report: a 3072 × 4096 photo, `cga16` with JJN under sRGB, in Brave on
  a Xiaomi 12, stopped at 2560 of 4096 rows, the page still working):
  the page never listened to the worker's `error` event, so a run whose
  worker threw, running out of memory say, never ended. Now the worker
  catches what the run throws and sends it back as a failure, with the
  error's name, and the page ends the run on the worker's `error` and
  `messageerror` events too. Running out of memory, told by the engines'
  own words (`Puregrain.Web.Status.outOfMemory`), is said in plain words:
  "The browser ran out of memory for this picture. Try a smaller one, or
  close other tabs and try again."; other errors as before, "The
  dithering failed: …". An engine at its hard memory limit may end a
  worker without an event, which no page can hear: a watchdog (no
  progress for much longer than the pace predicts) and measuring the
  lab's memory per megapixel are later steps (TODO.md). `check:web`
  makes the worker fail three ways in each engine. With it, the phone
  said what had happened: "RangeError: Maximum call stack size
  exceeded", not memory. The worker's row loop was `for_` over the
  rows in `Effect`, whose bind isn't stack-safe: it chained every row's
  step into one nested call, so the stack grew with the rows, and a
  phone's worker stack is smaller than a desktop's. Now `forE`,
  `Effect`'s own loop, in constant stack. Reproduced in Node first (a
  quarter of the stack: stopped at 4096 rows; the full stack: at
  200,000), and `RunSpec` dithers a picture 1 pixel wide and 200,000
  rows tall, which fails with the old loop. The band loop used `untilE`
  already. And the phone's
  header (the user's second report, a screenshot from Brave): the buttons
  had a line of their own, the tagline a third; now the brand has the
  first line, and the tagline and the buttons share the second, centered
  on it (checked in the three engines at 320, 393 and 700 pixels: the
  same center to the tenth of a pixel). At 320 pixels the brand itself,
  310 wide, overflows, as before: left so, since shrinking the pixel
  lockup by an uneven factor would make its pixels uneven. And a hint
  for phones (the user's idea, the look chosen from three mockups drawn
  in the real page): after the first picture, under the settings button,
  "Next: choose how to dither", in the panel's color with an accent
  outline and a point to the button; a tap on it opens the settings, as
  the button does, and once they've opened it's gone until a reload (no
  ✕ needed). Kept in the app's state only (`Status.NextHint`); hidden
  from screen readers, who hear the picture loaded, have the focus on the
  button, and hear the bar's "Open the settings to dither it." Not on a
  desktop, where the settings show beside the picture.
- **v2.11, the command line, with Copy** (2026-12-03/04, on `master`;
  decision 40): the result as a command for the command-line tool, in a
  box the bar's `>_` button opens, with a copy button; not on phones.
  And the header's Help and Source as icon links, `?` and `</>`, framed
  like the theme switch, the engine check's status icon left unframed
  (the user's idea, the icons chosen from a sketch in the real header);
  every link that leaves the lab opens in a new tab, saying so (the
  user's point: the picture lives only in the page, and Help would lose
  it).
- **v2.12, the MSX1** (2026-12-05, on the branch `msx1`, with the
  library's MSX1 work, `git show 2d6221d:docs/msx1-spec.md`; user docs `docs/machine-screens/msx.md`): a third machine, as the
  CLI's `--machine msx1-screen2`. "MSX1" in the target's menu, its line
  "256 × 192, 2 colors per 8×1 cell" (the line now names each machine's
  cells); its 15 colors as the machine's only palette, `full`, as the
  C64's; the SC2 download ("MSX screen, for BLOAD"), byte for byte the
  CLI's `.sc2`; "MSX1, 15 colors" among the palettes for any screen; the
  same hint for flat cells (2×2, or 4×4), by analogy with the other
  machines. The command line, pinned to the published CLI, runs only
  once a release with the MSX1 is on npm, so the branch goes into
  `master`, which publishes the lab, with that release.
- **v2.13, the C64's multicolor screen** (2026-12-07, on the branch
  `c64-multicolor`, with the library's and the CLI's multicolor work,
  `git show 8507141:docs/c64-multicolor-spec.md`; user docs
  `docs/machine-screens/c64.md`; decision 41): a fourth machine, as the
  CLI's `--machine c64-multicolor`. The C64's two targets named by their
  modes, "Commodore 64, hires" and "Commodore 64, multicolor" (the user's
  names), the latter's line "320 × 200, wide pixels, 4 colors per cell";
  its 16 colors as its only palette; under them the screen's background,
  black unless another is chosen; the PRG ("C64 program with a viewer")
  and KOA ("Koala Painter picture") downloads, byte for byte the CLI's;
  in the result's description "16 colors on dark grey", in a download's
  name `on-dark-grey`, both only when it isn't black, and in the command
  line always, `--machine-background black` included. As with the MSX1,
  the command line runs only once a release with the multicolor screen
  is on npm, so the branch goes into `master` with that release.
- **v2.14, command lines for fitted and transparent pictures**
  (2026-12-09, on the branch `fit-background`, with the library's
  `Puregrain.Preprocess` and the CLI's `--fit` and `--background`;
  step 4 of the road to 1.0, `git show d74cd8f:docs/fit-background-spec.md`):
  the page fits and flattens by the library's rules (its loops
  pinned to them by `PrepareSpec`), and the command line, which gave only
  a reason for such pictures (decision 40), now writes `--fit` and, where
  the background shows and isn't white, `--background RRGGBB`.
  `check:web` compares these results with the CLI's own runs with the two
  options (before, with the CLI's runs on pictures prepared in Node by the
  page's code), and runs their lines. Also with that release: the line
  pins the major and minor version, `npx puregrain@0.7`, which every 0.7
  patch serves (the patch rule, CONTRIBUTING.md, "Versions"), and a tape's
  line writes the download's own name with `--tape-name` (the CLI's new
  option), the page's name for the tape, instead of `<picture>.tap` and
  its note. As with v2.12, the lines run only
  once a release with the two options is on npm, so the branch goes into
  `master` with that release.
- **v3:** several results kept and compared; magnifying with synchronized
  pan; side by side. On a new branch from `master` (decision 20). From
  v2's design review (decisions 29 to 34): the gallery in a strip under
  the bar; "Start over" (back to the empty page, every setting at
  "none"), which clears the gallery, asking first when results aren't
  saved; an (i) next to each setting, opening a short description of it
  (the user's idea), and, the user added on 2026-11-05, of the item
  chosen in it, if any, with links to the docs that cover it in detail:
  opened by a click or a tap, not on hover (phones have none), as a
  disclosure like the download's ▾, since `popover` needs Safari 17;
  the texts taken from the docs, not written anew, so that the page
  claims nothing the docs don't; the links to the docs on GitHub, as the
  footer's are; and for them to lead to, a user guide (the user's idea,
  2026-11-15): a short document for the page's users, one section per
  setting (target, colors, method, gamma, background…), without the
  developers' material (building, checks, the checklist), linking to the
  project's docs for the advanced topics (error diffusion, gamma, machine
  screens). "Help" leads there, and the engine check's "Details in Help"
  (linear light, step 4c) moves from the README's section to the
  guide's, so that `web/README.md` goes back to being the developers' and
  the project's page. Where the guide lives is open: a Markdown file on
  GitHub, as the README, or a page served with the site, at the page's
  own address; a high-contrast theme (the user's idea); the zoom
  as a menu once there are more values. From the checks on devices
  (2026-11-03, the user's ideas): on phones, "Choose another picture"
  next to the download button, opening the file chooser at once and
  keeping the settings, as step 1's "Choose another…" does, which a
  phone hides in the settings' panel (not "Start over", which resets
  every setting; a phone has no drag and drop, so the empty page would
  only offer the same chooser); and a zoom of 0.5× at least, for
  pictures larger than the screen. Below 1× a screen pixel covers
  several picture pixels, so the dithering's pattern can't show as it
  is: an overview, to be marked as such. (The header's tagline, from
  the project's one-liner, was planned here; it came in v2.9, above. The
  one-liner speaks of a library, a command-line tool and a web app,
  which tells someone already in the lab little, so the lab has its own;
  the promise that pictures stay in the browser is a sentence of its
  own, for emphasis, the user's choice.) And an idea (the user's, 2026-11-05): how the
  dithered file's size compares with the original's, shown very small,
  as extra information, no diagram; no design yet. It says most once the
  downloads are compact, indexed PNGs of 1 to 8 bits per pixel (TODO.md,
  "Compact PNG output", for the CLI; the page would write them itself,
  since a canvas writes no indexed PNGs): with today's 8-bit PNGs it
  would mostly show growth, the test composite going from 62 KB to
  227 KB with `ansi16`. And a chart for choosing the gamma (the user
  found it very useful, 2026-11-12), now that the gamma setting exists
  (v2.3; `docs/gamma.md`):
  black-and-white line patches, half of white's light, in fields of the
  grays where half the light lies for each gamma offered (127.5 for 1.0,
  143 for 1.2, 161 for 1.5, 174 for 1.8, 187.5 for sRGB); seen from a
  distance, the patches melt into the field of the gamma that this
  screen and this view have. Drawn at the screen's own pixels, as the
  zoom draws pictures (any scaling with smoothing averages the stored
  values and makes 1.0 match), perhaps from the gamma's (i).
- **The pull request** comes at the end of v2 (decision 20), when the UI
  is functional and styled; the hosting follows the merge, from `master`
  (decisions 13 and 26; switching Pages on is the user's, since it
  publishes).
- **Later:** see "Later ideas".

## Decisions

1. **A long-term branch `web-ui`, with this file** (2026-10-19, the
   user's proposal). Short-lived branches may be cut from `master` or
   from `web-ui`, when useful, not as a rule, and merge back into the
   branch they came from by pull request. Written into CONTRIBUTING.md
   in phase 7 as an exception, not as a general rule (the user,
   2026-11-01): the next long-lived branch may need another scenario,
   so its rules are decided with it.
2. **PureScript with Halogen,** the standard PureScript UI library, in
   the Elm style (2026-10-19). A PureScript client doesn't test the
   JavaScript API; that stays the npm task's.
3. **In this repository, as the workspace package in `web/`** (2026-10-19):
   a library change the UI needs is one build away, and CI compiles the
   UI with everything else, so an API change that breaks it fails CI. It
   can move to a repository of its own later. Built into static files;
   run locally first.
4. **v1 writes PNG only;** the machines and their files come in v2.
5. **v1 is functional; the design comes in v2.**
6. **Progress and cancelling from v1 on.**
7. **The settings as in the CLI** (Q1, 2026-10-19): two axes, *colors*
   (a gray threshold, levels, a palette; a machine in v2) and *method* (a
   kernel, a Bayer map, or both combined). The CLI's rules carry over: no
   Bayer map with a palette or a threshold; gray processing for an
   all-neutral picture or when asked for.
8. **Pico CSS for v1** (Q2): no JavaScript, no build step, plain HTML
   controls styled. The frameworks for v2 are reviewed later. In v2, our
   own stylesheet takes its place (decision 34).
9. **The input** (Q3): the browser decodes the picture (PNG, JPEG, GIF,
   WebP, BMP); its color-profile conversion is turned off, so the stored
   values are dithered, as in the CLI. Transparent parts are put onto
   white; a configurable color, or one from the page's theme, may come
   later (decision 27: a color of the user's choice).
10. **No size limit and no warning in v1** (Q4): the progress indicator
    shows how long it takes. An estimate of the total time after the
    first rows comes later (v2).
11. **Cancelling ends the worker** (Q5): the worker runs a plain loop over
    the rows with the library's stepper and reports progress; cancelling
    ends it, and a new run starts a new worker. No coroutines.
12. **Names in a table of the web package** (Q6): decide after v1, with
    two clients side by side, whether the library should offer named
    presets. The web UI shows labels, not CLI names, and may one day show
    them translated: i18n isn't planned, but all the UI's texts stay in
    one module, so it stays possible.
13. **One branch, one merge** (Q7, 2026-10-19, the user's model): the web
    UI is developed on `web-ui` through its versions, until it's ready to
    present to users: functional, styled and hosted. Then it goes into
    `master` by one pull request, and the branch is deleted; a later
    stage would get a new branch from `master`. The versions are
    milestones on the branch, not merges. No short-lived branches for
    now; if one is needed, it merges back into its branch by pull
    request and is deleted. Since no branch carries on after its merge,
    squash merges cause no conflicts. Changes on `master` meanwhile come
    into the branch by a rebase or a merge of `master`. Changed
    2026-11-01 (the user's proposal): the merge comes before the hosting.
    With no users and no earlier version to break, the page is published
    from `master` after the merge, then checked on phones and in Safari
    and Chrome, with fixes on `master` (decision 26).
14. **Testing** (Q8): thin components; the logic (settings to library
    calls, valid combinations, the state's changes on each action) in
    pure functions with specs, run in Node like the other suites; a
    short manual checklist for the rest (`README.md`, "Checking a change
    by hand", since phase 5). Headless-browser tests are a later
    decision.
15. **The split slider is our own** (Q9): two canvases stacked in one
    box, the top one cut at the slider's position with CSS; in v1 a
    plain range input sets the position. A handle dragged on the picture,
    or components from Web Awesome, belong to v2's design review: there,
    a handle of our own, dragged on the picture (decision 31), and no
    component library (decision 34).
16. **Dithering starts by itself** (Q10, the user's design): after a
    picture is loaded, every setting starts at a "none" value, labelled
    as such, and the page shows the original. The first change of a
    setting starts dithering with the settings as they are, and every
    later change cancels the run and starts a new one; no "Dither"
    button. One rule follows (Claude's addition, for phase 3): when a
    method is chosen while the colors are still "none", the colors take
    the CLI's defaults: a gray threshold at 128, or 2 levels when a Bayer
    map is chosen (the CLI's `--bayer` alone), so there's something to
    dither with. "No Bayer map" and "gray first" aren't methods: with no
    colors, they leave the original. While a run goes, the original is
    shown; the result replaces it when it's done. Changed in v2: a new
    run keeps the previous result until the new one is ready (decision
    30, B), and on a phone a run starts when the settings close
    (decision 29).
17. **Browsers** (Q11): current desktop versions of Chrome, Firefox,
    Safari and Edge; phones on a best-effort basis.
18. **A `CLAUDE.md` in `web/`** (Q12, 2026-10-19): Claude Code reads a
    subdirectory's `CLAUDE.md` when it works on files there, not in every
    session, so the web package's gotchas and architecture go there,
    created with phase 0's facts; the root `CLAUDE.md` gets a short entry
    for the package with a pointer, in phase 1. Decisions that change
    the library (named presets, say) still go to the root.
19. **A self-contained static site** (2026-10-20): everything the page
    loads comes from our own build, served from one origin; no CDN. Our
    code (the library, Halogen, the app) is bundled by esbuild into the
    two scripts, which keep only the code used; third-party JavaScript
    (anime.js later, say) is imported from npm and bundled the same way;
    stylesheets and fonts are copied from their npm packages at build
    time, Pico CSS first. Why: a worker's script must come from the
    page's own origin anyway; browsers keep a separate HTTP cache per site
    since 2020–21 (Chrome 86, Firefox 85, Safari earlier), so a public
    CDN's copy is no longer shared between sites; a CDN sees every
    visitor's IP address, personal data in the EU; no outage or changed
    file elsewhere, exact versions from the lockfile, and it works
    offline locally. The cost, serving the bytes ourselves, is small:
    Pico is 11.7 KB gzipped, and the bundles are measured in phase 1.

Decisions for v2 (2026-10-22, from v2's questions Q1 to Q7):

20. **The merge after v2** (v2's Q1): with v2 the web UI is functional
    and styled, so `web-ui` goes into `master` by one pull request at the
    end of v2, and is hosted from there (decision 13's order since
    2026-11-01). v3 starts on a new branch from `master`, after
    dithering in linear light (see "Versions").
21. **Machine screens** (v2's Q2): both machines, the ZX Spectrum with its
    palettes full, normal and bright, and the C64's hires mode, with
    ordered dithering inside the cells, the kernels and gray first, as in
    the CLI. The result is a PNG; for a picture of the screen's size
    (256×192, 320×200) the machine's files too: `.scr` and `.tap`,
    `.prg` and `.art`. A machine with no method gives flat cells: a hint
    names the recommended method (ordered dithering, 8×8; 2×2 since
    2026-11-03, see decision 31's hint), and nothing is chosen by itself
    (decision 16). The tape's name follows the CLI's
    rule (the name without its extension, printable ASCII only, the
    first 10 characters), applied to the picture's name, since the
    download's is generated; `puregrain` when nothing printable is left.
    Progress comes after each band of cells, counted in the rows each
    band brings: no cell height is needed, and the last, partial band of
    a poster counts right.
22. **Fit to the screen** (v2's Q3): besides the CLI's rule (a PNG of any
    size, the machine's files only at the screen's size), the page
    offers to fit a picture to the machine's screen. Photos are far
    bigger than the screen: cropping alone would keep 0.4% of a
    12-megapixel photo. Settled for phase 2 (2026-10-25, with the user):
    - **Only with a machine as the target:** only a machine has a screen.
    - **One rule for every size:** scaled down, never up, so that it
      covers the screen as far as it can; centered; cropped where it
      overflows; the background color (decision 27) where it doesn't
      reach. A 6000 × 4000 photo becomes 288 × 192 and loses 16 columns
      on each side; a 100 × 80 icon stays as it is, the background around
      it. Enlarging isn't planned: no use case (the user).
    - **A checkbox in the size note,** off by default: unchecked, the
      picture is dithered as a poster, as by the CLI. Checked, the note
      says what was done (the user's idea).
    - **Our own scaling, not the browser's:** area averaging. Measured in
      Firefox (v2's phase 2): `drawImage` aliases badly at every
      smoothing quality, while the decoder's own high-quality resize is
      clean, but each browser has its own filter, and the CLI couldn't
      reproduce it. Ours is the same everywhere, and the CLI can get it
      with `--fit`; a sharper filter of our own could follow if needed.
    - **Download names** get `fit` when the picture is fitted.
23. **The time estimate** (v2's Q4, the user's design): time so far ÷
    rows done × rows left, from all the rows so far, updated with each
    progress message. Shown once the predicted total is over 10 s, the
    limit of attention in Jakob Nielsen's response-time limits
    (*Usability Engineering*, 1993): beyond it, users turn to other things
    and want to know when the computer expects to be done. Once shown, it
    stays until the end. As "about 40 s left" or "about 2 min 30 s left";
    the progress bar stays for every run. Rounded (phase 3): under a
    minute to the nearest 5 s, up to 10 minutes to the nearest 10 s,
    beyond to the nearest minute; "a few seconds left" at the end. The
    page's clock, from posting the job; checked in Firefox to within 20%
    of the time actually left.
24. **The design process** (v2's Q5, the user's): the logo first, in its
    own phase, since it can set the design's direction; then the screen's
    areas in text, sketches (as text, as HTML mockups, the user's as
    images), the components, and then the technical choices. Responsive,
    accessible (keyboard, labels, contrast), light and dark: today's
    standard. With a machine there are several downloads: a format menu
    next to the download button (the user's idea), settled in the design.
    Done in phase 5: decisions 29 to 34.
25. **A browser smoke test in v2** (v2's Q6): `npm run check:web`
    automates the checklist's exact parts: the CLI's pixels, the split,
    the downloads. Settled in phase 7 (2026-11-01): **Playwright**, as
    it covers the engines of all four target browsers (Chromium,
    Firefox, WebKit), where our own Marionette client has Firefox only
    and Puppeteer Chrome and Firefox. **Only the browsers run in a
    container**, Playwright's Docker image (the user's idea, a container;
    only the browsers, decided with the user): Playwright builds Firefox
    and WebKit for each Ubuntu version, so on the host this machine
    (22.04) and GitHub's runner (24.04) would test different builds; in
    one image they're the same, nothing for the browsers is installed on
    the host, and Docker was here already. The whole check in the
    container was weighed and left: its isolation is what CI already
    gives, a fresh machine on every run; locally it would rebuild from
    scratch each time, under the image's Node 24, neither this machine's
    nor CI's. `npm run check` runs it last, so it keeps running what CI
    runs, and needs Docker. CI runs it too; for `web-ui`, first on the
    delivery pull request, since CI runs on pushes to `master` and on
    pull requests only (the user's choice, 2026-11-01: no CI trigger for
    `web-ui`, and no early draft pull request). Details and gotchas:
    `web/CLAUDE.md`, "Checking in a real browser".
26. **Hosting on GitHub Pages** (v2's Q7): from `master` after the merge,
    built and deployed by a GitHub Actions workflow, at
    `https://roman-mkh.github.io/puregrain/`. **No visitor statistics**
    (the user's decision): Pages has none for a site (the repository's
    traffic page counts its pages on github.com), and an analytics script
    would break decision 19 and the README's privacy promise. Turning
    Pages on is the user's, since it publishes. Settled in phase 7
    (2026-11-01): a third job in `ci.yml` publishes from `master` only,
    once every check has passed, the very bundle `check:web` has just
    tested (an artifact of the checks' job), so a broken `master` can't
    replace a working page. No preview from `web-ui`: CI doesn't run
    there (decision 25), so a preview would publish unchecked bundles or
    need a trigger of its own; the checks on devices come after the
    merge, on the live page (decision 13). Checked before writing it: the
    page works under `/puregrain/`, all its paths being relative (served
    so to Chromium: every file found, no error, a download with the
    CLI's pixels).
27. **A background color for transparent parts** (2026-10-25, the user's
    proposal): one rule for both clients, transparent parts put onto a
    background color, white by default. The page offers a color picker
    (`<input type="color">`) for a picture with transparency; the CLI gets
    `--background RRGGBB`, a hex value as in CSS. The flattening is our
    own code, not the browser's compositing: color × alpha + background ×
    (1 − alpha), per channel, rounded; one formula for both clients,
    tested. For it the page needs the picture's exact RGBA, while a 2D
    canvas keeps colors premultiplied by alpha, which rounds
    semi-transparent ones. Settled for phase 2 (2026-10-25): the page
    reads a picture with transparency through WebGL, as a texture that
    isn't premultiplied, read back: exact in Firefox, where the 2D canvas
    was off by up to 254 at low alpha, our formula on its values by 1 in
    a third of the flattened values, and the browser's own compositing
    by 1 or 2 in about half of them. Without WebGL, the page falls back
    to the canvas values. The background is whatever lies behind the
    picture: under its transparent parts, and around a fitted picture
    that doesn't fill the screen (decision 22), so the color picker shows
    whenever the background shows. The page says so next to it (the
    user's idea). Download names get `bg-RRGGBB` when the background
    shows and isn't white. The page's part comes in phase 2, its formula
    a pure function of the web package; the library's helper and the
    CLI's flag come on `master` before v3 (flattening in the chosen
    gamma's light, as the page does since v2.3: linear light's decision
    6 in the root `CLAUDE.md`), and the page then takes
    the library's helper, as planned for `luma`. Until then the clients
    differ on a picture with transparency: the CLI dithers the colors
    stored under transparent parts. Done in v2.14 (2026-12-09): the
    library's `Puregrain.Preprocess`, the CLI's `--background` and
    `--fit`, the page on the library's rules.
28. **The logo** (2026-10-25 and 26, phase 4, the user's choices from
    five rounds of candidates): made by puregrain itself, in `logo/` at
    the repository's root, with its own README.
    - **The shapes:** the mark, "Pg" in a pixel font, the capital P at the
      top left and the g at the bottom right sharing a corner (the bottom
      bar of the P's head runs into the g's top bar); the wordmark,
      "puregrain" in a 5 × 9 pixel font; the lockup, the mark beside the
      wordmark; and the swash, the P's stem sweeping into the g's tail, an
      extra for special and fun uses (the user's "anniversary addition").
      A dithered sphere and a grain were tried first: in color they looked
      like a basketball and a baseball (the user).
    - **Two equal color sets:** the ZX Spectrum's red to green with the
      4 × 4 Bayer map, and the C64's orange to blue with the 8 × 8 one. A
      gray gradient dithered by the CLI to two levels gives the dots: the
      dark ones take the first color, the light ones the second. First
      called primary and secondary, made equal on 2026-10-26 (the user's
      proposal): chosen by what fits the colors and style around them,
      with a recommendation, not a rule, from the colors' contrast: on
      dark backgrounds the ZX set, since the outline disappears there and
      the C64's blue fades (1.92 on GitHub's dark page, the ZX green 9.75;
      the table is in `logo/README.md`). The web icons and the social
      preview, which must work on any background, use the ZX set.
    - **A black outline around everything,** the holes included, so the
      logo stands on white, dark and transparent backgrounds (round 4;
      round 5's outline around the outside only was the alternative).
    - **The files:** SVG (a rectangle per run of a color: Firefox draws
      each exactly as its PNG, at 1 and 4 times), PNG at 1 and 4 times.
      For the web, in the ZX set: `favicon.ico` with 16, 32 and 48
      pixels (at 16 the strokes are 1 pixel wide and the gradient turned
      into noise, so the P and the g are flat red and green), `icon.svg`
      (the 16), a 180 × 180 `apple-touch-icon.png`, and the 1280 × 640
      `social-preview.png`, GitHub's link preview, which the user uploads
      in the repository's settings once the logo is on `master`. The page
      links the icons as Evil Martians' "How to Favicon" recommends;
      every target browser's tab takes the SVG (Safari since 26), so the
      ICO serves older browsers and tools.
    - **Its own terms, not MIT** (`logo/LICENSE.md`, the user's wish): the
      logo may be used unchanged to refer to puregrain, to show that a
      product uses it ("powered by puregrain"), and in copies of the
      repository used to work on it; not as the logo of a modified
      version, of a fork published as its own project, or of anything
      else. MIT would allow exactly those uses. The terms cover the whole
      folder, the script included, since it holds the design; the name
      stays out of them (the registries keep it unique). The root
      `LICENSE` stays plain MIT, so GitHub still shows "MIT" (it reads
      only the root); the README's License section names the exception.
    - **`npm run logo`** makes it again: the script gives every setting of
      the CLI, so a change of the defaults can't change the logo (it
      will pass `--gamma off` once the CLI has the option), and it writes
      a file only when its pixels changed.
    - **In the root README** (phase 7, 2026-11-01, the user's choice):
      the ZX lockup as the README's heading, an SVG at twice its size,
      one picture for GitHub's light and dark pages and for Pursuit's
      light one, as the logo's README advises where one picture has to
      fit every background. Pursuit shows it: it rewrites a relative
      image path to `raw.githubusercontent.com` at the release's tag,
      which serves SVG as an image (checked). A `<picture>` with the C64
      set in light mode may be tried later from `master`; Pursuit would
      keep only its `<img>`, and whether GitHub takes relative paths in
      its `srcset` can only be seen once it's there.

Decisions of the design review (v2's phase 5, 2026-10-29 to 31): the
user's design (sketches and a concept) and Claude's (a concept and an
HTML mockup) were made separately, then compared goal by goal. Both stay
outside the repository (`samples/design-ram/`, `samples/design-claude/`);
these decisions are phase 6's reference (the user).

29. **The layout** (2026-10-30):
    - **Desktop:** the settings in a column left of the picture. A tab
      with a chevron on the column's right edge hides it («) and brings
      it back (»), so that the picture can take the whole width: for a
      large picture now, for side by side in v3. The tab doesn't look
      like the split handle; the column slides, except for those who
      turn animations off in their system.
    - **The header, in one line:** the lockup, the page's name after it,
      and a tagline; Help, Source and the light/dark switch on the
      right. The page is **puregrain lab**, the library stays puregrain
      (the user's choice: a place to try settings and compare results;
      "studio" would promise a full editor; and a photo lab is where
      grain is developed). The tagline puts the library and privacy at
      the top: "The puregrain library, at work in your browser: your
      pictures are never uploaded."; on phones, shorter: "Runs in your
      browser: nothing is uploaded." No second logo box: the logo stays
      modest.
    - **The empty picture area** holds the description (how to start)
      and the privacy promises: nothing uploaded, no ads, no
      registration, no tracking, free.
    - **One bar under the picture:** the zoom on the left; the run's
      state in the middle (the hint before dithering, the progress with
      the time left and Cancel, "Cancelled", an error); the actions on
      the right. The notes on settings stay in the column, next to their
      settings.
    - **The gallery** (v3) gets a strip under the bar.
    - **The footer:** the versions of the page and of the library
      ("puregrain lab v2.1, built on puregrain 0.2.0": the page's written
      in `Text.purs`, the library's read from `spago.yaml` at build
      time), the licenses (the code MIT, the logo its own terms),
      GitHub. Since 2026-11-03 (the user's design): the versions on the
      left, the links on the right, divided by thin lines within the
      footer's padding, drawn as borders so screen readers don't read
      them; on phones, where the links wrap, plain gaps instead. "Built
      on", not just "·", since two names alike read as a stutter to
      anyone who doesn't know that one is the page and the other the
      library.
    - **Phones:** the same column, hidden at first and opened over the
      picture by a settings button. An Apply button at its bottom closes
      it and starts the run; closing it any other way applies too.
      Unlike decision 16's start at each change, on purpose: on a phone
      the column covers the picture.
30. **The flow and the states** (2026-10-30):

    | State | Picture area | Bar under the picture | Settings column |
    |---|---|---|---|
    | Empty | drop zone, description, privacy promises | hidden | disabled; on phones no settings button |
    | Loading a file | the drop zone says "Loading photo.jpg…" | hidden | disabled |
    | Not a picture | a message above the drop zone | hidden | disabled |
    | Loaded, all at "none" | the original | "The original is shown. Choose colors or a method to dither it."; zoom; Download disabled | enabled |
    | Running | the previous result, or the original (B) | progress, the time left (decision 23), Cancel; Download disabled | enabled: a change restarts the run |
    | Finished | the split: original left, result right, handle, labels | zoom; Download | enabled |
    | Cancelled | the original | "Cancelled; the original is shown." | enabled |
    | The run failed | the original | the error | enabled |

    - **A. Errors stay in place** until the next action, not as toasts,
      which can vanish before they're read; a toast at most for a brief
      confirmation, such as "Copied".
    - **B. No flicker:** a new run keeps the previous result until the
      new one is ready; the original shows for the first run and after
      Cancel, when no result matches the settings. The progress shows
      only for a run of over 1 s: below that, no feedback is needed
      (Jakob Nielsen's limits, as for decision 23). Changes decision
      16's last sentence.
    - **C. A file that isn't a picture** leaves the loaded picture and
      its settings as they were, and the bar says so ("notes.txt isn't a
      picture; the current one stays"); until v2 the picture gave way to
      the error. Also right for several originals one day (the user).
    - **D. A drop anywhere on the page** loads the picture, so the
      browser never opens the file in place of the page. What's shown,
      as soon as a file is dragged over the page: in the empty state the
      drop zone lights up; with a picture, an overlay "Drop to load the
      picture" covers the picture area (the user's targets).
    - **E. Phones:** the settings button appears once a picture is
      loaded, left of the light/dark switch: a sliders icon, "Settings"
      for screen readers; not ☰, which means navigation.
31. **The components** (2026-10-30 and 31):
    - **The settings, as numbered steps:** 1 Picture, 2 Target, 3
      Colors, 4 Method, and 5 Background when the background shows.
    - **Picture:** its name and size, and "Choose another…", which keeps
      the settings and dithers the new picture at once, as before.
    - **Target:** three cards, each with a line on what it means ("any
      size, the colors you choose"; "256 × 192, 2 colors per 8×8 cell";
      "320 × 200, 2 colors per 8×8 cell"); since v2.5 one menu that
      looks like the chosen card (decision 37).
    - **Colors:** a menu, the palettes grouped; with a machine, its
      palettes. The levels with − and + around their number; the
      threshold with a slider and a number, the slider starting a run
      when released, not at each step of a drag.
    - **Error diffusion:** a menu.
    - **Bayer map:** five segments, None, 2×2, 4×4, 8×8, 16×16; when it
      can't apply, disabled, with the note beside it saying why.
    - **Gray first:** a toggle switch, a native checkbox marked as a
      switch for screen readers: by the usual convention a switch takes
      effect at once, as every change on the page does (decision 16).
    - **The machine's hint** has "Use 8×8": one click, and still the
      user's choice (decision 16). Since 2026-11-03 "Use 2×2", the same
      for both machines: "Recommended: ordered dithering, 2×2, the look
      of the time; 4×4 for smoother tones." One button, not two, since
      choosing a machine is mostly about its look (the user). Why 2×2
      and 4×4: the count of real loading screens in
      `docs/machine-screens/README.md`.
    - **Plain controls,** each with its label, and its notes beside it:
      the column and the phone's panel have the room. The user's idea of
      compact controls that grow when focused was dropped (the user): a
      native menu already shows its choices when opened, accessibly,
      while growing controls would need pop-ups of our own.
    - **Zoom:** four segments, 1× to 4×; 1× is the reset. A menu once
      there are more values (v3's magnifying, perhaps); the keys + and −
      (decision 33).
    - **The split handle** (decision 15): moved only by dragging it; a
      click on the picture doesn't move it, since on a touch screen
      dragging the picture scrolls it, and v3's pan needs that drag too.
      While it has focus, ← and → move it a column, with Shift ten, Home
      and End to the edges, like any slider, without scrolling the page.
      The knob stays in the visible part when the picture is taller than
      its area. "Original" and "Result" above the picture's corners, in
      the margin around it. Since 2026-11-03 (the user's idea; the user
      had clicked them once to see the whole original), a click or a tap
      on one shows the whole of it, as End and Home do on the handle:
      for the pointer only, with a tooltip and a pointer cursor; to the
      keyboard and to screen readers they stay plain text, since the
      handle does the same. Not a button, which would duplicate the
      handle's keys, and not a link, which would promise to go
      somewhere.
    - **Download** (decision 24's format menu, the user's idea): a
      button naming its format ("Download PNG"), with ▾ beside it when
      there are more: a machine's files, each with the name it's saved
      under, one that isn't possible disabled, with the reason. The
      button takes the format last chosen, falling back to PNG when that
      one isn't possible, its label always naming the format; the choice
      is kept, not the fallback, for the visit (keeping it for the next
      visit: later, if ever). With any screen, PNG only: no ▾.
    - **The command line** (Claude's idea): the settings as the CLI's
      command, with Copy, in the column. Postponed (2026-10-31, the
      user): it comes with the npm package, once `npx puregrain …` runs
      without the repository; until then the line couldn't be run as
      shown (see "Later ideas").
    - **Split or side by side, and "Start over":** v3 (see "Versions").
32. **The look** (2026-10-30 and 31):
    - **The themes,** as in Claude's design: dark with the ZX set of the
      logo and its green as the accent, light with the C64 set and its
      blue (the logo's own advice, from the colors' contrast). The logo
      stays modest; if it looks too big on the built page, its size
      changes then.
    - **The switch between them:** two states, light and dark, set from
      the system's setting at each load; the user's choice isn't kept, so
      the next load starts from the system's again. A third state,
      "Auto", would need explaining, and few would choose it.
    - **The rest as in Claude's mockup:** neutral grays, and the accent
      only on what's chosen or can be done (the selected card, until
      v2.5, or segment, the main button, the focus ring, the step
      numbers); the picture's area darker than the column in the dark
      theme, a warm light gray in the light one. The system's own font
      for reading, a monospace font for numbers, sizes and file names; no
      web font, and no pixel font for the headings: the logo is pixel
      enough. Retro in a few details: the logo, the square step numbers,
      the drop zone's frame and the progress bar's leading edge in
      2-pixel dithered dots, nearly square corners (3 px).
    - **"lab"** after the lockup in plain text, in the page's font and a
      muted color, so the logo stays as it is.
33. **Accessibility** (2026-10-31):
    - **Structure,** as in Claude's mockup: each step a group with its
      heading; every control labelled; the cards (until v2.5) and
      segments are radio buttons, the menus native selects, the target's
      described by its line (decision 37), the switch a checkbox marked
      as a switch; the pictures have text alternatives ("The original",
      "The result: 4 levels, Atkinson").
    - **The keyboard:** Tab goes in reading order (header, column,
      picture, bar, footer). Two skip links appear on the first Tab,
      "Skip to the settings" and "Skip to the picture" (WCAG's bypass
      blocks), in place of a key for the controls. The phone's panel
      takes the focus when it opens and gives it back to the settings
      button when it closes; Escape closes it, and the download menu.
    - **Shortcuts** (the user's idea): a single character only where its
      control has focus, since otherwise it gets in the way of screen
      readers and typing (WCAG 2.1.4); modifiers for the global ones.

      | Action | Key |
      |---|---|
      | Choose a picture | Ctrl+O (Cmd+O on a Mac) |
      | Download, in the button's format | Ctrl+S (Cmd+S) |
      | Cancel the run | Esc, when no menu or panel is open |
      | Zoom in, out | + and −, while the picture area has focus |
      | Move the split | ← → (with Shift ten), Home, End, on the handle |

      Ctrl+O and Ctrl+S are taken over from the browser, as web editors
      do (checked in Firefox; Chrome and Safari on the manual
      checklist). No key to hide the column, and none for a step: Ctrl+2
      for Target was considered, but Ctrl or Cmd with a digit switches
      the browser's tabs.
    - **Contrast and focus:** text at least 4.5:1; the outlines of
      controls at least 3:1 against their background (WCAG AA; Claude's
      mockup had 1.4:1; about `#5d6677` in the dark theme, `#92958f` in
      the light); the 2-pixel focus ring in the accent, never removed.
    - **Screen readers** hear the run's milestones (start, done, Cancel,
      errors), not each step of the progress; errors at once.
    - **No motion** (the column's slide, the switch's) for those who turn
      animations off; everything clicked or tapped at least 24 × 24
      pixels (WCAG 2.2), the handle's knob 32, 40 on phones.
34. **The technical choices** (2026-10-31; the facts, with their sources
    and checks, in `CLAUDE.md`, "Facts for v2's design"):
    - **Our own stylesheet instead of Pico** (decision 8): the mockup's
      design styles are 3.1 KB gzipped, Pico 11.6 KB, and its defaults
      would be overridden nearly everywhere. Pico leaves the
      dependencies and the build.
    - **CSS:** custom properties for the themes, media queries for the
      layout, `:has()` for the cards (since v2.5 for the target's
      menu's focus ring, and a disabled switch), `color-mix()`: all in
      the current Chrome, Edge, Firefox and Safari.
    - **The phone's panel is the column itself,** the rest of the page
      `inert` while it's open (checked), not `<dialog>`: one element
      serves both layouts. Our code handles Escape and the focus;
      opening it adds a step to the browser's history, so the back
      gesture closes it instead of leaving the page.
    - **The download menu:** a button that shows a list of buttons (the
      disclosure pattern), not the ARIA menu pattern, which promises
      arrow keys and type-ahead. Placed in its box, as in the mockup, not
      with anchor positioning (`position-anchor` in full only since
      Chrome 151, Firefox 151, Safari 27); Escape and a click outside
      close it.
    - **The split handle:** pointer events with capture (mouse, pen,
      touch); touch dragging taken over only on the handle, so the
      picture still scrolls by touch; the knob `position: sticky`
      (checked); the slider's keys.
    - **The drag overlay:** counting the drag events that enter and leave
      elements (they fire for each child), shown only while files are
      dragged; the counting a pure function with a spec.
    - **The theme:** the system's setting read at each load, a theme
      attribute on the page, `color-scheme` so the browser's own controls
      follow; the logo as the 1× PNGs with sharp pixels (2.9 and 4.6 KB,
      against 33 KB SVGs), CSS showing the theme's set, copied from
      `logo/` by the build, like the icons.
    - **Icons:** small inline SVGs (sliders, sun and moon, chevrons, the
      knob's arrows), not characters such as ☾ ☼ ◐, which render
      differently from system to system, as emoji on some.
    - **Copy,** for the command line, once it comes (decision 31): the
      browser's clipboard, which needs HTTPS or localhost: Pages and the
      dev server are.
    - **Halogen stays** (the user asked): its cost is paid once, about 19
      KB gzipped of the page's 34; the heavy work runs in the worker, and
      the page's updates are small; it keeps one language with the
      library, typed state, and the rules as pure functions tested in
      Node, and makes the page the library's second client. In phase 6,
      `App.purs` gets its rendering split into modules (header, column,
      picture area, bar), one component unless a part needs its own
      state.
35. **The sample picture** (2026-11-21, v2.4; the user's idea and
    choices): a picture to try the lab on without one of your own.
    - **Which:** a photo-like picture, not the test composite, which
      shows the methods but not a picture anyone would dither: a scarlet
      macaw and a toucan before a blurred rainforest, with what shows
      dithering at its best and worst (a smooth background, saturated
      colors, the darkest and lightest tones, fine detail). Generated by
      Lumo (Proton), MIT like the repository; its origin, the prompt and
      the crop in `pictures/README.md`, shared with the CLI's docs. A
      PNG, since browsers may decode a JPEG to different pixels.
    - **Where:** only before the first picture: "Or try the sample
      picture." on a line of its own after the formats, which stay with
      the chooser they describe, as a quieter second way in; and in step
      1's hint, "Or drop one anywhere on this page, or try the sample
      picture." The link in the hint's size, 12.5 px (11 px was
      considered: the page's smallest text, hard to read on phones), and
      in its gray, underlined, as the footer's links: in the accent
      color it looked like a main action (the user). A button that looks
      like a link, as "Use 2×2", since it acts on the page.
    - **Shipped with the page,** copied by the build next to it and
      fetched only on a click, not read from GitHub: the page loads
      nothing from other sites (its promise), works from the local
      server without a network and in `check:web`'s container, and a
      published lab's sample can't change under it.
    - **Loaded as a chosen file,** named `macaw-and-toucan.png`, so the
      downloads are named after it; if it can't be fetched, the empty
      page says so until the next action.

36. **Serpentine scanning** (2026-11-23, v2.5; the user's choices): the
    CLI's `--serpentine`, the library's `withScan serpentine`
    (`docs/error-diffusion.md`, "Serpentine scanning").
    - **A switch under the kernel's menu,** the setting it modifies, not
      at the step's end with "gray first": "Serpentine: every other row
      right to left", the word that the result's name ("4 levels,
      Atkinson, serpentine"), the download's (`-serpentine` after the
      kernel) and the CLI's option share.
    - **On only where it acts** (`Settings.serpentineAllowed`): with a
      kernel, and colors to dither with; disabled otherwise, dimmed as
      the Bayer map's segments are, without a note (it sits under the
      kernel's None). The user extended the rule from "a kernel" to "and
      colors": with the colors at "none" nothing is dithered.
    - **It turns off** when the kernel or the colors go back to "none",
      as a Bayer map does when new colors don't allow it, and doesn't
      come back by itself (the user's choice over keeping it, inactive):
      the settings never hold a choice that isn't in effect, and the
      worker rejects one (`fromMessage`).

37. **The target as one menu that looks like its card** (2026-11-23,
    v2.5; the user's idea, checked by the user on Claude's mockup before
    it was built): decision 31's three cards became one menu the size of
    a card, showing the chosen target's name and line, with ▾.
    - **Why:** the cards took about 171 pixels of the column, the menu
      takes about 53 (from `app.css`'s sizes), and the column, about 960
      pixels tall with a machine and the sample picture, scrolled on
      most laptops; each new target (the C64's multicolor mode, TODO.md)
      would have added a card of about 60 pixels, where a menu adds a
      line; and the colors and the error diffusion were menus already.
    - **The browser's own select** (Claude's condition, which the user
      accepted), invisible over the face (`Controls.cardMenu`): the
      clicks, the keys, the focus and a phone's picker stay the
      browser's, as decision 31 wanted of the settings' controls. Not a
      list of our own showing the cards: it would have needed its own
      keys, Escape, clicks outside and phones, and checking all of that
      again, for three entries. Screen readers hear the select, named
      "Target" and described by the chosen target's line; the face is
      hidden from them. The face is plain, with the controls' outline,
      not tinted as the chosen card was (the mockup's other option): the
      accent under the pointer, as on the buttons, and the focus ring
      around the whole face.
    - **What it costs, accepted:** with a picture loaded, the machines
      are no longer in sight at a glance (the empty page still names
      their files), and someone after a machine's look may stop at the
      colors menu's palette of the same name; and the open list shows
      the names only, since the browser draws it, the line coming with
      the choice.
    - **Checked** (`check:web`): disabled before a picture, the focus on
      it after the first, and its face and the select's description
      following each choice, in all three engines; the target is now
      chosen with `selectOption`, and the menus are found by their
      names.

38. **Weights by tone** (2026-11-28, v2.7; the user's choices; the
    library's design in `docs/weights-by-tone/` and CLAUDE.md, "Weights by
    tone"; the spec in git history: `git show
    1642784:docs/ostromoukhov-spec.md`).
    - **A group of its own in the kernel's menu, "Weights by tone"**,
      after "Like Floyd-Steinberg" and "Like Jarvis-Judice-Ninke", with
      "Ostromoukhov" (the user's idea, as "dynamic kernel"; the name over
      "Variable weights", which doesn't say what they vary with). Zhou–Fang
      is to join it as "Zhou-Fang".
    - **The serpentine switch on and disabled** while Ostromoukhov is
      chosen (the user's choice over off and disabled): the method always
      scans serpentine, so the switch shows what happens and can't change
      it (`Settings.serpentineFixed`); the result's name and the
      download's say "serpentine" (`scansSerpentine`), as the CLI's
      report line does. The setting keeps the user's own choice, which
      comes back with another kernel; the worker's message carries it,
      and the library forces the scan anyway.
    - **v2.7** (the user's choice over v3, which stays the styled UI's).
    - **Checked:** `RunSpec` against the CLI's path for 6 settings with
      Ostromoukhov and 3 machine settings (its tone in the cells the share
      along their two colors); `SettingsSpec` for the switch's rule;
      `check:web` for a run, the download's name and the switch, in three
      engines. Two deliberate breakages caught: Ostromoukhov mapped to
      Floyd–Steinberg (`RunSpec`, `DitherSpec`), the switch showing the
      stored choice (`check:web`).

39. **Zhou–Fang** (2026-11-29, v2.8; the user's choices).
    - **"Zhou-Fang", second in "Weights by tone"**, after Ostromoukhov;
      the serpentine switch on and disabled with it, as with Ostromoukhov
      (`serpentineFixed`).
    - **Never with a Bayer map,** as the CLI rejects `--bayer` with
      `--kernel zhou-fang` (P7 in the spec, `git show 1642784:docs/ostromoukhov-spec.md`, kept by the
      user on 2026-11-29): Zhou–Fang raises the threshold by noise, and a
      map would replace that threshold, so the pair would be Zhou–Fang's
      weights without its noise under Zhou–Fang's name. A palette, where
      the noise has no threshold to raise either, stays allowed: there the
      user asked for no other threshold, and the weights act (the docs say
      so). The lab keeps the two apart as it keeps a Bayer map from a
      palette: choosing Zhou–Fang turns a map off (`fitBayer`), the map's
      segments are disabled while it's chosen (`bayerAllowed` now takes the
      settings; the colors' part is `bayerTakesColors`), a note says why
      and points to Ostromoukhov for ordered dithering with weights by
      tone, and the worker rejects such a message.
    - **v2.8** (the user's choice over folding it into v2.7, unreleased
      too).
    - **Checked:** `RunSpec` against the CLI's path for 6 settings with
      Zhou–Fang (a palette, a threshold of 100 and gray first among them)
      and 3 machine settings; `SettingsSpec` for the Bayer rule and the
      worker's message; `check:web` for a run after a Bayer map was chosen,
      the download's name, the map off and disabled with its note, and the
      serpentine switch, in three engines. Five deliberate breakages caught
      by the lab's suite (Zhou–Fang keeping the map, the map allowed with
      it, its scan not fixed, the worker taking the pair, Zhou–Fang mapped
      to Ostromoukhov).

40. **The command line, with Copy** (2026-12-03/04, v2.11; designed with
    the user from mockups in the real page, the user's own sketches
    included; decision 31's postponed "command line" item).
    - **Where:** a `>_` button, icon only, left of the download (which
      stays the bar's main action at its end), its tooltip "Command line:
      the same result with puregrain's command-line tool"; it opens a box
      above the bar like the list of formats, its right edge at the bar's
      end and a point under the button (placed by measuring). Not on
      phones: no terminal there (the user). Rejected: a step in the
      column (it describes the result, not settings being changed), the
      bar turning into the line (the user's sketch B: it hid the zoom and
      the progress).
    - **The line:** `npx puregrain@VERSION picture output options`, pinned
      to the library version the page runs (its major and minor since
      v2.14, `@0.7`: a patch never changes output or options,
      CONTRIBUTING.md), with every setting written
      out, the CLI's defaults included (the user's request, so a change of
      defaults can't change it; only `--serpentine`, `--gray` and
      `--bayer N` are absent when off, having no value for off). The
      picture's name and the download's; names quoted only when needed,
      and refused when no quoting carries through bash, PowerShell and cmd
      alike (`" $ ` \ ! %`); a name starting with `-` gets `./`. The
      line breaks only between whole options (an option with its value).
      Until v2.14 no line, but the reason, for a fitted picture or one with
      transparent parts (the CLI had no `--fit` or `--background`); since
      v2.14 the line has `--fit` for a fitted picture, and `--background
      RRGGBB` only where the background shows and isn't white (the CLI's
      default), as the download's name has `bg-`.
    - **The format:** the line follows the download button's format, named
      in the box's heading as a word of the sentence, "The same PNG▾ on
      the command line:" (the user's design, after segments looked
      bulky): a native select in the sentence's font, ▾ in the accent,
      plain text where only PNG is possible. Choosing there changes the
      line and the button, without downloading; the ▾ list keeps
      downloading (rejected: the list changing behaviour while the box is
      open).
    - **A tape** is written as `<picture>.tap`: the CLI names the tape
      after its file, the page after the picture, so this keeps the tape's
      name and bytes the download's (the user's choice of three; a
      `--tape-name` option is a later idea, TODO.md). A note under the
      line says so. Since v2.14 the line writes the download's own name
      and `--tape-name` with the page's name, and the note is gone.
    - **Copy:** a copy icon at the heading's end, "Copy the command";
      a toast pointing to it, "Copied" with ✓ in the accent, or "Couldn't
      copy: it's selected, press Ctrl+C" with ✕ in the warning color (the
      theme's, the user's "red"), the line then selected; icons of our own,
      not emoji. The box stays open after a copy (the user). Opening it
      puts the focus on Copy (Enter copies); Ctrl+C copies while it's open
      and nothing else is selected; Esc and a click outside close it.
    - **Checked:** `CommandSpec` (the line for each kind of setting, the
      tape, the reasons, the quoting); `check:web` in three engines: for
      every setting run and every machine format, the line run with the
      CLI writes the downloaded file (a PNG's pixels, a machine's file byte
      for byte); TAP chosen in the box on a picture named `zx.png`
      (nothing downloaded, the button's format, the note, the tape the
      download's, which the download's own name would break); the focus,
      Copy and Ctrl+C with their toasts, Esc; the reasons for a fitted and
      a transparent picture; no button at a phone's width.

41. **The screen's background** (2026-12-06/07, v2.13; designed with the
    user from mockups in the real page, four designs and their variants).
    - **Where:** in step 3, under the colors' menu, labelled "Screen
      background" (step 5, "Background", is the color under transparent
      parts and around a fitted picture, another thing), with a note:
      "Every cell may use it, besides 3 colors of its own; a picture's
      files show it as the border too." Only for a screen that has one
      (`Settings.screenBackgroundsOf`, the CLI's `backgroundNames`).
    - **The control** (the user's choice of four mocked designs: the 16
      swatches always open; a native select with a swatch beside it; a
      customizable `<select>`, `appearance: base-select`, which Firefox
      157 lacks; this one): a button like the menus, with the chosen
      color's swatch and name and ▾, that shows the 16 as swatches in a
      box over the page, eight to a row the column's width on a desktop.
      On a phone, four to a row of 48 × 48 pixels (a finger's size, as
      decision 33 asks), in a box only as wide as the grid at the
      button's right, under its ▾ (the user's choice over a box the
      panel's width, whose right half was empty, and over a grid opening
      in the flow, pushing the controls down). A line under the swatches
      names the one under the pointer or the focus, ", chosen" after the
      chosen one: swatches alone carry no names. Rejected: the browser's
      color picker, which can't be limited to 16 colors (`<input
      type=color list>` only suggests them).
    - **Keys and focus:** the swatches are buttons, `aria-pressed` on the
      chosen one, each named by its color, one in the Tab order (the
      chosen); opening puts the focus there; the arrow keys move between
      them, by a row up and down, Home and End to the ends
      (`Keys.gridStep`), without choosing: native radio buttons would
      choose on every arrow and close the box. A click, Enter or Space
      chooses, closes and puts the focus back on the button; Escape (before
      the phone's panel) and a click outside close without choosing, as
      the list of formats (decision 34).
    - **The setting:** `Settings.screenBackground`, a color code, black (0)
      by default, as in the CLI; kept when the target changes and for the
      next picture, like the fit, and used only where the screen has a
      background. Its names are the CLI's (`dark-grey`), shown capitalized
      without hyphens ("Dark grey"); the swatches' colors are the library's
      `c64` preset, the very colors of the screen's mode (`DitherSpec`).
    - **Checked:** the specs (the setting's rules and message, the
      pipeline and the worker against the CLI's results and files on four
      backgrounds, the names, the command line, the keys; six mutations,
      each caught); `check:web` in three engines: the target's face, the
      multicolor screen on dark grey, its PNG, PRG and KOA the CLI's and
      the command lines giving them, and the picker: open on the chosen
      swatch, the arrows, Enter, Escape, a click outside, at a phone's
      width four to a row and Escape closing it before the panel.

## v1 in detail

- **Project:** a workspace package `puregrain-web` in `web/`, modules
  `Puregrain.Web.*`. Its dependencies (Halogen, the browser APIs) never
  reach the library. Scripts for a local build and a dev server.
- **Load:** file picker and drag and drop; decoding as in decision 9.
- **Settings:** as in decision 7.
- **Dithering:** in a Web Worker, so the page stays responsive, row by
  row with the library's stepper; progress after every few rows. A
  changed setting cancels the run and starts a new one (decisions 11,
  16).
- **View:** the original and the result in one box with a vertical split
  slider (decision 15), at whole-number zoom (1× to 4×) with sharp pixels: dither
  patterns blur or form moiré at any other scale. Both layers share the
  box, so they share zoom and scrolling. The original shows left of the
  split, the result right of it; the split moves by whole picture
  columns, starts in the middle for each picture and stays there across
  runs (phase 4).
- **Download:** the result as a PNG, named after the picture and the
  settings, with the CLI's names in the form's order:
  `photo-levels4-atkinson-bayer8.png` (Claude's addition, phase 4: a
  name per setting tells several downloads apart).
- **Tests:** as in decision 14.

## Phase 0 results of v1 (2026-10-20)

Everything v1 needs is available; the details, with their sources, are
in `web/CLAUDE.md`.

- **Packages:** our package set (81.4.0) has `halogen` 7.0.0, `web-html`,
  `web-file`, `web-uievents`, `web-workers`, `canvas`, `arraybuffer-types`,
  `aff` and `js-promise-aff`. A few lines of FFI fill the gaps:
  `createImageBitmap`, `toBlob`, an `ImageBitmap` as a canvas image.
- **Bundles:** two, made by `spago bundle --platform browser`, each a
  self-running script: the page's (`Puregrain.Web.Main`) and the
  worker's (`Puregrain.Web.Worker`, loaded as a classic worker). It needs
  esbuild as a dev dependency; its install script can be denied.
- **Serving:** a worker can't start from a page opened as a file, so
  even locally the page needs an HTTP server; esbuild serves a folder.
- **Browsers:** every API and CSS feature v1 uses works in current
  Chrome, Edge, Firefox and Safari: decoding without color conversion,
  workers and `terminate`, the canvas's pixel access, `toBlob`, drag and
  drop, the download link, `image-rendering: pixelated`, `clip-path`.
- **Pico CSS** 2.1.1 (MIT, no install script), copied into the build:
  11.7 KB gzipped.

### The data flow (design)

1. **Load:** the file (picked or dropped) is decoded with
   `createImageBitmap(file, { colorSpaceConversion: "none" })`, drawn onto
   a canvas filled white (decision 9), and read back with
   `getImageData`: the original's pixels, also shown on the page.
2. **Run:** on a change (decision 16), the page ends the running worker,
   if any, starts a new one, and sends it the settings as plain data, the
   size, and a copy of the pixels (transferred, not copied again).
3. **Worker:** turns the settings into library values (the same pure
   module the page uses to check them, as the CLI's `Pipeline`), dithers
   the rows one by one with the stepper (`initDithering`, `ditherRow`),
   writes each into the result's pixels, and reports progress every few
   rows; at the end it sends the result's pixels back (transferred).
4. **Show:** the page puts the result onto its canvas, under the split
   slider, and enables the PNG download (`toBlob`).
5. **Cancel:** the page ends the worker (decision 11).

The gray processing (an all-neutral picture, or gray asked for) needs the
CLI's `isNeutral` and `luma`, which live in the CLI's `Pipeline`: like
the names (decision 12), copied into the web package first, and a
candidate for the library after v1.

## Phase 0 results of v2 (2026-10-22)

Everything v2's phase 1 needs is in the library and the CLI already; the
package facts are in `web/CLAUDE.md`.

### The machine path in the worker

- **No library change.** The CLI dithers a machine's screen in memory
  (`ditherCells`); `ditherBands` gives the same bands lazily (the
  library pins the two equal), with all its work inside `defer`: a
  band's rows are read and dithered only when the band is forced. So the
  worker can report progress between bands with today's API.
- **Rows read as needed:** the input is a lazy list made with `unfoldr`,
  whose step runs only when its cell is forced; a pure function reads a
  row from the job's pixels, which nothing writes during the run. So a
  poster of any size holds about one band at a time: as RGB records, a
  6000 × 4000 picture would be 24 million objects.
- **The loop:** force the next band, write its rows into the result's
  pixels, keep its cells, report the rows done, counted from the band
  (decision 21). At the end, for a picture of the screen's size, the
  file writers get `{ cells, image }`, the image read back from the
  result's pixels (a screen is only 49,152 or 64,000 pixels).
- **Gray and color:** as in the CLI, "gray first" turns the picture gray
  before anything else, and a machine's screen always runs on RGB.
- **Checked against the CLI** as in v1's phase 3: a spec compares the
  worker's band loop with the CLI's path (`ditherCells` on the whole
  picture) for each machine and rule; the browser check compares the
  downloaded files with the CLI's, byte for byte.

### The CLI's rules to mirror

- **Names:** `zx-spectrum`, with the palettes `full` (the default),
  `normal` and `bright` (`Zx.screen`, `Zx.normalScreen`,
  `Zx.brightScreen`); `c64-hires`, with only `full`
  (`C64.hiresScreen`).
- **Inside the cells:** `nearestInCell`, or `orderedInCell (bayer n)`
  with a Bayer map; any kernel. So the page offers a Bayer map with a
  machine too.
- **The size:** a PNG of any size, with a note naming the screen's size
  and the picture's; the files only at 256 × 192 or 320 × 200.
- **The tape's name:** the CLI's `tapeName`, on the picture's name (the
  name without its extension, codes 32 to 126 only, the first 10). The
  library takes an empty name too (10 spaces on the tape); `puregrain`
  instead is the page's choice (decision 21), and the CLI's too since
  0.7.0 (v2.14, with `--tape-name`).
- **Defaults:** the CLI's kernel is Floyd–Steinberg (none with
  `--bayer`); the page keeps none and shows the hint (decisions 16, 21).
- **Download names:** the colors' part is the machine's name, with its
  palette unless it's the full one: `photo-zx-spectrum-bright-bayer8.tap`,
  `photo-c64-hires-atkinson.prg`.

### Downloads made from bytes

- The writers give `Either String (Array Int)`. `web-file` makes a
  `Blob` only from strings, so a few lines of FFI make one from bytes,
  saved like the PNG (a link with `download`, its URL revoked later), as
  `application/octet-stream`.
- The worker makes the files, since it has the cells, and sends them with
  the result's pixels, transferred: `.scr` 6912 bytes, `.tap` 6980,
  `.prg` 14,145, `.art` 9009. The job carries the tape's name.

### The estimate's rule (decision 23)

- **The clock** is the page's: `Effect.Now.now` (package `now`, in our
  set; `web-html` has no `performance`), in milliseconds, from posting
  the job to each progress message.
- **A pure function, with a spec:** the time left, elapsed ÷ done ×
  (total − done), and whether to show it (a predicted total over 10 s;
  once shown, the page keeps showing it). Its text lives in `Text.purs`.
  Proposed rounding, to settle in phase 3: under a minute in steps of 5
  s ("about 45 s left"), up to 10 minutes as minutes and steps of 10 s
  ("about 2 min 30 s left"), beyond that in whole minutes.

## Open questions

None left for v2: the last, the logo in the root README, was settled in
phase 7 (decision 28).

## Later ideas

- The page's settings as the CLI's command, with Copy (decision 31),
  once the CLI is on npm and `npx puregrain …` runs without the
  repository (TODO.md, "npm package").
- The background's default from the page's theme, in dark mode
  (decision 27 has white).
- Translations of the UI's texts.
- Keeping transparency in the output, for icons and sprites: in TODO.md's
  future directions, since it concerns the library and the CLI too.
- **Pasting a picture** (the user's idea, 2026-11-04): an image copied
  anywhere, from a web page or another program, and pasted onto the
  page becomes the original, as a file chosen or dropped does. On a
  phone, which has no Ctrl+V, pasting needs something to tap.
- **A picture from its address** (the user's idea, 2026-11-04): a link
  to an image, given to the page, loads that image as the original; a
  link to something that isn't a picture, or not one the browser can
  read, gets a message, as such a file does. Pasting the link may be
  enough, so that one gesture covers both ideas: an image, or a link to
  one. To keep in mind: a page that runs only in the browser can read
  another site's picture only when that site allows it (CORS), and many
  sites don't; a server of our own in between would break the promise
  that nothing leaves the browser. A picture dragged from another page
  often brings only its link, the same case.
- **Fresh files after each deploy** (2026-11-05): the page loads
  `app.js`, `app.css` and the worker's script under the same names each
  time, and GitHub Pages lets a browser keep them for 10 minutes
  (`max-age=600`). So after a deploy a normal reload can still show the
  old script (v2.1's footer, after v2.2's deploy, until a hard reload),
  and a browser can combine a new `index.html` with an old script. A
  small fix in `web/build.mjs`: each address carries a fingerprint of
  the file's content (`app.js?v=3f2a1c`), in `index.html` and, for the
  worker, in the script that starts it.

## Phases of v1

0. **Verify and design, no code:** Halogen in our package set; `spago
   bundle` for the app and for the worker; how a worker loads the
   compiled code; the decoding options of decision 9 in each browser;
   the download.
   **Before phase 1:** the package set from 81.4.0 to 81.9.0 (2026-10-19;
   compiler 0.15.16, ours; small steps in 25 of our dependencies), as its
   own change on `master`, since it affects the library, the CLI and the
   examples: `npm run check:clean`, the CLI's outputs byte-identical, and
   a check that the workspace's own `puregrain` is used, not the set's
   0.2.0 of the same name. Then `web-ui` is rebased onto `master`.
1. **Setup:** the package (`web/spago.yaml`, `web/src/`, `web/static/`
   with `index.html`); an empty Halogen app and an echoing worker; esbuild
   and Pico CSS as dev dependencies (esbuild's install script denied);
   scripts to build into `web/dist/` (gitignored) and to serve it; the
   root `CLAUDE.md`'s entry; CI builds the package.
2. **Load and show:** picker and drag and drop, decoding, the picture at
   whole-number zoom.
3. **Settings and dithering:** the settings, the worker with the
   stepper, progress, cancelling.
4. **Compare and save:** the split slider, the PNG download.
5. **Delivery of v1:** user docs (`web/README.md`), `web/CLAUDE.md` and
   the root CLAUDE.md as far as they're due; the branch carries on
   (decision 13). CONTRIBUTING.md gets the branching rule (decisions 1
   and 13) with the pull request.

## Progress of v1

- [x] 0. Verify and design
- [x] 1. Setup: the package, the two bundles, the dev server; checked in headless Firefox
- [x] 2. Load and show: picker, drop, decoding, whole-number zoom; checked in headless Firefox at ratios 1 and 1.5
- [x] 3. Settings and dithering: the form, the worker with the stepper, progress, cancelling; the results equal the CLI's
- [x] 4. Compare and save: the split view with a range input, the PNG download; checked in headless Firefox at ratios 1 and 1.5
- [x] 5. Delivery: user docs in `README.md`, with the manual checklist (decision 14)

## Phases of v2

The scope and the phases are settled now; the technical details and the
design before each phase; and the plan is corrected as the phases teach
us (the user's proposal, 2026-10-22). The sizes are rough.

0. **Verify and design, no code** (small): the machine path in the
   worker (`Puregrain.Cells.ditherBands` with the rows read as needed,
   progress after each band, the `{ cells, image }` record the file
   writers take); the CLI's rules to mirror (the size check, the tape's
   name, how the defaults combine); downloads made from bytes; the
   estimate's rule.
1. **Machine screens** (large): decision 21. The settings, the worker's
   band path, the four files, the downloads; the results checked against
   the CLI's, by specs and in the browser.
2. **Preparing the picture** (medium): fitting it to the machine's
   screen (decision 22), and the background color for transparent parts
   (decision 27).
3. **The time estimate** (small): decision 23.
4. **The logo** (medium): its concept and colors, the script that makes
   it with puregrain, SVG and PNG, the favicon (decision 28, `logo/`);
   before the page's design (decision 24).
5. **Design review** (medium, mostly discussion): the screen's areas in
   text, sketches, components, the technical choices (decision 24).
   Done: decisions 29 to 34.
6. **Design** (large): decisions 29 to 34, in six steps. Each ends with
   the specs and `npm run check` green, its checks in headless Firefox,
   screenshots for the user, and the user's commit.
   1. **Foundations:** our own stylesheet in place of Pico; the two
      themes (the system's setting at load, the toggle switch, the
      logo's PNGs copied from `logo/`); the skeleton: header, column,
      picture area, bar, footer with the versions; `App.purs`'s
      rendering split into modules. Everything the page does today works
      in its new place; phones get a simple stacked layout until step 5.
   2. **The settings column:** the numbered steps, the Target cards, the
      colors' menu with the levels' stepper and the threshold's slider,
      the Bayer segments, the toggle switch, the background's swatch,
      the notes beside their settings, "Use 8×8", the « / » tab, and
      the column disabled on the empty page.
   3. **The picture area and the bar:** the drop zone with the
      description and the promises, "Loading…", a bad file keeping the
      picture, the drag overlay; the split handle (pointer, keys, the
      sticky knob, labels); the previous result kept during a run, the
      progress after 1 s; the bar's messages, the zoom's segments.
   4. **Download and keys:** the button naming its format, with its list
      of formats; the remembered format and its fallback; Ctrl/Cmd+S and
      +O, Esc, + and −.
   5. **Phones:** the column as a panel, opened by the settings button,
      closed with Apply; the rest `inert`, the focus in and out, Escape,
      the back gesture; the run when the panel closes; the short
      tagline.
   6. **Accessibility and docs:** skip links, the announcements, text
      alternatives, reduced motion, 3:1 outlines, target sizes; a scan
      with axe-core, run from Claude's scratchpad, not a dependency;
      `README.md` (using it, the checklist), `CLAUDE.md`, this file.

   The checks: specs for each new rule (the download's format and its
   fallback, when the progress shows, which picture shows during a run,
   the bar's message in each state, the drag counter, the panel holding
   changes until it closes, a bad file keeping the picture); in headless
   Firefox, the results still the CLI's, the split exact to the screen
   pixel, the downloads byte for byte, the keyboard paths, both themes,
   both widths, reduced motion; the manual checklist for what only
   Chrome and Safari can show (Ctrl+S and +O there, phones).
7. **Delivery of v2** (medium): user docs, the checklist and the
   CLAUDE.md notes; the smoke test (decision 25); the Pages workflow
   (decision 26); the pull request, with the logo in the root README and
   CONTRIBUTING.md's branching rule (decisions 1 and 13); Pages switched
   on (the user's, just before the merge); after the merge, the
   checklist on the live page, on phones and in Safari and Chrome, with
   fixes on `master`.

## Progress of v2

- [x] 0. Verify and design: the machine path needs no library change; the CLI's rules, downloads from bytes, the estimate's clock
- [x] 1. Machine screens: the target menu, both machines with their palettes, the band loop with progress, the four files; the screens and files equal the CLI's, byte for byte
- [x] 2. Preparing the picture: the background under transparent parts, read exactly through WebGL, and the fit by our own area averaging; both equal independent references, and the dithered results the CLI's
- [x] 3. The time estimate: shown for runs predicted over 10 s, rounded in steps, kept to the end; within 20% of the time actually left in Firefox
- [x] 4. The logo: the mark, the wordmark, the lockup and the swash in two color sets, dithered by puregrain; SVG, PNG, the favicons and the social preview; its own terms; the SVGs and the icons checked in Firefox
- [x] 5. Design review: two designs made separately, compared goal by goal; decisions 29 to 34, and phase 6's plan
- [x] 6. Design: decisions 29 to 34 built in six steps, each checked in headless Firefox: our own stylesheet in place of Pico, the two themes, the page's skeleton; the settings' column as numbered steps, with the « / » tab; the picture area and the bar (the drop zone, the drag's overlay, a bad file keeping the picture, the split's handle with its sticky knob, the result kept during a run, the progress after a second); download and keys (the button naming its format with ▾ and its list, the format kept with its fallback, Ctrl/Cmd+O and +S, Esc, + and −); phones (the settings as a panel over the screen, with Apply, the runs held until it closes, the back gesture); accessibility (skip links, live regions for the run's milestones and errors, the pictures' names, an `<h1>`, contrast and target sizes measured, axe-core 4.14.0 finding nothing)
- [x] 7. Delivery: the browser checks (`npm run check:web`: Playwright, only the browsers in Docker, also in CI); publishing on GitHub Pages from `master`, after the checks; the docs for the merge (the README's logo heading, long-lived branches as exceptions in CONTRIBUTING.md, the roadmap kept); the pull request, merged on 2026-11-02 (#5); then the user's checks on devices (Firefox, Edge, Brave, Safari 16.6, and Chrome and Brave on Android), which found one issue, a text selection in Safari, fixed in v2.1 (#6, 2026-11-03)
