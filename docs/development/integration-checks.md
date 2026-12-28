# Checking plugin integrations

Run the [focused spec](testing.md#testing) for your change from the repository
root. Use a disposable profile and project for manual checks. Keep real
sessions, tool installations and project files out of the test.

| Change | Checks |
| --- | --- |
| Maintained plugins | [Contract and spec by feature](#changing-a-fork-integration) · [Pin changes](plugin-updates.md) |
| Guides and shortcuts | [Topic destinations, history and keymap search](#verify-guides-and-shortcuts) |
| Search and navigation | [Telescope](#checking-search-backends) · [Neo-tree](#verify-neo-tree-external-search) · [Scoper and clangd](#check-scoper-with-a-live-clangd) |
| Saving and recovery | [AutoSession and Scope](#checking-an-auto-session-upgrade) · [Diffview+](diffview-notes.md#session-ownership-and-upgrade-checks) · [Large files](#check-large-file-recovery) · [Swap files](architecture.md#swap-file-ownership) |
| Editing | [Folds](#checking-folding-changes) · [Snippets](#check-neogen-and-snippets) · [TODOs](#checking-todo-marker-matches) · [Native comparisons](#native-feature-comparisons) |
| UI | [Scrolling](#checking-centered-scrolling) · [Lualine](#checking-lualine-progress-after-a-theme-change) · [Terminals](#checking-terminal-integration) |
| Configuration and tools | [Root selection](#checking-configured-filesystem-roots) · [Tool health](#check-tool-health-without-provisioning) · [Ruff](#verify-ruff-initialization) |
| Reports | [Diagnostic privacy](#check-diagnostic-privacy) · [Formatting and workspaces](#verify-format-and-workspace-reports) |

## Changing a fork integration

Compare the old and proposed revisions from `lazy-lock.json` in the fork.
Inspect the implementation behind the API the host calls. A fork may fix how a
panel closes while the host still decides *when* to close it. Check explicit
spec pins alongside the lockfile using the
[fork update guide](plugin-updates.md#forks-and-compatibility-checks).

| When changing | Where the behavior belongs | Host regression to run |
| --- | --- | --- |
| Saved breakpoints | The fork owns profiles and validates edits. Check the picker before file reads, previous and Default shortcuts during debugging, unloaded entries in quickfix and clear failures. Restore a named profile after a missed read before running any breakpoint command. Verify the condition and the profile name in `:WorkspaceInfo`. Also test prompt cancellation, restart, DAP UI edits, first launch and workspace recovery. | `tests/breakpoint_profiles_spec.lua`, `tests/breakpoint_workspace_spec.lua`, `tests/breakpoint_lifecycle_spec.lua`, `tests/dap_breakpoint_edit_spec.lua`, `tests/debug_first_launch_spec.lua` |
| Trouble paths, diagnostics and references | The fork preserves literal paths, matches buffer IDs and converts URIs. The host maps `<leader>xX` to the current buffer, focuses the panel and keeps a single `gr` result open. | `tests/trouble_paths_spec.lua`, `tests/trouble_buffers_spec.lua`, `tests/trouble_navigation_spec.lua`, `tests/trouble_lifecycle_spec.lua`, `tests/trouble_fallback_spec.lua` |
| Which-key mode triggers | The fork schedules input after `ModeChanged` and identifies prefix callbacks with `is_trigger(map)`. The host filters these out of local help and search while preserving user bindings and Git review actions. | `tests/which_key_layout_spec.lua`, `tests/keymap_picker_spec.lua`, `tests/context_help_spec.lua`, `tests/git_review_keys_spec.lua` |
| Directory launches | Restart attached editors after closing the last split beside Neo-tree. Check the active file, both Scope groups, a failed save, scrolling floats, the real buffer picker and empty-session cleanup. | `tests/directory_launch_spec.lua` |
| Scope tab membership | The fork handles groups and repair. The host selects file buffers, drafts and Git exclusions. Check that AutoSession applies the map once on a verified restart and never on a skipped restore. Test hidden files in inactive tabs and background reads. | `tests/session_scope_spec.lua`, `tests/session_nested_restore_spec.lua`, `tests/session_draft_spec.lua`, `tests/git_review_handoff_spec.lua` |
| Bufferline diagnostic cache | The host enables the fork’s cache. Check a silent diagnostic change on a reused buffer, then fire `SessionLoadPost` and check the count again. | `tests/bufferline_diagnostics_spec.lua` |
| Closing shared buffers | Check window contents and the Scope snapshot before changing tabs. Then check listing and Bufferline entries in each tab and repeat after a session restore. The native smoke runs `<leader>bd` in the real UI. | `tests/scoped_buffer_close_spec.lua`, `tests/buffer_lifecycle_spec.lua`, `tests/picker_help_spec.lua`, `tests/manual/portable_smoke.lua` |
| Bufferline order | In `lua/plugins/ui.lua`, keep `tab_local_order` aligned with Scope's startup condition. Compare the UI row, picker IDs and jump destinations before and after a Lazy reload, `:tabmove` and a fresh AutoSession restore. | `tests/scoped_buffer_order_spec.lua`, `tests/manual/portable_smoke.lua` |
| Bufferline session restore | Bufferline stores and resolves pins and order. The single `config.session.restore_buffers` hook waits for Scope to restore hidden buffers and reconcile membership. AutoSession isolates hook failures, so only independent work such as breakpoint loading belongs in a separate hook. | `tests/session_scope_spec.lua` |
| Debugger sources | Stop in `sample[1].lua` with only `sample1.lua` open. Inspect the actual extmarks, jump to the literal target and reopen its file URI after an edit. The native smoke runs the same fixture with the locked Lua locals query. | `tests/debug_source_spec.lua`, `tests/fixtures/debug_source.lua` |
| Debugger panels | DAP UI manages its controls and panel sizes. `lua/plugins/dap.lua` decides when sessions share or release the panels. `lua/config/session_panels.lua` calls the fork's `dapui.suspend()` before a session save and runs its restore function on completion. | `tests/debug_first_launch_spec.lua`, `tests/dap_ui_lifecycle_spec.lua`, `tests/dap_sidebar_width_spec.lua`, `tests/dap_resize_spec.lua` |

The [attached UI spec](../../tests/dap_resize_spec.lua) exercises both
directions of the resize problem. Open both layouts, show Neo-tree on
the left, wait for its file row, then close it. At 120 columns the sidebar,
file and console should return to 40, 79 and 39 columns in the same windows.
The [fork's resize controller](https://github.com/abhi-k9/nvim-dap-ui/blob/52da3cfa61d49bffe185d96797fdcb7fe9bf33d3/CONTRIBUTING.md#following-a-layout-resize)
compares split trees, grid sizes and border positions after Neovim redistributes
space. A manual resize from another window can change a preference. A screen
resize or new neighbor can only change what fits. Set the tray to 12 rows
and open a second file to show Bufferline. The tray should still have 12
rows after switching to an empty tab and back, even when the terminal
dimensions never change.

To test the opposite order, open Neo-tree first, split the file above a
six-row fixed tool and toggle DAP. In a 120-column UI both file and tool
should shrink from 87 to 46 columns. The attached UI test first queues a
change from 32 to 34 columns immediately before enlarging the grid. Verify
that the new width survives even if the grid grows before `WinResized`
reports the edit. Return to 120 by 42, then resize Neo-tree to 36 columns.
Enlarge the grid to 180 by 54, then return to 120 by 42. Verify that the
tray still has ten rows and the tool has six. On close, the file and tool
should recover to 83 columns. The fork owns these dimensions. Keep the host's
`open`, `close` and `toggle` references unchanged during setup.

During a manual save, use `package.loaded.dapui` to avoid loading an unused
debugger. Call `suspend()` once and keep the returned function until the
save completes. Clear the pending function before invoking it. On a
successful restart save, defer it until the next turn and discard it if
Neovim exits. At shutdown close the UI and clean up runtime buffers.

The fork restores only visible panes in surviving tabs. It checks the
debug session and layout identities between opens. A newer panel action
cancels the old request. The [visibility tests](../../tests/session_ui_visibility_spec.lua)
cover deferred restart, vetoes, failed writes and changes during a save.
The [first-launch spec](../../tests/debug_first_launch_spec.lua) exercises
recovery with the F5 fixture still paused. In an attached UI, close Stacks,
let its split settle, then resize the sidebar to 47 columns and save in
the same turn. Check that Watches keeps focus and the toolbar returns.
A size change in the same callback as a split closure counts as structural
redistribution and keeps the previous preference.

Bufferline captures optional `g:BufferlineTabPositions` rows in display order
on `SessionWritePre`. Keep AutoSession's nested events enabled for exit saves.
Scope owns membership and Bufferline resolves exact filenames against the
new buffer IDs. Preserve the second call to `restore_order()` after Scope
recreates unlisted files. Keep `config.bufferline` and picker actions on the
public live snapshot so a tab switch before redraw cannot target another tab.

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

Run `tests/mapping_counts_spec.lua` after changing either navigation fork.
The [shared UI test](../../tests/fixtures/mapping_counts.lua) sends real
input to an embedded editor in the host suite and native smoke checks.
It verifies that quickfix stays lazy, then tests counted panel movements
and jumps from the editing window. It waits for the Visual prefix before
sending the last key because a complete batch can bypass which-key.
Let each fork capture the count at entry. Scheduling a second jump or
feeding another count from the host can apply it twice.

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
For interactive Git reviews, run `tests/git_review_spec.lua` with the [host runner](testing.md#testing).
It creates its own commits, conflicts and linked worktree. The shared
buffer case also checks that Diffview+ restores LSP code lenses after a
refused close and a tab move. Run `tests/git_review_keys_spec.lua` for a
delayed choice from OURS after a LOCAL edit and `tests/git_review_async_spec.lua`
for a source edit during revision lookup.

The Linux and Windows CI jobs run the path fixture against the exact Diffview+ pin.
To repeat it with your locked plugin checkout, run

```bash
nvim --headless --noplugin -u NONE -i NONE -l tests/fixtures/git_review_paths.lua /path/to/diffview-plus.nvim
```

Run a single host regression from the repository root. This command exercises fixed columns with the locked DAP UI.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/dap_sidebar_width_spec.lua
```

## Verify guides and shortcuts

Run `make check-docs` first. It compares the printed shortcuts with their
source and checks the generated search index. For behavior inside Neovim,
use the [single-spec command](contributing.md#run-just-that-test) with the
file that matches your change.

| Change | Spec | What to verify |
| --- | --- | --- |
| Topic name, heading or plugin tag | `tests/workflow_guides_spec.lua` | Every Markdown topic opens at the intended heading. Plugin tags open native help. |
| Link, search or history | `tests/help_navigation_spec.lua` and `tests/guide_links_spec.lua` | Split copies navigate independently. A failed destination keeps the current view. Moved headings still resolve. |
| A shortcut or its description | `tests/keymap_picker_spec.lua` | The picker shows the correct mode and owner. A stale or shadowed mapping cannot run. |
| Staged guide or index checks | `tests/hooks_spec.lua` | A corrected working file cannot mask a stale staged copy. |

For a manual check, follow the [first-launch link exercise](../getting-started/context-help.md#read-a-guide-or-inspect-the-workspace).
After Ctrl-o returns you to the link, press Ctrl-i to revisit the linked
section. Press `q` to close the guide.

## Checking search backends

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

## Verify Neo-tree external search

Use a temporary project and an attached UI. Keep an unsaved source buffer
open. In Neo-tree, press `/`, type a distinctive filename, replace the
query and clear the filter. Check the results, focus and draft after
switching roots and tabs. Include a dotfile named in `always_show`.

Run `tests/explorer_search_spec.lua` with the host runner. The native
smoke test also runs the same fixture with the installed plugins. In the
[fork](https://github.com/abhi-k9/neo-tree.nvim), run the filesystem
`filter_external_spec.lua` and `search_lifecycle_spec.lua` with the
locked Plenary and NUI versions. Keep the [per-tree search changes](https://github.com/nvim-neo-tree/neo-tree.nvim/pull/2132)
when updating the pin.

- Search for `a`, wait for results and type `p`. The header and rows should
  now match `ap`. Keep the filter with Shift-Enter, reopen it and press
  Backspace. Check the broader results. Escape clears the filter.
- Hold one search open, replace it and start another in a second tab.
  The first request must lose ownership before its job stops. Verify
  that delayed output cannot change either current query.
- Hold the completion callback after a match. Clear the filter, close
  the sidebar and release the callback. Repeat with completion before
  closing and with the callback discarded. Verify the tree stays closed,
  the source keeps focus and the draft and disk contents are unchanged.
- In a disposable repository, merge two edits to the same line. Confirm
  `git status --porcelain=v2` reports just one `u UU` record. Check the file
  and its parent in the tree before and after modifying a second file.
  Compare `git ls-files --stage` and the working files across status reads.
- Preview a generated single-line file and a modified source buffer.
  Check the 64 KiB limit and live edits. Verify that Escape, tree closure
  and tab closure leave no preview window or loaded file buffers behind.

## Check Scoper with a live clangd

Run `tests/scoper_plugin_spec.lua` to check the installed revision, command
list and inspection of multiple records. Keep the inspector open during the
sharing check. Compiler flags must stay out of `:DiagnosticShare`.

For a live comparison, use a disposable project with a `.cpp` record
containing `-std=c++17` and the [short template](../templates/cpp/.clangd).
Check that `<leader>ci` still shows the saved C++17 command. In a
[temporary verbose run](../configuration/tooling-configuration.md#clangd-logging-and-position-encoding),
look for the later `-std=c++20` in the command for that same file.
Confirm that the database is unchanged, then remove the test overrides.
Do not require a compile command in the default error-only log.

### Verify clangd initialization and hover

Run the [initialization spec](../../tests/clangd_initialization_spec.lua)
before a live test. It observes JSON after Neovim combines the server,
Blink and local settings.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/clangd_initialization_spec.lua
```

For a live position check, open a disposable C++ file containing
`int f() { /* π 😀 */ int café = 1; return café; }`. Try `K`, `gd` and
`gr` at the second `café`. Complete it from `caf` using Blink, then
rename the local variable. Both occurrences should change and the
comment should survive. Introduce an undeclared name there, check its
underline and undo it. Repeat after restarting with
`clangd = { capabilities = { general = { positionEncodings = { "utf-16" } } } }`
under `lsp.servers`. [Check the negotiated encoding](../configuration/tooling-configuration.md#clangd-logging-and-position-encoding)
in both sessions. Remove the test override afterwards.

To isolate the server, run the [direct probe](../../tests/manual/clangd_churn.py)
with clangd on PATH. It uses Python's standard library and temporary files.

```sh
python3 tests/manual/clangd_churn.py
```

Each process opens and closes 20 files, then requests hover in a fresh
file. Only the second run sends a change immediately before each close.
The probe uses one worker and disables background indexing to expose the
race in a small project. On clangd 23.1.0, the second run can time out
after the server logs receipt. The probe exits nonzero on timeout. It is
an opt-in diagnostic and a successful run cannot rule out the race.

To check whether the stall extends beyond hover, run the following command.

```sh
python3 tests/manual/clangd_churn.py --follow-up
```

After each hover the probe opens a separate file and sends seven requests
without waiting between them. It checks the definition, completion,
references, document symbols, inferred type, semantic tokens and hover
against the fixture. A deliberate unknown name tests diagnostic delivery.
After a timeout it also cancels the original hover. The follow-up has its
own shared ten-second observation window. A late reply cannot turn the
original timeout into a pass. A cancellation notification has no reply
of its own. Look for a result or error on the original request ID.

In a Linux x86-64 run with clangd 23.1.0, all checks passed after open/close.
After open/change/close the server logged cancellation and all seven
requests, but none answered in that window and the diagnostic never arrived.
The input loop was still reading. This evidence cannot establish a permanent
deadlock. Compare the two cases with the same binary and record its
`clangd --version` output. Keep these timing experiments out of CI gates.

[Windows thread stacks](https://github.com/abhi-k9/nvim-config/actions/runs/52128539017/job/161189700677)
showed two workers waiting in `PreambleThread::update` and nine blocked
on the worker semaphore. In [clangd's scheduler](https://github.com/llvm/llvm-project/blob/ea7d852a70e8bdfaf601d6626a760f9771b2c4b4/clang-tools-extra/clangd/TUScheduler.cpp#L453-L546),
the update waits for a required pending preamble to be consumed. Stop
clears the pending slot, but the [AST worker drains queued work](https://github.com/llvm/llvm-project/blob/ea7d852a70e8bdfaf601d6626a760f9771b2c4b4/clang-tools-extra/clangd/TUScheduler.cpp#L1397-L1465).
An instrumented Linux build captured two updates after stop on the same
file. The open filled the empty slot with a required preamble. The change
then waited on that slot while holding a worker permit. With the consumer
stopped, a single worker is enough to reproduce starvation on another file.
The Windows stacks are consistent with this sequence but cannot establish it.

[LLVM PR #256655](https://github.com/llvm/llvm-project/pull/256655) checks
for stop before queuing more preambles. In three paired Linux trials using
the same build settings, the unpatched scheduler stalled on every changed
case. With the patch, both cases returned the expected hover, all seven
follow-up results and the diagnostic in every trial. Check your build before
assuming it includes the fix.

An edit followed by undo can legitimately produce one incremental
`didChange` containing both operations just before `didClose`. Check the
outgoing RPC trace before diagnosing duplicate sends. Do not suppress
that flush or alter Neovim's document tracking to work around the stall.

The manual header switch and symbol preview share one pending action.
Starting either asks clangd to cancel the previous one if it is still
pending. A late reply cannot change the window. The direct probe and C++
stress profile use neither mapping, so this cancellation cannot fix the
open/change/close stall.

For an editor stall, record the actual request ID and timings for send, server
receipt, reply, callback and populated hover window. Check
`client.requests` and `LspRequest` events. A cancelled request stays in
the table until the peer answers. Compare a normal asynchronous `K`
with a separate `request_sync` run. Keep the same open documents, changes,
undo, closes and concurrent requests in a direct protocol replay. Answer
server requests and drain both streams continuously. Separate fresh and
warm indexes and report timeouts alongside completed samples.

### Verify the launcher and build switches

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
manual reloads, filtered rows and cache reuse. It loads the host options
with different project and client paths, checks the database argument at
each RPC launch and verifies that native and disabled modes leave the last
client running. Windows uses a real short name when available and falls
back to a junction. Unix uses a directory symlink.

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

To test a late reply, open a disposable source with a matching header and
one attached clangd. Run these together so shutdown starts before the
editor handles the response.

```lua
local c = assert(vim.lsp.get_clients({ bufnr = 0, name = "clangd" })[1])
local actions = require("config.clang_actions")
actions.request(actions.header)
c:stop()
```

The source should stay visible with edits intact. A live client should
still open the header with `<leader>ch`. Repeat with a rename in place of
`c:stop()`. The reply still refers to the old URI.

When timing restarts, distinguish the shutdown handshake from
`client:stop(true)`, which asks the transport to terminate immediately.
Record the child process state, client exit, `LspDetach` and disappearance
from `vim.lsp.get_client_by_id()` separately. A lookup can succeed while
cleanup is queued. Detaching one buffer can also leave a shared server
running. Scoper owns managed restarts.

## Checking an auto-session upgrade

The [maintained fork at e8cf9d0](https://github.com/abhi-k9/auto-session/blob/e8cf9d0034d73e75d6c348e58c3f2ac44fa072cb/docs/architecture.md)
owns session persistence. It requires Neovim 0.12 or newer. The full config
requires 0.13. Lazy passes the [session spec](../../lua/plugins/session.lua)
options to the fork's normal setup. No host method overrides are needed.

| Operation | AutoSession | nvim-config |
|---|---|---|
| Select | Resolves names, filters picker rows and dispatches commands | Supplies shortcuts, picker preferences, suppression and file-argument thresholds |
| Prepare | Traverses windows safely, skips modified buffers, terminals and readable files, then closes ignored filetypes | Exempts ordinary windows and specific panes, snapshots and closes Neo-tree and DAP panels, serializes Scope |
| Publish | Validates and atomically replaces each file, locks mutations and rejects stale writers | Registers the review suffix and wraps Diffview's synchronous listener with `with_current_save` |
| Complete | Calls success or failure hooks, then `save_complete_cmds` once under the recursion guard | `config.session_panels` checks shutdown and restart state, then lets the fork restore the suspended panels if ownership still matches. |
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

An exception in `pre_restore_cmds` stops a restore before LSP shutdown or
buffer cleanup. Fix the hook and retry. Returning `false` cancels only an
automatic restore. Check picker history after a nested restore. The inner
session should be current and the outer one should be the alternate.

If `published` is true and `success` is false, recover the UI without
undoing the published script. This includes a rejected metadata listener.

The layout and its companions can belong to different generations after a
crash. See [recovery](../workflows/state-files.md#sessions).

Scope owns membership, filename resolution and visibility. Inspect
`require("scope").buffers(tab)` or `require("scope").snapshot()` and see
`:help scope-lua-api`. The file and draft rules live in `config.session`.

### Restoring tab membership

The config uses the public session API from the
[pinned Scope fork](https://github.com/abhi-k9/scope.nvim/blob/1598e08dc7f0f75a08031848d124397a804e961a/doc/scope.txt).
Existing `ScopeState` JSON remains readable. Scope loads at startup with
`restore_state = false`. AutoSession applies the map once after rebuilding
the tabs, including on a verified `ZR` restart.

1. On save, `scope.session.serialize_state()` records ordinary named files in
   visual tab order, including hidden files in inactive tabs. The filter
   checks file type and name without requiring `buflisted`, which describes
   only the active tab. The host resets `last_tab` to zero and leaves every
   live visibility flag alone.
2. After auto-session recreates the windows, `deserialize_state()` validates
   every group, skips old terminal URIs through the host filter and resolves
   literal names. Spaces, Unicode, brackets, `%`, `#`, `$` and legal Ex
   separators survive. A background read leaves the file in its owning tab.
3. Even without a saved map, `scope.reconcile()` repairs missing memberships.
   A visible file joins every tab displaying it, once per tab. A hidden file
   without an owner joins the active tab. The host includes preserved unnamed
   drafts and skips one-shot Git messages. Bufferline pins and order are
   restored after this step.

A tab change or nested session can interrupt a restore. Scope also returns
`false` if an enter callback unlists a file that the active tab still owns
during relisting. If Scope cancels or raises an error, the config skips
the remaining membership and Bufferline steps. If restoring pins changes
the session, discard the old buffer order. Saved breakpoints still refresh
independently. Scope keeps edits
made during an interrupted lookup reachable and avoids relisting files
that keep their tab membership.

`tests/session_scope_spec.lua` covers literal names, invalid metadata, moved tabs,
reentrant tab changes and missing scope.nvim. The native filesystem fixture
uses the pinned fork to restore real files with literal names and check their
contents and tab visibility. It also runs in Windows CI.
[Scope filename lookup](https://github.com/abhi-k9/scope.nvim/blob/1598e08dc7f0f75a08031848d124397a804e961a/lua/scope/utils.lua)

Check the [AutoSession path matcher](https://github.com/abhi-k9/auto-session/blob/e8cf9d0034d73e75d6c348e58c3f2ac44fa072cb/lua/auto-session/lib.lua#L620)
against the [directory exclusions](../workflows/sessions.md#exclude-directories-or-named-layouts)
after a fork change.

### Reproducing the integration checks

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
    nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua "tests/${spec}_spec.lua"
  done
  make ci
  printf 'Disposable test profile: %s\n' "$profile"
)
```

- Update the commit in the Lazy spec and lockfile together. Check the
  [runtime source and pin](../workflows/update-recovery.md#autosession) before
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

## Check large-file recovery

[Large-file mode](../../lua/config/autocmds/bigfile.lua) checks size on
each read. [Recovery](../../lua/config/bigfile_recovery.lua) resolves the
policy then, observes buffer changes even in hidden buffers and schedules
the checkpoint outside textlock. Recheck the buffer, modified state and
swap ownership at dispatch. A reload can supersede an edit and another
editor can claim the file while it is open without a swap.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/bigfile_recovery_spec.lua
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

## Checking folding changes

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

## Check Neogen and snippets

For a Neogen update, run `tests/neogen_spec.lua` for snippet previews and
the real `<leader>cd` mapping with Neovim's bundled Lua parser. Run
`tests/native_snippets_spec.lua` for placeholder order, Tab and Shift-Tab,
indentation and undo in an embedded editor. Run `tests/completion_spec.lua`
to check the shared completion configuration.

With the `cuda`, `typescript` and `tsx` parsers installed, try `<leader>cd` on
`__global__ void add(float *out, int n) {}` and `:Neogen declaration` on
`export interface Options<T> { readonly value?: T }`. Expect two kernel
parameters, no void return and one optional field. Repeating the command
on the declaration should leave the first comment intact. The fork tests
these grammars at pinned revisions. Host CI only requires bundled parsers.

## Checking TODO marker matches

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

## Native feature comparisons

Use separate disposable HOME, XDG and writable plugin directories. Remove
the candidate plugin from the comparison profile and confirm its checkout
is absent. Match the viewport, files and tools. Use [paired runs](performance.md#paired-editor-measurements)
and distinguish requesting a redraw from painting it.

| Integration | Behavior to verify |
| --- | --- |
| LazyDev and LuaLS | Check completion and hover on `vim.api.nvim_get_current_buf`, `vim.uv.hrtime` and `require("which-key").show`. Include an unknown global as a control. Check on-demand plugin libraries and Blink module names. |
| Snippets | Check that the collection supplies entries for C, C++, JavaScript, TypeScript, Lua and Python. Try Python `ase` through Blink, Shift-Tab and optional message removal. Neovim 0.13 rejects mixed text and nested defaults such as `${1:hello ${2:inner}}`. Verify Blink's single-stop fallback and mirrored fields. |
| Markdown and context | Check rendered tables, checkboxes, fenced Lua and sticky ancestors in an attached UI. Run `tests/markdown_review_spec.lua` and `tests/treesitter_context_bigfile_spec.lua` for raw content, hard breaks, rereads and counted jumps. |
| Flash | Run `tests/flash_review_spec.lua`. Verify `s` gives the same match a different label in each split. Use `yR` to yank the same identifier from the other split and verify the window at `TextYankPost`. The portable smoke test checks the displayed keys, inline boundaries and cleanup with the bundled Lua parser. Exercise `S`, `R` and command-line Ctrl-s. Verify labels after a paste, remote yanks and independent drafts and cursors after buffer replacement. On two lines of `ab cde`, `dsd<Enter>` then `j0.` should leave two lines of `e`. A repeat without another match must preserve the text. |

## Checking centered scrolling

Run `nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/neoscroll_spec.lua`.
The attached UI starts at line 401 with `scroll=15`. At 25, 70 and 210 ms
between keys, Ctrl-d then Ctrl-u and the reverse sequence should return
to line 401 with the original viewport. Three Ctrl-d presses should
settle at 446 with the same view as `normal! zz`. The test
compares Ctrl-f and Ctrl-b against native cursor and viewport destinations for counts, reversals and mixed half pages. It also checks a counted Visual motion, immediate big-file movement, loading
Snacks images and Telescope's buffer-local Ctrl-d. Use
`tests/ui_policy_spec.lua` for the reduced-motion fallback.

After updating Neoscroll, run `:checkhealth neoscroll` in a file. The fork
owns animation and centering after `VeryLazy`. The config limits each
animation to 155 ms. Avoid adding a second centering step after a motion.

## Checking Lualine progress after a theme change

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

## Checking terminal integration

Run `nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/terminal_window_spec.lua`
after changing the Toggleterm pin. The POSIX case distinguishes output from
an explicit send using the same job. It checks the reader's row, editor
focus and a marker expanded by the shell. The fork's `tests/scrollback_spec.lua`
drives a UI with keyboard input. Its `tests/paste_spec.lua` records the
bytes received by a PTY as the program enables and disables paste mode.

When changing startup or shutdown, run the fork's `tests/pty_start_spec.lua`
on Linux. It closes a job immediately and checks that a failed launch can
release its buffer without touching a replacement. The fork's
[PTY diagnostic](https://github.com/abhi-k9/toggleterm.nvim/blob/6d209db8abe0724769b2d2aa23f37ae1c16e16f7/CONTRIBUTING.md#closing-a-newly-started-pty)
explains how to reproduce the inherited SIGHUP race under `strace`.

Keep the fork responsible for job and window ownership. Neovim batches
screen updates and follows the last row per view. A host output hook that
jumps to the bottom would move a reader and can race a window change.
Keep paste opt-in at the call site because a single shell can run several
programs with different input modes.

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

## Checking configured filesystem roots

Run `nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/filesystem_roots_spec.lua`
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

## Check tool health without provisioning

Run the following focused test from the repository root.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/health_profile_spec.lua
```

Run `tests/tool_intent_spec.lua` to check that resolving several servers
reads the merged server settings once. A later call must see updated project
overrides. Package-only checks skip the server lookup.

The fresh profile compares the real `:checkhealth config` buffer against
`config.tool_intent.missing_packages()` after `FileType checkhealth`. It
checks that the bridge remains deferred until an ordinary scratch filetype.
The registry fixture builds local tools and receipts before the read-only
phase, then forbids refresh and package changes. It also removes the
launcher records from a disposable receipt and expects health and seed
preflight to reject it for the same reason. Both fixtures run in the
opt-in Windows and macOS smoke workflow.

Use `tests/health_probes_spec.lua` for interruption, timeout and alias cases.
`config.health_probes` queues at most four concurrent jobs with a 1.5 second
timeout each. Neovim can take additional time to terminate a stuck child.
Only identical executable and argument probes share results within a report.
When testing `vim.system` callers, supply both `code` and `signal`. A child
terminated by a signal can return code zero with partial output. The POSIX
case in `tests/health_probes_spec.lua` uses a shell script in place of
`python3` that sends itself SIGTERM. The CMake case in `tests/tooling_spec.lua`
injects the same result and checks that the build stops.
`config.health_tools` reads the resolved declarations, applies the same
receipt and prerequisite checks as provisioning and reports packages in
name order. Use `tests/health_tool_intent_spec.lua`, `tests/tooling_spec.lua`
and `tests/mason_installer_spec.lua` for the Windows, policy and offline cases.

For timing comparisons, launch fresh processes with the same locked plugins
and local registry. Time `:checkhealth config` through the final report
filetype. Record subprocess counts, keep setup outside the timer and compare
installed, empty PATH, slow, hung and aliased executable cases separately.

## Verify Ruff initialization

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/ruff_initialization_spec.lua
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

## Check diagnostic privacy

[DiagnosticShare](../../lua/config/diagnostic_share.lua) builds its own
summary. Only the [writer](../../lua/config/diagnostics.lua) is shared with
the full dump. Add fixed labels, booleans or bounded counts. Avoid
stringifying user values, exceptions, plugin specs or callback results.
Keep DAP redaction and the log-tail limits independent of the summary.
Use synthetic credentials only. Include a standalone bearer value and a URL
with an `access_token` query parameter in the launch arguments. Check that
the default dump hides both, the raw dump preserves both and the shareable
summary includes neither.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/diagnostic_share_spec.lua
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/diagnostic_redaction_spec.lua
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/diagnostic_tail_spec.lua
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/retention_policy_spec.lua
```

The sharing spec reads the final files, checks that synthetic private data
stays out of the summary and verifies that both detailed commands retain
their intended output. Three child editors compete with a pre-existing file
at the same timestamp. Tests also cover failed creates and short writes.
Use synthetic data only. See [report contents](../workflows/troubleshooting.md#share-diagnostics)
before including evidence in an issue.

## Verify format and workspace reports

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/format_info_spec.lua
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/workspace_info_spec.lua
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
