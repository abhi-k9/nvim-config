# State files: undo history, ShaDa, sessions, logs

**Recovering work after a crash?** Start with [swap recovery](swap-files.md#recover-unsaved-work)
for unsaved text. Use [sessions](#sessions) to reopen files and restore
your window layout. For problems after an update, try
[clearing generated caches](troubleshooting.md#clearing-caches) first.

Most of the files below stay on disk until you remove them. The config
rotates large LSP logs at startup and cleans up old fold views on exit.

| What | Windows | Linux, macOS | What you lose if deleted |
|---|---|---|---|
| Undo history | `%LOCALAPPDATA%\nvim-data\undo\` | `~/.local/state/nvim/undo/` | undo past the last restart |
| ShaDa | `%LOCALAPPDATA%\nvim-data\shada\` | `~/.local/state/nvim/shada/` | marks, registers, command and search history, recent files |
| Sessions | `%LOCALAPPDATA%\nvim-data\sessions\` | `~/.local/share/nvim/sessions/` | the window layout restored per project |
| Breakpoints | `%LOCALAPPDATA%\nvim-data\nvim_checkpoints\` | `~/.local/share/nvim/nvim_checkpoints/` | saved DAP breakpoints |
| Scoper | `%LOCALAPPDATA%\nvim-data\scoper\` | `~/.local/share/nvim/scoper/` | named scopes, filter status and build selection |
| Fold views | `%LOCALAPPDATA%\nvim-data\view\` | `~/.local/state/nvim/view/` | saved fold state |
| Logs | `%LOCALAPPDATA%\nvim-data\logs\*.log` | `~/.local/state/nvim/logs/*.log` | troubleshooting evidence |

These are default locations. XDG directory overrides and `NVIM_APPNAME` can
change them, including side-by-side installations. To print the actual folders:

```vim
:echo stdpath('state') .. "\n" .. stdpath('data') .. "\n" .. stdpath('log')
```

Before using the cleanup commands, quit all interactive instances. In the
same shell you normally use to run Neovim, run the matching command below.
It sets a variable for the rest of this guide and prints the state directory
without loading your config or ShaDa.

```powershell
$nvimState = & nvim --headless -u NONE -i NONE --cmd 'lua io.write(vim.fn.stdpath([[state]]))' --cmd quit
$nvimState
```

```sh
nvim_state=$(nvim --headless -u NONE -i NONE --cmd 'lua io.write(vim.fn.stdpath([[state]]))' --cmd quit)
printf '%s\n' "$nvim_state"
```

Check the printed path before deleting anything. If you override native
options, inspect `:set undodir? viewdir? shadafile?` in the configured
editor before quitting. Those options can move individual files outside
the standard state directory.

## Undo history

`undofile` is on. Eligible ordinary file writes keep undo history under
`undodir`, normally the undo folder above, with the full file path encoded in
the name. Undo files of renamed, deleted or long-untouched files remain until
removed; there is no automatic undo janitor. Removing one loses that file's
persistent undo history, not the source file. A running editor may write the
history back, so do cleanup after quitting. Undo files can retain earlier source
text, including text already removed from the saved file.

Delete undo files older than 90 days:

```powershell
# Windows (PowerShell)
Get-ChildItem -LiteralPath (Join-Path $nvimState 'undo') -File |
  Where-Object LastWriteTime -lt (Get-Date).AddDays(-90) |
  ForEach-Object { Remove-Item -LiteralPath $_.FullName }
```

```sh
# Linux / macOS
find "${nvim_state:?Resolve the Neovim state directory first}/undo" -type f -mtime +90 -delete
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

  ```powershell
  Get-ChildItem -LiteralPath (Join-Path $nvimState 'shada') -Filter 'main.shada.tmp.*' -File |
    Where-Object { $_.Name -cmatch '^main\.shada\.tmp\.[a-z]$' } |
    ForEach-Object { Remove-Item -LiteralPath $_.FullName }
  ```

  ```sh
  for suffix in a b c d e f g h i j k l m n o p q r s t u v w x y z; do
    tmp="${nvim_state:?Resolve the Neovim state directory first}/shada/main.shada.tmp.$suffix"
    if [ -f "$tmp" ] && [ ! -L "$tmp" ]; then rm -f "$tmp"; fi
  done
  ```

- **Stale marks, registers or recent files.** Inside Neovim, `:delmarks!`
  clears the current buffer's marks/changelist except A–Z and 0–9;
  `:delmarks A-Z0-9` clears those file marks. `:wshada!` rewrites the file
  from the current in-memory state, without merging the older file. This is
  a mark cleanup, not a register/history reset. For a full reset, quit every
  Neovim using this state tree and delete `shada/main.shada`. Other running
  instances can otherwise repopulate it on exit.

## Sessions

By default auto-session saves a `.vim` file named after the editor's global cwd
when Neovim quits, and restores it for a bare `nvim` or single-directory launch.
Home, Downloads, configured temp paths and the filesystem root are suppressed
by default; their subdirectories are not automatically suppressed. File-argument
launches skip automatic restore and save only after reaching the configured
file/tab thresholds. Manual names and local policy can change these rules;
see [session policy](../configuration/search-session-configuration.md#sessions-and-global-buffers).

**Returning to a project.** Run `nvim .` from the same directory. By default
Neo-tree opens alongside the saved layout. Closing the last editing window
with `:q`, `:close`, `Ctrl-w c` or `<leader>wc` leaves the sidebar open.
The next save keeps that file in its original tab while it still belongs
there. This also works after `:only` from the sidebar. The directory stays
in `:args` without adding a file to `H`, `L` or `<leader>fb`.

If a previous save kept only the directory and no file names, open a
file and quit normally to establish the layout for the next visit.

**Closing the last file.** Quitting with only blank, unnamed, unmodified
listed buffers can delete the saved layout and its unchanged companions.
This applies only when automatic saving is allowed and the active script
still matches the version this editor saved or restored. Suppression,
a different directory target or a newer save from another editor protects
the layout. Run `:AutoSession disable` before quitting to keep it for later.

Sessions keep file names, argument lists, window/tab layout and selected local
state. Save unsaved text separately. Running terminals and debuggees cannot be
recovered from a session. Sessions are executable Vim scripts, so do
not restore a session file from an untrusted source. Save files and keep recovery
data independently of sessions. Restoring a session in a running editor keeps
modified buffers in memory. You can find hidden edits with `:ls!`.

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

Save your edits, including hidden buffers, before pressing `ZR`. It runs
`:AutoSession restart` and saves once before quitting. If the current layout
is named, the new editor restores that exact name and its review even when
a different session exists for the same directory. Disabled autosave, an
empty layout, a session filter, a veto or a write failure leaves you in
the current editor. Check `:messages`. A late failure can leave a new
script on disk with older companions.

The new editor waits up to five seconds for the previous process to exit
and verifies the session and companion files. A timeout, a new draft or a
changed file stops restoration and disables autosave. Save any drafts,
check the files and use `:AutoSession restore NAME` for a named session
or `:AutoSession restore` for the directory. Then run `:AutoSession enable`.

For a native restart without AutoSession, use `:restart`. This is also
available in excluded directories. Direct `:restart!` uses the usual
automatic policies without verifying the previous save. **`9ZR` forces
the outgoing editor to quit and can discard unsaved text.** It uses
that unverified path.

After a crash, try `:AutoSession restore` (or `:AutoSession restore NAME`
for a named layout). The last complete `.vim` script survives an interrupted
overwrite. This protects the layout only. For unsaved text, follow
[swap recovery](swap-files.md#recover-unsaved-work). The restore guard checks for an empty file, a write that stopped partway
through the standard `let SessionLoad = 1` header, or a recognized generated
session missing its closing `unlet SessionLoad`. It cancels the restore before
closing your windows in those cases. Restore a trusted backup or rebuild and save the
layout. These checks cannot detect every kind of script damage.

If another editor replaces the script or its extra commands during restore,
inspect the open windows and `:ls!` before retrying. A failure after cleanup
begins can leave a partial layout with autosave disabled. Save any drafts,
verify the intended layout and use `:AutoSession enable` to resume autosaving.

**An older session is missing.** Try the original logical name first.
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

AutoSession locks final writes and deletions with a hidden `.save-*.lock`
directory. Retry a busy save when the other editor finishes. After a crash,
close **all** editors using that folder. Check the exact path in the error
before removing an abandoned empty lock. Never source hidden `.auto-session-*`
staging files. Diffview+ uses a private temporary file for each save.
Leave other writers' temporary files alone.

The layout, extra commands, optional per-session ShaDa and review metadata
are separate files. Each can be complete but belong to a different save
after an interruption. A delayed writer that loses ownership reports
failure. Check which layout is current before retrying or restoring. Keep
backups for power loss and filesystems without atomic rename.

- **Directory layout.** `<leader>wD` and `:AutoSession delete` target the global
  working directory even while a named layout is active.
- **Named layout.** Include the name, for example `:AutoSession delete weekly notes`.
  Deleting the active layout disables autosave until you enable it again
  or restart Neovim. Deleting another layout keeps the current autosave policy.
- **Choose from a list.** Open `<leader>wf`, then press `<CR>` to load the
  highlighted session or `<C-d>` to delete it. The picker and command remove the
  review, extra commands and optional session ShaDa only after deleting the
  script. If deletion fails, Telescope keeps the session selected. Fix the
  cause and press `<C-d>` again in the same picker.
- Projects that no longer exist: delete their files from the sessions
  folder. Each file name contains the project path, so they are easy to
  spot. A `<name>.vim.diffview.json` next to a session belongs to it
  (diffview+ keeps the views that were open there); delete it together
  with the `.vim` file.

A stale session can often be repaired by deleting just that session and saving
a clean layout. Deleting it does not fix a missing plugin or restore a deleted
source file. Keep useful sidecars and inspect the original error first.

## Breakpoints

The config keeps versioned breakpoint JSON in
`stdpath("data")/nvim_checkpoints/v1-<sha256-of-canonical-cwd>.json`.
`<leader>dX` saves an empty map for the owned project before clearing live
markers. A failed clear keeps the markers. Keep stores and recovery exports
private because they contain source paths, conditions and log messages.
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

An unset `SCOPER_STATE_DIR` is normal. If you already use a custom location,
keep it consistent across launches. Changing the variable alone does not move
files. If you explicitly migrated storage with the standalone CLI, follow
[Scoper's migration and rollback instructions](https://github.com/abhi-k9/scoper-lua/blob/87a344ced2f096fc8409b3f0b9d462764a0184b6/docs/interface.md#state-migration).

Back up the scope files before resetting a profile. The generated clangd
databases under `stdpath('cache')/scoper/` can be rebuilt. They contain
neither your scope definitions nor a backup of your build selection.
[Resolve unsaved changes](../scoper/scoper-core-notes.md#persistence-and-conflict-recovery)

## Other saved state

- Fold views live under `viewdir` and contain folds only in this config.
  Modified buffers skip view saves and restores. See
  [fold persistence](../configuration/editing-ui-configuration.md#fold-persistence-and-split-sizing)
  for how edits affect the delayed restore.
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

- `lsp.log` is Neovim's client log, including server messages according to its
  log level. At startup this config
  attempts to rotate logs larger than 20 MiB to `lsp.log.old`, replacing the
  previous generation. It can still grow during a long running session;
  rotation may also fail if another process holds the file open. Its path:
  `:lua =vim.lsp.log.get_filename()`. Delete or empty it, and remove
  `lsp.log.old` if unwanted, while no Neovim runs.
- `mason.log` and others: same treatment.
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

```powershell
# Windows: quit every Neovim first
$nvimLogs = & nvim --headless -u NONE -i NONE --cmd 'lua io.write(vim.fn.stdpath([[log]]))' --cmd quit
Get-ChildItem -LiteralPath $nvimLogs -File |
  Where-Object { $_.Name -like '*.log' -or $_.Name -eq 'lsp.log.old' -or $_.Name -like 'diagnostic_*.txt' } |
  ForEach-Object { Remove-Item -LiteralPath $_.FullName }
```

```sh
# Linux / macOS: quit every Neovim first
nvim_logs=$(nvim --headless -u NONE -i NONE --cmd 'lua io.write(vim.fn.stdpath([[log]]))' --cmd quit)
rm -f "${nvim_logs:?Resolve the Neovim log directory first}"/*.log "$nvim_logs"/lsp.log.old "$nvim_logs"/diagnostic_*.txt
```

## A periodic tidy-up

Every few months, or before moving to a new machine:

1. `:SwapClean`, and recover anything it keeps for unsaved changes.
2. Trim undo files older than 90 days (above).
3. Delete sessions and breakpoint files of projects that are gone.
4. Quit Neovim and delete the logs.

Copying your setup to another machine: copy the config folder only.
Plugins reinstall when online; eligible Mason packages and parsers install only
when their platform/runtime/compiler prerequisites are available. Use an offline
seed where networking is unavailable. State files carry absolute paths and are
rarely useful elsewhere (sessions and
breakpoints point at paths that may not exist there).
