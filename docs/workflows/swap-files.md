# Swap files: collisions, recovery and cleanup

Neovim periodically writes unsaved changes to a swap file. After a crash,
lost connection or power failure, that file can help you recover work.
A swap can also belong to someone still editing the file. **Check the
owner and compare the text before deleting anything.**

| Situation | Do this |
|---|---|
| A prompt says "Swap file found" | [Check the suggested action](#when-you-open-a-file-that-has-a-swap). Press Esc to cancel if unsure. |
| A file opened read-only by itself | Check the notice for a live owner, a remote owner or an unreadable swap. Resolve that case before `:e!`. |
| You recovered a file | [Compare it with the disk copy](#recover-unsaved-work), save or discard your changes, then use `:SwapDelete`. |
| Leftovers keep piling up | [Run `:SwapClean`](#clean-up-leftovers) to review candidates. It asks before deleting any swaps. |
| Neovim won't start cleanly | `nvim --clean -r` lists swaps in the default search directories without loading the config |

## Where swaps live

Swaps go to `stdpath("state")/swap/` (Neovim's default `'directory'`):

| OS | Folder |
|---|---|
| Windows | `%LOCALAPPDATA%\nvim-data\swap\` |
| Linux, macOS | `~/.local/state/nvim/swap/` (`$XDG_STATE_HOME/nvim/swap/` when that is set) |

With `NVIM_APPNAME=foo` the `nvim` part becomes `foo`. Run
`:echo &directory` to check the actual paths. A custom `'directory'`
can contain several locations, including `.` for the edited file's
directory. WSL and native Windows normally use separate swap folders.

If the OS denies permission to check a local owner PID, the guard and cleanup
commands treat the swap as in use. An explicit `:SwapDelete` path preserves
literal dollar signs in filenames.

With a directory ending in `//` (the default), Neovim encodes the full
path in the swap name using `%` for path separators. Other directory
settings can use shorter names. When a `.swp` already exists, the
next one is `.swo`, then `.swn`, and so on. Examples:

| Swap name | Edited file |
|---|---|
| `C%%Users%me%proj%main.cpp.swp` | `C:\Users\me\proj\main.cpp` |
| `%home%me%proj%main.cpp.swp` | `/home/me/proj/main.cpp` |

## Editing large files

Files **larger than** `vim.g.big_file_size` (default 1 MiB) skip swap by
default. If you decide to edit one, run **`:BigFileSwap`** before typing or
when the first unprotected edit warns you. It enables local swap, runs
`:preserve` immediately and checks the original filename, host and process
ID in the swap header before reporting the path. It does not write the
original file or turn highlighting, LSP, automatic folding, saved fold views
or parser installation back on.

When a reread crosses the size limit, each file split switches to manual
folding and turns off spelling. A split created while the file is large
inherits those limits. After the file shrinks, rereading it restores each
split's previous options. An option you changed to another value stays as
you set it. A window showing a different buffer updates when you return.

To apply a policy to future reads, merge this into [local.json](../configuration/customization.md)
and restart Neovim. The Lua equivalent is `big_file = { recovery = "on_edit" }`
inside the table returned by `local.lua`.

```json
{ "big_file": { "recovery": "on_edit" } }
```

| Policy | While reading | When you edit |
|---|---|---|
| `never` (default) | No persistent swap | Warn once per read. Use `:BigFileSwap` to opt in for this buffer. |
| `on_edit` | No persistent swap | At the next event-loop turn after the first change, enable swap and checkpoint the unsaved text. |
| `always` | Keep native swap enabled | Neovim writes periodically. Use `:preserve` for an immediate checkpoint. |

Neovim can check for conflicts and create a small swap header before the
config sees the file size. The first two policies release that header before
reading the contents. Choose `always` if other editors should see a live
swap as soon as you open the file. Use `:noswapfile edit path` to opt out
explicitly. Automatic recovery respects that choice and leaves `-n` alone.
The policy applies to local files, excluding URI and special buffers.

A checkpoint can pause editing while Neovim copies the file to swap. A
crash **before** the checkpoint can lose that edit. Afterward, ordinary
`'updatetime'` and `'updatecount'` rules apply. Use `:swapname` to check
the actual path. After a crash, [recover and compare](#recover-unsaved-work)
before replacing the saved file.

If a checkpoint fails, **keep the editor open**. Use `:write {unused-path}`
to save a separate copy of the draft. Check `:set directory? updatecount?`,
free space and permissions. After fixing the problem, retry `:BigFileSwap`.
If another swap appeared or the active path now belongs to another writer,
the default guard marks the buffer read-only. Keep both drafts. Check for
a moved swap and verify the owner of the replacement before closing the
editor or cleaning up. Neovim can remove its active swap path on exit.
Retrying does not clear read-only mode. Avoid `:e!` with unsaved edits.

## When you open a file that has a swap

A guard in this config (`lua/config/autocmds/swap.lua`) replaces Neovim's
long E325 prompt. What happens depends on who owns the swap:

- **Another running Neovim** (same file open twice). The file opens
  read-only here, with a notice naming the other process. Finish there,
  quit that Neovim and save any draft here to a separate file before
  using `:e!` to reload. It discards this buffer’s changes. Don't force the write:
  two editors saving the same file overwrite each other's changes.
- **Another or unknown host.** The file opens read-only. A local process
  check cannot establish whether an editor is running on a different
  machine sharing the swap directory. Verify that editor is closed before
  taking over or deleting its swap.
- **A different Unix user.** Neovim handles the prompt. If the guard
  cannot look up your own Unix account, it opens the file read-only.
- **No running owner: a leftover.** A prompt offers
  Recover / Open read-only / Edit anyway / Delete swap / Quit, and the
  default button is picked for you:
  - **Delete** when the swap reports no unsaved changes.
  - **Recover** when it holds unsaved changes.
  - **Open read-only** when it holds unsaved changes *but the file on
    disk is newer* than the swap, so recovering would put older text over
    newer edits. Compare first (see below).
  - `Esc` quits without touching anything.
- **Unreadable swap** (empty, cut short by a crash, or from another
  program). The guard avoids the stock E325 prompt during session restore.
  It deletes an empty swap older than a minute. Otherwise, the file opens
  read-only with a notice. Preserve a copy if you might need it. Once you
  have checked the owner and contents, use `:SwapDelete`. Save any draft
  separately before using `:e!` to reload.

`:SwapGuardToggle` switches to stock Neovim behaviour (edit anyway for a
running owner, the full E325 prompt otherwise) until you toggle it again or restart Neovim.

## Recover unsaved work

1. [ ] **Recover.** First confirm the original editor has stopped. Choose
   **Recover** when opening the file, or use `nvim -r "path/to/file"`
   in a terminal. Check the recovery message for the original filename
   and any read errors. The recovered text is in memory only.
2. [ ] **Compare.** If the original file still exists, open its saved version
   in a vertical split. Check the highlighted differences for your missing
   edits. If the file never reached disk, skip the comparison.

   ```vim
   :vert new | set bt=nofile | r ++edit # | 0d_ | diffthis | wincmd p | diffthis
   ```

   The command returns focus to the recovered buffer. When you finish comparing,
   use `:wincmd p` to enter the scratch window showing the disk copy, then
   `:q!` to close that copy. Run `:diffoff` in the recovered buffer.
3. [ ] **Save and verify.** To preserve both versions, use
   `:write recovered-copy.txt` with an unused filename. Use `:w` only if
   you intend to replace the original. Read the saved file from disk
   in another viewer and check for the recovered edits. Keep the swap
   if the write failed or anything is missing. `:e!` discards changes in the current buffer.
4. [ ] **Remove the old swap.** In the original buffer, run `:SwapDelete`.
   Compare the listed path and unsaved-change status with the copy you
   recovered. Cancel if unsure. The command skips this editor's active
   swap and refuses other live local owners. After cleanup, the next open
   should no longer warn about that old swap.

If recovery reports E305 even though a swap exists, check the swap
directory shown by `:echo &directory`. A name containing brackets such
as `draft [x].txt` can confuse the lookup by source filename. In the shell,
pass the **exact swap path** to `nvim -r`. Quote it literally, especially
if a directory contains a dollar sign. In a POSIX shell you can run
`nvim -r '/data/$ARCHIVE/nvim/swap/%work%notes.txt.swp'`. Verify the original
filename in the recovery message and compare the text before saving. The
inventory uses Neovim’s stored directory values without expanding them again.

Several leftovers for one file (`.swp`, `.swo`, …): start
`nvim -r <file>` from a shell; Neovim lists them and asks which one to
use. Recover, compare and save one at a time; `:SwapDelete` then lists
and deletes them together.

## Clean up leftovers

### Inside Neovim (all platforms): `:SwapClean`

`:SwapClean` reads swaps in the scannable `'directory'` entries and sorts them into
two groups:

- **Delete:** no running owner and no unsaved changes, or empty and more
  than a minute old.
- **Kept, with the reason:** in use by a running Neovim, owned by another
  or unknown host, has unsaved
  changes (open the file and recover first), or unreadable but not empty
  (check it, then `:SwapDelete! <path>`). A change you undid before the
  crash still counts as unsaved: the swap keeps that flag.

Each group shows at most eight entries and a count of any others.
If there are deletion candidates, one confirmation covers the **entire**
Delete group. Cancel is the default. Cancel and use an exact path if
you want to check individual entries first.

Both cleanup commands recheck the file, header and owner after confirmation
and verify the entry acquired for deletion. A different clean swap at
the same path still counts as a change. If a check fails, the command
reports the affected path and can continue with other entries. Inspect
the current swap before retrying. Even `:SwapDelete!` cannot override
this safeguard.

`:SwapClean` omits this editor's own swaps. A swap whose
recorded process ID now belongs to an unrelated running program is kept
as "in use"; that errs on the safe side.
Per-file `.` or `./subdirectory` entries cannot be scanned globally, so they
are excluded from this inventory. Use `:SwapDelete` for the current file or an
explicit swap path when those locations need attention.

`:SwapDelete` without a path looks for this file's leftovers. It also
recognizes the unchanged unreadable swap that caused the guard to open
this file read-only. Renaming the buffer or replacing that swap invalidates
the association.

`:SwapDelete <path>` targets one regular file named `*.swp`, `*.swo`, etc.
Use the **swap path**, which can differ from the original filename shown
by `:SwapClean`. Paste it literally, including spaces and `%` characters.
Completion is off because it would expand `%` to the current filename.
An explicit path can even target this editor's own active recovery file.

`:SwapDelete! <path>` also permits unreadable files and swaps from another
or unknown host. **An ordinary file with a swap suffix can be deleted this
way.** Verify the exact file, any needed recovery copies and that the owner
has stopped before confirming. A live local owner in another process still
blocks deletion.

Check both the swap path and the original file shown in the confirmation
when the header is readable. On POSIX, a path containing `..` follows any
preceding symlinks before moving up a directory. If that parent cannot be
resolved, deletion stops even with the bang.

### If cleanup was interrupted

On Linux and macOS, a cleanup in progress can briefly leave a **directory**
with the swap's name and a hidden folder named `.nvim-swap-…` next to it.
This keeps a new editor from claiming the name while the original file is
being checked. If a replacement won the race, cleanup switches it back.
On Windows the commands request deletion through an open file handle.
A sharing violation leaves the swap in place.

If a cleaner stops or cannot switch a file back, `:SwapClean` reports the
hidden folder in the directories it scans. It never purges these folders
by age. Check file-relative swap locations separately. An ordinary
`nvim -r` listing can miss data in a hidden folder.

1. Let any running cleanup finish. Check **every** editor using this
   location, including remote ones. A live editor can still be writing to
   the moved file. Save its draft to a separate file before closing it.
2. Inspect the exact hidden folder. A **regular file** inside it can hold
   the only recovery copy. Keep it and any other swap generations. Once
   the owners are closed, pass each regular swap's full path to
   `nvim -r`, for example
   `nvim -r '/data/swap/.nvim-swap-0123456789abcdef/%work%notes.txt.swp'`.
   [Compare the text](#recover-unsaved-work) and save it separately.
3. Only after verifying the saved text, remove reviewed leftovers and
   any **empty** guard directories left by the stopped cleanup. Use
   `rmdir` on the exact empty directory. Never recursively clear the swap
   directory. Leave unfamiliar entries in place.

These protections apply to `:SwapClean` and `:SwapDelete`. Neovim's own
collision choices, exit cleanup and shell commands have separate behavior.
On an unsupported filesystem, stop all editors sharing the folder and
[review the exact file offline](#from-a-shell-without-the-config).

### From a shell, without the config

List swaps with their recorded file name, process ID and whether they
hold unsaved changes ("modified: YES"). This works the same on every OS
and doesn't start an editor:

```sh
nvim --clean -r
```

This clean invocation uses Neovim's default swap search directories; it does
not load a custom `'directory'` from this configuration. Check `:echo &directory`
in the configured editor when its swaps live elsewhere. Keep the same
`NVIM_APPNAME` and XDG environment when inspecting an alternate installation.

Look at the folder directly:

```powershell
# Windows (PowerShell)
Get-ChildItem "$env:LOCALAPPDATA\nvim-data\swap" | Sort-Object LastWriteTime |
  Format-Table LastWriteTime, Length, Name -AutoSize
```

```sh
# Linux / macOS
ls -lt "${XDG_STATE_HOME:-$HOME/.local/state}/nvim/swap"
```

Delete a leftover by hand only after checking that its owner is closed and
the swap holds no needed unsaved work. A local process list cannot check an
owner on another host. Use the exact reviewed path, rather than clearing a
directory that may also contain unrelated files:

```powershell
# Windows: quit every Neovim first (terminals, VS Code, other sessions)
Get-Process nvim -ErrorAction SilentlyContinue   # check local instances
Remove-Item -LiteralPath 'C:\exact\reviewed\swap.swp' -Confirm
```

```sh
# Linux / macOS: quit every Neovim first (tmux panes, SSH sessions)
pgrep -l nvim                                    # check local instances
rm -i -- '/exact/reviewed/swap.swp'
```

**Before [resetting or removing a profile](maintenance.md#before-moving-files)**,
run `nvim --clean -r` and check any custom swap directories. Recover and
save anything marked "modified: YES" before moving the state folder.

## Avoid new leftovers

- Quit Neovim (`:qa`) before you close its terminal window or tab, end an
  SSH session, or shut down. Closing the window kills Neovim and leaves
  a swap for each swap-backed file.
- On Windows, a terminal tab killed by an update or a crash leaves
  swaps too. Run `:SwapClean` after such an event.
- Open a file in one Neovim only. Use `:e!` to take over once the other
  one has quit, rather than "Edit anyway".
- To avoid creating a swap for a file, open it with `:noswapfile edit path`.
  Turning swap off later removes the existing recovery file.

## Diagnose

- `:checkhealth config` checks that the swap folder is writable. If it
  isn't, Neovim edits without a swap (E303) and there is nothing to
  recover after a crash.
- `:swapname` shows this editor's current swap, if any. After Edit anyway,
  Open read-only or Recover it can show a new `.swo` while the original
  `.swp` still holds a crashed draft. `:SwapDelete` searches by the
  original filename recorded inside each swap.
- More in [plugins.html → Swap files](../cheatsheets/plugins.html) and
  [workflows.html → Troubleshoot](../cheatsheets/workflows.html).
