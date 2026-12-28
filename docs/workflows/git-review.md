# Review Git changes and resolve conflicts

Press Space, then `g`, to see the Git shortcuts. Open this guide with
`:ConfigHelp git`. Inside a review, F1 or `g?` shows actions for the focused
panel or layout. Use `q` or Esc to dismiss help.

[Compare](#choose-the-comparison) · [Review keys](#move-through-the-review) ·
[History and worktrees](#history-and-worktrees) · [Conflicts](#resolve-a-conflict-deliberately) ·
[Files outside Git](#compare-files-outside-git) · [Troubleshooting](#troubleshooting)

Git tracks three versions during ordinary editing. **HEAD** is the current
commit. The **index** contains the changes staged for the next commit.
The **working tree** is the set of files on disk. Save your edits first
if you want Git to see them.

The left gutter shows changes beside the code. The right-hand
[overview scrollbar](../configuration/editing-ui-configuration.md#overview-scrollbar)
marks hunk locations across the file, including unsaved edits. Press
`<leader>wb` to toggle it. The gutter remains visible. Outside Git, the
overview compares text with its last save. The star tracks the latest edit
independently of staging.

Opening many splits can grow Neovim's list of Gitsigns namespace names
until exit. Closing a split still removes its preview lines. Keep the
normal Git settings and shortcuts. See the [measured impact](../development/performance.md#gitsigns-namespace-growth)
if you are investigating memory use.

## Link to committed lines

On a tracked file, place the cursor on a line or select a range. Press
`<leader>gy` to copy its permalink or `<leader>gY` to open it in your browser.
If no clipboard is available, paste with `"0p`. When several supported
repositories are configured, select one or cancel. Cancel leaves the clipboard
and browser alone. If you edited the file while waiting, select the lines
again and repeat the shortcut. Copying uses local Git metadata only.
Neither action uploads edits.

Links point to the full local HEAD commit, including detached HEAD. Push the
commit separately if the recipient cannot see it. An unsaved edit or byte
difference (including line endings) triggers a warning because the selected
lines may differ on the remote. New files need a commit first.

Use a repository-local HTTPS or Git SSH remote on github.com, gitlab.com
or bitbucket.org. The picker strips credentials and ignores unsupported
URLs, including local paths, ports and query strings. Disabling Snacks
also disables these mappings.

## Choose the comparison

| I want to see | Shortcut or command | What Git compares |
| --- | --- | --- |
| Work still to stage | `<leader>gd` | Index against working tree. The panel also lists staged changes separately. |
| What the next commit would include | `<leader>gi` or `:DiffviewOpen --cached` | HEAD against the index |
| All tracked local changes together | `:DiffviewOpen HEAD` | HEAD against the working tree |
| This file against a branch, tag or commit | `<leader>gf` | Enter one revision such as `HEAD~2`. Press Enter to accept HEAD. |
| Committed changes on my branch | `<leader>gm` | Type the base branch, for example `origin/main`. Shows changes from the common ancestor through HEAD. |
| Two exact snapshots | `:DiffviewOpen v1.0..v1.1` | The two named endpoints, even if they diverged |
| A single commit | `:DiffviewOpen HEAD^!` | The commit against its parent |

The merge-base review is equivalent to `:DiffviewOpen origin/main...HEAD`
when you choose `origin/main`. It excludes changes unique to the base branch
and uncommitted edits. Use a local ref that already exists. Fetch separately
if you need a fresher remote-tracking branch. No checkout or fetch runs here.

Git finds changed paths on disk and in the index. A local pane can show
your unsaved buffer once a path is listed. A change made only in memory
might not appear in the list. Opening a review never saves it for you.
For a small edit in an attached file, use Gitsigns `]h` / `[h` and
`<leader>gp` to preview it. `<leader>gs` explicitly stages or unstages a
hunk. `<leader>gr` discards a hunk.

To scroll through several files in one read-only patch, run
`:Gitsigns diff --patch` from an attached file. Unstaged changes come
first. A partially staged file appears in both sections. Use `]f` and
`[f` for files, `]c` and `[c` for hunks and `q` to return. Add
`--diff=split` for two columns. The review shortcuts below open Diffview+.

Diffview+ temporarily hides LSP code lenses so the lines in the two
panes line up. This also affects other windows showing the same buffer.
When the review releases it, previously enabled lenses can appear again.
If a language server attaches during the review, Diffview+ keeps diff
folding in the comparison panes.

## Move through the review

- `j` / `k` move in the panel. Enter opens the highlighted entry.
  Tab / Shift-Tab visit the next / previous file, and `]F` / `[F` go to the
  last / first. In a diff pane, use `]c` / `[c` to move by hunk.
- `<leader>e` focuses the review panel. `<leader>gt` hides or shows it.
  The buffer prefix `<leader>b` stays available. Below 100 columns the file
  panel opens at the bottom. Use `i` there to switch tree/list, or
  `g<C-x>` to cycle layouts. Pane headers identify each side.
- In the files panel, `w` marks a file or Visual selection, `H` hides or
  reveals marked entries and `C` clears marks. Marks last for that review.
  Marking does not stage anything. Clear marks before using a bulk action.
  In Normal mode `s` / `-` stages or unstages the selection. Check the
  targets first. Avoid `S` (stage all), `U` (unstage all) and `X` (restore)
  during inspection. The history panel also uses `X` to restore an entry.
  Visual `w` marks files. Use Visual `<leader>gh` in a source file to see
  the history of selected lines.
- Check both sections for a partially staged file. Renames show old and new
  paths where Git detects them. A deleted or newly added file has one empty
  side. Binary panes may be blank. Inspect the path and status in the panel.
  Use the working-tree review for untracked files.
- `<leader>gD` closes the current review. `<leader>gd` inside a review
  also closes it. In the file, history or worktree list, `q` does the same.
  These keys return to the source window if it still displays the original
  buffer. A window reused for another buffer stays untouched. Native
  `:DiffviewClose` uses Neovim's tab selection.

**An index pane is editable.** Writing it changes what is staged. A normal
close refuses to lose unsaved index edits. Inspect those edits and undo
unwanted changes in that pane or intentionally write them. Avoid
`:DiffviewClose!` and `:DiffviewRefresh!` because they can discard edits.
Use `R` in the files panel or `:DiffviewRefresh` after external Git changes.

## History and worktrees

Use `<leader>gh` for the current file or Visual line range, `<leader>gl`
to keep the working copy beside older revisions, and `<leader>gH` for
repository history. The history panel offers `L` for details, `y` to copy
a hash and `g!` to change options. A new, uncommitted path has no history.
The file shortcuts handle spaces, Unicode, Git pathspec characters such as
brackets, and Windows separators. A literal POSIX backslash is ambiguous
to Diffview. Use Git directly for that file. Raw Diffview commands still
accept patterns.

Open a file in the intended checkout, including a nested repository.
`<leader>gw` opens `:DiffviewWorktreeOverview`. Use `j` / `k` to select,
`R` to refresh and Enter to inspect the worktree. When it has unique
commits, Diffview can open a branch comparison. Otherwise it can show the
working tree. Check the headers. Use `<leader>gi` for that checkout's index
and close each nested review to return to the list. If the overview reports
that `git_cmd` is unavailable, check Git on PATH or the absolute executable
configured for Diffview+.

**Literal worktree names.** Enter, `o`, `l` and double-click open the
selected checkout literally, including names like `tree [ab]` and
`tree {a,b}`. Staged, file and merge-base comparisons (`<leader>gi`,
`<leader>gf` and `<leader>gm`) also pass the resolved checkout directly
to Diffview+. Check `:pwd` and the pane labels before editing.

The review shortcuts still refuse paths where a set environment variable
like `$PROJECT` could redirect the tab's working directory. They also
refuse line breaks and, on POSIX, literal backslashes that Diffview+
treats as separators. If you see a path warning, run Git directly in the
intended checkout.

`<leader>tg` opens LazyGit for committing, fetching or continuing a merge.
A running process keeps its old directory. Check the repository before
acting, or quit it with `q` and reopen. To keep separate processes across
worktrees, enable [per-project LazyGit](../configuration/debug-terminal-configuration.md).

## Resolve a conflict deliberately

1. Press `<leader>gd` and select a conflicted file. In the initial mixed
   layout OURS and THEIRS are above the editable LOCAL result. During a
   rebase, OURS is typically the branch being rebased onto and THEIRS is
   the commit being replayed. Check the labels before choosing.
2. In LOCAL, use `]x` / `[x` to move between conflict markers. Edit freely
   or choose `<leader>co` for OURS, `<leader>ct` for THEIRS or `<leader>ca`
   for all marker content, including any BASE text. `dx` deletes the region.
3. BASE is the common ancestor. Use `<leader>cb` to take BASE for the
   current conflict or `<leader>cB` for every conflict. These actions need
   ancestor markers from Git's `diff3` or `zdiff3` conflict style.
   If any targeted conflict lacks
   those markers, Diffview+ warns and leaves the result unchanged.
   To inspect BASE with ordinary Git markers, cycle with `g<C-x>` to four
   panes. In LOCAL, `1do` obtains a BASE **diff hunk**, `2do` OURS and
   `3do` THEIRS. A hunk can have different boundaries from a conflict.
4. Uppercase `cO`, `cT`, `cB`, `cA` after the leader and `dX` affect **every
   conflict**. A whole-file replacement also discards cleanly merged lines
   and unsaved edits in LOCAL. Use the [whole-file choices](#replace-the-whole-result)
   only if you intend that. For a modify/delete conflict, decide explicitly
   whether to keep the file.

### Check the resolution before continuing

Run the Git commands in the worktree you reviewed. Replace `path/to/file`
with the affected path relative to your current directory.

- [ ] **Review LOCAL.** Check the intended combination of both sides,
  including changes outside the conflict. Save the file if you kept it.
  A confirmed deletion is already staged.
- [ ] **Stage the reviewed result** in Git or LazyGit. Run
  `git ls-files -u -- "path/to/file"`. Expect **no output** for a resolved
  path. A marker count of zero alone cannot confirm this.
- [ ] **Inspect the index.** Check `git diff --cached -- "path/to/file"`
  against the intended result. It can be empty when you kept the current
  version. `git diff --cached --check` should flag no new conflict markers
  or whitespace problems.
- [ ] **Check the entire operation.** Run `git status`. Resolve any other
  unmerged paths and check the staged file list before following Git’s
  instructions to commit or continue the operation.

### Replace the whole result

In a merge pane in Normal mode, press `<leader>cs` and pause to see the
choices in which-key. The prefix leaves the result alone even after the
mapping timeout. Press Esc to cancel or finish with one letter. You can
also type the full shortcut without pausing. Without which-key a prompt
waits for the same letter or Esc.

Finish a pending choice in the same pane. A delayed choice is ignored if
you switch windows or tabs, change the active buffer or edit LOCAL while
the menu is open. This protects LOCAL even when you opened the menu in
OURS, THEIRS or BASE. Check the result and start the shortcut again.

| Shortcut | Replace LOCAL with | Required layout |
| --- | --- | --- |
| `<leader>cso` | Entire OURS file | Three or four panes |
| `<leader>cst` | Entire THEIRS file | Three or four panes |
| `<leader>csb` | Entire BASE file | Four panes |

Use `g<C-x>` to show the required side. A choice outside the current
layout leaves LOCAL unchanged. Copying file contents replaces the buffer
in memory. Check the result before saving or staging. Use `u` immediately
to undo a mistaken copy.

**If one side deleted the file**, choosing that side prompts for confirmation.
The default is **No**. Diffview+ refuses deletion while LOCAL has unsaved
edits. **Yes** runs `git rm -f`, removing the working file and staging the
deletion. Check `git diff --cached`. For a regular file, Diffview+ prints
a recovery command in `:messages`. Buffer undo cannot reverse a staged deletion.

In an ordinary editing tab, including one displaying the same file,
`<leader>cs` swaps the next parameter and `<leader>cS` swaps the previous
one. A custom buffer-local `<leader>cs` takes priority. Inspect it with
`:verbose nmap <leader>cs`. Diffview borrows the three longer shortcuts for
the review and restores existing local bindings when it detaches. The
whole-file actions are Normal-mode only.

## Compare files outside Git

Start in a directory containing the inputs. Use `:DiffviewDiffFiles old.txt new.txt`
or `:DiffviewDiffDirs old/ new/`. Both sides can be real editable files.
For a three-way merge, prepare the output file first, then run
`:DiffviewMergeFiles result.txt ours.txt theirs.txt`. To supply an ancestor,
use `:DiffviewMergeFiles result.txt base.txt ours.txt theirs.txt`.
Write only the intended output. These commands also work outside a repository.

For these three commands, Diffview+ detaches language servers from editable
files in temporary directories by default. Use `--scratch-guard=false` for
ordinary files there or `--scratch-guard=true` for scratch copies elsewhere.
Put `--` before filenames that start with a dash. The plugin sets
`b:autoformat` to false, but the config has its own save policy. Check
`:FormatInfo` and use `:FormatToggle` to pause formatting if needed.

## Troubleshooting

- For slow repositories, restrict the list with `:DiffviewOpen -- src/ docs/`
  or `:DiffviewOpen -uno` and try `:DiffviewFileHistory --max-count=50`.
  History skips the remote reachability scan for subject colours. Revision
  panes above 20,000 lines skip Tree-sitter highlighting.
- The revision prompts reject options and ranges. Esc cancels the prompt.
  `<leader>gD` cancels a pending comparison. Editing the file during
  the prompt or Git lookup cancels `<leader>gf`. Review your edits and run
  the shortcut again. A lookup times out after ten seconds. Diffview's
  own Git calls can still take longer. Check
  `:DiffviewLog`, `:pwd`, Git 2.31+ on PATH and whether the refs have a
  common ancestor.
- Use `:ConfigHelp diffview-commands`, `:ConfigHelp diffview-conflict-versions`
  or `:ConfigHelp gitsigns` for plugin references. See the
  [reproductions for the pinned revision](../development/diffview-notes.md).
