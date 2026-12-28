# Share a plugin update

For maintainers changing the tested plugin versions in `lazy-lock.json`.
To use a published version, follow the [normal update instructions](../workflows/install-update-uninstall.md#update-an-installed-git-checkout).
To undo an update, [recover the desired lockfile first](../workflows/install-update-uninstall.md#roll-back).

[Test an update](#review-and-test-the-change) · [Publish pins](#publish-the-reviewed-pins) ·
[Explicit pins and fork checks](#forks-and-compatibility-checks) ·
[Dependency audit](#dependency-audit) · [Node requirements](#verify-node-requirements)

For Lazy, follow the [fork review checklist](https://github.com/abhi-k9/lazy.nvim/blob/4beeec69b14e4a3b10b55ba30ceba93f3fe09cfb/FORK.md).
Pin the tested merge on `abhi-k9/lazy.nvim` main. Its inherited `stable`
reference belongs to upstream. Check the manager origin after a restore,
an update in a disposable profile and a full restart.

For a manager upgrade, run `python3 tests/bootstrap_git_test.py` for
first installs, interrupted downloads and legacy migrations. Run
`nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/lock_upgrade_spec.lua`
to verify automatic installation, restore and cleanup with a nested local
override. The fixture also enables `checker.check_pinned` in its disposable
editor and verifies that an incoming commit sets `outdated` while
`has_updates` stays false. A check must preserve HEAD and the pulled
lock. Run [the fork’s pinned check spec](https://github.com/abhi-k9/lazy.nvim/blob/4beeec69b14e4a3b10b55ba30ceba93f3fe09cfb/tests/manage/pinned_spec.lua)
for cached checks, concurrent results and fetch failures.

The upgrade fixture checks the staged version, worktree, untracked file
and lockfile, and removes a separate unused repository. Run the fork's
`tests/manage/cleanup_spec.lua` for sync, links and concurrent editors.
Rebuild [offline seeds](../workflows/offline-seed.md#keeping-a-seed-current)
from the restored pins. A seed contains only the locked plugin list.
Keep local development work and backups separate.

## Review and test the change

1. [ ] Save local work and close Neovim. Look for a clean tree in `git status`. Preserve any
   existing changes to the lockfile before pulling. If necessary,
   [resolve conflicts](../workflows/update-recovery.md) first.
2. [ ] From a clean `main` tracking the project, run `git pull --ff-only`,
   then `git switch -c update-plugin-lock` with an unused branch name.
   Confirm `git branch --show-current` prints the new name.
   Check [dependency drift](#dependency-audit) and the
   [compatibility checks](#forks-and-compatibility-checks) below.
3. [ ] In Neovim, prefer a targeted update such as `:Lazy update snacks.nvim`.
   Use `:Lazy update` for a planned refresh of all eligible dependencies.
   Check `:Lazy` for failed builds. Restart to load the new code.
   Run `:checkhealth config`, relevant plugin health
   checks and the affected editing, search, LSP or debugging workflows.
4. [ ] Quit all editors so none can rewrite the lockfile during review.
   Review `git diff HEAD -- lazy-lock.json` alongside any spec edits.
   Confirm only the intended sources and revisions changed.
   Run [`make ci`](testing.md#testing) and relevant integration tests.
   If local tooling is missing, describe exactly what you verified
   and require hosted CI before merging.

## Publish the reviewed pins

For a lockfile-only update, review and stage just that file. If the
spec also changes, include it in the same commit and review both.
An automatic rewrite alone is insufficient reason to publish a change.

```sh
git status
git add -- lazy-lock.json
git diff --cached
```

If the staged diff contains only the intended change and verification
is complete, commit and push the branch to a remote you can write to.

```sh
git commit -m "Update tested Neovim plugin versions"
git push -u origin HEAD
```

Use `git push -u fork HEAD` if your writable remote is named `fork`.
Open a PR against `main` and check the hosted results. On a rejected
push, integrate newer changes and verify the resulting pins again.
Never force-push a shared branch.

Mason tools and parsers have [separate update commands](../workflows/install-update-uninstall.md#update-tools-and-parsers).
[Action pins](testing.md#update-github-actions) are independent too.
A new lockfile requires a [matching offline seed](../workflows/offline-seed.md#keeping-a-seed-current).

## Forks and compatibility checks

Lazy follows each spec’s branch, version range or explicit commit. Blink selects
release tags. The plugins below have explicit commits
that stay in place during `:Lazy update`. For an intentional change, update
the corresponding spec and `lazy-lock.json` together.

| Plugin | Spec |
|---|---|
| auto-session | `lua/plugins/session.lua` |
| Bufferline | `lua/plugins/ui.lua` |
| Diffview+ (`dlyongemallo/diffview-plus.nvim`) | `lua/plugins/git.lua` |
| Plenary | `lua/plugins/finder.lua` |
| Scoper | `lua/plugins/scoper.lua` |

The standalone Scoper suite manages its own Plenary revision.

| Dependency | Contract to verify before switching source or removing a workaround |
|---|---|
| Tree-sitter, context and textobjects | Update all three lock entries together. Run `tests/config_runtime_spec.lua` with the bundled Vim parser. Check that an older grammar gets [rebuild guidance](../configuration/tooling-configuration.md#refresh-tree-sitter-parsers). With the matching parser, verify `]f` and sticky context in a Vim script. |
| auto-session fork | [Check the fork writer and host hooks](integration-checks.md#checking-an-auto-session-upgrade), retry a failed deletion in Telescope and restore an active review after restart. |
| Scope fork | Check `:ScopeList!` with a shared file and a modified draft. Verify the [session integration](../workflows/sessions.md#tabs-and-panels) restores hidden files and leaves global-buffer mode alone. |
| Bufferline fork | Check numeric labels against jump targets after pinning, `is_pinned(bufnr)`, diagnostic caching, and compact rendering. Restore a session with hidden buffers, a custom order and a pinned filename containing a comma. [Migration and rollback](../configuration/editing-ui-configuration.md#migrating-saved-pins) |
| TODO comments fork | Check timestamps, comment jumps and [location-list ownership](integration-checks.md#checking-todo-marker-matches). |
| Plenary fork | Verify exact field names with the [loopback curl suite](https://github.com/abhi-k9/plenary.nvim/blob/5e77cebf021f29a3ce0ba25c5be8f6537fbcb7db/tests/plenary/curl_spec.lua). Run [the Telescope path spec](../../tests/plenary_filesystem_spec.lua) with the [host runner](testing.md#install-the-test-runner), then run `make ci`. It checks real file entries and preview contents, including POSIX symlinks and literal punctuation. |
| scoper-lua | Run `make test` and `make test-scoper`. Check scoped search, build selection and clangd reloads. |
| nvim-ufo fork | Open a folded buffer and peek a fold with `K`. |
| which-key fork | Press Space and check the leader groups. Pause after `v` and verify the statusline changes before you move. Check [mode triggers and contextual help](integration-checks.md#changing-a-fork-integration). |
| DAP UI fork | Verify repeated open/close, immediate reopen after a control-buffer wipe and floating-window cleanup. Check fixed columns beside nested splits in both panel opening orders. Verify `suspend()` restores focus after failed saves and respects newer panel choices. [Lifecycle checks](../configuration/debug-terminal-configuration.md#dap-ui-fork-and-toolbar-lifecycle) |
| DAP virtual text fork | Check current-frame inline values and the optional all-frames mode. Deliver a delayed variables response after switching sessions and verify the focused session’s values stay visible. |
| Persistent breakpoints fork | Before switching, verify that the candidate reads existing project stores, preserves all breakpoint fields, rejects stale writes, exports pending edits with `:PBExport`, and reports failed clears. Back up the stores before a trial. [Storage and recovery](../workflows/breakpoint-persistence.md) |
| Toggleterm fork | Start `:3TermFocus` from a one-line buffer before loading Toggleterm. Check `<leader>tp` in a linked worktree, `<leader>tm` with one shell, and [terminal lifecycle tests](integration-checks.md#checking-terminal-integration). |
| Diffview+ | Check working-copy pinning, worktree overview, selected-line history and merge help. Reopen a saved review in a fresh editor and verify the index pane contains the staged text. |
| Trouble fork | Run the Trouble lifecycle spec. Check that a single reference stays visible, closing the source window allows reopening the panel, and a late result leaves the reopened list intact. |
| Neo-tree fork | Review the [fork notes](https://github.com/abhi-k9/neo-tree.nvim/blob/928b555ee4f02accf07d2212efb57043f5906014/FORK.md). Run the [search and preview checks](integration-checks.md#verify-neo-tree-external-search). The optional Scoper filter wraps the renderer’s `show_nodes`. Replace the wrapper when a supported filter hook can preserve mixed directories, nested files and toggle restoration. Run the Scoper explorer spec against the candidate. |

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
This checks the plugin sources and the [Node release table](#verify-node-requirements).
In guides and cheatsheets, link to plugin files and trees with the full
locked commit. The audit matches the GitHub owner and repository even
when Lazy gives a checkout a different name. It reports the page, line
and expected revision for each stale link.
Run both targets in one Make invocation to share the check.

Use `--resolve NAME` with a lockfile key to print the GitHub repository
and full commit for one plugin. The native Diffview+, Mason and Scope fixtures
use this lookup so a fork change also changes their checkout source.
An unknown name or any inventory error stops the fetch.

The online modes use public GitHub metadata. Set `GH_TOKEN` or `GITHUB_TOKEN`
in the environment for larger scans. The weekly **Dependency report** workflow
also accepts manual runs. It uses a read-only token. The scan stops at 250
requests, ten pages per repository or tag listing, or a rate limit. Check warnings
before interpreting an empty updates list. Incomplete remote evidence stays
advisory. Local integrity errors fail the check.

- `updates` checks every locked plugin, including third-party sources, and
  reports differences without discovering unused forks. `all` includes the
  complete inventory. Use `maintained` for the owner's repositories or
  `forks` for comparisons with their parents.
- `new` counts commits at the target that are absent from the lock.
  `lock_only` counts the reverse. The target is the locked branch tip
  unless the spec selects stable releases with `version = "*"`, as Blink
  does. In that case `tag` identifies the highest stable version and
  `head` is its commit. Review branch mismatches, archives, renames and
  explicit pins before considering a change.
- `fork_only` and `upstream_only` compare default branches. Both positive
  indicates divergence. Inspect the commits for equivalent patches. A count
  alone cannot establish a missing fix.
- Unused candidates include public Lua forks, matching repository names
  and known exceptions. Diffview+ deliberately uses upstream. Scoper Lua
  is standalone. Review branches are outside this scan.

The report never edits a checkout or authorizes an upgrade. Check the
maintained repository's CI, test a candidate against the host and review the
pin and any matching source links together.

## Verify Node requirements

Run `nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/node_runtime_spec.lua`
and repeat with `tests/mason_installer_spec.lua`. Keep the version probe
behind the installer's pending-work check. Count launches with an executable
shim on PATH. Expect zero at startup and on current installs, one per short
burst of known pending releases and one fresh check per selected health run.

The weekly **Dependency report** runs a separate read-only Node job on
Mondays at 08:23 UTC and on manual dispatch. Read its job summary or
download the `node-requirements` JSON artifact within 30 days. The job uses
public metadata without credentials. It cannot install tools, edit policy
or open a PR. The Node inventory checks in ordinary CI use local data and test fixtures.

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
