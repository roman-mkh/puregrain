# Three releases: the spec (branch `fit-background`)

The library, the npm package and the lab are released on their own, each
with its own tag. Why: since v2.11 the lab's command line pins the CLI it
names, and CI deploys the lab on every push to `master`, so from a merge
until `npm publish` the live lab names a CLI that is older (without the
options its lines use, `--fit` now) or not yet on npm. A fix to the npm
package alone (its README, a CLI message, later the JS API) should not need
a library release either, nor a Pursuit doc fix an npm release.

**Status: deferred** (the user, 2026-12-10). Independent versions need,
in one repository, a lot of machinery (three tags with their own checks,
a guard, two versions in `--version`, CHANGELOG sections for the lab,
rules for GitHub Releases) for cases that haven't happened yet: no
npm-only fix so far, no JS API. They fit better once the parts are
separate projects, or once the JS API gives the npm package a life of its
own. Until then the previous procedure stays: one version for the library
and the npm package, the lab deployed from `master`, and a branch whose
lab needs a new CLI merged together with its release, going straight
through the steps (the lab's lines name a version not yet on npm only for
those minutes). This file stays in git history as the record; TODO.md
points to it.

**Kept and done at once** (the user, 2026-12-10): the patch rule (a patch
never changes output or options, before 1.0 too; CONTRIBUTING.md,
"Versions"), and the lab's line pinning the major and minor version,
`npx puregrain@0.7` (v2.14).

**Agreed for the scheme, when it comes back** (2026-12-09/10):
- the three tags `vX.Y.Z` (the library, unprefixed: spago and the registry
  expect it, and it's the project's main version), `npm-vX.Y.Z`,
  `lab-v2.N`; to verify first that spago, the registry's importer and CI's
  `v*` trigger ignore the prefixed ones;
- variant C for the versions (below);
- the lab deployed only from its tags, with the guard, its lines run with
  the published package;
