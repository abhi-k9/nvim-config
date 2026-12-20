# Testing and development

Run commands from the repository root unless a step says otherwise. For a
walkthrough of your first change, start with [Contributing](contributing.md).

| If you want to… | Start here |
| --- | --- |
| Check a change locally | [Run one test or choose a Make target](#testing) · [Run without Make](#run-without-make) |
| Diagnose a failure | [Test cache and pin mismatches](#verify-test-dependencies-after-a-fork-update) · [CI troubleshooting](ci-troubleshooting.md) |
| Change a feature | [Find the owning module](#finding-the-code-behind-a-feature) · [Add a shortcut](#adding-a-discoverable-shortcut) |
| Update a plugin | [Dependency audit](#dependency-audit) · [Fork integrations](#changing-a-fork-integration) · [AutoSession checks](#checking-an-auto-session-upgrade) |
| Compare performance | [Startup measurements](#paired-editor-measurements) · [Bufferline](#measure-bufferline-redraws-under-diagnostic-load) · [Scoper](#measure-scoper-explorer-filtering) |
| Maintain CI or cut a release | [CI and pre-commit checks](#enforcement-ci--pre-commit-hook) · [Action pins](#update-github-actions) · [Release packaging](#package-a-release) |

## Stabilization checklist

Use `git ls-files` to inventory tracked sources, including hidden files.
Use `git status --short` to catch new files. Keep generated outputs in
sync with their sources and leave private profiles, logs, seeds and build
caches out of the review.

- [ ] **Startup and plugins**
  Compare `init.lua`, `lua/config/`, `lua/plugins/`
  and the lockfile. Check the [dependency audit](#dependency-audit), explicit
  commits and version constraints before testing a clean install.
- [ ] **Input and UI**
  Exercise local and global mappings with and without
  the owning plugin loaded. Check [fork integrations](#changing-a-fork-integration),
  cancellation, focus changes, tab switches and hidden buffers.
- [ ] **Guides and templates**
  Follow the README and help links. Check
  `doc/`, `docs/` and templates against the actual commands. Regenerate
  the shortcut index and run `make check-docs`.
- [ ] **Privacy and automation**
  Review offline packaging, diagnostic output,
  ignore rules, hooks and workflow permissions. Verify [action pins](#update-github-actions)
  and [diagnostic privacy](#check-diagnostic-privacy) with synthetic data.
- [ ] **Tests and fixtures**
  Run the affected specs, `make ci` and
  `python3 scripts/portable-smoke.py --stress --cycles 100` in isolated
  profiles. Record native-only checks separately. Compare the final diff
  with current upstream changes, especially other lockfile updates.

## Testing

Start with a single spec, a Lua file containing related tests. This command
boots the real config in a headless editor and checks startup, plugin pins
and duplicate leader mappings. The first run needs Git and network access
to fetch the locked plugins. Use Neovim 0.13.0 or newer.

```sh
nvim --headless --noplugin -u NONE -l tests/run.lua tests/config_spec.lua
```

For a host setting, run the focused inspection checks as well.

```sh
nvim --headless --noplugin -u NONE -l tests/run.lua tests/settings_inspection_spec.lua
```

The consumer owns runtime defaults and invalid-value behavior. Keep the
on-demand [inventory](../../lua/config/settings_schema.lua) in sync when
adding a setting. Record the accepted shape, a safe default description,
read timing and any inherited key. Prefer a pure consumer helper for
derived defaults, as with search visibility. The spec checks literal
settings readers, simple defaults and both shipped templates. Add explicit
examples for dynamic keys and precedence.

[Settings](../../lua/config/settings.lua) owns matching and merging.
[Validation](../../lua/config/settings_validate.lua) checks the loaded layers
and static conflicts. The [report](../../lua/config/settings_report.lua)
only formats safe summaries. Never run user code to improve a preview or
print raw errors, environment values or plugin data. Exercise new extension
points with a callback that records calls and a synthetic private value.

Replace `tests/config_spec.lua` with the relevant `tests/*_spec.lua` path.
Omit that argument to run the full config suite. A missing path or a
directory without specs fails the run. Scoper has a separate runner
whose spec paths are relative to the plugin checkout.

| Command | What it does |
| --- | --- |
| `make check` | Runs `make lint` (Luacheck) and `make fmt-check` (StyLua) on Lua sources, scripts and tests. |
| `make format` | **Rewrites files in place.** Review the diff afterwards. |
| `make check-docs` | Verifies the plugin inventory, layout, mappings, commands, version, templates, guide links and generated keymap index. |
| `make check-performance` | Tests report statistics, compatibility and the native seed import offline. |
| `make check-actions` | Checks GitHub Actions pins and tests the updater offline. |
| `make check-dependencies` | Validates plugin declarations and pins, then tests the dependency auditor offline. |
| `make test` | Runs the full config suite through `tests/run.lua`. |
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
Python 3 and a POSIX shell such as Git Bash run the documentation checks.
Override a tool path with a Make variable such as `make check-docs PYTHON=python`.

Both suites use temporary config and state directories. The host copies the
checkout's runtime files, including uncommitted changes, and its lockfile.
Lazy can rewrite that copy during installation. The tests ignore private
`local.lua` and `local.json` files. Dependencies persist under
`stdpath("cache")/config-tests/` for later runs.

[tests/run.lua](../../tests/run.lua) starts Neovim with `--noplugin` to
isolate it from user packages. [tests/minimal_init.lua](../../tests/minimal_init.lua)
then enables `'loadplugins'` so Lazy can start. Specs run sequentially
to avoid competition for the plugin cache and short UI deadlines. The
test initializer disables automatic parser and tool installs. Installer
specs supply their own tasks. If setup fails, read the child editor's
traceback before investigating assertions in the spec.

In a directory run, Plenary gives each child a temporary directory and
expects a completion record. Let the spec return normally. An early
`:qa` can exit successfully while leaving tests unfinished, which fails
the run. When testing a fuzzy picker, use a distinctive filename in the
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
- For a paused writer, [barrier.lua](../../tests/fixtures/barrier.lua) publishes
  a complete payload by closing a temporary sibling and renaming it. Give each
  signal a fresh path and a single writer. `await` returns the validated line
  or reports an early child exit. For `vim.system` children, check both `code`
  and `signal`. A killed child can report code zero.
- To test a race, control the interleaving. The [publication tests](../../tests/barrier_spec.lua)
  inspect the gap before the first byte. The [RPC tests](../../tests/embedded_spec.lua)
  have a real child return nil, false and then a unique label on successive calls.

### Run without Make

Run these commands separately in a POSIX shell, cmd.exe or PowerShell.

```sh
nvim --headless --noplugin -u NONE -l tests/run.lua
nvim --headless --noplugin -u NONE -l tests/run_scoper.lua
luacheck init.lua lua scripts tests
stylua --check init.lua lua scripts tests
```

For the equivalent of `make check-docs`, run these commands in a POSIX
shell such as Git Bash from the repository root.

```sh
python scripts/audit-dependencies.py offline --check-docs
sh scripts/check-docs.sh
python -m unittest discover -s tests -p "docs_guard_test.py"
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
before running specs. `tests/plugin_revisions.lua` overlaps at most four local
Git checks, waits for all of them and sorts the errors by plugin. Missing
checkouts can be installed. An invalid checkout or a revision mismatch stops
both single-spec and full runs. Stop
other test runs, move the **test-only** plugin directory printed by the error
aside and rerun the command with network access. Leave your editor’s data
directory alone. The host checks HEAD plus staged and unstaged tracked
changes. It ignores untracked build outputs. The standalone Scoper launcher
also checks tracked changes when Git is available. The portable smoke preparation step can restore its own
dedicated cache and verifies the result against the same source lock.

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
  individual cases. Feature-specific specs cover [integration behavior](#integration-ownership).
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
- [Scoper](https://github.com/abhi-k9/scoper-lua/blob/87a344ced2f096fc8409b3f0b9d462764a0184b6/docs/neovim.md#testing)
  tests state, paths, picker backends, per-project clangd restarts,
  `:Scoper*` commands and directory changes. Windows case-insensitivity
  tests run on every OS. The launcher uses a detached checkout under
  `stdpath("cache")/config-tests/`. Run one Scoper spec with the following command.

```sh
nvim --headless --noplugin -u NONE -l tests/run_scoper.lua tests/state_contract_spec.lua
```

### Verify Neo-tree external search

Use a temporary project and an attached UI. Keep an unsaved source buffer
open. In Neo-tree, press `/`, type a distinctive filename, replace the
query and clear the filter. Check the results, focus and draft after
switching roots and tabs. Include a dotfile named in `always_show`.

The upstream `tests/neo-tree/sources/filesystem/filter_external_spec.lua`
suite also exercises cancellation in teardown. Run it against the installed
Plenary revision. When testing a revision that exposes numeric PIDs, use a
disposable editor with a logging shell that intercepts `kill` and `taskkill`.
A successful suite alone cannot prove that a saved PID is safe to signal.

Check both cases before removing the
[search warning](../configuration/search-session-configuration.md#roots-and-visibility).

- **Cancellation.** Neo-tree `0375b1b` treats Plenary's `job.pid` method as
  a number. Hold one search open, replace it, and check that the first
  callback cannot cancel the second search or a search in another tab.
  Plenary's [`job:shutdown()`](https://github.com/abhi-k9/plenary.nvim#plenaryjob)
  closes pipes and finishes callbacks. Its exit watcher collects the child
  when it exits. Signalling a saved PID afterwards can affect a different
  process. Leave cancellation to the search owner.
- **Late completion.** Hold the filesystem search's `on_exit` callback after
  `fd` returns a match. Clear the filter, close the sidebar, then release
  the callback. Repeat with the callback delivered before closing and
  again with it discarded. In all three cases, check that clearing the
  filter succeeds, the tree stays closed, focus stays in the source
  window, and both the draft and original file contents survive.

### Verify Ruff initialization

```sh
nvim --headless --noplugin -u NONE -l tests/run.lua tests/ruff_initialization_spec.lua
```

A local Neovim process stands in for the server and records the first
JSON-RPC request over stdio. Check the wire data after Neovim merges the
runtime configuration and overrides. An empty Lua table can encode as an
array. The default request omits `initializationOptions`. The second start
must preserve explicit settings, including false values and lists.

For a real-server check, open a Python project with Ruff and Pyright
installed. Verify both clients with `:checkhealth vim.lsp`. Try a type
error, an unused import and unsorted imports, then check hover and format
the buffer. Run `:lsp restart ruff` and check `:log lsp` for new invalid
client settings warnings. Repeat with each supported project file described
in [Python provider coordination](../configuration/tooling-configuration.md#python-provider-coordination).

### Verify format and workspace reports

```sh
nvim --headless --noplugin -u NONE -l tests/run.lua tests/format_info_spec.lua
nvim --headless --noplugin -u NONE -l tests/run.lua tests/workspace_info_spec.lua
```

The format spec uses real Neovim LSP clients with a controlled transport.
On POSIX it also records synthetic formatter processes launched by Conform
and verifies that the reports launch none. When adding a formatter, keep
the filetype list in the plugin spec. Review its command, working directory
and condition before allowing inspection to query it. An unrecognized hook
should leave the plan indeterminate. Keep PATH hints separate from the
loaded plugin's decision and avoid resolving Lazy functions or registry
metadata just to display a report.

The interactive workspace report defers user resolvers. Its programmatic
`snapshot(win, buf)` still resolves paths for callers that request them.
Pass the original window and buffer through refresh and check their identity
before querying providers. Never use a focused report buffer as the source.

## Dependency audit

Run from the checkout without starting Neovim. The default mode only reads
shipped files. It checks literal Lazy repository names, aliases, adjacent
branch and commit fields and the bootstrap against the lock. Keep identity
fields at the start of a spec. Dynamic declarations and whether a dependency
is still used at runtime need human review.

```sh
make check-dependencies
python3 scripts/audit-dependencies.py offline --json
python3 scripts/audit-dependencies.py offline --cache-key
python3 scripts/audit-dependencies.py offline --resolve scope.nvim
python3 scripts/audit-dependencies.py all
python3 scripts/audit-dependencies.py maintained
python3 scripts/audit-dependencies.py forks
python3 scripts/audit-dependencies.py updates --json
```

Both `make check-docs` and `make check-dependencies` run `make check-inventory`.
This checks the documented plugin sources against the lock and the
[Node release table](#verify-node-requirements) against runtime evidence.
Run both targets in one Make invocation to share the check.

Use `--resolve NAME` with a lockfile key to print the GitHub repository
and full commit for one plugin. The native Diffview+, Mason and Scope fixtures
use this lookup so a fork change also changes their checkout source.
An unknown name or any inventory error stops the fetch.

The online modes use public GitHub metadata. Set `GH_TOKEN` or `GITHUB_TOKEN`
in the environment for larger scans. The weekly **Dependency report** workflow
also accepts manual runs. It uses a read-only token. The scan stops at 250
requests, ten pages of public repositories or a rate limit. Check warnings
before interpreting an empty updates list. Incomplete remote evidence stays
advisory. Local integrity errors fail the check.

- `new` counts locked-branch commits absent from the lock. `lock_only` counts
  the reverse. Review branch mismatches, archives, renames and explicit pins
  before considering a change. Blink completion tracks releases.
- `fork_only` and `upstream_only` compare default branches. Both positive
  indicates divergence. Inspect the commits for equivalent patches. A count
  alone cannot establish a missing fix.
- Unused candidates include public Lua forks, matching repository names
  and known exceptions. Diffview+ deliberately uses upstream. Scoper Lua
  is standalone. Review branches are outside this scan.

The report never edits a checkout or authorizes an upgrade. Check the
maintained repository's CI, test a candidate against the host and review the
pin and any matching source links together.

## Finding the code behind a feature

Start in [init.lua](../../init.lua) for the load order. Each spec in
`lua/plugins/` names the dependency, its load triggers, mappings and setup
options. Follow its `require("config.…")` calls into `lua/config/` for the
behavior the host supplies. The [repository layout](../configuration/config-reference.md#layout)
lists the host entry points. [Scoper's Lazy spec](../../lua/plugins/scoper.lua)
configures the external [scoper-lua plugin](https://github.com/abhi-k9/scoper-lua).

For swaps, `lua/config/autocmds/swap.lua` handles collisions at open time.
`lua/config/swap.lua` reads headers and classifies entries for both cleanup and
diagnostics. `lua/config/swap_commands.lua` owns explicit confirmation and
rechecks the approved header and owner. The final removal belongs to
`lua/config/swap_ownership.lua`. Run the process regression on a disposable
profile from the checkout root.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/fixtures/swap_ownership.lua
nvim --headless --noplugin -u NONE -l tests/run.lua tests/swap_ownership_spec.lua
```

The fixture replaces an approved swap with a real writer, checkpoints later
edits, stops that writer and recovers the new text with `nvim -r`. It runs in
Linux and Windows CI and the manual Windows and macOS smoke jobs. The Linux
spec also kills child cleaners after each filesystem transition on both
the deletion and restoration paths.

A final stat cannot bind a pathname unlink to the approved file. On Linux
`renameat2(RENAME_EXCHANGE)` and on macOS `renamex_np(RENAME_SWAP)` exchange
the current entry and an empty directory in one operation. Exclusive
`mkdir` reserves a private workspace. An open descriptor pins the inode.
After checking the acquired entry, cleanup either exchanges it back or
releases the public name with `rmdir` and unlinks only the private file.
A plain rename would let a third editor claim the name and lose its swap
when the displaced writer exits. On Windows `CreateFileW` denies concurrent
write and delete sharing during validation. `SetFileInformationByHandle`
marks that handle's file for deletion.

This requires LuaJIT FFI, native filesystem support and a trusted swap
directory. It protects against concurrent editors and cleaners, assumes
other programs leave the private directory and guard alone, and does
not ensure power-loss durability or serialize writes through existing
descriptors. Keep the [interrupted cleanup procedure](../workflows/swap-files.md#if-cleanup-was-interrupted)
in sync with changes to staging.

### Integration ownership

Start with the plugin spec for load triggers and public options. Keep a
temporary action with the feature that knows when it ends. Use a shared
helper only for decisions that must stay identical across consumers.

| Entry point | Owner | Lifetime |
|---|---|---|
| Right-click or `<leader>bm` | [Buffer menu](../../lua/config/buffer_menu.lua) | Loaded on first use. Both inputs share one current request. Rebuilding Bufferline options leaves it alone. |
| Buffer placement and closing | [Bufferline adapter](../../lua/config/bufferline.lua) | Resolves the current editor window and close policy when the action runs. Safe deletion stays in `config.util`. |
| Centered undo preview | [Atone spec](../../lua/plugins/atone.lua) | After plugin setup, a displayed float can borrow an unmapped `q`. `config.mapping_owner` releases it on hide and preserves later remaps. |
| `[q` and `]q` | [Trouble spec](../../lua/plugins/trouble.lua) | Register during `init` so quickfix navigation can run before Trouble loads. An open list takes precedence in its own tab. |
| Search roots and Scoper status | [Workspace report](../../lua/config/workspace.lua) | One public `status_snapshot()` supplies the scope root and clangd details. Ordinary actions read `snapshot()` when invoked. Neither needs to load Scoper. |
| Tool provisioning | [Mason specs](../../lua/plugins/mason.lua) | The tool installer runs its deferred check even in an empty editor. Only the LSP bridge needs both Mason and the client settings before it can enable servers. |
| Tool requirements | [Tool intent](../../lua/config/tool_intent.lua) | Health and seed checks read the same declarations. Seed checks require readable local metadata. Neither formatter execution nor client configuration starts the installers. |
| Explorer display | [Scoper adapter](../../lua/config/scoper_explorer.lua) | Markers use a name component. Only the opt-in filter borrows the renderer and releases it when switched off. |
| Save recovery | [Session panels](../../lua/config/session_panels.lua) | Sidebars belong to a tab. An in-place tree can return only to the same split and fallback buffer. |
| DAP UI visibility | [Layout adapter](../../lua/config/dap_ui_layout.lua) | The pinned UI lacks a public visibility query. Keep layout access here and discard saved indices when the UI replaces its layout list. |
| Statusline | [UI spec](../../lua/plugins/ui.lua) | Read Git counts from the buffer, Trouble mode from the window and the active scope from an already loaded Scoper. A redraw must never start a plugin. |
| Format inspection | [Save and trim policy](../../lua/config/format_policy.lua) and [report](../../lua/config/format_info.lua) | Share write exclusions and the direct LSP candidate lookup. Keep formatter selection in Conform. |
| LSP attach and format-on-save | [Buffer predicates](../../lua/config/util.lua) | Both accept ordinary drafts and skip large or virtual buffers. Formatting adds write checks. Named-file consumers keep their own size and draft rules. |

For deferred work, capture the target separately from the source window.
Check both again after changing focus because window hooks can change the
layout. For an example, run `tests/buffer_menu_split_spec.lua` with the
single-spec command below. It pauses a selection, opens another menu and
then resumes the stale callback.

### Adding a discoverable shortcut

Put the full action name in the mapping's `desc` where the key is registered.
For a plugin-owned panel, pass it through the plugin's mapping API so the
panel's own help can read it. Add contextual shortcuts to the keymap cheat
sheet when users should be able to find them with the panel closed.

`lua/config/keymap_picker.lua` combines live mappings with those guide rows
for both keymap search and `:ConfigHelp keymaps`. Keep short popup labels in
`lua/plugins/which-key.lua`. To check a change, open its buffer, search for
the full action with `<leader>fk`, and inspect the hint in the popup.
`tests/keymap_picker_spec.lua` selects real Telescope entries and checks
overrides by mode, lazy loading and changes to the source window or binding.
Read live mappings afresh on each invocation. Only the static guide index
can be cached across calls. Keep compact labels inside which-key.
`tests/picker_help_spec.lua` drives both live buffer pickers and scripts the
answers to `confirm()`. Check disk bytes, in-memory edits, the modified flag
and tab membership separately. In particular, a failed read can empty the
buffer and a write hook can edit it again before the write command returns.
A throwing post-write hook can prevent later observers from running. Check
that a second close still protects the newer text after such a failure.
For Alt-r, compare raw bytes before the read and after writing the recovered
draft. Reading lines alone hides a lost BOM, CRLF, missing final newline or
DOS Ctrl-Z. Test both `BufReadPre` and `BufReadPost` errors. A post-read hook
can leave newer text marked clean. Check that it survives, stays modified
and keeps its own write options. Include a hidden buffer in another tab and
check the highlighted row after the results have redrawn.

For a manual check, mark two disposable edits with Tab, press Alt-r, answer
Yes then Cancel, and verify both edits remain. Repeat with All remaining to
verify the reload. F1 lists the mappings. For Alt-x, let the second write
rename the first buffer. Both files should be saved under their approved
names and the renamed buffer should stay open. `tests/buffer_lifecycle_spec.lua`
also checks renames during window replacement.

`tests/help_navigation_spec.lua` checks local link boundaries, outline
search, view history and resizing. `tests/transient_close_spec.lua` covers
closing the last help window and preserving edits and native handlers.
`tests/scrollbar_spec.lua` attaches a UI and reads the rightmost cells in a
temporary repository and a standalone file. ScrollView owns the viewport,
search, diagnostics and latest change mark. `lua/plugins/scrollbar.lua`
keeps a decoded snapshot for eligible files and drops it when Gitsigns
reports the buffer, the file changes names or the buffer unloads.

Test both `:edit missing.txt` and `:enew` followed by `:file missing.txt`.
Only the first fires `BufNewFile`. For the second, pair `BufFilePre` with
`BufFilePost` by buffer because `:saveas` can rename two buffers. Check
the rendered `+` after naming an edited draft without moving the cursor.
Both paths require `ENOENT` from `fs_lstat` for an empty comparison. A
dangling link still has a directory entry. Repeating a name with `:file %`
should preserve later hunks. Test a copy write from a clean renamed buffer
too. Its `modified` flag alone cannot identify the write destination.

For a late UI, run the file commands before `nvim_ui_attach`. The startup
listener records only the source of the comparison. The UI can snapshot
an unmodified read or save, or check a new path once. ScrollView sets its
default limits on a timer. Keep the startup limits in sync with the pinned
`autoload/scrollview.vim`. Shrinking an oversized startup file should never
reveal a deletion mark from an out-of-bounds snapshot.

Keep path checks out of redraws and run `vim.text.diff` only after an edit
settles. Test undo across a write, writing a copy and switching splits with
unsaved changes in both buffers.
Keep the equal-count move case when changing this integration. A hunk can
move without a new status summary. Check the idle refresh as well as the
Git event, and avoid building patches during ordinary scrolling.

`tests/which_key_layout_spec.lua` renders the real popup at 100 columns.
The docs guard compares complete quoted leader chords to keycaps, including
punctuation in `<leader>f/` and `<leader>f:`. Keep each chord in one keycap.

Use `lua/config/mapping_owner.lua` for temporary buffer mappings. Keep one
owner per attachment lifetime and release it on detach. LSP clients share
one owner per buffer. `lua/config/lsp_bindings.lua` refreshes only affected
methods after Neovim processes a capability change. Test changes against
`tests/lsp_lifecycle_spec.lua`, including two clients and late registration.

Document plugin help with `:ConfigHelp <tag>` and add the exact tag and lazy
plugin name in `lua/config/guides.lua`. Verify the provider opens from a
fresh editor in `tests/workflow_guides_spec.lua`. A manually populated cache
can match every commit and still [lack generated help tags](../getting-started/context-help.md#read-a-guide-or-inspect-the-workspace).
Let Lazy prepare the test cache before copying it between profiles.

### Updating keymap help

Edit the key and description cells in [the printable guide](../cheatsheets/keymaps.html),
then run `python3 scripts/keymap-index.py` and commit the generated
`docs/cheatsheets/keymaps.json` alongside it. `make check-docs` checks the index.
The picker and `:ConfigHelp keymaps` read this data without parsing HTML at
runtime. Live descriptions still come from the mappings themselves. Put
abbreviations in the which-key display rules only.

Keep printable styles in [layout.css](../cheatsheets/layout.css). Use local
fonts and avoid remote resources. Check narrow and wide windows, keyboard
focus on links and print preview. The local asset guard runs with `make check-docs`.

### Changing a fork integration

Compare the old and proposed revisions from `lazy-lock.json` in the fork.
Inspect the implementation behind the API the host calls. A fork may fix how a
panel closes while the host still decides *when* to close it. Check explicit
spec pins alongside the lockfile using the
[fork update guide](../workflows/install-update-uninstall.md#forks-and-compatibility-checks).

| When changing | Where the behavior belongs | Host regression to run |
| --- | --- | --- |
| Saved breakpoints | The fork validates prompt targets and owns the store. Check mapping cancellation, missed file reads, saved fields after restart, DAP UI edits, first launch and workspace recovery against the locked revisions. | `tests/breakpoint_workspace_spec.lua`, `tests/breakpoint_lifecycle_spec.lua`, `tests/dap_breakpoint_edit_spec.lua`, `tests/debug_first_launch_spec.lua` |
| Trouble paths, diagnostics and references | The fork preserves literal paths, matches buffer IDs and converts URIs. The host maps `<leader>xX` to the current buffer, focuses the panel and keeps a single `gr` result open. | `tests/trouble_paths_spec.lua`, `tests/trouble_buffers_spec.lua`, `tests/trouble_navigation_spec.lua`, `tests/trouble_lifecycle_spec.lua`, `tests/trouble_fallback_spec.lua` |
| Which-key mode triggers | The fork schedules input after `ModeChanged` and identifies prefix callbacks with `is_trigger(map)`. The host filters these out of local help and search while preserving user bindings and Git review actions. | `tests/which_key_layout_spec.lua`, `tests/keymap_picker_spec.lua`, `tests/context_help_spec.lua`, `tests/git_review_keys_spec.lua` |
| Directory launches | Restart attached editors after closing the last split beside Neo-tree. Check the active file, both Scope groups, a failed save, scrolling floats, the real buffer picker and empty-session cleanup. | `tests/directory_launch_spec.lua` |
| Scope tab membership | The fork handles groups and repair. The host selects file buffers, drafts and Git exclusions. Check that AutoSession applies the map once on a verified restart and never on a skipped restore. Test hidden files in inactive tabs and background reads. | `tests/session_scope_spec.lua`, `tests/session_nested_restore_spec.lua`, `tests/session_draft_spec.lua`, `tests/git_review_handoff_spec.lua` |
| Bufferline diagnostic cache | The host enables the fork’s cache. Check a silent diagnostic change on a reused buffer, then fire `SessionLoadPost` and check the count again. | `tests/bufferline_diagnostics_spec.lua` |
| Closing shared buffers | Check window contents and the Scope snapshot before changing tabs. Then check listing and Bufferline entries in each tab and repeat after a session restore. The native smoke runs `<leader>bd` in the real UI. | `tests/scoped_buffer_close_spec.lua`, `tests/buffer_lifecycle_spec.lua`, `tests/picker_help_spec.lua`, `tests/manual/portable_smoke.lua` |
| Bufferline pins and ordering | Bufferline stores and resolves pins and order. The single `config.session.restore_buffers` hook waits for Scope to restore hidden buffers and reconcile membership. AutoSession isolates hook failures, so only independent work such as breakpoint loading belongs in a separate hook. | `tests/session_scope_spec.lua` |
| Debugger sources | Stop in `sample[1].lua` with only `sample1.lua` open. Inspect the actual extmarks, jump to the literal target and reopen its file URI after an edit. The native smoke runs the same fixture with the locked Lua locals query. | `tests/debug_source_spec.lua`, `tests/fixtures/debug_source.lua` |
| Debugger panels | DAP UI manages its controls. `lua/plugins/dap.lua` decides when sessions share or release the panels. `lua/config/dap_ui_layout.lua` preserves fixed editor-column widths around layout changes. | `tests/debug_first_launch_spec.lua`, `tests/dap_ui_lifecycle_spec.lua`, `tests/dap_sidebar_width_spec.lua` |

The [Trouble path tests](../../tests/trouble_paths_spec.lua) use real
ripgrep TODO results and a Telescope picker. They keep `$FORK_TAG` and its
expansion in separate directories. Send results from two tabs, refresh
the first list and verify the file and cursor after Enter. The same spec
checks both split mappings and a symlink followed by `..` on POSIX.

The [column fixture](../../tests/fixtures/trouble_columns.lua) runs in
the navigation spec and the native portable smoke test. It compares
`<leader>xq` and `<leader>xL` followed by Enter with `:cc` and `:ll`.
After a leading tab, visual column 9 lands on the first letter. Byte
column 9 lands seven bytes farther along.

The buffer spec opens diagnostics through Lazy, renames a draft without
pressing `r` and checks that the focused list updates automatically.
Another tab’s workspace list must stay separate.
The [references fixture](../../tests/fixtures/trouble_references.lua) starts
a Neovim LSP client with an in-process server. Both the spec and native
portable smoke checks use the real `gr` and Enter mappings to jump past an
emoji in unsaved text. The same fixture checks the filename and byte
offset for definitions and document symbols. On Windows it also checks
drive and UNC spelling without accessing a share. No external language
server is required.

For a which-key update, compare the repository and revision printed by
`python3 scripts/audit-dependencies.py offline --resolve which-key.nvim`
with `git remote get-url origin` and `git rev-parse HEAD` in the test checkout.
After loading the plugin, check that
`debug.getinfo(require("which-key.events").setup, "S").source` points inside
that same checkout. In a scratch buffer containing `one two three`, pause
after `2d`, then type `w`. Only `three` should remain. Undo and try `d`,
Ctrl-C, then `w`. The cursor should move to `two` with the line intact.

Run `tests/git_review_session_spec.lua` for saves, deletions and legacy files,
`tests/git_review_restore_spec.lua` for tab layouts and autosaves, and
`tests/git_review_replacement_spec.lua` for replaced or failed writes.
Each spec has its own editor process budget so a slow restart does not
consume the time for every round trip.
For restarts and competing editors, run `tests/git_review_handoff_spec.lua`.
For interactive Git reviews, run `tests/git_review_spec.lua` with the host runner below.
It creates its own commits, conflicts and linked worktree. The shared
buffer case also checks that Diffview+ restores LSP code lenses after a
refused close and a tab move. The Linux and
Windows CI jobs also run the path fixture against the exact Diffview+ pin.
To repeat it with your locked plugin checkout, run

```bash
nvim --headless --noplugin -u NONE -i NONE -l tests/fixtures/git_review_paths.lua /path/to/diffview-plus.nvim
```

Run a single host regression from the repository root. This command exercises the width guard.

```sh
nvim --headless --noplugin -u NONE -l tests/run.lua tests/dap_sidebar_width_spec.lua
```

### Check diagnostic privacy

[DiagnosticShare](../../lua/config/diagnostic_share.lua) builds its own
summary. Only the [writer](../../lua/config/diagnostics.lua) is shared with
the full dump. Add fixed labels, booleans or bounded counts. Avoid
stringifying user values, exceptions, plugin specs or callback results.
Keep DAP redaction and the log-tail limits independent of the summary.

```sh
nvim --headless --noplugin -u NONE -l tests/run.lua tests/diagnostic_share_spec.lua
nvim --headless --noplugin -u NONE -l tests/run.lua tests/diagnostic_redaction_spec.lua
nvim --headless --noplugin -u NONE -l tests/run.lua tests/diagnostic_tail_spec.lua
nvim --headless --noplugin -u NONE -l tests/run.lua tests/retention_policy_spec.lua
```

The sharing spec reads the final files, checks that synthetic private data
stays out of the summary and verifies that both detailed commands retain
their intended output. Three child editors compete with a pre-existing file
at the same timestamp. Tests also cover failed creates and short writes.
Use synthetic data only. See [report contents](../workflows/troubleshooting.md#share-diagnostics)
before including evidence in an issue.

### Checking folding changes

Run `tests/fold_provider_spec.lua` in a fresh test cache to exercise UFO
without `promise-async`. Its unindented Lua functions need Tree-sitter to
supply ranges, including the one added after opening the file.
Run `tests/fold_interaction_spec.lua` for Python block headers, manual ranges,
`zM`, `zR`, `zr` and nested `K` previews. Run `tests/fold_view_freshness_spec.lua`
and `tests/fold_split_write_spec.lua` for saved views and split ownership.
`tests/fold_session_spec.lua` restores two splits in a fresh editor and
opens one of the restored folds in just one split, then delivers a delayed
LSP response after `CursorHold`. Check that the two windows still disagree
on that fold and agree on the unrelated manual range. The host restores
native views on entry or at `SessionLoadPost`. UFO handles later updates.

Check late LSP attachment separately with two fresh Neovim processes sharing
a temporary `viewdir` and the same unmodified file.

1. Create four unindented lines of plain text. Have a folding server supply
   just one range, lines 2–3 (zero-based `startLine = 1` and `endLine = 2`).
   Wait for the range, close it with `:2foldclose` and save with `:mkview!`.
2. Reopen the file without the server, place the cursor on line 4 and trigger
   `:doautocmd CursorHold`. Only then attach the server and return its range.
3. After the provider applies the range, run `:echo foldclosed(2) line('.')`.
   Expect `2 4`. A result of `-1 4` means the cursor survived but the fold
   reopened. Check the closed state as well as the presence of a fold.

### Checking configured filesystem roots

Run `nvim --headless --noplugin -u NONE -l tests/run.lua tests/filesystem_roots_spec.lua`
on Linux or macOS with ripgrep. The fixture puts different text and launch
configurations in two directories named `src`. It reads the file found by
the configured command, runs ripgrep and calls the installed DAP provider.
It also checks that a missing directory before `..` blocks replacement.

`python3 scripts/portable-smoke.py --stress` runs the bare editor fixture
`tests/fixtures/window_context.lua` before loading the plugins. It exercises
window-local directories, POSIX symlink traversal and Windows drive and
UNC handling on their respective platforms. Preparation installs the full
lock, including motion-dependent plugins. The UI and timing phases keep
reduced motion enabled. Use an empty disposable data directory to catch
a missing checkout that a warm cache can hide.

### Checking centered scrolling

Run `nvim --headless --noplugin -u NONE -l tests/run.lua tests/neoscroll_spec.lua`.
The attached UI starts at line 401 with `scroll=15`. At 25, 70 and 210 ms
between keys, Ctrl-d then Ctrl-u and the reverse sequence should return
to line 401 with the original viewport. Three Ctrl-d presses should
settle at 446 with the same view as `normal! zz`. The test
also checks a counted Visual motion, immediate big-file movement, loading
Snacks images and Telescope's buffer-local Ctrl-d. Use
`tests/ui_policy_spec.lua` for the reduced-motion fallback.

After updating Neoscroll, run `:checkhealth neoscroll` in a file. The fork
owns animation and centering after `VeryLazy`. The config limits each
animation to 155 ms. Avoid adding a second centering step after a motion.

### Checking terminal integration

After `make ci`, run `python3 scripts/portable-smoke.py --stress` with the
optional `msgpack` transport installed. The runner uses an attached UI and
disposable state. It starts a numbered job from a one-line buffer before
loading Toggleterm, then checks 25 focus/hide cycles, stable job identity,
unlisted buffers and handler counts. It checks that Scope's serialized
state excludes terminals and that an independent PTY survives shutdown
of the managed shell. On Windows it also asks cmd.exe to
report its working directory. The CI workflow's manual stress option runs
these checks on Windows and macOS.

To check session exclusion, project switches and simultaneous windows,
run `python3 scripts/terminal-parity.py --plugin-root /path/to/test/lazy --backend toggleterm`.
Use a disposable plugin directory with the locked revisions. Both runners
set a temporary home and clear inherited editor, shell startup and Scoper
overrides. Only the supplied plugin cache persists between runs. When changing
command registration, keep the shared command definitions in the fork and
the Lazy loading callback in `lua/plugins/terminal.lua`. Run the fork's
`nvim -u NONE -i NONE -l tests/lifecycle.lua` from its checkout for process,
exit status, retained output and shutdown checks.

### Checking search backends

Run `tests/search_policy_spec.lua` after changing search flags or Telescope.
Test the final argument list that reaches Telescope’s job constructors. The
file picker adds hidden, ignore and follow flags, while grep adds only hidden.
Keep paths and flags as individual arguments. `tests/alternate_picker_spec.lua`
opens the `<leader>fv` pickers, checks literal paths and result sets, and
checks that buffers and diagnostics under `node_modules` remain visible.
Run `tests/scoper_telescope_spec.lua` with the real host defaults for the
explicit-root cases. Overriding `find_command` there can hide a leaked
directory filter. In `tests/jumplist_spec.lua`, path formatting runs once
per buffer in a picker and a second request sees a renamed file.
`tests/selector_spec.lua` covers the native menu and user-owned selection.

To compare Telescope's Lua and compiled file sorters after building the
native extension, run the following from the repository root. Append the
Lazy plugin directory if it differs from `stdpath("data")/lazy`.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/manual/telescope_sorters.lua
```

The probe scores identical synthetic paths with each sorter in alternating
order. It discards a warm-up and reports the median and maximum over nine
pairs, the match count and the first best match. Check case sensitivity and
extended operators alongside speed. The timer excludes file enumeration,
final ordering, previews and redraws.

### Checking an auto-session upgrade

The [maintained fork at cee6fd0](https://github.com/abhi-k9/auto-session/blob/cee6fd085950542feb5dbaac687f58eca6f181ed/docs/architecture.md)
owns session persistence. It requires Neovim 0.12 or newer. The full config
requires 0.13. Lazy passes the [session spec](../../lua/plugins/session.lua)
options to the fork's normal setup. No host method overrides are needed.

| Operation | AutoSession | nvim-config |
|---|---|---|
| Select | Resolves names, filters picker rows and dispatches commands | Supplies shortcuts, picker preferences, suppression and file-argument thresholds |
| Prepare | Traverses windows safely, skips modified buffers, terminals and readable files, then closes ignored filetypes | Exempts ordinary windows and specific panes, snapshots and closes Neo-tree and DAP panels, serializes Scope |
| Publish | Validates and atomically replaces each file, locks mutations and rejects stale writers | Registers the review suffix and wraps Diffview's synchronous listener with `with_current_save` |
| Complete | Calls success or failure hooks, then `save_complete_cmds` once under the recursion guard | `config.session_panels` checks the debug session and shutdown state. `config.dap_ui_layout` restores visible panels in their original tabs if the layout list still belongs to the same UI. |
| Restore | Checks script edges, revalidates layout and commands across hooks and guards preserved edits during sourcing | Preserves modified buffers, restores Scope membership, reconciles filetypes, Bufferline order and pins, and persistent breakpoints |
| Delete and copy | Rechecks generations after delete hooks, removes unchanged companions after primary deletion and refuses occupied copy destinations | Supplies the Diffview suffix and cleanup policy |
| Exit and restart | Saves once, verifies the exact script and companions, and protects incoming drafts | Maps `ZR` to `:AutoSession restart`, keeps the forced `9ZR` separate and guards panel recovery and Diffview’s exit callback |

`should_autosave(name, empty)` is a pure filter for both writes and empty
cleanup. The fork passes `nil` for directory sessions and the logical name
for named sessions. Only `true` permits automatic work. The host inverts
`sessions.suppress` and allows normal cleanup of an unchanged, owned session.
Manual saves bypass this check. Filtered requests and recursive calls dispatch
no completion. A late preparation veto dispatches one completion with
`reason = "veto"`, `published = false` and `success = false`.

AutoSession owns traversal and checks that each candidate still displays
the same buffer. The host keeps ordinary buffers through `preserve_buftypes`
and recognizes Neo-tree, DAP and Diffview panes in `panels.preserve_window`.
Let the fork apply its default `checkhealth` cleanup.

If `published` is true and `success` is false, recover the UI without
undoing the published script. This includes a rejected metadata listener.

The layout and its companions can belong to different generations after a
crash. See [recovery](../workflows/state-files.md#sessions).

Scope owns membership, filename resolution and visibility. Inspect
`require("scope").buffers(tab)` or `require("scope").snapshot()` and see
`:help scope-lua-api`. The file and draft rules live in `config.session`.

#### Reproducing the integration checks

Run on the old and proposed revisions in separate disposable environments.
From the checkout root on Linux, use the following commands. Each run uses
a new plugin cache. The directory must have enough room for the locked plugins.

```sh
(
  set -eu
  profile=$(mktemp -d)
  export HOME="$profile/home" XDG_CONFIG_HOME="$profile/config"
  export XDG_DATA_HOME="$profile/data" XDG_STATE_HOME="$profile/state"
  export XDG_CACHE_HOME="$profile/cache"
  mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME"
  for spec in search_policy session_atomic session_delete session_ui_visibility git_review; do
    nvim --headless --noplugin -u NONE -l tests/run.lua "tests/${spec}_spec.lua"
  done
  make ci
  printf 'Disposable test profile: %s\n' "$profile"
)
```

- Update the commit in the Lazy spec and lockfile together. Check the
  [runtime source and pin](../workflows/install-update-uninstall.md) before
  trusting a warm cache. Keep the old adapter and its pin together on rollback.
- `tests/session_delete_spec.lua` saves `one two` using the installed fork.
  Both delete and restore must reject missing names `one%20two` and
  `one/20two`. Compare the script and review file IDs and bytes, Scope state,
  hidden draft, manual session and autosave setting. The native portable
  smoke also saves both spellings and deletes each independently.
  Keep name decoding in AutoSession so picker and command behavior agree.
- `tests/fixtures/session_transition.lua` enables global directory handling
  for one child editor. Expect one `auto-session.atomic.save` and one post
  event for each Lua, command, mapping, automatic and directory-change save.
  The fixture also checks suppression, completion counts and an unsaved draft.
- `tests/fixtures/session_exit.lua` pauses before a real empty exit. The
  parent compares layout and companion bytes after suppression, a directory
  change or another writer's save. Only the unchanged owned layout should
  disappear. The restore test replaces a script in a pre-restore hook and
  checks that neither live tab was disturbed.
- `session_atomic_spec.lua` pauses real editors at `SessionWritePre` or
  during an extra-command write. It kills a writer and restores in a fresh
  process, or lets another editor publish before releasing the first.
  Check layout and companion bytes, stale return values, permissions, links
  and argument lists. The restore probe permits a 64-byte header and
  1,024-byte footer.
- `session_delete_spec.lua` injects a failed primary unlink, checks exact
  picker results and retries Ctrl-D in the same live or resumed picker.
  It also checks that legacy migration refuses occupied command and
  Diffview metadata destinations.
  `git_review_session_spec.lua` checks real ShaDa, commands and review bytes through
  named and file-level deletion.
- `session_ui_visibility_spec.lua`, `session_debug_owner_spec.lua` and
  `session_explorer_spec.lua` exercise vetoes, failures, changing debugger
  identity and panel visibility. Run the full suite for draft, Scope, filetype,
  pin and breakpoint reconciliation.
- On Linux, `git_review_handoff_spec.lua` delays the outgoing save during real
  restarts. Check one writer before exit and verify directory and named
  layouts, including a competing directory session and the review companion.
  An incoming draft must block restoration. The timeout case delays the
  parent’s exit and shortens the configured five-second wait. For competing editors and
  review write failures, see [Diffview+ checks](diffview-notes.md#rechecking-the-host-adapter).

### Checking Lualine progress after a theme change

Reproduced with Neovim 0.13 and Lualine `221ce6b`, including with only
Lualine on the runtime path. Enable the `lsp_status` component and attach
two clients with distinct names. Use a wide editor so both names are visible.

1. Have client A send `$/progress` begin events for tokens 1 and 2. Have
   client B begin token 3. Both names should show activity.
2. As a control, end token 1. Both clients stay busy. End token 2 and only
   A completes. End token 3 and B completes.
3. Repeat with new tokens, running `:colorscheme habamax` before the first
   end event. Both spinners disappear. Ending A’s first token can now show
   completion while its second token is active. Calling
   `require("lualine").setup()` directly also reproduces the reset.

Lualine’s `ColorScheme` handler calls setup, which reloads components.
The new `lsp_status` instance starts with empty per-client counts. There
is still only one progress listener. An upstream fix could retain the
progress state across theme refreshes, clearing it on client exit and
honoring end events for completed or cancelled work. Verify repeated theme
changes, independent clients and detach before retiring this note.

The compact layout intentionally hides the component. Keep one progress
owner upstream. Reading `vim.lsp.status()` on each redraw would consume
pending messages.

### Checking TODO marker matches

Run `tests/todo_comments_spec.lua` with real ripgrep. Keep the timestamp in
`TODO: recorded at 10:20:30: UTC` intact and verify the byte columns of
both that match and `FIXME: second`.
With a Lua parser, `]t` and `[t` skip a string containing `FIXME:`. Project
searches include it. For a line with multiple markers the first requested
spelling wins in ripgrep. The highlighted marker can differ.

`tests/todo_paths_spec.lua` checks the installed search module and opens a
match from quickfix, a location list, Trouble and Telescope. On POSIX the
filename contains both `:12:34:` and a newline. A second file shares the
suffix after the newline. Check the selected buffer's path, contents and
byte column after the jump so a plausible label cannot hide a wrong target.

Try `<leader>xt` with and without Trouble, `<leader>fT` in Telescope and
`:TodoLocList current_buffer_only=true` on an unnamed draft. Change windows
before results arrive. The list should belong to the invoking window and
leave focus alone. Start two searches for different keywords in that
window and check that the latest wins. Repeat with `open=false` and
replace the list before results arrive. The replacement should survive.
Run `./scripts/test` in the fork for controlled callback and reset tests.

With a previous build open in Trouble, run `:TodoQuickFix` or
`:TodoLocList` from its source window. Wait for the rendered rows to
change before checking the destination of `]q`. `tests/todo_comments_spec.lua`
covers both panels. List setters bypass `QuickFixCmdPost`, so keep the
`BufReadPost quickfix` trigger when reviewing Trouble defaults.

Try the first list or picker command before opening any file. After a
directory change, check both the selected file and `:messages`. The first
picker can trigger language server setup. `tests/scoper_plugin_spec.lua`
checks that a missed directory event leaves one live scope-change hook.

### Check Scoper with a live clangd

The Windows Scoper job runs `tests/fixtures/mason_clangd.lua` with the
locked Mason and Scoper checkouts. To reproduce on Windows, pass the path to
the locked mason.nvim checkout as the final argument.

```powershell
nvim --headless --noplugin -u NONE -i NONE -l tests/fixtures/mason_clangd.lua C:/test/mason.nvim
```

The fixture loads the host's Scoper options, uses a local registry and
captures argv and the server environment at the RPC launch boundary. It
checks PATH order, workspace decoys, custom flags and overrides, receipt
schemas 1.0, 1.1 and 2.0, missing and malformed receipts, a second editor's
upgrade, removal and reinstallation. The live-server test below checks two
manual reloads, filtered rows and cache reuse.

`tests/scoper_checkout.lua` compares the explicit plugin spec with the
lock before using its private detached checkout. The Windows debug job
uses this same revision. To run its clangd portion on Linux or macOS,
use a disposable project with clangd and Neovim on PATH.

```sh
(
  set -eu
  export NATIVE_REPO="$PWD"
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  export NATIVE_ROOT="$tmp/Native project"
  export XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state"
  export XDG_CONFIG_HOME="$tmp/config" XDG_CACHE_HOME="$tmp/cache"
  mkdir "$NATIVE_ROOT"
  cd "$NATIVE_ROOT"
  echo 'int main() { return 0; }' > smoke.cpp
  nvim --headless --noplugin -u NONE -i NONE -l "$NATIVE_REPO/tests/fixtures/clangd_scope.lua"
)
```

## Paired editor measurements

Use Git, Neovim 0.13+ and the test transport
(`python3 -m pip install msgpack==1.2.1`). From the repo root, use a
disposable directory for reports and plugin downloads. The shell example
compares a change with a trusted local checkout of its parent. Substitute
the revision you want to measure. Both revisions execute Lua code.

```sh
results=$(mktemp -d)
git worktree add --detach "$results/base" HEAD^
python3 scripts/portable-smoke.py --bench 10 --data-home "$results/data" --config-root "$results/base" --json-out "$results/before.json"
python3 scripts/portable-smoke.py --bench 10 --data-home "$results/data" --json-out "$results/after.json"
python3 scripts/performance.py "$results/before.json" "$results/after.json"
git worktree remove "$results/base"
```

Use `python3 scripts/portable-smoke.py --bench 10` for a single run or pass
one saved report to `scripts/performance.py` to print its tables. On Windows
use `python` and replace the shell paths with a disposable directory. Keep
`--data-home` separate from your personal Neovim data. Preparation can
download or restore checkouts there. The default uses temporary directories.
Save the JSON files you want and remove the disposable directory afterwards.

### Compare like workloads

Use the **same runner** for both revisions. It copies the selected config,
ignores private preferences and verifies the source lock before timing.
`--config-root` requires identical plugin pins. Each sample runs a separate
editor with a 180 × 60 attached UI, fresh home, state and project data.
The verified plugin paths stay fixed. One unmeasured process primes the
warm XDG cache. Each cold sample starts with an empty XDG cache. The order
alternates between pairs. OS filesystem caches and compiled artifacts may
stay warm. The profile uses reduced motion. Language servers, Mason registry
refresh, automatic provisioning, parser downloads and native sorter builds
stay off. Available bundled parsers vary by platform.

The versioned JSON includes UTC, config revision and modification flag,
workload and lock fingerprints, environment, cache policy, units, raw rows
and summaries. Each metric reports count, median, nearest-rank P90 and
maximum. The last stdout JSON omits the individual rows. Keep the full
`--json-out` files for comparisons. The comparison rejects differing
harnesses, profiles, sample counts, toolchains, locks, parser availability
and sorter availability. Even matching metadata cannot establish identical
hardware, CPU load or power settings.

Timing rows appear in descending order of median increase. A positive
delta means slower. Inspect the absolute difference and raw spread before
investigating a large percentage on a sub-millisecond operation. With five
samples P90 equals the maximum. Confirm a suspected slowdown locally with
more pairs, reverse the order of the two revisions and check the first
affected operation. Keep CI timing informational. Fail on broken behavior
or deterministic counts such as duplicate handlers and unexpected probes.

### Interpret the measurements

- `init_to_enter` spans the pre-init command through VimEnter.
  `process_to_redraw` includes process creation, UI attachment and receipt
  of a scheduled redraw acknowledgement. Both measure an empty editor.
  `git_process` separately measures a local Git invocation.
- `first_file` opens a small text file. Lua, Python, C++ and a 1.21 MB Lua
  comment file follow in that order. Edit and redraw precede parser checks.
  Parser availability, highlighting and large-file flags are 0/1 values.
  `fold_ready` waits for a Lua fold after switching back.
- Buffer switching, hidden buffer closes, split and tab operations,
  statusline evaluation, redraws and a 200-diagnostic tabline workload use
  the batch sizes in the metric names. The two keymap measurements build
  the live reference with a cold and warm static guide index.
- `telescope_buffers` includes construction, first results, filtering and
  close. The construction and result-wait metrics are parts of this total.
  Neo-tree measurements separate the open and refresh calls from waiting
  for actual filenames. Session restore verifies the contents of two saved
  splits after replacing the layout. A delayed sidebar draw cannot satisfy
  that check. The terminal command waits for a file written by the shell.
  Waits measure the remaining delay after a call returns.
- Debugger UI, Git review and Scoper use real plugins. Scoper switches two
  small projects with empty databases. For large databases with clangd use
  `tests/manual/scoper_worktrees.lua`. A separate editor builds 22 local
  Mason receipts outside the timed intervals. The setup, installed check
  and update must finish without a Python prerequisite probe.
- Startup and end snapshots report plugin, module, buffer, window and
  autocommand counts, Lua heap and RSS when available. These endpoints
  include first-use initialization. Use the [warmed stress checks](ci-troubleshooting.md#manual-native-smoke-and-stress-checks)
  to investigate retained resources.

### Check large-file recovery

[Large-file mode](../../lua/config/autocmds/bigfile.lua) checks size on
each read. [Recovery](../../lua/config/bigfile_recovery.lua) resolves the
policy then, observes buffer changes even in hidden buffers and schedules
the checkpoint outside textlock. Recheck the buffer, modified state and
swap ownership at dispatch. A reload can supersede an edit and another
editor can claim the file while it is open without a swap.

```sh
nvim --headless --noplugin -u NONE -l tests/run.lua tests/bigfile_recovery_spec.lua
nvim --headless --noplugin -u NONE -i NONE -l tests/fixtures/large_file_recovery.lua
nvim --headless -u NONE -i NONE -l tests/manual/large_file_recovery.lua /path/to/baseline 21 > timings.csv
```

Use `tests/bigfile_reread_spec.lua` to check spell and fold options across
a size threshold crossing, a new tab and a split temporarily showing another file.
`tests/ui_policy_spec.lua` also checks that naming a draft updates inactive
winbars without replacing a custom label or moving focus.

The standalone fixture uses its own temporary file and swap directory.
Two readers edit in turn, then the test kills only its own writer, opens
the stale swap read-only and runs `nvim -r` in another process. It compares
the recovered bytes and the untouched disk file independently. This fixture
also runs on the Linux and Windows CI runners and in manual native smoke.

For the benchmark pass an unchanged checkout as the baseline. Each row
uses a fresh headless process with only swap and large-file handlers.
After one warmup per mode, the runner rotates the order of the baseline
and three policies on identical 128-byte lines. Exactly 1 MiB exercises
normal editing. The 10 and 32 MiB files exceed the default threshold.
Opening excludes startup. First change includes any scheduled checkpoint.
The final column times 100 further line replacements together. Report
median, nearest-rank p95, range and sample count by size and mode. Compare
matching rounds and keep the CSV outside the checkout. These timings exclude
UI rendering and later periodic swap flushes.

### Measure Bufferline redraws under diagnostic load

In a disposable terminal UI, start `nvim -u NONE -i NONE --noplugin` from
this checkout. Supply the absolute plugin path and run the probe once. Use `cached` for
this config's default. Repeat in a new editor with `native` for the live
scan used when `ui.bufferline_diagnostic_cache` is false.

```vim
:lua arg = { "cached", "/path/to/bufferline.nvim", "500" }
:lua vim.print(dofile("tests/manual/bufferline_compare.lua"))
:qa!
```

Use a new process at the same screen size for each count (default 100,
range 2–1,000). Each buffer owns 100 diagnostics. The probe measures 25
tabline generations after three warm-ups. It then checks the per-buffer
summaries and reports calls to `get`, `count` and `is_enabled` for one
separate redraw. A dense live scan can use `count` alone, so zero `get`
calls do not establish a cache hit. Timings exclude drawing and file reads.

### Measure Scoper explorer filtering

Use a trusted earlier adapter from this repository. The comparison runs both
versions with the same pinned Scoper matcher and a disposable project.

```sh
baseline=$(mktemp)
git show v2026.12.12:lua/config/scoper_explorer.lua > "$baseline"
nvim --headless --noplugin -u NONE -i NONE -l tests/manual/scoper_explorer.lua "$baseline"
rm "$baseline"
```

The fixture compares all 4,501 retained rows from 5,001 directory entries.
Append `files` after the baseline path to exercise repeated file decisions
over the same tree.
After six warm-ups, 40 paired runs alternate the order and report median,
p95, range and normalization calls. Timings exclude plugin installation,
directory scans and screen drawing.

To check cache turnover, use `git show 20ca4c3:lua/config/scoper_explorer.lua`
as the baseline above and pass `switch` after its path. This fills 8,192 file
decisions, changes the tree without changing scope and redraws 1,000 other
files, retaining 900. It also reports the total time to filter 32 batches of
1,000 new paths. Keep that last number separate from warm redraw latency.

The host retains up to 8,192 decisions in insertion order. Each scan admits
at most its first 8,192 file rows, including nested children. Later rows still
use the matcher on a miss. This keeps an oversized scan from evicting its own
first rows. On a scope change the host discards the entire cache.

### Check Scoper with two worktrees and live clangd clients

Run from the repository root with Git, Neovim and clangd on PATH. The probe
uses the pinned Scoper test checkout and creates a temporary Git repository,
two worktrees with spaces in their names and four compilation databases.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/manual/scoper_worktrees.lua 10000
```

The argument is rows per database (3 by default, up to 500000). Allow room
for all four source files. Each retains two commands for the same file.
The probe promotes a tab-local directory directly to global cwd, even when
Neovim omits `DirChanged`. With file watching disabled, it switches builds
in each project and checks the filtered flags, both client roots and the
other client's ID. This fixture tests isolation with sparse matches.

### Check tool health without provisioning

Run the following focused test from the repository root.

```sh
nvim --headless --noplugin -u NONE -l tests/run.lua tests/health_profile_spec.lua
```

Run `tests/tool_intent_spec.lua` to check that resolving several servers
reads the merged server settings once. A later call must see updated project
overrides. Package-only checks skip the server lookup.

The fresh profile compares the real `:checkhealth config` buffer against
`config.tool_intent.missing_packages()` after `FileType checkhealth`. It
checks that the bridge remains deferred until an ordinary scratch filetype.
The registry fixture builds local tools and receipts before the read-only
phase, then forbids refresh and package changes. Both fixtures also run
in the opt-in Windows and macOS smoke workflow.

Use `tests/health_probes_spec.lua` for interruption, timeout and alias cases.
`config.health_probes` queues at most four concurrent jobs with a 1.5 second
timeout each. Neovim can take additional time to terminate a stuck child.
Only identical executable and argument probes share results within a report.
`config.health_tools` reads the resolved declarations, applies the same
receipt and prerequisite checks as provisioning and reports packages in
name order. Use `tests/health_tool_intent_spec.lua`, `tests/tooling_spec.lua`
and `tests/mason_installer_spec.lua` for the Windows, policy and offline cases.

For timing comparisons, launch fresh processes with the same locked plugins
and local registry. Time `:checkhealth config` through the final report
filetype. Record subprocess counts, keep setup outside the timer and compare
installed, empty PATH, slow, hung and aliased executable cases separately.

### Verify Node requirements

Run `nvim --headless --noplugin -u NONE -l tests/run.lua tests/node_runtime_spec.lua`
and repeat with `tests/mason_installer_spec.lua`. Keep the version probe
behind the installer's pending-work check. Count launches with an executable
shim on PATH. Expect zero at startup and on current installs, one per short
burst of known pending releases and one fresh check per selected health run.

The weekly **Dependency report** runs a separate read-only Node job on
Mondays at 08:23 UTC and on manual dispatch. Read its job summary or
download the `node-requirements` JSON artifact within 30 days. The job uses
public metadata without credentials. It cannot install tools, edit policy
or open a PR. The ordinary CI checks use only local data and test fixtures.

```sh
make check-dependencies
python3 scripts/audit-node-requirements.py offline --check-docs
python3 scripts/audit-node-requirements.py check
python3 scripts/audit-node-requirements.py check --actionable
python3 scripts/audit-node-requirements.py check --json
python3 scripts/audit-node-requirements.py check --package prettierd
```

The script reads the literal installer lists in [mason.lua](../../lua/plugins/mason.lua),
server aliases in [tool_intent.lua](../../lua/config/tool_intent.lua) and
the reviewed sources in [tooling.lua](../../lua/config/tooling.lua).
Keep one literal per line and all `review_npm` calls together. The last
arguments name the Mason consumers of that distribution. Use `false` for
a reviewed release with no declared minimum. The editor uses these same
rows directly. The audit never executes Lua or examines a personal install.

In `check` mode the script reads the public Mason registry release archive,
then requests each exact npm manifest once, including extra packages.
It uses at most 32 metadata requests with a ten-second socket timeout,
no retries and stops after a rate limit. Treat a service failure as a gap
in coverage. Check again when the service recovers.

| Finding | What to do |
| --- | --- |
| LOCAL | Offline evidence only. Run the live check to confirm currency. |
| VERIFIED | Both the exact source and declared minimum match. |
| REVIEW REQUIRED | Inspect a changed source, alias, missing package or stricter extra dependency. Even an unchanged minimum expires on a new release. |
| REQUIREMENT CHANGED | Recheck a changed or removed declaration on the same release. |
| NEW CONSUMER / OBSOLETE | Review installer and runtime needs for an addition or removal. |
| UNSUPPORTED EXPRESSION | Interpret complex ranges manually. Keep unknown compatibility advisory. |
| UNDECLARED / RUNTIME ONLY | Leave the shared web servers without a floor. Test the VSIX debugger separately. |
| ADDITIONAL | The extra package fits the primary minimum. Check project TypeScript and Prettier separately. |
| UNAVAILABLE | Retry or inspect incomplete remote metadata manually. |
| INTEGRITY ERROR | Repair local evidence, literal structure or documentation. This fails the check. |

`--actionable` omits local, verified and expected informational rows.
Remote findings exit zero. Bad local evidence exits one. Invalid command
arguments exit two. The default inventory excludes user overrides and
cannot identify arbitrary wrapper scripts.

To refresh evidence, inspect Mason's `source.id` and `extra_packages`.
Read `npm view @fsouza/prettierd@0.29.0 engines --json` with the exact
selected name and version. Confirm the published archive's `package.json`.
Use isolated runtimes immediately below and at the minimum. Launch the
real client or format a sample file and check its output. A successful
launch alone cannot establish declared support. Replace the distribution's
one reviewed row, update the [release table](../configuration/tooling-configuration.md#nodejs-requirements)
and retest old pins, ranges and unknown releases. Avoid accumulating old
floors. The installed copy has its own manifest.

Mason receipts identify installed versions but omit npm engines. Health
reads the installed distribution under the package root. Missing or complex
constraints stay unknown. The installer never fetches engine data. The LSP
bridge has no pending-only hook after registry refresh, so avoid probing
from its FileType setup.

### Measure Mason provisioning

`tests/mason_installer_spec.lua` uses isolated child editors with a local
Lua registry and disposable receipts. It tests a release published between
checks, all 22 default packages, the 13 server protections, Node and Python launch
counts and cleanup of an unrelated tool. Its offline preflight cases use
real receipts and local aliases without the LSP bridge and reject unreadable
metadata. For a local provisioning sample,
set `P` to the disposable Lazy plugin root and run

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/mason_installer_spec.lua offline-registry bench "$P/mason.nvim" "$P/mason-tool-installer.nvim"
```

The last JSON line gives setup, first startup-policy check and explicit update
in milliseconds plus Python launches. Receipt creation precedes timing. The
check models the work deferred from VimEnter. It excludes the UI and network.
Never run an
uninstall test against a personal Mason directory.

For a Neogen update, run `tests/neogen_spec.lua` for snippet previews and
the real `<leader>cd` mapping with Neovim's bundled Lua parser. Run
`tests/native_snippets_spec.lua` for placeholder order, Tab and Shift-Tab,
indentation and undo in an embedded editor. Run `tests/completion_spec.lua`
to check the shared completion configuration.

### Native feature comparisons

These checks used Neovim 0.13.0 on Linux. Use separate disposable HOME and
XDG trees, disable the candidate specs and remove their checkouts from the
comparison tree. Do not share a writable plugin cache across revisions.
Keep identical sources, viewport and tool settings on both sides.

- **Lua development.** Compare LuaLS completion and hover on
  `vim.api.nvim_get_current_buf`, `vim.uv.hrtime` and
  `require("which-key").show`. Include an unknown global as a diagnostic
  control. LuaLS 3.19.4 with static runtime and luv libraries knew both
  built-in APIs. LazyDev also located the plugin library on demand and
  offered module names through Blink. It stays unloaded in an empty editor.
- **Snippets.** Run `tests/native_snippets_spec.lua`. The collection supplies
  C, C++, JavaScript, TypeScript, Lua and Python entries. Without it the six
  selected entries disappeared. Native expansion and navigation still
  work with supported snippet text. Check Python `ase` through Blink, including
  Shift-Tab and removal of the optional message. Neovim 0.13 rejects mixed
  text and nested defaults such as `${1:hello ${2:inner}}`. The default Blink
  expander can retry those as a single outer stop. Test custom expanders and
  mirrored fields with `tests/completion_spec.lua`.
- **Markdown and context.** Check actual rendered rows with an attached UI.
  With both plugins removed, native parsing still found Lua inside fences.
  It provided neither rendered tables and checkboxes nor sticky ancestors.
  Check `tests/markdown_review_spec.lua` and `tests/treesitter_context_bigfile_spec.lua`
  for rereads, raw content, hard breaks and counted jumps.
- **Flash.** Run `tests/flash_review_spec.lua` and test `S`, `R` and
  command-line Ctrl-s in a UI. Verify selected text and cursor positions.
  The attached UI tests read a label after a paste, check a remote
  yank and replace buffers during pending operations. Use disposable
  text and verify that each split keeps its own draft and cursor. Check `dsd<Enter>` followed
  by `j0.` on two lines containing `ab cde`. Both should become `e`.
  A subsequent repeat on a line with no later match must preserve its text.
- **Plugin management.** `config.plugin_spec` uses Lazy's public plugin
  list for help, image availability, diagnostic dumps and option lookups.
  Keep private installation and load flags and the merged option resolver
  inside this module. Run `tests/plugin_spec_spec.lua` and
  `tests/lock_upgrade_spec.lua` after manager updates. The latter and native
  smoke use the real manager with local Git remotes. During automatic
  installation, Lazy records even stale installed revisions. The adapter
  redirects that write and invalidates Lazy's cached lock when setup ends.
  Check that a restore in the same process reads the pulled pins and an
  explicit update still writes the real lockfile. Build hooks need
  inherited and function-valued options before setup. Seed preflight must
  fail when it cannot inspect installed plugins. Tool declarations still
  come from `config.tool_intent.resolved()`. It takes a fresh list per
  inventory. Mason installers already receive their own resolved options
  and query only the other installer for conflicts. A broken parser override
  must never block either installer.

For paired timing, alternate fresh processes, discard a warm-up pair and
report the median and range. Use the same viewport, files and tools.
Distinguish the time to request a redraw from the time to paint it.
See [paired editor measurements](#paired-editor-measurements).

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

Manually dispatch **Actions → CI → Run workflow** for the native Windows and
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
StyLua on staged Lua files, then checks the documentation and offline
plugin and Node inventories across that snapshot. A failed check blocks the commit.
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
action repository and update tag must agree on the commit. The updater
resolves each pair once, checks for concurrent edits before writing, then
replaces each changed file atomically. If interrupted, inspect the diff and
rerun the check. This pins the action source, while tools downloaded
by actions, Mason and parser versions keep their existing update policies.

## Package a release

After CI passes, create and push an annotated version tag on the tested
`main` commit. Create an empty release draft for that tag with the full
commit SHA as its target. Run **Package draft release** from `main` with
the tag and the numeric draft ID. The workflow checks that the tag, draft
target and workflow commit agree, compares the extracted files with Git,
and uploads the archive and checksum. It leaves publication to the maintainer.
Verify both downloads using the [installation guide](../workflows/install-update-uninstall.md#install-from-a-zip)
before publishing. A partial upload needs inspection before retrying.
