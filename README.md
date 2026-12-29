# ShipSoft / .github

Shared GitHub Actions reusable workflows and the organisation profile for
the [ShipSoft](https://github.com/ShipSoft) GitHub organisation. The
[CI & repository conventions](https://shipsoft.github.io/Documentation/dev-guide/ci-and-conventions/) and
[CI workflows and secrets](https://shipsoft.github.io/Documentation/packaging/ci-and-secrets/) pages of the SHiP
software documentation describe how the repositories use them.

## Reusable workflows

All workflows live in [`.github/workflows/`](.github/workflows) and are
invoked from caller workflows via `uses:
ShipSoft/.github/.github/workflows/<workflow>.yml@main`.

### `pixi-lock-diff.yml`

Comments a per-package table of the `pixi.lock` changes on a pull request,
rendered with `pixi-diff-to-markdown`. Renovate refreshes pixi lock files
every weekend (see [Renovate preset](#renovate-preset)), and its PRs come
without such a table. The comment is updated in place on every push. The job
summary always has the full table; if the comment would exceed GitHub's size
limit, it is cut and links to the summary.

```yaml
name: pixi lock diff
on:
  pull_request:
    paths:
      - pixi.lock
      - "**/pixi.lock"
jobs:
  diff:
    uses: ShipSoft/.github/.github/workflows/pixi-lock-diff.yml@main
    permissions:
      contents: read
      pull-requests: write
```

Inputs: `all-authors` (default `false`). By default only Renovate's PRs get a
comment; set it to `true` to comment on every PR from the same repository.

### `pixi-cmake-build.yml`

Runs a sequence of pixi tasks with `--locked`. Use for CMake-based
projects whose build/test logic is encoded as pixi tasks.

```yaml
name: Build and test
on: [push, pull_request, workflow_dispatch]
jobs:
  build:
    uses: ShipSoft/.github/.github/workflows/pixi-cmake-build.yml@main
    with:
      tasks: '["configure","build","test","ci-sim helium"]'
      lfs: true
      env-vars: |
        QT_QPA_PLATFORM=offscreen
```

Each `tasks` element is shell word-split, so positional pixi task args
(e.g. `ci-sim helium`) work directly.

Compilation is routed through [ccache](https://ccache.dev/) by default
(`hendrikmuhs/ccache-action` installs it and persists the cache between runs;
`CMAKE_{C,CXX}_COMPILER_LAUNCHER` are exported so CMake picks it up at
configure time — no changes needed in the caller's pixi tasks). Set `ccache:
false` if a project misbehaves under ccache, and set `ccache-key` to keep
caches separate across matrix configurations.

Inputs: `tasks` (JSON array, default `'["test"]'`), `lfs`, `runs-on`,
`cache`, `env-vars`, `artifact-name`, `artifact-path`,
`artifact-retention-days`, `ccache` (default `true`), `ccache-key`.

### `pixi-coverage.yml`

Builds the project with coverage instrumentation, runs its tests, and uploads
the report to [Codecov](https://app.codecov.io/gh/ShipSoft). It is meant to run
as its own job next to `pixi-cmake-build.yml`, because an instrumented `-O0`
build is slower and should not hold up the required build check.

```yaml
name: Coverage
on:
  pull_request:
    branches: [main]
  push:
    branches: [main]
  workflow_dispatch:
concurrency:
  group: coverage-${{ github.event.pull_request.number || github.ref }}
  cancel-in-progress: true
jobs:
  coverage:
    permissions:
      contents: read
      id-token: write
    uses: ShipSoft/.github/.github/workflows/pixi-coverage.yml@main
```

Run it on pushes to `main` as well as on pull requests. Codecov compares each
pull request with the last upload from its base branch.

The upload authenticates with a GitHub OIDC token, so the caller job has to
grant `id-token: write` and the repository needs no Codecov token. The Codecov
GitHub app must be installed for the repository. Pull requests from forks get
no OIDC token, and Codecov accepts their uploads without one because our
repositories are public.

The workflow runs pixi tasks in a dedicated environment, so the repository has
to provide:

- a pixi environment called `coverage` (or pass `environment`) that adds
  `gcovr` to the default features, in the default solve group so it builds
  against the same dependencies;
- a task called `coverage-report` (or pass `tasks`) that configures an
  instrumented build in its own build directory, runs the tests and writes
  the report. With GCC that means `--coverage` in the compile and link flags
  and, for code that runs on several threads, `-fprofile-update=atomic`;
- the report in `coverage/` (or pass `report-dir`): Cobertura XML in
  `coverage.xml`, which is uploaded, plus an optional `summary.md`, which is
  added to the job summary. The whole directory, including any HTML report, is
  also uploaded as an artifact, named `coverage-report` unless you pass
  `artifact-name`.

aegir's `pixi.toml` has a complete example: its `coverage` feature, the
`coverage-*` tasks, and the `gcovr` call that writes all three outputs.

Coverage does not gate pull requests yet. The upload never fails the job
unless `fail-on-upload-error` is set, and the shared `.codecov.yml` (synced by
`config-sync.yml`) marks Codecov's project and patch statuses as
informational. Gating later means changing the `patch` status there.

Inputs: `environment` (default `coverage`), `tasks` (default
`'["coverage-report"]'`), `report-dir` (default `coverage`), `artifact-name`
(default `coverage-report`), `flags`, `lfs`,
`runs-on`, `env-vars`, `fail-on-upload-error` (default `false`).

### `pixi-main-deps.yml`

Builds the caller against the `main` branch of a ShipSoft library before that
library is released. ship-conda-recipes builds each library's main nightly
into [prefix.dev/ship-experiment/nightly](https://prefix.dev/channels/@ship-experiment/nightly)
(`nightly-main.yml` there). This workflow points the named packages at that
channel in `pixi.toml`, updates only those packages in `pixi.lock`, and runs
the tasks. Everything else stays at its locked version, so a failure comes
from the swapped library or from the PR.

Use one matrix entry per library, so a red job names the library that caused
it:

```yaml
name: "Advisory: build against library main"
on:
  pull_request:
    branches: [main]
  workflow_dispatch:
jobs:
  main-deps:
    name: vs ${{ matrix.dep.name }} main (advisory)
    strategy:
      fail-fast: false
      matrix:
        dep:
          - { name: ship-random, packages: '["ship-random"]' }
          - { name: field-service, packages: '["field-service-*"]' }
    uses: ShipSoft/.github/.github/workflows/pixi-main-deps.yml@main
    with:
      packages: ${{ matrix.dep.packages }}
      tasks: '["configure", "build", "install", "test"]'
```

These jobs are advisory. Keep them in their own workflow, don't trigger it on
`merge_group`, and never call the job `All checks passed`; the rulesets then
leave it out of the required checks (see [Required checks](#required-checks)).

Glob patterns in `packages` match the manifest's entries. An exact name the
manifest doesn't list (a transitive dependency, e.g. `shipgeometry` for a repo
that uses only `shipgeometryservice`) is added as a dependency. The pin
accepts any version, because a main build carries the version of the last
release. The step summary shows the manifest diff and the nightly builds that
were resolved; their build string `main_<sha7>_<hash>` names the commit.

Inputs: `packages` (JSON array, required), `tasks` (JSON array, default
`'["test"]'`), `environment` (default `default`), `nightly-channel` (default
`https://prefix.dev/ship-experiment/nightly`), `lfs`, `runs-on`, `env-vars`,
`ccache` (default `true`).

### `doxygen-pages.yml`

Generates Doxygen HTML and deploys it with GitHub Pages actions. The caller
repository's Pages source must be set to GitHub Actions.

```yaml
name: Doxygen Pages
on:
  push:
    branches: [main]
  workflow_dispatch:
jobs:
  docs:
    uses: ShipSoft/.github/.github/workflows/doxygen-pages.yml@main
```

Inputs: `doxyfile` (default `doxygen/Doxyfile`), `html-dir` (default
`doxygen/html`), `theme` (default `true`), `theme-ref` (default `main`).

Both Doxygen workflows run Doxygen from the repository root and apply the SHiP
theme from [`doxygen-theme/`](doxygen-theme) unless `theme: false` is passed.
The theme's settings are appended after the caller's Doxyfile, so it sets the
logo, footer, stylesheets, colours and graph format, and the Doxyfile keeps
everything else. `theme-ref` picks the ref of this repository the theme is
taken from. The [theme README](doxygen-theme/README.md) explains how to build
with it locally.

### `doxygen-gh-pages.yml`

Generates Doxygen HTML and publishes it to the `gh-pages` branch,
preserving auxiliary directories such as `plots/`. It applies the SHiP theme
like `doxygen-pages.yml`.

```yaml
name: Doxygen
on:
  push:
    branches: [master]
  workflow_dispatch:
jobs:
  deploy:
    uses: ShipSoft/.github/.github/workflows/doxygen-gh-pages.yml@main
    with:
      doxyfile: doxygen/Doxyfile
      preserve: plots
```

Inputs: `doxyfile`, `html-dir`, `preserve`, `theme`, `theme-ref`.

### `prek.yml`

Runs the [prek](https://github.com/j178/prek) hooks (a drop-in pre-commit
replacement) via pixi. The hook *tools* come from a pixi `lint` environment, so
versions are tracked in `pixi.lock` and the same hooks run identically on every
platform (no per-hook toolchain downloads). Check-only: it fails on any diff.

When hooks fail on a pull request, the workflow posts the hook output as a
single sticky PR comment (updated in place on subsequent pushes, and flipped to
a "passed" note once the hooks pass). Commenting is **opt-in**: the caller job
must grant `pull-requests: write`. Without it, linting still runs normally and
the comment step is simply a no-op:

```yaml
name: Lint
on:
  pull_request:
  push:
    branches: [main]   # or master
jobs:
  prek:
    permissions:
      contents: read
      pull-requests: write   # omit to lint without PR comments
    uses: ShipSoft/.github/.github/workflows/prek.yml@main
```

> **Do not** add `pull-requests: write` to `prek.yml` itself. A reusable
> workflow that *requests* more than the caller grants fails at startup for
> every caller, so the permission must be granted by each caller instead.

Commenting is also a no-op when the token is read-only for other reasons (e.g.
pull requests from forks); set `comment-on-failure: false` to disable it
explicitly. The job status always reflects the hooks' own pass/fail regardless
of whether the comment is posted.

The caller repo must define a pixi environment (default name `lint`) that
provides `prek` and the hook tools. Inputs: `environment` (default `lint`),
`runs-on`, `cache`, `extra-args`, `comment-on-failure` (default `true`).

### `clang-tidy.yml`

Runs [clang-tidy](https://clang.llvm.org/extra/clang-tidy/) against the
canonical `sync/.clang-tidy`, which enables whole check families to push the
code towards idiomatic modern C++ along the
[C++ Core Guidelines](https://isocpp.github.io/CppCoreGuidelines/CppCoreGuidelines).

A config that strict would be unusable as a plain gate: the existing code
predates it, so any pull request touching an older file would fail on findings
its author did not introduce. The workflow is a **ratchet** instead. On a pull
request it reports only findings that land on lines the patch adds or changes,
and fails on those. On a push it runs over the whole tree and reports what it
finds without failing, so the backlog stays visible.

It needs a compilation database, so unlike `prek.yml` it builds the project
first, running `["configure", "build"]` by default, through ccache.

Headers are not in that database; only translation units are. A changed header
is therefore analysed through the ones that include it, followed from the
repository's own `#include` lines, and changing a widely included header costs
close to a full-tree run. A header nothing in the repository includes has no
translation unit to be checked in, so the job warns. A changed source file with
no compile command gets an error instead, since the build does not know about
it, and `fail-on-tool-error` decides what that costs.

```yaml
name: clang-tidy
on:
  pull_request:
  push:
    branches: [main]   # or master
  workflow_dispatch:
concurrency:
  group: clang-tidy-${{ github.event.pull_request.number || github.ref }}
  cancel-in-progress: true
jobs:
  clang-tidy:
    permissions:
      contents: read
      pull-requests: write   # omit to run without PR comments
    uses: ShipSoft/.github/.github/workflows/clang-tidy.yml@main
```

Commenting follows the same rules as `prek.yml`: a sticky comment on failure,
flipped to a passing note once the findings are gone, and a no-op unless the
caller grants `pull-requests: write`. **Do not** add that permission to
`clang-tidy.yml` itself.

The caller repo needs four things:

- the canonical `.clang-tidy` in its root, which means listing it in the `files`
  input of its `config-sync.yml` caller (the C++ set, below). clang-tidy reads
  the config out of the repository it is analysing, so a repo without it is
  checked against clang-tidy's own default of `clang-diagnostic-*` and
  `clang-analyzer-*`, and the job passes having enforced none of the policy;
- `set(CMAKE_EXPORT_COMPILE_COMMANDS ON)` in `CMakeLists.txt`, or there is no
  compilation database to analyse;
- `clang` and `clang-tools` in the pixi environment named by `environment`.
  Both: `clang-tools` provides clang-tidy, but does not depend on the `clang`
  package that ships clang's own builtin headers, and without those every
  translation unit fails to parse;
- `configure` and `build` pixi tasks, or a `tasks` list naming the equivalents.

Put those dependencies in the *build* environment rather than `lint`.
clang-tidy replays the commands in `compile_commands.json`, so it needs the
same headers the compiler saw, and `lint` is in its own solve group in most
repos, so its versions can drift from the ones the database was generated
against.

Land it with `fail-on-new: false` for a soak period to see a repo's findings
without blocking anyone, then drop the input. That input is also the relief
valve if one repo turns out noisier than expected: better a visible line in
its caller workflow than a `.clang-tidy` that has drifted from everyone
else's.

Inputs: `environment` (default `default`), `tasks` (JSON array, default
`'["configure", "build"]'`), `build-dir`, `build-artifact`, `source-filter`,
`pathspecs`, `fail-on-new` (default `true`), `fail-on-tool-error` (default
`true`), `extra-args`, `lfs`, `runs-on`, `cache`, `ccache`, `ccache-key`,
`comment-on-failure` (default `true`).

### `commit-check.yml`

Validates that every commit in a pull request follows
[Conventional Commits](https://www.conventionalcommits.org/), using
[commitizen](https://commitizen-tools.github.io/commitizen/) (`cz check`). Like
`prek.yml`, commitizen comes from the pixi `lint` environment, so the version is
tracked in `pixi.lock` and matches the local `commit-msg` hook — a single source
of truth, no separately-installed tool to drift. The job only runs on
`pull_request` events (a push has no commit range to check). Merge and revert
commits are skipped by commitizen's default `allowed_prefixes`.

Pair it with the local `commit-msg` hook (below) for fast feedback before push;
this workflow is the authoritative, non-bypassable server-side check.

```yaml
name: Lint
on:
  pull_request:
  push:
    branches: [main]   # or master
jobs:
  prek:
    uses: ShipSoft/.github/.github/workflows/prek.yml@main
  commit-check:
    permissions:
      contents: read
      pull-requests: write   # omit to check without PR comments
    uses: ShipSoft/.github/.github/workflows/commit-check.yml@main
```

Commenting is **opt-in** and follows the same rules as `prek.yml`: the caller
job must grant `pull-requests: write`, and a sticky comment is posted (and
flipped to a "passed" note) on pull requests. **Do not** add `pull-requests:
write` to `commit-check.yml` itself.

The caller repo must define a pixi environment (default name `lint`) that
provides `commitizen`. Inputs: `environment` (default `lint`), `runs-on`,
`cache`, `comment-on-failure` (default `true`).

To enforce the same rule locally, add the commitizen hook to the repo's
`.pre-commit-config.yaml`:

```yaml
  - repo: local
    hooks:
      - id: commitizen
        name: commitizen (conventional commits)
        language: system
        entry: cz check --commit-msg-file
        stages: [commit-msg]
```

and add `commitizen = "*"` to the pixi `[feature.lint.dependencies]`. Install
the hook with `prek install --hook-type commit-msg` (wire it into the repo's
`install-hooks` task so a single `pixi run install-hooks` sets up both the
`pre-commit` and `commit-msg` hooks).

### `release.yml`

Publishes a GitHub Release for a pushed tag. Generates the release body
from conventional commits via [git-cliff](https://git-cliff.org/) using
the caller repo's `cliff.toml`. Pairs with a local release script that
bumps the version, regenerates the changelog and pushes the tag.

```yaml
name: Release
on:
  push:
    tags:
      - 'v*'
jobs:
  release:
    uses: ShipSoft/.github/.github/workflows/release.yml@main
    permissions:
      contents: write
```

Inputs: `cliff-config` (default `cliff.toml`).

### `config-sync.yml`

Opens (or updates) a PR that copies canonical configuration files from this
repository's [`sync/`](sync) directory into the caller repo, keeping shared
configs from drifting. Designed to be called from a `schedule:` trigger.

```yaml
name: Update shared configs
on:
  workflow_dispatch:
  schedule:
    - cron: 0 6 1 * *
jobs:
  sync:
    permissions:
      contents: write
      pull-requests: write
    uses: ShipSoft/.github/.github/workflows/config-sync.yml@main
    with:
      base: main         # or master
    secrets:
      app-private-key: ${{ secrets.APP_PRIVATE_KEY }}
```

Pass `app-private-key` so the PR is opened by the ship's mate GitHub App.
GitHub doesn't start workflows for PRs opened with `GITHUB_TOKEN`, so without
the key CI never runs on the PR until someone pushes to it or starts it by
hand. The app's client ID comes from the org variable `APP_CLIENT_ID`; only the
private key has to be passed, because a reusable workflow can't read the
caller's secrets otherwise. Without the key the workflow falls back to
`GITHUB_TOKEN`.

Like `prek.yml`, the workflow requests no permissions itself: the caller job
must grant `contents: write` (to push the branch) and `pull-requests: write`
(to open the sync PR). **Do not** add these to `config-sync.yml` itself.

The default `files` list is the **universal set** — currently just
`AI_POLICY.md`, which every repository carries. C++ repos additionally sync
`.clang-tidy` and `cliff.toml` by passing the **C++ set** explicitly:

```yaml
    with:
      base: main         # or master
      files: |
        AI_POLICY.md
        .clang-tidy
        cliff.toml
```

Repos that use `pixi-coverage.yml` also add `.codecov.yml` to the list.

The canonical copies live in `sync/`, and that is where they must be edited.
This repository carries the policy like any other, but its root `AI_POLICY.md`
is a symlink to `sync/AI_POLICY.md`, so the source of truth cannot drift from
what is shipped to everyone else.

Only files without intentional per-repo customisation belong in these lists:
`.clang-format` is repo-specific (include ordering) and is deliberately **not**
synced. Callers that customise one of the shared files pass a narrower `files`
list.

`.clang-tidy` is shared, but repos do still differ. Rather than let each one
edit its root copy, layer the difference on top. clang-tidy reads the nearest
`.clang-tidy` walking up from the file it was handed, and
`InheritParentConfig` makes that additive:

```yaml
# src/.clang-tidy -- repo-owned, never synced
InheritParentConfig: true
Checks: >
  -cppcoreguidelines-pro-type-vararg,
CheckOptions:
  readability-identifier-naming.ClassCase: lower_case
```

`Checks` concatenates with the parent's and the later entry wins, so a layer
can switch a check off; `CheckOptions` merges, so it can also configure one the
shared file leaves silent. `readability-identifier-naming` is the case that
matters today: the shared config sets the namespace rule (see below) and leaves
every other identifier kind unset, so the check says nothing about those until a
repository opts in like this.

Which layer applies is decided per *reported* file, not per translation unit:
`GetConfigPerFile` is on by default, so a diagnostic about a name declared in a
header takes its configuration from that header's directory, even when the
translation unit sits elsewhere with a different layer. Put a layer in each
directory whose *declarations* it governs, `include/` included. config-sync only
ever writes the paths in its `files` list, so these never collide with it.

To confirm this for a layer you have just added, make a deliberate violation in
one of the files it should govern and check that clang-tidy reports it. A layer
that is never read fails silently and looks exactly like a clean tree.

Inputs: `base` (required), `files` (newline-separated, default `AI_POLICY.md`),
`pr-branch`, `pr-label`.

### `physics-metrics.yml`

Stores and compares physics-metrics JSON files produced by
[ship-ci-metrics](https://github.com/ShipSoft/ship-ci-metrics)
(`ship-metrics-extract`). References live in git notes
(`refs/notes/ci/physics-metrics/<config>`), one ref per configuration, written
on pushes to the reference branch; pull requests are compared against the
newest reference on that branch and get a sticky summary comment.

The caller's CI must upload the extracted metrics as artifacts matching
`artifact-pattern` (one `metrics-<config>.json` per configuration, e.g. via
`pixi-cmake-build.yml`'s `artifact-name`/`artifact-path` inputs). The compare
job runs `ship-ci-metrics` via `pixi exec`, so it needs no caller pixi
environment — only the `config` file in the caller repo.

```yaml
jobs:
  store-metrics:
    if: github.event_name == 'push' && github.ref == 'refs/heads/main'
    needs: build
    permissions:
      contents: write
    uses: ShipSoft/.github/.github/workflows/physics-metrics.yml@main
    with:
      mode: store
      reference-branch: main
  compare-metrics:
    if: github.event_name == 'pull_request'
    needs: build
    permissions:
      contents: read
      pull-requests: write   # omit to compare without PR comments
    uses: ShipSoft/.github/.github/workflows/physics-metrics.yml@main
    with:
      mode: compare
      reference-branch: main
      config: ci/metrics_config.yaml
```

Like `prek.yml`, the workflow requests no permissions itself: the caller
grants `contents: write` for store and `pull-requests: write` for the compare
comment (the comment is best-effort and skipped for fork PRs).

Inputs: `mode` (required, `store` or `compare`), `reference-branch`
(required), `config` (required for compare), `artifact-pattern` (default
`metrics-*`), `notes-ref-prefix` (default `ci/physics-metrics`),
`comment-on-pr` (default `true`).

### `rerun-unacquired.yml`

Re-runs the failed jobs of a run in which a job never got a runner. GitHub's
hosted macOS arm64 runners are often short of capacity, and a job that waits
too long is cancelled with the annotation "The job was not acquired by Runner
of type hosted even after multiple attempts". Nothing in the run went wrong,
but the gate job fails and the PR goes red.

Call it from a workflow triggered when the workflows with macOS jobs complete:

```yaml
name: Re-run jobs that never got a runner
on:
  workflow_run:
    workflows: [Build and test]  # the `name:` of each workflow to watch
    types: [completed]
jobs:
  rerun:
    uses: ShipSoft/.github/.github/workflows/rerun-unacquired.yml@main
    permissions:
      actions: write  # re-run the run
      checks: read    # read the jobs' annotations
```

It waits `delay-seconds` and then re-runs the run's failed jobs, if one of
them has that annotation. Build failures and cancellations by a concurrency
group alone do not trigger a re-run. Runs for a merge queue are not re-run,
since the queue has already dropped the entry (add the PR to the queue
again), nor are runs that a newer run of the same workflow, branch and event
has superseded. Each attempt that completes triggers the caller again, so
`max-attempts` caps the retries. `workflow_run` only fires from the default
branch, so the caller takes effect once it is merged. After the delay it checks
again that the run is not superseded and has not been re-run meanwhile.

Inputs: `max-attempts` (default `3`), `delay-seconds` (default `300`, at most
`1500` to stay within the job's timeout).

## Namespace convention

`SHiP` is the single top-level C++ namespace across the ShipSoft repositories,
spelled after the collaboration. Everything nested inside it is `lower_case`:

```cpp
namespace SHiP { ... }                  // the data model's persistent classes
namespace SHiP::units { ... }
namespace SHiP::geometry { ... }
namespace SHiP::geometry::calo { ... }
namespace SHiP::aegir::g4 { ... }
```

A type inside `SHiP` does not repeat it. `SHiP::GeometryService`, not
`SHiP::SHiPGeometryService`; `SHiP::geometry::Materials`, not
`SHiPGeometry::SHiPMaterials`.

Two mechanisms hold this, because neither covers it alone.

`sync/.clang-tidy` carries the case rule, as
`readability-identifier-naming.NamespaceCase: lower_case` with
`NamespaceIgnoredRegexp: '^SHiP$'`. The regexp is anchored at both ends, so a
name that merely starts with it, such as `SHiPGeometry`, is still a finding.

What that check cannot say is that one particular lower_case name is wrong.
`ship` passes `lower_case`, but it is the pre-2026 spelling that three
repositories ended up sharing by accident, and it must not come back.
`readability-identifier-naming` has no forbidden-name option, so the
`forbid-ship-namespace` hook in [`.pre-commit-hooks.yaml`](.pre-commit-hooks.yaml)
covers that half. A repository opts in with one entry:

```yaml
  - repo: https://github.com/ShipSoft/.github
    rev: <tag>
    hooks:
      - id: forbid-ship-namespace
```

prek and pre-commit want an immutable `rev`, and this repository carries no tags
yet, so consuming the hook needs the first one cut. Once it exists, the shared
Renovate preset enables the pre-commit manager, so the `rev` is kept current for
every caller without anyone editing it.

The hook matches namespace *definitions* only, so a transitional
`namespace ship = SHiP;` alias still compiles while a repository's downstreams
migrate. It deliberately does not fire on a lower_case name that is simply not
nested under `SHiP` — neither mechanism knows a namespace's nesting depth, so a
stray top-level `namespace shannon` is caught in review rather than by a tool.

The hook reads each file whole, so it also catches a definition with the
opening brace on its own line. `tests/forbid-ship-namespace.sh` runs the hook
against the fixtures next to it, and the `test hooks` workflow runs that script
on every change to the hook.

## Renovate preset

The organisation's shared [Renovate](https://docs.renovatebot.com/) config
lives in [`default.json`](default.json) at the repository root, which is where
Renovate looks for a repository's default preset. Repositories opt in with a
root `renovate.json`:

```json
{
  "$schema": "https://docs.renovatebot.com/renovate-schema.json",
  "extends": ["local>ShipSoft/.github"]
}
```

The preset extends `config:recommended`, enables the pre-commit manager, runs
at weekends with at most five open PRs, compares pixi conda dependencies with
conda versioning instead of the manager's pep440 default, leaves the pinned
`python` interpreter alone, and tracks CMake `FetchContent` `GIT_TAG`s that
point at GitHub.

Lock file maintenance is on for the pixi manager only. Every weekend Renovate
re-solves each `pixi.lock` from scratch (in-series `python` patches included)
and opens one PR labelled `pixi`. To run it sooner, tick the lock file
maintenance box on the repository's Dependency Dashboard issue. Add a
`pixi-lock-diff.yml` caller so those PRs get a per-package diff.

A repository needing an exception adds its own `packageRules` next to the
`extends`: FairShip disables Eigen updates because acts-ship requires an exact
version. This repository carries `renovate.json` too, so Renovate keeps the
actions pinned in the reusable workflows above up to date for every caller.

## Contributor setup snippet

Repositories that lint via `prek.yml` should document the matching local
setup in their `CONTRIBUTING.md`. To keep the wording consistent, copy the
canonical "Pre-commit hooks" step below (adjust the surrounding numbering
and the dependency list to the repo):

````markdown
**Pre-commit Hooks**: We use [`prek`](https://github.com/j178/prek) (a
drop-in `pre-commit` replacement) to enforce coding standards. The hook
tools come from the pixi `lint` environment, so versions are tracked in
`pixi.lock` and run identically everywhere. Install the hooks once:

```bash
pixi run install-hooks
```

Run all hooks manually at any time with `pixi run lint`.
````

Do **not** tell contributors to run `pre-commit install`: that would use
whatever tool versions are on their `PATH` rather than the pinned `lint`
environment. The full rationale lives in the
[Linting & git hooks](https://shipsoft.github.io/Documentation/dev-guide/linting-and-hooks/)
dev-guide page.

## Repository settings

Reusable workflows cover what runs *in* a repository; [`repo-config/`](repo-config)
covers the repository settings themselves: merge methods and the branch
rulesets that give every repo a merge queue, a review requirement and a linear
history.

```bash
repo-config/apply-repo-config.sh              # dry run: print the diff
repo-config/apply-repo-config.sh --apply      # write it
repo-config/apply-repo-config.sh --repo aegir # one repo at a time
```

It needs `gh` (authenticated as someone with admin on the target repos) and
`jq`, and nothing else. Re-running it is safe, and a dry run doubles as the
drift check.

This is deliberately *not* wired into a scheduled workflow: `GITHUB_TOKEN`
cannot write another repository's rulesets, so automating it would mean keeping
a PAT or App token as an org secret.

### What it sets

Each repository gets two rulesets on its default branch, following the split
FairShip already used:

- `main-1`: no deletion, no force-push. No bypass for anyone.
- `main-2`: linear history, merge queue (rebase, all-green grouping), two
  approving reviews (one from a code owner where the repository has a
  CODEOWNERS file), resolved conversations, and squash/rebase as the only merge
  methods. Repository admins may bypass this one.

The split matters: an admin can land an urgent fix without waiting for
reviewers, while nobody at all can rewrite or delete the default branch.

Repository-level toggles disable merge commits outright. They also enable
auto-merge, so a pull request can be handed to the queue before its checks
finish, and "update branch", so a stale branch can be refreshed from the
web UI.

### Required checks

A merge queue only works if its required checks also run on the `merge_group`
event, and the ruleset can only be identical everywhere if the check names are.
So each repository provides two aggregator jobs that gate on everything else in
their workflow. `All checks passed` in the build workflow, `Lint passed` in
the lint workflow:

```yaml
  all-checks:
    name: All checks passed
    if: always()
    runs-on: ubuntu-latest
    needs: [build, test]     # every other job in this workflow
    permissions:
      actions: read          # check-jobs lists the run's jobs
    steps:
      - uses: ShipSoft/.github/actions/check-jobs@main
        with:
          needs: ${{ toJSON(needs) }}
```

[`check-jobs`](actions/check-jobs/action.yml) fails if a needed job failed or
was cancelled, as a check on `needs.*.result` would. It also looks up the jobs
inside the reusable workflows this job needs. A job there that never got a
runner ("The job was not acquired by Runner of type hosted", which happens to
macOS arm64 jobs when capacity is short) is cancelled, but its caller's result
is neither `failure` nor `cancelled`, so `needs` alone let the gate pass without
that job having run. Jobs outside `needs` don't count, but don't name one
`<needed job id> / ...`: it would look like a job inside a reusable workflow.

A skipped job counts as a pass, which matters: `commit-check.yml` only runs on
`pull_request` events, so it is skipped inside a merge group. Commit messages
are checked on the pull request, not again in the queue.

Both contexts are pinned to the GitHub Actions app (`integration_id` 15368), so
a status posted under one of those names by anything else does not satisfy the
rule. FairShip's original ruleset left this unset; ship-conda-recipes already
pinned it.

[`repos.json`](repo-config/repos.json) records a `tier` per repository for the
repos that cannot provide both contexts: `single` for repositories that build,
test and lint in one job, `none` for repositories with no pull-request CI at
all. A `none`-tier repo still gets reviews and a linear history; its queue
simply has nothing to gate.

The script will not require a check unless it has reported on the default
branch and the workflow that produced it triggers on `merge_group`. Either
gap would leave every pull request waiting on a status that never arrives, so
when one is found the repository's rulesets and branch protection are left
untouched and the run exits nonzero. The merge-method toggles are settled
earlier and are written either way. The aggregator job has to land before the
ruleset does.

### CODEOWNERS

`require_code_owner_review` is on for every repository. GitHub ignores it
where there is no CODEOWNERS file, so a repository picks it up as soon as one
lands, with nothing to change here. A code owner's approval counts towards the
two required reviews.

## Versioning

Reusable workflows are referenced via `@main`. Pin to a tag (e.g.
`@v1.0.0`) for production stability once the API stabilises.