- Q1 one CHANGELOG (it isn't published; its sections become the GitHub
  Releases' notes); Q2 the npm tag pushed right before `npm publish`,
  after a local check, so the npm page's links work from the start; Q4
  `@0.7`;
- every release made, of any of the three, gets a GitHub Release, one per
  release event: a full release's from its `v` tag, with the notes of all
  three; an npm-only or lab-only release's from its own tag. The library is
  released only when it changed; a library release brings npm and lab
  releases.
- **Still open:** CHANGELOG sections for the lab (its Releases need notes);
  the "Latest" badge (proposed: npm-only and lab-only Releases "not
  latest"); a full release's Release made on the `v` tag, before npm and
  the lab are out, or on the lab tag, the last step.

The rest of this file is the proposal as it stood.

## The three releases

| | Tag | Published by | To | Version from |
|---|---|---|---|---|
| library | `vX.Y.Z` (as now) | `spago publish` (pushes the tag) | the registry, Pursuit | `spago.yaml` |
| npm package | `npm-vX.Y.Z` | the user, `npm publish` (two-factor) | npm | `npm/package.json` |
| lab | `lab-v2.N` (`lab-v2.N.M` for a fix) | CI, on the tag | GitHub Pages | `Puregrain.Web.Text` |

- **`vX.Y.Z` stays the library's,** unprefixed: `spago publish` makes and
  checks the tag as `v` and the version, and the registry's daily importer
  reads version tags; and the library is the project's core, the version
  "puregrain 0.7" names. (To verify in spago's and the importer's code:
  that `npm-v…` and `lab-v…` are ignored by both, as they don't start
  with `v`, and that CI's `tags: ['v*']` doesn't match them.)
- Every tag is on a commit of `master` (as check D asks now).

## Versions (variant C)

- **A library minor or major version always brings an npm minor or major
  version; not the other way round.** The npm package may raise its own
  minor (before 1.0) or major (after) for a reason of its own, a JS API
  break say, with the library unchanged. Most of the time the two are
  equal; when they drift, each version tells its own users the truth:
  npm's covers the CLI's options and pixels and the JS API, the
  registry's the PureScript API.

  | What happens | library | npm |
  |---|---|---|
  | 0.7.0 released | 0.7.0 | 0.7.0 |
  | a fix in the CLI or its README only | 0.7.0 | 0.7.1 |
  | a library fix the CLI should carry | 0.7.1 | 0.7.2 |
  | a Pursuit doc fix only | 0.7.2 | (none) |
  | a JS API break | 0.7.2 | 0.8.0 |
  | new options, or an output change | 0.8.0 | 0.9.0 |

- **The patch rule, from now on (also before 1.0):** a patch version never
  changes output (pixels, files) nor options, in either package. An output
  change (a corrected palette, a fixed rule, a changed default, a bug fix
  that changes pixels) is a minor version. Already planned for after 1.0
  (TODO.md); it now holds at once, since the lab's lines rely on it.
- **`--version`** names both: `puregrain 0.7.1 (library 0.7.0)`. Two
  constants in `Puregrain.Cli.Options`, `version` (the npm package's,
  checked by `OptionsSpec` against `npm/package.json`) and
  `libraryVersion` (checked against `spago.yaml`, as now).
- **`npm/package.json`** gets its own `version`. Today it has none, so an
  `npm publish` in `npm/` itself fails; the same guard then by `"private":
  true`, which `npm/build.mjs` drops from `npm/dist/package.json`. The
  build takes the version from there instead of `spago.yaml`, and checks
  that a library minor isn't ahead of npm's (library 0.8.x with npm 0.7.x
  fails).
- **The npm page's links** name the npm package's tag, `npm-vX.Y.Z`, not
  the library's (its README, logo and docs as of that release).

## The lab

- **Its line pins the npm package's major.minor:** `npx puregrain@0.7 …`,
  not `@0.7.0`, so users get the npm patches, which by the patch rule give
  the same pixels and take the same options. `web/build.mjs` writes it
  into a meta element of its own (`puregrain-npm`, major.minor from
  `npm/package.json`), as it writes the library's version for the footer.
  `Command` takes it instead of the library's version; the footer keeps
  "powered by puregrain 0.7.0" (the library the page runs).
- **Deployed only from a lab tag:** the `pages` job runs on `lab-v*`
  tags, not on pushes to `master`. `master` stays plain development, and a
  lab-only fix is a lab tag alone.
- **The guard,** in CI on a lab tag, before the deploy:
  - the tag equals the version in `Puregrain.Web.Text` (`lab-v2.14` and
    "puregrain lab v2.14");
  - npm has a version of the pinned major.minor (`npm view
    puregrain@0.7 version`);
  - **`check:web` runs the command lines with the published package**
    (`npx puregrain@0.7` in a scratch folder) instead of the local
    launcher, so the deployed lab's lines are proved to give its
    downloads with what users get. This also catches what the version
    numbers can't see: a library change on `master` that changes pixels
    while `spago.yaml` still says the released version.
- GitHub's `github-pages` environment allows deploys from the default
  branch only, by default: a rule for tags `lab-v*` is needed (Settings →
  Environments → github-pages → Deployment branches and tags), by the user.

## CI

- **Push to `master`, pull requests:** check A, as now; no deploy.
- **`v*` tag:** as now (checks A–F, the GitHub Release).
- **`npm-v*` tag** (pushed by the user after `npm publish`? or before, as
  a check: open question 2): check A, the npm package's own checks (the
  tag equals `npm/package.json`'s version, its CHANGELOG section, the
  patch rule below), and a GitHub Release from its section.
- **`lab-v*` tag:** check A, the guard, then the `pages` job.
- **The patch rule checked:** before an npm patch, `check:npm` also runs
  its configurations with the previous published version of the same
  minor (`npx puregrain@0.7.1` against the new build) and requires the
  same bytes. For a new minor there's nothing to compare with.

## The CHANGELOG

One file, as decided on 2026-11-18, or two: open question 1. Either way an
npm release names the library version it bundles, and the release checks
find each section by its plain heading.

## The release of 0.7.0, the first under the scheme

1. Library: "Release 0.7.0" commit (`spago.yaml`, the CHANGELOG), checks,
   `git tag v0.7.0`, `spago publish`.
2. npm: `npm/package.json` 0.7.0 (in the same release commit), build,
   `npm publish ./npm/dist`, tag `npm-v0.7.0`.
3. Lab: tag `lab-v2.14`; CI checks the guard (npm has 0.7, the lines run
   with it) and deploys.

The branch `fit-background` can be merged into `master` before step 1: no
deploy happens until step 3.

## Phases

1. The versions: `npm/package.json`'s own version and `"private"`, the
   build, `--version` with both, `OptionsSpec`, the npm page's links.
2. The lab: the npm pin in its build and line, `CommandSpec`, `check:web`
   able to run the lines with the published package.
3. CI: the three tag jobs, the guard, no deploy from `master`; the patch
   rule's comparison in `check:npm`; the release checks per tag.
4. The docs: CONTRIBUTING.md (versions, the three release checklists, the
   changelog), CLAUDE.md, TODO.md (the patch rule done), the CHANGELOG.

## Questions

- **Q1. The CHANGELOG:** one file, the library's versions as `## X.Y.Z -
  date` and the npm package's as `## npm X.Y.Z - date`, each npm section
  starting "Bundles the library X.Y.Z" (proposed: one place to read, as
  decided 2026-11-18)? Or a second file, `npm/CHANGELOG.md`, shipped in
  the package too, with the CLI's entries moving there?
- **Q2. The npm tag, before or after `npm publish`:** after (proposed: the
  tag then marks what is on npm, and a failed publish leaves no tag to
  delete), with CI on the tag checking what was published? Or before, so
  CI's checks run first, as `release:check` does for the library?
- **Q3. A GitHub Release per npm and lab tag,** or only for the library's
  (proposed: per npm tag, from its CHANGELOG section; none for the lab,
  whose versions are in `web/ROADMAP.md`)?
- **Q4. The lab's line:** `npx puregrain@0.7` (proposed), or `@^0.7.0`,
  the same range spelled out, which reads less clearly?
