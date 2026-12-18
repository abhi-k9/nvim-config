# Diffview+ integration notes

Use the [Git review guide](../workflows/git-review.md) to learn the keys.
Use these checks when changing the [plugin spec](../../lua/plugins/git.lua),
the [review commands](../../lua/config/git_review.lua) or the
[session integration](../../lua/config/session_review.lua).

The config pins [Diffview+ 1b6da47](https://github.com/dlyongemallo/diffview-plus.nvim/tree/1b6da475fb7dc37f3182b2f9491de0d2c49dcfc1).
Keep the commit in `lua/plugins/git.lua` and `lazy-lock.json` together.
See [session ownership](#session-ownership-and-upgrade-checks) before
changing how the host handles saves and exits.

Diffview+ [preserves diff folds](https://github.com/dlyongemallo/diffview-plus.nvim/pull/422)
when an `LspAttach` handler changes fold settings in a review pane.
The earlier `76972ae` update [suspends code lenses](https://github.com/dlyongemallo/diffview-plus.nvim/pull/415)
and [reports failed process starts](https://github.com/dlyongemallo/diffview-plus.nvim/pull/416)
through the job's normal failure callback.

In `tests/git_review_spec.lua`, the working file is also open in two
editing windows. Enable lenses on that buffer, enter the review and check
that they are off. After a refused close, undo the index edit, move the tab
and close it. The original buffer should regain its lenses, focus and draft.
Keep this lifecycle in Diffview+. A host callback that enables lenses on
every exit would also enable them for users who had turned them off.

The earlier `b30808e` update covered [worktree Git discovery](https://github.com/dlyongemallo/diffview-plus.nvim/pull/411)
and [error reporting](https://github.com/dlyongemallo/diffview-plus.nvim/pull/414),
[shared LOCAL windows](https://github.com/dlyongemallo/diffview-plus.nvim/pull/412),
[modify/delete conflicts](https://github.com/dlyongemallo/diffview-plus.nvim/pull/409)
and [window option restoration](https://github.com/dlyongemallo/diffview-plus.nvim/pull/410).

| What to check | Where to start |
| --- | --- |
| A partial shortcut swaps parameters or inserts a line | [Merge timing](#merge-prefix-and-keyboard-timing) and `tests/git_review_keys_spec.lua` |
| Choosing BASE changes the wrong text | [Ancestor markers](#base-without-ancestor-markers) |
| A review opens the wrong checkout | [Worktree paths](#literal-worktree-selection-and-restore) |
| Closing history produces a late error | [Closing a pending history](#history-closed-during-initial-population) |
| A restore duplicates tabs or brings back an old review | [Session checks](#session-ownership-and-upgrade-checks) and `tests/git_review_spec.lua` |

The Bash examples load Diffview+ alone so you can separate plugin behavior
from the config's mappings and checks. Set `DV` once in that shell to the
absolute path of the checkout you want to test. For example, if Neovim uses
the default Linux data path, run
`export DV="$HOME/.local/share/nvim/lazy/diffview-plus.nvim"`.
Check the revision with `git -C "$DV" rev-parse HEAD`. The original
comparisons used Linux, Neovim 0.13.0, Git 2.56.1 and the plugin's default
mappings at `fc4438a`.

## Merge prefix and keyboard timing

In an ordinary editing tab, `<leader>cs` swaps parameters. In a review,
that same prefix starts a whole-file choice. Press `o` for OURS, `t` for
THEIRS or `b` for BASE with the fourth pane visible. The same file can
be open in both tabs, so the buffer alone cannot identify the action.
Previously, pausing for 400 ms could swap `add(alpha, beta)` and a late
`o` could insert a line.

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

Set a Git identity for the test commits. The following commands create
a temporary repository and deliberately cause a conflict.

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
then `cb`. At `fc4438a` this left only `head` and `tail`, even though
`git show :1:merge.txt` contained `ancestor`. The bulk action `cB` had the
same problem.

Since `a64565c`, both actions warn and leave the buffer unchanged. The bulk
action checks every conflict before editing. An empty ancestor with
explicit diff3 markers remains a valid BASE. The config uses the native
`<leader>cb` and `<leader>cB` actions. `tests/git_review_spec.lua` exercises
both Git marker styles and checks that the index and disk stay untouched.

## Literal worktree selection and restore

Create two worktrees whose names could match the same shell pattern.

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

Press Enter on `brackets`. At `a64565c`, the overview passed the path
through `-C=` expansion and the LOCAL pane showed `sibling`. At the current
pin it shows `literal`. The overview passes Git's resolved root separately
as `literal_cpath` and the session companion preserves it for replay.
Interactive `-C` still expands variables. The plugin's
`worktree_literal_spec.lua` exercises both paths.

Repeat with worktrees named literally `$REVIEW_TEST` and `other` and set
`REVIEW_TEST=other`. Open a file in each checkout, with the literal one last.
At `76972ae`, `require("diffview").open({})` could select `other`. Now the
review should reuse the literal file's buffer. The plugin's
`literal_buffer_spec.lua` also checks overview discovery, comparison with
the default branch and line history (`-L`).

The overview and staged, file and merge-base comparisons pass literal
roots. Two cases still need a check when opening a review.

- With `REVIEW_TEST=other`, Neovim 0.13.0 expands `$REVIEW_TEST` in
  `:tcd` even with `magic.file=false`. The plugin can display the intended
  file while `:pwd` points at the sibling. Check the environment at
  activation because it may have changed since the last refresh.
- On POSIX, create worktrees named `tree\child` and `tree/child` with
  different local changes. Even with `literal_cpath`, the adapter treats
  the backslash as a separator and opens the sibling.

`tests/git_review_spec.lua` checks the LOCAL pane and tab directory for
literal paths, plus refusal of unsafe names after refreshing with `R`.

## History closed during initial population

Run this from a Git repository with at least one commit. The editor should
open and immediately close history without reporting an error.

```bash
nvim --headless -u NONE -i NONE --cmd 'lua vim.opt.rtp:prepend(vim.env.DV)' \
  +'runtime plugin/diffview.lua' +'lua require("diffview").setup({})' \
  +'lua vim.cmd.DiffviewFileHistory(); vim.cmd.DiffviewClose(); vim.wait(200)' +qa
```

At `a64565c`, queued work could access the destroyed panel's entries.
The current pin cancels pending log streams and ignores late callbacks.
The plugin's `file_history_close_spec.lua` covers immediate close, a stream
that has yet to deliver its first record, and a late completion after a
second history opens.

## Missing Git in the native overview

Start the same isolated editor with no Git executable available, using
absolute paths for Neovim and the plugin. For example, on Linux run

```bash
NVIM_BIN=$(command -v nvim)
PATH=/missing "$NVIM_BIN" --headless -u NONE -i NONE \
  --cmd 'lua vim.opt.rtp:prepend(vim.env.DV)' +'runtime plugin/diffview.lua' \
  +'lua require("diffview").setup({})' +DiffviewWorktreeOverview +qa
```

Expect a `git_cmd` error and no review tab. The plugin also catches
failures to start Git during discovery. Let `<leader>gw` use this check.
A host check for `git` on PATH would reject a working absolute `git_cmd`.
Keep the literal path checks and the separate Git checks for comparisons
that use the host's Git executable.

## Shared file after session restore

In a disposable Git repository, change a tracked file on disk. Start
Neovim with only the pinned Diffview+ on the runtime path and run
`:runtime plugin/diffview.lua` and `:lua require("diffview").setup({})`.
Open the changed file in the first tab, run `:DiffviewOpen`, wait for
both panes and save with `:mksession! Review.vim`. Quit and start a new
editor with the same plugin setup. Run `:source Review.vim`.

At `0b02a40`, two saved tabs became three because the editor already
owned the LOCAL buffer. New saves record which windows belong to the
review. Expect one editing tab and one live review. Diffview+ checks the
saved split order and names before closing unmodified review windows.
It leaves ambiguous layouts alone. A legacy companion can still leave an
extra tab. Check its contents and save the corrected layout again.

## Scrolling after a review

With the same changed file, run `:set scrollopt=ver`, open a review,
wait for both panes, then run `:DiffviewClose` and `:set scrollopt?`.
Repeat with the Neovim default `ver,jump`. On Neovim 0.13.0 with the
plugin alone, `0b02a40` left the option empty in both cases. At `1b6da47`
the custom value still changes to `ver,jump`. Use `:set scrollopt=ver`
again if needed.

Recheck with a real layout when updating the pin. The view saves and
restores the option, but opening the files runs `:diffoff!`, which can
remove `hor` from the value the view just applied. Diffview+ preserves
mid-review changes. A host reset on tab leave could overwrite intentional
user changes too.

## Session ownership and upgrade checks

Neovim saves the window layout in a Vim script. Diffview+ saves review
details in a separate file beside it, called a sidecar. For example,
`Review.vim` and `Review.vim.diffview.json` need to describe the same save.
AutoSession serializes writes for the sessions it manages. Other tools
can still call `:mksession` directly.

| Upstream behavior | Integration boundary |
| --- | --- |
| [Exit tracking](https://github.com/dlyongemallo/diffview-plus.nvim/pull/418) keeps a native save intact if the review closes and the script stays unchanged. | A changed script can belong to another editor. Suppress the exit fallback for managed sessions. |
| [Private staging](https://github.com/dlyongemallo/diffview-plus.nvim/pull/419) gives each writer an exclusive temporary file in the destination directory. | An occupied legacy `.tmp` is irrelevant. The last rename still wins, so keep the AutoSession lock and ownership check. |
| [Script matching](https://github.com/dlyongemallo/diffview-plus.nvim/pull/420) checks `session_sha256` before using the companion for cleanup or replay. | Older v1 files without the field remain readable. A digest cannot distinguish two saves of identical script bytes. |
| [Deferred restoration](https://github.com/dlyongemallo/diffview-plus.nvim/pull/421) ties cleanup and replay to one load and one snapshot. [Supersession checks](https://github.com/dlyongemallo/diffview-plus.nvim/pull/430) also cover adapter errors and views opened during replay. | Keep the original callbacks so Diffview+ can advance its generation. These checks run inside one editor. |

### Rechecking the host adapter

Run `nvim --headless --noplugin -u NONE -l tests/run.lua tests/git_review_spec.lua`
from the config root with the chosen dependency available to the test
profile. The fixtures use separate editors for saving and restoring. Check
autosave with the file panel open and closed. At least one virtual pane must
survive so Lazy loads Diffview before `SessionLoadPost`. Test a file already
open in the editing tab as well as a file opened by the review.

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

Managed saves request nested events so `SessionWritePost` also runs on exit.
The exit regression pauses a review editor in `VimLeavePre`, after Diffview+
has observed the script. A second editor saves an ordinary layout. Without
the host's `VimLeave` guard the first editor writes its stale review against
the **new** script, so even the new digest matches. Check the companion's
absence and the visible tabs in a fresh editor.

The pinned Diffview+ returns no status for a failed metadata rename.
While holding the lock, the host checks the pinned plugin's
`_session_record` on live views and verifies that a review was published
or cleared. A legacy staging file must survive a successful save untouched.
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
