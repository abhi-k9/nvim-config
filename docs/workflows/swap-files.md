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

A swap's name is the edited file's full path with `%` for every path
separator, plus `.swp`. When a swap with that name already exists, the
next one is `.swo`, then `.swn`, and so on. Examples:

| Swap name | Edited file |
|---|---|
| `C%%Users%me%proj%main.cpp.swp` | `C:\Users\me\proj\main.cpp` |
| `%home%me%proj%main.cpp.swp` | `/home/me/proj/main.cpp` |

## Editing large files

Files **larger than** `vim.g.big_file_size` (default 1 MiB) skip swap by
default. If you decide to edit one, run **`:BigFileSwap`** before typing or
when the first unprotected edit warns you. It enables local swap, runs
`:preserve` immediately and reports the swap path. It does not write the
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
If another swap appeared while you were reading, the default guard marks
the buffer read-only. Verify the owner and recover any stale draft separately.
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
- **A different Unix user.** Neovim's stock prompt remains in force; the
  guard does not choose for that owner.
- **No running owner: a leftover.** A one-line prompt offers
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
  have checked the owner and contents, use `:SwapDelete`, then `:e!`.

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
   recovered. Cancel if unsure. The command refuses a running editor's
   swap. After cleanup, the next open should no longer warn about that
   old swap.

If Neovim cannot locate the swap by source filename, check the swap directory
printed by `:checkhealth config`. In the shell, pass the **exact swap path**
to `nvim -r` instead. Quote it literally, especially if a directory contains
a dollar sign. For example, in a POSIX shell you can run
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

It then shows both lists and asks once, with Cancel as the default.
Both cleanup commands recheck the file and its owner after confirmation.
They also verify the entry they acquire for deletion. If the entry has
changed or the filesystem cannot protect the operation, they stop and
report the affected path. Check the message before retrying. Even
`:SwapDelete!` cannot override this safeguard.
Swaps of the Neovim you run it from are never listed. A swap whose
recorded process ID now belongs to an unrelated running program is kept
as "in use"; that errs on the safe side.
Per-file `.` or `./subdirectory` entries cannot be scanned globally, so they
are excluded from this inventory. Use `:SwapDelete` for the current file or an
explicit swap path when those locations need attention.

`:SwapDelete <path>` deletes one swap by path, for example a kept one you
have checked. Paste the path as `:SwapClean` shows it: file-name
completion is off for this command, because it would turn the `%` in swap
names into the current file's name. It only takes a swap: a regular file
(not a link or folder) named `*.swp`, `*.swo`, … whose header Neovim can
read, so a mistyped path can't delete an ordinary file. For an unreadable
swap, use `:SwapDelete! <path>`. An explicit bang also permits deleting a
swap from another or unknown host, after confirmation that its owner's
liveness cannot be checked here. Use it only after verifying that editor
is closed; `:SwapClean` never forces deletion of these swaps.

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
- `:swapname` shows the current buffer's swap. It's empty after Edit
  anyway, Open read-only or Recover, which is why `:SwapDelete` searches
  by the name recorded inside each swap instead.
- More in [plugins.html → Swap files](../cheatsheets/plugins.html) and
  [workflows.html → Troubleshoot](../cheatsheets/workflows.html).
