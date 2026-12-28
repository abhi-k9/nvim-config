# State files: undo history, ShaDa, sessions, logs

**Recovering work after a crash?** Start with [swap recovery](swap-files.md#recover-unsaved-work)
for unsaved text. Use [sessions](#sessions) to reopen files and restore
your window layout. For problems after an update, [check the plugin version](update-recovery.md)
before clearing anything.

Most of the files below stay on disk until you remove them. The config
rotates large LSP logs at startup and cleans up old fold views on exit.

| What | Windows | Linux, macOS | What you lose if deleted |
|---|---|---|---|
| Undo history | `%LOCALAPPDATA%\nvim-data\undo\` | `~/.local/state/nvim/undo/` | undo past the last restart |
| ShaDa | `%LOCALAPPDATA%\nvim-data\shada\` | `~/.local/state/nvim/shada/` | marks, registers, command and search history, recent files |
| Sessions | `%LOCALAPPDATA%\nvim-data\sessions\` | `~/.local/share/nvim/sessions/` | the window layout restored per project |
| Breakpoints | `%LOCALAPPDATA%\nvim-data\nvim_checkpoints\` | `~/.local/share/nvim/nvim_checkpoints/` | saved DAP breakpoints |
| Scoper | `%LOCALAPPDATA%\nvim-data\scoper\` | `~/.local/share/nvim/scoper/` | named scopes, filter status and build selection |
| External Clang files | `%LOCALAPPDATA%\nvim-data\clang-policies\` | `~/.local/state/nvim/clang-policies/` | local paths to formatting and analysis rules |
| Fold views | `%LOCALAPPDATA%\nvim-data\view\` | `~/.local/state/nvim/view/` | saved fold state |
| Logs | `%LOCALAPPDATA%\nvim-data\logs\*.log` | `~/.local/state/nvim/logs/*.log` | troubleshooting evidence |

These are default locations. XDG directory overrides and `NVIM_APPNAME` can
change them, including side-by-side installations. To print the actual folders:

```vim
:echo stdpath('state') .. "\n" .. stdpath('data') .. "\n" .. stdpath('log')
```

Before cleaning up, check `:set directory? undodir? viewdir? shadafile?`
in the configured editor. Custom settings can move files.
[Back up and close the profile](maintenance.md#before-moving-files), then open the
specific folder in your file manager or terminal. The examples below
**list files for review**. Move selected items to a private backup before
deleting them. Skip folders that do not exist.

[Undo](#undo-history) · [Marks and history](#shada-marks-registers-history) ·
[Session recovery](#sessions) · [Breakpoints](#breakpoints) ·
[Scoper](#scoper) · [Logs](#logs)

## Undo history

`undofile` is on. Eligible ordinary file writes keep undo history under
`undodir`, normally the undo folder above, with the full file path encoded in
the name. Undo files of renamed, deleted or long-untouched files remain until
removed; there is no automatic undo janitor. Removing one loses that file's
persistent undo history, not the source file. A running editor may write the
history back, so do cleanup after quitting. Undo files can retain earlier source
text, including text already removed from the saved file.

In a named file, run `:setlocal undofile?` and `:echo undofile(expand('%:p'))`.
The second command prints the expected path. Check that it exists after
saving. Use `<leader>u` to browse retained branches. For edits lost before
a write, check [swap recovery](swap-files.md#recover-unsaved-work) first.

To review old undo files, open the **undo folder** and sort by date
modified. Ninety days is an example cutoff. Keep older files for projects
you may resume. These commands list candidates in the current folder.

**Bash, Zsh or Fish**

```sh
find . ! -name . -prune -type f -mtime +90 -print
```

**PowerShell**

```powershell
Get-ChildItem -LiteralPath . -File |
  Where-Object LastWriteTime -lt (Get-Date).AddDays(-90) |
  Format-List LastWriteTime, FullName
```

**Command Prompt**

```cmd
forfiles /D -90 /C "cmd /c if @isdir==FALSE echo @path"
```

Press `<leader>u` to browse a file's retained undo branches in Atone.
Use `j` and `k` to preview changes without editing the buffer. Press `gd` for a
larger diff and `q` to return to the tree. From the tree, `q` closes the panes
and Enter applies the selected state to the buffer. Saving is a separate step.

To bookmark a state, press `m`, enter `1:stable` and press Enter. Jump back
with `'1` or use `s` to search marks. A mark points to an undo node. It
cannot recover a node once the underlying undo history is gone.

## ShaDa (marks, registers, history)

Neovim writes `shada/main.shada` when it quits. Two problems come up:

- **"E138: All main.shada.tmp.X files exist, cannot write ShaDa file"**
  on quit. Earlier Neovims that were killed while writing left temporary
  files behind. Quit every Neovim using this state directory. The temporary
  filenames end in one lowercase letter, from `.tmp.a` through `.tmp.z`.

  In the profile's `shada` folder, move aside **only** those leftover
  files. Keep `main.shada` itself. An easy way to review candidates is to
  sort by name in your file manager, with hidden files visible. Restart
  and check that `:qa` no longer reports E138.

- **Stale marks, registers or recent files.** Inside Neovim, `:delmarks!`
  clears the current buffer's marks/changelist except A–Z and 0–9;
  `:delmarks A-Z0-9` clears those file marks. `:wshada!` rewrites the file
  from the current in-memory state, without merging the older file. This is
  a mark cleanup, not a register/history reset. For a full reset, quit every
  Neovim using this state tree and move `shada/main.shada` aside. Other running
  instances can otherwise repopulate it on exit.

## Sessions

Use the [session guide](sessions.md) to save, restart, delete or archive
a layout. For recovery, quit other editors and back up the **whole sessions
folder** first. Each layout can have a script, extra commands, ShaDa and a
Git review. Keep the matching files together. Restore only trusted scripts.

[Interrupted saves](#interrupted-saves-and-restores) · [Missing names](#missing-or-conflicting-names) ·
[Competing editors](#competing-editors) · [Git reviews](#git-reviews)

### Interrupted saves and restores

The last complete `.vim` script survives an interrupted overwrite.
Check the result before allowing another save.

- [ ] **Recover text first.** Check for [unsaved work](swap-files.md#recover-unsaved-work)
  and save any recovered files. A layout only records which files to open.
- [ ] **Choose the layout.** In `<leader>wf` check the exact name or
  directory. Use `:AutoSession restore` for the directory or
  `:AutoSession restore NAME` for a named layout.
- [ ] **Check what returned.** Look for the expected files, splits and
  tabs. Check `:messages` for restore errors and `:ls!` for hidden drafts.
  If the layout is incomplete, keep the backup and inspect the errors
  before overwriting the saved session.

AutoSession cancels the restore before closing windows if the script is
empty, stops partway through the standard `let SessionLoad = 1` header or
has that header but lacks the closing `unlet SessionLoad`. Restore a trusted
backup or rebuild and save the layout. These checks cannot detect every
kind of script damage.

If another editor replaces the script or its extra commands during restore,
inspect the open windows and `:ls!` before retrying. A failure after cleanup
begins can leave a partial layout with autosave disabled. Save any drafts,
verify the intended layout and use `:AutoSession enable` to resume autosaving.

### Missing or conflicting names

Try the original logical name first.
For example, `one%20two.vim` belongs to `one two`. A literal `one%20two`
has its own filename. Current names take precedence. AutoSession migrates
unambiguous older layouts with their commands, ShaDa and Diffview metadata.
It leaves uncertain aliases alone. An older Windows name such as
`C++-src-app.vim` could mean two directories or a single folder with a dash.

If the name is ambiguous, a destination is occupied or the filesystem lacks
hard links, close other writers and back up the entire sessions folder.
Inspect the saved directory and buffers in the script as text. Verify that
the review belongs to that layout. Choose an unused simple name such as
`Recovered`. Check that all its destinations are free before moving anything.
Move only matching companions to `Recoveredx.vim`, `Recovered.vim.shada` and
`Recovered.vim.diffview.json`, then move the script to `Recovered.vim`.
Run `:AutoSession restore Recovered` and check the tabs and review before
retiring the backup. See `:help auto-session-storage-older-session-names` for
the fork's naming rules.

If Neovim reports a session name conflict, close editors using that folder
and back up the whole sessions folder. Neovim runs `Layoutx.vim` when
restoring `Layout.vim`. If **both** are generated sessions, move one layout
and its associated files out of the folder, then restore the other. To keep
both, give the moved session a distinct name such as `Alternate.vim` and
update the matching companion filenames before moving them back. Leave a
genuine extra-commands file with its original session. If `Layoutx.vim` holds
extra commands for `Layout.vim`, `:AutoSession delete Layoutx` refuses to
delete them as a separate session.

### Competing editors

AutoSession stages the layout beside the destination, checks the generated
header and closing command, then rechecks the destination under a shared
lock. It refuses symlinks, hard links, special files and read-only targets.
A failed rename leaves the old layout available. When two editors save the
same name, the last successful layout rename wins. A superseded writer
reports failure and discards its pending updates.

AutoSession locks final writes and deletions with a hidden `.save-*.lock`
directory. Retry a busy save when the other editor finishes. After a crash,
close **all** editors using that folder. Check the exact path in the error
before removing an abandoned empty lock. Never source hidden `.auto-session-*`
staging files. Diffview+ uses a private temporary file for each save.
Leave other writers' temporary files alone.

The layout, extra commands, optional per-session ShaDa and review metadata
are separate files. Each can be complete but belong to a different save
after an interruption. Check which layout is current before retrying or
restoring. Keep backups for power loss and filesystems without atomic rename.

### Git reviews

For an open Git review, keep the matching `<session>.vim.diffview.json`
beside the session script. Autosave keeps the `diffview://` panes in the
layout even when the file panel is hidden. Entering a restored pane loads
Diffview+ in time to reopen the review. The plugin reruns the comparison
against the current repository. Save any index edits separately. New saves
distinguish the review panes from editing windows showing the same file.
If an older session leaves an [extra file tab](../development/diffview-notes.md#shared-file-after-session-restore),
check its contents before closing it with `:tabclose` and save the layout again.

Diffview+ checks new review files against the saved session script. If the
script changed separately, it skips the mismatched review. Older companions
without a digest remain readable. If only the working file returns, open
the intended review again and save with `<leader>wS`. Keep a backup of the
old session and companion until you have checked the new layout.

Saving an ordinary layout over the same name retires the old review, even
in a fresh editor that never loaded Diffview+. A failed script write keeps
the previous review. A filtered exit leaves the saved review alone. If you
see a stale review from an older version, back up the pair and save the
intended layout again with the review closed.

## Breakpoints

The config keeps versioned breakpoint JSON in
`stdpath("data")/nvim_checkpoints/v1-<sha256-of-canonical-cwd>.json`.
This file holds Default. Named profiles add a sibling index and snapshots.
Before downgrading, select Default and close all editors. Back up and restore
the entire directory together. An export covers only the active profile.
`<leader>dX` stages an empty snapshot for the active profile, clears the
live markers and verifies they are gone before publishing the snapshot.
If clearing or publishing fails, the plugin tries to restore the markers.
If restoration fails too, [export and restart](breakpoint-persistence.md#failure-recovery-and-multiple-editors).
Keep stores and exports private because they contain paths, conditions and log messages.
A debugger root or `launch.json` path does not relocate storage. During an active
debugging session, project switching is deferred to preserve adapter state.

Legacy files are imported without modification; an existing versioned empty store
prevents old breakpoints from reappearing. Do not delete the versioned file to
clear breakpoints, since that would expose its legacy source again. See
[breakpoint persistence](breakpoint-persistence.md) for failure recovery,
concurrent editors, migration and rollback.

## Scoper

Scoper saves one JSON file per project under `stdpath('data')/scoper/` by
default. The filename depends on the normalized absolute project root.
Moving a checkout or launching a different Neovim profile can make the
same project appear new. Check `:ScoperShow` and these values in the
original editor before changing anything.

```vim
:echo stdpath('data')
:echo $SCOPER_STATE_DIR
```

Windows short and long names now use the expanded project key when Windows
can resolve it. If only the old short-name file exists, open that spelling
and save a scope change to populate the expanded store. Back up both files
if both exist. The expanded store takes precedence. Review any previous
state migration before importing edits. Deliberate symlink and junction
roots retain separate scope files.

An unset `SCOPER_STATE_DIR` is normal. If you already use a custom location,
keep it consistent across launches. Changing the variable alone does not move
files. If you explicitly migrated storage with the standalone CLI, follow
[Scoper's migration and rollback instructions](https://github.com/abhi-k9/scoper-lua/blob/a029428cc0ef303f87e7f529a15985d4f9b9da51/docs/interface.md#state-migration).

Back up the scope files before resetting a profile. The generated clangd
databases under `stdpath('cache')/scoper/` can be rebuilt. They contain
neither your scope definitions nor a backup of your build selection.
[Resolve unsaved changes](../scoper/scoper-core-notes.md#persistence-and-conflict-recovery)

## Other saved state

- [External Clang selections](../configuration/tooling-configuration.md#external-clang-files-per-project)
  live under `stdpath('state')/clang-policies/`. Each record contains an
  absolute path and can reveal private directory names. Use `:ClangFormatFile!`
  or `:ClangTidyFile!` in the project to remove a selection. Back up the
  external files themselves separately.

- Fold views live under `viewdir` and contain folds only in this config.
  Modified buffers and large files skip view saves and restores. Splits
  share one saved view per file. Each split can then change folds without a
  delayed restore undoing that choice. See
  [fold persistence](../configuration/editing-ui-configuration.md#fold-persistence-and-split-sizing).
  At most once every 24 hours, an exit prunes recognized views older than
  90 days by default. Editors sharing a view directory and Neovim state directory
  share the cleanup marker under `stdpath('state')/fold-view-cleanup/`.
  Cleanup moves expired views into a private `.view-cleanup-*` directory
  under `viewdir` and checks them again before deletion. A changed view is
  restored if its name is free and the filesystem supports hard links.
  After an interruption or restore conflict, check that directory for saved
  folds before removing it. Keep any newer view at the original path.
  `retention.views_days` changes the cutoff or disables cleanup. Removing a view loses saved folds.
- Atone marks use `stdpath('data')/atone_marks.json`; Diffview reviewed-file
  selections use `stdpath('data')/diffview_selections.json`. Removing these loses
  the plugin's saved marks/selections, not source files.
- `stdpath('state')/tooling-reminder` records the last optional-tool reminder.
  Removing the stamp makes the next eligible check due again. The adjacent
  `tooling-reminder.lease/` directory coordinates concurrent checks. Leave
  the lease in place while editors are running.

## Logs

Neovim 0.13 writes new logs under `stdpath('state')/logs`. When investigating
an incident from before the upgrade, look in the parent state directory as well.

- `lsp.log` is Neovim's client log. Clangd normally emits only errors
  on stderr. For compile commands use a [short server trace](../configuration/tooling-configuration.md#clangd-logging-and-position-encoding).
  At startup this config
  attempts to rotate logs larger than 20 MiB to `lsp.log.old`, replacing the
  previous generation. It can still grow during a long running session;
  rotation may also fail if another process holds the file open. Its path:
  `:lua =vim.lsp.log.get_filename()`. Delete or empty it, and remove
  `lsp.log.old` if unwanted, while no Neovim runs.
- Check `:MasonLog` for installation failures. Preserve useful logs before
  cleanup. This config’s size-based rotation applies only to `lsp.log`.
- `diagnostic-share_*.txt` files are local [`:DiagnosticShare` summaries](troubleshooting.md#share-diagnostics).
  Review the contents and filename before sharing. They contain no log tails
  or launch settings. Delete unwanted copies in `stdpath('log')` directly.
- `diagnostic_*.txt` files are `:DiagnosticDump` snapshots in
  `stdpath('log')`. Keep these private. Paths, messages and log tails can
  include project data. `:DiagnosticDump!` additionally includes unredacted
  DAP configuration. Delete the files once you finish troubleshooting.

Both commands create new files exclusively and add a numeric suffix on
collision. They request owner-only access on POSIX systems. On Windows,
check the log directory permissions. Reports have no automatic expiry.

Dumping state does not load an unused debugger. Debugger or plugin-inventory
inspection failures are included in the snapshot, while the other sections
continue. This keeps `:DiagnosticDump` useful when an optional plugin is broken
or absent.

The startup log threshold is configurable through `retention.log_max_bytes` in
the ignored root `local.lua`; `false` disables rotation. The view janitor's
default 90-day cutoff is separately configurable through `retention.views_days`.
See [retention preferences](../configuration/editing-ui-configuration.md#retention) for the
ownership safeguards and cross-editor limits.

After closing the editors, open the folder printed by `:echo stdpath('log')`.
Sort by size or date and remove only the logs and reports you have reviewed.
Keep troubleshooting evidence until the issue is resolved. Avoid deleting
the parent state folder or its subdirectories.

## A periodic tidy-up

Use the [housekeeping checklist](maintenance.md#routine-housekeeping) to
review unused plugins, packages and project state. Skipping cleanup is
fine if you still need the history.

**Moving machines?** Copy the config and the personal settings you need.
Review machine-specific paths before opening it. Online, plugins reinstall
and eligible tools and parsers install when prerequisites are available.
Offline, use a [kit or seed](offline-install.md). Saved sessions and
breakpoints contain absolute paths. Keep the originals backed up and
verify paths before transferring them.
