# Testing and development

Run commands from the repository root unless a step says otherwise. For a
walkthrough of your first change, start with [Contributing](contributing.md).

| If you want to… | Start here |
| --- | --- |
| Check a change locally | [Run one test or choose a Make target](#testing) · [Run without Make](#run-without-make) |
| Diagnose a failure | [Test cache and pin mismatches](#verify-test-dependencies-after-a-fork-update) · [CI troubleshooting](ci-troubleshooting.md) |
| Change a feature | [Find the module](architecture.md#finding-the-code-behind-a-feature) · [Add a shortcut](architecture.md#adding-a-discoverable-shortcut) · [Integration tests](integration-checks.md) |
| Update a plugin | [Share a plugin update](plugin-updates.md) · [Dependency audit](plugin-updates.md#dependency-audit) · [Fork integrations](integration-checks.md#changing-a-fork-integration) · [AutoSession checks](integration-checks.md#checking-an-auto-session-upgrade) |
| Compare performance | [Startup measurements](performance.md#paired-editor-measurements) · [Bufferline](performance.md#measure-bufferline-redraws-under-diagnostic-load) · [Scoper](performance.md#measure-scoper-explorer-filtering) |
| Maintain CI or cut a release | [CI and pre-commit checks](#enforcement-ci--pre-commit-hook) · [Action pins](#update-github-actions) · [Release packaging](#package-a-release) |

## Testing

For a first run, [check prerequisites](#install-the-test-runner). Start with a
single spec, a Lua file containing related tests. This command boots the real config in a headless editor and checks startup, plugin pins
and duplicate leader mappings. The first run needs Git and network access
to fetch the locked plugins. Use Neovim 0.13.0 or newer.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/config_spec.lua
```

Replace `tests/config_spec.lua` with the relevant `tests/*_spec.lua` path.
Omit that argument to run the full config suite. A missing path or a
directory without specs fails the run. Scoper has a separate runner
whose spec paths are relative to the plugin checkout.

The runner isolates each child editor. The parent can open its log before
the runner starts. If you see a log permission warning on a restricted
host, set `XDG_STATE_HOME` to a private writable directory outside the
checkout before launching Neovim. A startup prompt can consume test input.

| Command | What it does |
| --- | --- |
| `make check` | Runs `make lint` (Luacheck) and `make fmt-check` (StyLua) on Lua sources, scripts and tests. |
| `make format` | **Rewrites files in place.** Review the diff afterwards. |
| `make check-docs` | Verifies plugin and Node inventories, layout, mappings, commands, version, templates, guide links and generated keymap index. |
| `make check-performance` | Tests report statistics, compatibility, C++ fixtures, process cleanup and the native seed import offline. |
| `make check-actions` | Checks GitHub Actions pins and tests the updater offline. |
| `make check-dependencies` | Checks plugin pins and Node requirements, then runs both auditors’ offline tests. |
| `make test` | Runs the Git editor and profile launcher tests, then the full config suite through `tests/run.lua`. |
| `make test-scoper` | Runs the standalone suite at the locked scoper-lua revision. |
| `make test-seed` | Tests offline installation with Python and a simulated Neovim executable. |
| `make all` | Runs `check`, `check-docs` and `test`. This is also the default for `make`. |
| `make ci` | Runs the checks and all three suites in the [Makefile](../../Makefile), including Scoper and offline installation. |
| `make hooks` | Enables the [optional pre-commit hook](#enforcement-ci--pre-commit-hook) in this clone. |

### Install the test runner

The Lua suites fetch their own Plenary test runners on first use. The host
uses the same Lazy-managed Plenary fork for plugins and tests. Standalone
Scoper caches its own pinned fork. For linting and formatting, see the
[tool setup reference](../getting-started/setup-reference.md#optional).
Use Python 3.9+ for the launcher tests and a POSIX shell such as Git Bash
for the documentation checks. Keep `git` and `nvim` on PATH for the child editors.
Override a tool path with a Make variable such as `make check-docs PYTHON=python`.

Both suites use temporary config and state directories. The host copies the
checkout's runtime files, including uncommitted changes, and its lockfile.
Only deliberate updates should rewrite that copy. The tests ignore private
`local.lua` and `local.json` files. Both entry points clear inherited
startup commands, RPC addresses, remote-plugin manifests, Scoper overrides
and Git paths such as `GIT_DIR` and `GIT_INDEX_FILE`. This keeps fixture
writes out of the calling repository, even inside a Git hook. The host
runner switches to a temporary home after plugin setup. Dependencies
persist under `stdpath("cache")/config-tests/` for later runs.

[tests/run.lua](../../tests/run.lua) starts Neovim with `--noplugin` to
isolate it from user packages. [tests/minimal_init.lua](../../tests/minimal_init.lua)
then enables `'loadplugins'` so Lazy can start. Specs run sequentially
to avoid competition for the plugin cache and short UI deadlines. The
test initializer disables automatic parser and tool installs. Installer
specs supply their own tasks. If setup fails, read the child editor's
traceback before investigating assertions in the spec.

Single-spec and directory runs both require a completion record from
Plenary. Let the spec return normally. An early `:qa` can exit with code
zero and leave tests unfinished. If you see `No test results`, check
the child output for a premature quit or a failure to write the report.

When testing a fuzzy picker, use a distinctive filename in the
query. A short query can match the random directory shared by all rows.

### Synchronize host fixtures

Wait for a result the next step actually needs. Keep the timeout as a failure
bound. Use [drain.lua](../../tests/fixtures/drain.lua) only for work already
queued with `vim.schedule`. Timers, nested callbacks and other processes need
their own observable condition. A test for a premature edit during a key chord
must still exercise the full mapping timeout.

- For embedded editors, [embedded.lua](../../tests/fixtures/embedded.lua)
  waits through false, nil and the truthy RPC sentinel `vim.NIL`. Use the
  returned value directly for a transient label. Assert a normal exit with
  `quit`, use `crash` only for a deliberate interruption, and call `stop` in
  teardown. Each editor owns its exit callback.
- Linux [restart tests](../../tests/git_review_handoff_spec.lua) run each
  native `:restart!` under a [Python 3.9+ supervisor](../../tests/fixtures/restart_editor.py).
  It uses the Linux child subreaper flag to adopt a detached editor when
  the outgoing editor exits first. Wait for the supervisor before reading
  the report. The replacement can publish its result while still running.
- For a paused writer, [barrier.lua](../../tests/fixtures/barrier.lua) publishes
  a complete payload by closing a temporary sibling and renaming it. Give each
  signal a fresh path and a single writer. `await` returns the validated line
  or reports an early child exit. For `vim.system` children, check both `code`
  and `signal`. A killed child can report code zero.
- To test a race, control the interleaving. The [publication tests](../../tests/barrier_spec.lua)
  inspect the gap before the first byte. The [RPC tests](../../tests/embedded_spec.lua)
  have a real child return nil, false and then a unique label on successive calls.

### Run without Make

Run these commands separately in Bash, Zsh, Fish, cmd.exe or PowerShell.
Substitute `python` or `py -3` if needed. Start with the three commands
that make up `make test`.

```sh
python3 tests/bootstrap_git_test.py
python3 tests/profile_launcher_test.py
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua
```

For Scoper, offline seed tests, lint and formatting, run

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run_scoper.lua
python3 -m unittest discover -s tests -p "offline_seed_test.py"
luacheck init.lua lua scripts tests
stylua --check init.lua lua scripts tests
```

For the equivalent of `make check-docs`, run these commands in a POSIX
shell such as Git Bash from the repository root.

```sh
python3 scripts/audit-dependencies.py offline --check-docs
python3 scripts/audit-node-requirements.py offline --check-docs --actionable
sh scripts/check-docs.sh
python3 -m unittest discover -s tests -p "docs_guard_test.py"
```

### Verify test dependencies after a fork update

CI keys the host and native smoke caches separately by OS, architecture,
Neovim version and the digest from `offline --cache-key`. The digest covers
every checkout's Lazy name, repository, branch and commit. Switching forks
at a shared commit changes it. Editing mappings, comments or plugin options
leaves it alone. The portable key also covers the smoke script. Bump the
relevant cache prefix in `.github/workflows/ci.yml` when a build change
requires recreating untracked artifacts at unchanged pins.

The host runner compares installed Git revisions against the checkout’s
`lazy-lock.json` before loading the test cache and checks new installs again
before running specs. For an invalid pin, check the source lockfile first.
Each key must name one plugin directory and each commit needs 40 hexadecimal
digits. Run `make check-inventory` before replacing any cached checkouts.

`tests/plugin_revisions.lua` overlaps at most four local
Git checks, waits for all of them and sorts the errors by plugin. A revision
mismatch or a tracked change in the index or working tree stops both
single-spec and full runs. Untracked build outputs are ignored. The
standalone Scoper launcher also checks tracked changes when Git is
available. Portable smoke can restore its own dedicated cache and verifies
the result against the same source lock.

For a full `make ci` run, leave `NVIM_OFFLINE` unset. Some tests simulate
online installs and check the resulting prompts. To prevent Git from
reaching the network after warming both caches, run
`GIT_ALLOW_PROTOCOL=file make ci` in a POSIX shell. This permits the local
Git repositories used by the bootstrap and upgrade tests.

- [ ] **Missing checkout.** With `NVIM_OFFLINE=1`, the host and Scoper
  runners stop if their checkout is missing. Prepare the relevant suite
  online with that variable unset, then retry offline.
- [ ] **Stale or modified checkout.** Stop other test runs. Inspect the
  reported changes and move the affected **test checkout** aside before
  retrying online. Leave your editor’s data directory alone.
- [ ] **Missing plugin help.** After verifying the pins, the host runner
  builds a missing `doc/tags` from the plugin’s `doc/*.txt` files. It
  leaves existing indexes alone. If a tag still fails, check the provider
  and the index in the test cache. Rerun `tests/workflow_guides_spec.lua`
  and expect each tag to open the matching plugin help file.

### What the suites exercise

- [Config startup](../../tests/config_spec.lua) verifies that Lazy loaded
  plugin specs, matches the resolved plugins against the shipped lockfile,
  checks key descriptions and confirms that Scoper registered its commands.
- **Duplicate leader mappings.** During startup, `tests/minimal_init.lua`
  records global calls to `nvim_set_keymap`. The spec counts each Lazy
  `keys` entry once to allow for Lazy replacing its temporary mappings.
  Registering the same leader key twice in one mode fails the test.
  Check buffer-local mappings, prefix conflicts and later plugin callbacks
  separately.
- [Behavior regressions](../../tests/behavior_spec.lua) cover buffer
  deletion, debugger fallbacks, big files, swap recovery, folds, formatting
  and other editing operations. Check the file's `describe` blocks for
  individual cases. Feature-specific specs cover [integration behavior](architecture.md#integration-ownership).
- [clangd initialization](../../tests/clangd_initialization_spec.lua)
  checks the effective command and the JSON sent to a stdio peer with
  the locked LSP and completion plugins. It runs without LLVM. For
  real edits and latency checks, see [live clangd verification](integration-checks.md#check-scoper-with-a-live-clangd).
- [Overview scrollbar](../../tests/scrollbar_spec.lua) checks rendered signs
  and comparison lifetimes. The [Insert fixture](../../tests/fixtures/scrollbar_insert.lua)
  also runs in native smoke. It warms up editing plugins, counts actual
  Insert exits and compares `TextChangedI` registrations **before** the next
  edit can consume pending listeners. Run `python3 scripts/portable-smoke.py --stress`
  for 3,000 empty visits using `i`, `a` and `A`. Check the star during typing
  and after toggling `latestchange`. See [scrollbar updates](architecture.md#scrollbar-updates).
- [Offline installation](../../tests/offline_seed_test.py) uses temporary
  directories and a simulated Neovim executable. It checks path traversal,
  unsafe links, duplicate entries, size limits, checksums, lockfiles and
  platform mismatches. It also verifies that `--force` backs up existing
  files, a failed swap rolls back, and a crash, timeout or missing report
  fails the completeness check. Kit tests inject corrupt transfers, failed
  moves and failed verification, then check the original bytes and user data.
  Separate Python processes exit mid-rename during backup, deployment,
  rollback and recovery. Tests also cover a second installer competing for
  the lock and two editors holding the same profile open across launch.
  [Offline startup](../../tests/offline_mode_spec.lua) checks the real plugin
  options and recovery without Lazy. The [native smoke fixture](../../tests/manual/seed_roundtrip.py)
  builds a Core kit from a clean checkout and installs it under network
  restrictions with PowerShell and cmd on Windows or zsh and Bash on macOS.
  It interrupts a real update after moving the config, recovers from the
  transfer folder, corrupts a plugin and checks that update repairs the
  original bytes without changing a saved session.
  For language tools, repeat the [kit guide](../workflows/offline-install.md)
  with a disposable user account and open a C++ file offline. Check clangd
  hover, formatting and parser highlighting before exercising rollback.
- [Scoper](https://github.com/abhi-k9/scoper-lua/blob/0a1ea6df90b6ddf11fbfff138cd0bc4a48584437/docs/neovim.md#testing)
  tests state, paths, picker backends, per-project clangd restarts,
  `:Scoper*` commands and directory changes. Windows case-insensitivity
  tests run on every OS. The launcher uses a detached checkout under
  `stdpath("cache")/config-tests/`. Run one Scoper spec with the following command.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run_scoper.lua tests/state_contract_spec.lua
```

### Check Gitsigns preview lifetimes

Run the [standalone probe](../../tests/manual/gitsigns_namespaces.lua) with
a path to the plugin checkout. It creates a disposable Git repository and
loads only Gitsigns. Native smoke runs it against the verified cache.

```sh
nvim --headless -u NONE -i NONE -l tests/manual/gitsigns_namespaces.lua /path/to/gitsigns.nvim
```

At `af9d944`, the default 400 clean split/redraw/close cycles take
`gitsigns_removed_win_*` from 1 to 401 names. Detach leaves 401 names,
zero virtual lines and no extra window-close handlers. Add `--check` after
the path to require a flat count when evaluating an upstream fix. This
stricter assertion fails at the current pin. For a local stress run, pass
`--cycles=10000`. Keep the larger count out of routine CI.

The JSON samples give Lua heap before and after collection (`heap` and
`collected`) and resident memory (`rss`, when available), all in KiB.
The probe checks for leftover marks, extra `WinClosed` handlers and active
timer or process growth separately from the optional name check. Both
handle checks use a zero polling interval so `vim.wait()` does not count
its own timer. If `initial diff did not settle` appears, check that Git
and Gitsigns can finish the first diff before measuring splits. If
`active processes or timers did not settle` appears, compare `timers` and
`processes` with `before` and repeat in a fresh editor. The probe prints
`detached` before allowing two seconds for pending work to finish.

For rendered cells and window isolation, run `tests/scrollbar_spec.lua`
with the host runner.
See [interpreting namespace growth](performance.md#gitsigns-namespace-growth)
before comparing memory figures.

[The renderer](https://github.com/lewis6991/gitsigns.nvim/blob/af9d944f1975414b5642cc189fb80af65f04d547/lua/gitsigns/deleted_preview.lua#L398-L411)
allocates a namespace before checking for preview state, even with
`show_deleted` off. Closing a window clears its marks, scope and Lua entry.
[Neovim retains the name](https://github.com/neovim/neovim/blob/v0.13.0/src/nvim/api/extmark.c#L37-L86)
until exit. No supported Gitsigns setting skips that allocation while
keeping the normal signs. The on-demand `<leader>gp` preview uses its own
namespace.

[Upstream PR #1643](https://github.com/lewis6991/gitsigns.nvim/pull/1643)
delays allocation until deleted lines are visible and reuses a slot only
after clearing the old marks and window scope. Two views of the same file
can have different visible hunks and line numbers. Check both views again
after closing and reopening a split before adopting a future revision.

Keep the same buffer attached during the split loop. With this pin,
explicitly detaching and reattaching a loaded buffer 40 times left 41
`gitsigns.attach` write handlers and dispatched one edit 41 times. Ordinary
split churn kept one handler. To check this separately, count buffer-local
`BufWritePre` handlers in the `gitsigns.attach` group before and after
reattaching. The [attachment code](https://github.com/lewis6991/gitsigns.nvim/blob/af9d944f1975414b5642cc189fb80af65f04d547/lua/gitsigns/attach.lua#L424-L447)
registers buffer callbacks and a write handler on each attach. Avoid
cycling attachment as a cleanup strategy.

## Finding the code behind a feature

Trace a [shortcut](architecture.md#adding-a-discoverable-shortcut) or a
[setting](architecture.md#adding-a-setting) from its definition to the
running editor. Check [integration ownership](architecture.md#integration-ownership)
before moving behavior across a plugin boundary.

## Dependency audit

Run `make check-dependencies` for an offline check. For new releases, use
the [read-only audit](plugin-updates.md#dependency-audit) and check
[Node requirements](plugin-updates.md#verify-node-requirements) separately.

## Paired editor measurements

`make check-performance` tests the reporting tools. To time the editor,
[compare two revisions](performance.md) with the same fixtures and runner.
For a live server run `python3 scripts/portable-smoke.py --cpp smoke`
after installing the [optional C++ dependencies](performance.md#long-running-c-sessions).
Ordinary checks require neither clangd nor a large project. The process
counter tests skip without psutil.

To extend the C++ workload, generate deterministic inputs in
[cpp_fixture.py](../../scripts/cpp_fixture.py), add an asserted editor
operation to [cpp_session.lua](../../tests/manual/cpp_session.lua) and
schedule it from [cpp_session.py](../../scripts/cpp_session.py). Keep
OS observations outside timed Lua operations. Shared lifecycle counters
belong in [portable_resources.lua](../../tests/manual/portable_resources.lua).
Run `make check-performance` and a live smoke check afterwards.

## Stabilization checklist

For the editing shortcuts, run `lsp_lifecycle_spec.lua`, `neoscroll_spec.lua`,
`splitjoin_spec.lua`, `build_label_spec.lua`, `diagnostic_filter_spec.lua`,
`permalink_spec.lua` and `quickfix_history_spec.lua` with the single-spec
runner above. Use synthetic repositories and intercept browser and clipboard
calls. Test a detached HEAD and a canceled remote choice.

Use `git ls-files` to inventory tracked sources, including hidden files.
Use `git status --short` to catch new files. Keep generated outputs in
sync with their sources and leave private profiles, logs, seeds and build
caches out of the review.

- [ ] **Startup and plugins**
  Compare `init.lua`, `lua/config/`, `lua/plugins/`
  and the lockfile. Check the [dependency audit](plugin-updates.md#dependency-audit), explicit
  commits and version constraints before testing a clean install.
- [ ] **Input and UI**
  Exercise local and global mappings with and without
  the owning plugin loaded. Check [fork integrations](integration-checks.md#changing-a-fork-integration),
  cancellation, focus changes, tab switches and hidden buffers.
- [ ] **Guides and templates**
  Follow the README and help links. Check
  `doc/`, `docs/` and templates against the actual commands. Regenerate
  the shortcut index and run `make check-docs`.
- [ ] **Privacy and automation**
  Review offline packaging, diagnostic output,
  ignore rules, hooks and workflow permissions. Verify [action pins](#update-github-actions)
  and [diagnostic privacy](integration-checks.md#check-diagnostic-privacy) with synthetic data.
- [ ] **Tests and fixtures**
  Run the affected specs, `make ci` and
  `python3 scripts/portable-smoke.py --stress --cycles 100` in isolated
  profiles. Record native-only checks separately. Compare the final diff
  with current upstream changes, especially other lockfile updates.

## Enforcement: CI + pre-commit hook

[GitHub Actions](../../.github/workflows/ci.yml) runs the following checks on
pull requests and on pushes to `main` or `master`. Neovim jobs use v0.13.0,
the minimum version in `init.lua`. Run `make ci` for local coverage.
Hosted jobs also exercise native platform behavior.

| Job | What runs |
| --- | --- |
| Lint and docs on Ubuntu | `make check`, then `make check-docs check-actions check-performance check-dependencies`. |
| Full config on Ubuntu | `make test` with StyLua, the Tree-sitter CLI, ripgrep, fd and ImageMagick available. Pending Plenary cases appear in the job summary. |
| Scoper on Ubuntu and Windows | The locked suite with ripgrep and the native Diffview+ path check. Windows also checks DAP process creation, image opening, window context and Scope session restoration. |
| Offline install on Ubuntu, Windows and macOS | The same Python tests as `make test-seed`. Windows runs a relocated Python launcher from the runner's bundled pip resources. |

See [CI troubleshooting](ci-troubleshooting.md#automatic-checks-execution-bounds-and-failure-visibility)
for time limits, failure annotations and reproduction steps.

Select a [C++ profile](ci-troubleshooting.md#manual-c-checks) for the
dedicated clangd jobs. Leave **cpp** at **none** when you manually
dispatch **Actions → CI → Run workflow** for the native Windows and
macOS UI and offline-seed checks. The same dispatch runs a separate Windows
job for live clangd reloads and CodeLLDB launches with a PDB. The **stress**
checkbox adds 25 UI lifecycle cycles. Enabling **performance** adds Linux and
five cold/warm pairs per platform, with 100 cycles if stress is selected.
The macOS seed and routine smoke jobs use the standard macOS 26 Intel pool
to avoid Arm64 queue cancellations. Performance runs keep the Arm64 runner
so comparisons use the same architecture.
See the [native checks guide](ci-troubleshooting.md#manual-native-smoke-and-stress-checks)
for the job limits and local UI command.

### Check staged files before committing

Run `make hooks` once per clone to point Git's `core.hooksPath` at
`.githooks`. If you already use a custom hooks directory, record its
value first so you can restore it. Otherwise, undo the setting with
`git config --unset core.hooksPath`.

The [pre-commit hook](../../.githooks/pre-commit) uses a temporary copy of
the Git index, including the staged tool settings. It runs Luacheck and
StyLua on staged Lua files and checks the guides. With Python, it also
compares the staged shortcut sheet with its generated index and checks
the offline plugin and Node inventories. If the index is stale, run
`python3 scripts/keymap-index.py` and stage both files. Fixing only the
working copy leaves the staged check failing.
If Luacheck, StyLua or Python is missing, the hook warns and skips the
affected check. CI requires all three tools.

Use `make check` to lint and check formatting in the working tree. Surround
intentionally aligned tables with `-- stylua: ignore start` and
`-- stylua: ignore end`. Check the diff after running `make format`.

### Update GitHub Actions

CI actions are pinned to full commit SHAs. Their comments record the selected
update tags; updates happen only when you run the updater with authenticated
GitHub CLI access:

```sh
python3 scripts/update-ci-actions.py --dry-run
python3 scripts/update-ci-actions.py
# To move one action to a new major explicitly:
python3 scripts/update-ci-actions.py --ref actions/checkout=v8
make ci
git diff -- .github/workflows/
```

Commit and push the reviewed diff when ready. `--check` and `make check-actions`
work offline. They check block-style `uses` entries in every `.yml` and `.yaml`
workflow, including the scheduled dependency report. Workflows sharing an
action repository and update tag must agree on the commit. Put the update
tag first in the comment, as in `# v7 keep until the runner upgrade`.
The updater preserves the note and quotes. It resolves each pair once,
checks for concurrent edits before writing and replaces each changed file
atomically. If interrupted, inspect the diff and
rerun the check. This pins the action source, while tools downloaded
by actions, Mason and parser versions keep their existing update policies.

## Package a release

- [ ] **Identify the build.** After CI passes, create and push an annotated
  version tag on the tested `main` commit. Run `git rev-list -n 1 TAG`
  with your tag. The printed SHA should match that commit.
- [ ] **Check the draft.** Create an empty release draft for the same tag.
  Confirm its target is the full tested SHA. Record the numeric draft ID.
- [ ] **Package.** Run **Package draft release** from `main` with the tag
  and draft ID. Check that the workflow verified the tag, draft target,
  workflow commit and extracted files. If upload was interrupted, inspect
  the draft before retrying.
- [ ] **Verify the downloads.** The draft should still be unpublished and
  contain `nvim-config.zip` and `nvim-config.zip.sha256`. Download both.
  [Verify the checksum](../workflows/release-archives.md#verify-the-download)
  and [check the extracted layout](../workflows/release-archives.md#stage-the-files)
  before publishing.

For a private transfer, run `git archive --format=zip --prefix=nvim/ -o ../nvim-config.zip HEAD`
from the repository root with an unused output name. Substitute a tested tag
for `HEAD` if needed. This includes only committed files. From the archive's
directory, write the matching checksum with `sha256sum nvim-config.zip > nvim-config.zip.sha256`
on Linux, `shasum -a 256 nvim-config.zip > nvim-config.zip.sha256` on macOS,
or the following in PowerShell on Windows.

```powershell
$hash = (Get-FileHash -LiteralPath ./nvim-config.zip -Algorithm SHA256).Hash
"$hash  nvim-config.zip" | Set-Content -Encoding ascii -LiteralPath ./nvim-config.zip.sha256
```

Transfer the pair with a [seed built for the same lockfile](../workflows/offline-seed.md#build-a-manual-seed-online)
when the destination is offline.

### Profile launcher

Run `python3 tests/profile_launcher_test.py -v` with Neovim on PATH.
The fixture creates matching sibling directories, launches real editors
and checks which startup and runtime scripts ran. A zero exit code alone
can hide a lookup in the wrong directory. It also checks the physical
destinations of XDG writes, concurrent starts, restarts and conflicts.
For direct paths the alias store must stay absent. With `--no-links`,
ambiguous names must fail before the editor starts or creates any folders.
These tests run in `make test` and in the native Windows and macOS jobs.
Run `tests/config_runtime_spec.lua` through the host runner for a second
check with the full config, pinned plugins and a devicons reload.

### First parser discovery

The same spec and native smoke run [cold_install.lua](../../tests/fixtures/cold_install.lua)
in a separate editor. It forces a plugin install during discovery, then
primes a failed parser lookup. The real `:TSInstall` command creates the
storage for a local fixture. A renamed copy of the bundled Lua parser
stands in for the build, so the test needs no compiler or network. Loading
it by name must succeed before a restart or any further plugin load.

### First launch from Git

Run `python3 tests/bootstrap_git_test.py` with Neovim and Git on PATH.
It uses only local repositories. Each editor checks its inherited Git
environment. The parent checks both indexes, committed content and
pending edits. Native smoke includes the same hooks, rebase and concurrent
migration checks. The failed migration case verifies one actionable error
and a successful retry. Run `tests/bootstrap_spec.lua` for simulated
publication races, dangling links and cleanup after a failed rename.
Use `tests/lock_upgrade_spec.lua` for a pull followed by an immediate restore.
For a pin change, use a disposable profile to [check the migration](../workflows/install-update-uninstall.md#migrate-the-plugin-manager)
from each supported pin and test a fresh offline kit.
