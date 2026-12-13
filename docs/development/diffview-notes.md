# Diffview+ integration notes

Reproduced on Linux with Neovim 0.13.0, Git 2.56.1 and
[Diffview+ fc4438a](https://github.com/dlyongemallo/diffview-plus.nvim/tree/fc4438ab0be5a9c0f7d7e739be065a6ba73e0d39).
The examples use the plugin's default mappings in an isolated editor.
The host guards missing BASE markers and ambiguous worktree activation.
The reproductions below describe the underlying plugin behavior.
See [Git reviews](../workflows/git-review.md) for the user workflow.

As of 2026-12-13 upstream main is still the pinned revision.
[BASE protection PR 401](https://github.com/dlyongemallo/diffview-plus.nvim/pull/401)
is open. All ten review fixes remain outside the upstream default branch.
After adoption, retest the BASE guard, literal worktree selection, temporary
sidecar name check and exit fallback separately. Private staging files do
not establish session ownership. AutoSession still owns the publication
lock and generation checks.

## Merge prefix and keyboard timing

The pinned plugin attaches complete side mappings to the result buffer
while its review tab is active. The same Lua file can also be open in an
editing tab. A global `<leader>cs` with no context check used to swap
`add(alpha, beta)` after the 400 ms timeout, then a late `o` opened a line.

The Tree-sitter callback checks the active review tab and live buffer-local
side callbacks, including in the one-pane layout with diff mode off. Direct
chords invoke Diffview. A temporary shorter mapping with `nowait` could
swallow them or overwrite an existing local binding.

Replaying a delayed chord after a tab switch can run the swap in the source
tab. The which-key filter excludes only Diffview's three side bindings.
Its dynamic choices capture the window, buffer, change tick and callback
and check them again before dispatch. Without which-key, the same actions
are available through a single-key prompt. Neither path installs a map.

The pinned plugin looks up existing bindings by the exact left-hand side
reported by Neovim. For example, Neovim reports a space followed by `cso`
when the configured key is `<leader>cso`. The host supplies the expanded
key to Diffview and includes the symbolic shortcut in the help description.
Recheck this workaround when the plugin changes how it restores keymaps.

`tests/git_review_keys_spec.lua` drives the real input loop in a child process.
It compares each complete result with the corresponding Git stage and checks
that the bytes on disk and all index entries stay unchanged. It also tests
cancellation, tab changes, layout cycling and native help.

## BASE without ancestor markers

Use Bash in a new temporary directory with a Git identity configured.
Export `DV` with the absolute path of a checkout at the revision above.

```bash
cd "$(mktemp -d)" || exit 1
git init -b main
printf 'head\nancestor\ntail\n' >merge.txt
git add merge.txt
git commit -m ancestor
git switch -c topic
printf 'head\ntopic\ntail\n' >merge.txt
git commit -am topic
git switch main
printf 'head\nmain\ntail\n' >merge.txt
git commit -am main
git -c merge.conflictStyle=merge merge topic
# The merge should report a conflict.
nvim -u NONE -i NONE --cmd 'lua vim.opt.rtp:prepend(vim.env.DV)' \
  +'runtime plugin/diffview.lua' +'lua require("diffview").setup({})' \
  +'DiffviewOpen' merge.txt
```

In LOCAL place the cursor on line 3 and press the default leader (backslash)
then `cb`. The buffer now contains only `head` and `tail`, even though
`git show :1:merge.txt` contains `ancestor`. Exit without writing. The
whole-file `cB` action has the same ambiguity.

In `lua/diffview/actions.lua`, `conflict_choose` and `resolve_all_conflicts`
substitute an empty list when BASE content is missing. The proposed fix is
to distinguish an absent ancestor **marker** from a present empty ancestor
region in the parser. Refuse an unavailable BASE with a warning. Check every
target before changing any region in the bulk action. Cover ordinary, diff3,
empty-ancestor and mixed-marker fixtures. Keep explicit deletion available.

## Overview opens a different worktree

In a separate temporary directory, with the same `DV` variable, run

```bash
cd "$(mktemp -d)" || exit 1
git init -b main main
cd main || exit 1
echo base >f
git add f
git commit -m base
git worktree add -b brackets '../tree [ab]'
git worktree add -b sibling '../tree a'
echo literal >'../tree [ab]/f'
echo sibling >'../tree a/f'
nvim -u NONE -i NONE --cmd 'lua vim.opt.rtp:prepend(vim.env.DV)' \
  +'runtime plugin/diffview.lua' +'lua require("diffview").setup({})' \
  +'DiffviewWorktreeOverview' f
```

Press Enter on `brackets`. The LOCAL pane shows `sibling` instead of
`literal`. In `WorktreeOverviewView:enter_selected` the path from Git is
appended to `-C=`, then `diffview_open` asks the argument parser to expand it.
The lifecycle hook is a notification and cannot veto the dispatch.

The host registers a status provider on the first overview open, as
documented in `:help diffview-worktree-overview-hooks`. The **BLOCKED**
column can arrive asynchronously. The guard uses the public refresh hook
and the configured bare-row visibility to track ambiguous rows per tab. It guards all four default activation keys
before invoking the native action. If the row count disagrees with the last
refresh, it asks for a refresh. This assumes the pinned overview displays
entries in the order supplied by the hook. Recheck that contract on upgrades.
Direct plugin dispatch still needs an upstream fix.

A second reproduction uses sibling directories named literally `$REVIEW_TEST`
and `other`. Set `REVIEW_TEST=other`, open the literal file with filename
expansion disabled and call Diffview's ordinary open action. Its path
library expands the whole component even with no explicit `-C`. The host
checks for defined variable components before opening a review, including
from a real file buffer. Raw plugin commands still need upstream handling.

Pass the already resolved worktree path as a literal directory through the
internal API, bypassing command-line expansion for this caller. Preserve
interactive `-C` expansion. Test both sibling names together, assert the
opened adapter's root and check that the two working copies remain unchanged.

## History closed during initial population

In a nonempty Git checkout with the same exported `DV`, run

```bash
nvim --headless -u NONE -i NONE --cmd 'lua vim.opt.rtp:prepend(vim.env.DV)' \
  +'runtime plugin/diffview.lua' +'lua require("diffview").setup({})' \
  +'lua vim.cmd.DiffviewFileHistory(); vim.cmd.DiffviewClose(); vim.wait(200)' +qa
```

The history tab closes, then `FileHistoryPanel:num_items` at line 458
passes a nil entries table to `ipairs`. The scheduled callback in
`FileHistoryView:post_open` still calls `file_safeguard` after the panel
was destroyed. Waiting for the initial history to display before closing
avoids this race.

The upstream fix should check the view's closing signal and tab validity
at the start of the scheduled callback and again in the completion handler
before reading panel state. Test immediate close, close during a delayed log,
and opening a second history before the first one returns. Delaying the
host's close by one event-loop turn can also block during panel shutdown.

## Missing Git in the native overview

Start the same isolated editor with no Git executable available, using
absolute paths for Neovim and the plugin. For example, on Linux run

```bash
NVIM_BIN=$(command -v nvim)
PATH=/missing "$NVIM_BIN" --headless -u NONE -i NONE \
  --cmd 'lua vim.opt.rtp:prepend(vim.env.DV)' +'runtime plugin/diffview.lua' \
  +'lua require("diffview").setup({})' +DiffviewWorktreeOverview +qa
```

The fallback `resolve_git_overview_adapter` tries to spawn Git after adapter
discovery skips the unavailable executable. Check the configured executable
before the bare-repository probe and return a normal warning on spawn failure.
The config's worktree shortcut checks PATH first.

## Shared file after session restore

In a disposable Git repository, change a tracked file on disk. Start
Neovim with only the pinned Diffview+ on the runtime path and run
`:runtime plugin/diffview.lua` and `:lua require("diffview").setup({})`.
Open the changed file in the first tab, run `:DiffviewOpen`, wait for
both panes and save with `:mksession! Review.vim`. Quit and start a new
editor with the same plugin setup. Run `:source Review.vim`.

Two saved tabs become three, with the local file in two ordinary tabs
plus a working review. In `lua/diffview/session.lua`, `cleanup` treats
files the review created as temporary, but the existing file is absent
from `created_paths`. Its window keeps the old tab alive. Diffview+ can
address this by tracking which windows belonged to a saved view. The
host cannot safely infer ownership from duplicate filenames alone.

## Session ownership and upgrade checks

The [integration revision eec9879](https://github.com/abhi-k9/diffview-plus.nvim/commit/eec98792798bb788e13413b56d055e49039ed66d)
was tested in a disposable profile. The configured revision remains
`fc4438a`. A change on the integration branch does not establish that it
has reached upstream or the lockfile.

| Reproduction on the pin | Observation with the integration revision |
| --- | --- |
| Overlap two native sidecar writes before rename. Both use the same temporary path. | Each writer has a private temporary file. |
| Replace the script without updating its companion, then source it with Diffview loaded. The old review reopens. | A digest mismatch prevents replay of a newly written companion. |
| Write a native session, close the review and exit without another write. The exit fallback deletes the saved review. | The unchanged script keeps its companion. |
| Change sessions before deferred cleanup runs. The older callback can remove the newer session's virtual buffer. | The callback checks which load it belongs to. |
| Select a worktree named `$REVIEW_TEST` with that variable pointing at a sibling. The wrong checkout can open. | Native overview selection keeps the literal path and LOCAL file. |

The integration revision also records window ownership for new saves.
A legacy companion can still leave an extra tab when the file was open
before the review. Preserve the original files, check the layout and save
again with a version that records ownership. Do not infer which tab to
close from a shared filename.

### Rechecking the host adapter

Run `nvim --headless --noplugin -u NONE -l tests/run.lua tests/git_review_spec.lua`
from the config root with the chosen dependency available to the test
profile. The fixtures use separate editors for saving and restoring. Check
autosave with the file panel open and closed. At least one virtual pane must
survive so Lazy loads Diffview before `SessionLoadPost`. Loading the plugin
early by itself can leave an extra ordinary tab.

The [host review integration](../../lua/config/session_review.lua) runs when
Lazy loads Diffview+. It preserves the complete callbacks in the
`diffview_session` group, including any closure that advances the plugin's
restore generation. AutoSession's `with_current_save` checks the published
layout under its shared lock. Keep the callback synchronous. A true result
means the callback ran. A false result means ownership was lost or the
update failed. Only `nil` permits the normal native `:mksession` path.
The `redirect` fixture changes `v:this_session` with a native write before
the managed listener runs. The layout is already on disk. Expect one
completion with `published = true` and `success = false`, and no review
written to either destination by that listener.
Managed saves request nested events, so the host skips the duplicate
`VimLeave` callback for scripts in the session directory.

At `fc4438a`, Diffview+ returns no status for a failed metadata rename.
While holding the lock, the host checks the pinned plugin's
`_session_record` on live views and verifies that a review was published
or cleared. It also refuses to reuse an occupied `.diffview.json.tmp`.
An error reaches AutoSession completion even when the layout was already
published. The regression fails the first rename and a later replacement,
then checks a successful retry. Revisit this check if Diffview+ reports
write results directly or changes how it records views.

AutoSession filters picker entries and manages the registered
`.diffview.json` suffix for deletion, expiry and copy conflicts. When
Diffview+ is unloaded, the host requests cleanup on publication. When
loaded, Diffview+ owns the contents. A failed primary deletion leaves
the review alone. A successful deletion removes only unchanged companions.

Pause one editor in `SessionWritePost` before the review handler. In a second
editor, save a review over an ordinary layout, save an ordinary layout over a
review, or delete the layout. Resume the first editor. The newer review must
still restore in the first case. No companion should exist in the other two.
Recheck all three cases before removing the guard. Native writes by other
tools do not participate in AutoSession's lock.
