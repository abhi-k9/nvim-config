# Housekeeping, cleanup and uninstall

**A working setup needs little maintenance.** Review unused tools after
an upgrade or when space is tight. Keep undo history and saved layouts
as long as they are useful.

| Goal | Start here |
| --- | --- |
| Tidy an existing installation | [Review unused items](#routine-housekeeping) |
| Repair a single feature | [Targeted repairs](#repair-one-component) |
| Rebuild generated files | [Clear the cache](#clear-generated-caches) |
| Test a fresh setup | [Try a separate profile](install-update-uninstall.md#try-it-next-to-your-current-config) before [resetting](#reset-a-profile) |
| Stop using this config | [Uninstall](#uninstall) |
| Recover unsaved work | [Recover swaps first](swap-files.md#recover-unsaved-work) |

## Routine housekeeping

Keep `lazy-upstream-*` backups in the data folder through
[manager verification](install-update-uninstall.md#migrate-the-plugin-manager).
Before uninstalling, copy any checkout you want to retain outside the
profile. Remove a backup only after checking it for local work.

Every few months, or before moving to another machine, review just the
items you care about. Commands in this section run **inside Neovim**.
For a managed [offline kit](offline-install.md#update-check-or-undo), use
the kit installer for updates and repairs. Keep its dependency set intact.

| Item | Review first | Remove only if you agree |
| --- | --- | --- |
| Swap files after a crash | `:SwapClean` lists candidates and files it will keep. | Confirm the reviewed list. Recover modified files separately. [Swap safety](swap-files.md#clean-up-leftovers) |
| Plugins after an update | Open `:Lazy` and check unused checkouts for local edits and disabled plugins you want to keep. | [Review local plugins](#before-cleaning-plugins). Both `:Lazy clean` and `:Lazy sync` remove unused checkouts. |
| Tools installed by Mason | Run `:MasonToolsClean --dry-run`, then `:messages`. Manually installed tools can appear too. | Press `X` on one package in `:Mason`. Use `:MasonToolsClean` only to remove **all** proposed packages. [Protect a package](../configuration/tooling-configuration.md#preview-cleanup-before-removing-packages) |
| Project sessions | Press `<leader>wf` and check the selected path or name. | Ctrl-d deletes that layout and its companions. [Session deletion](sessions.md#delete-or-archive-a-layout) |
| Breakpoints | Check `:PBProfileCurrent` and review `<leader>dq`. | `<leader>dX` immediately clears the active profile, including unopened files. Keep the [versioned store](state-files.md#breakpoints) to prevent old entries from returning. |

- [ ] **Before removal**, check the project, profile and exact entries.
  Cancel if the preview includes anything you need.
- [ ] **After removal**, reopen the same list. Only the selected items
  should be gone. For Mason, repeat the dry run and check `:messages`.
- [ ] **After restart**, open a familiar project. Check that the tools you
  kept still work. If a removed tool returns, review [what requests it](../configuration/tooling-configuration.md#selection-and-merge-rules).

The config already rotates large LSP logs and prunes old fold views by
default. There is no automatic undo purge. For optional cleanup while
Neovim is closed, see [old undo files](state-files.md#undo-history),
[logs and reports](state-files.md#logs) and [ShaDa history](state-files.md#shada-marks-registers-history).

## Before cleaning plugins

After pulling the config, [restore the manager and restart](install-update-uninstall.md#migrate-the-plugin-manager)
before using `:Lazy clean` or `:Lazy sync`. An older editor can still
delete a development checkout under the plugin root. Close other editors
using that root, including embedded sessions.

The updated manager keeps a plugin declared with `dir` or a selected
development path, even when its name differs or the checkout is nested.
If development lookup falls back to a downloaded plugin, Lazy manages
that clone. Keep personal repositories outside the installation root if
you sometimes start without their declarations.

Open `:Lazy` and review the unused entries. In each checkout you want to
keep, check `git status --ignored`, `git diff` and `git diff --cached`.
Back up the entire directory outside the plugin root first. Cleanup can
delete unused managed checkouts even with local commits or edits.

If cleanup stops, close every editor using the profile. Inspect any
`.lazy-clean-*` directory for files to save. Deletion may be partial.
Move interrupted directories and stale `.lazy-local-*` guard files
outside the root only after all writers exit. Restart and review the
list again before retrying.

## Repair one component

These repair commands need a connected profile. For an offline destination,
build a new kit or seed on a connected machine first. Transfer it, then
[update the kit](offline-install.md#update-check-or-undo) or
[restore the seed](offline-seed.md#keeping-a-seed-current) on the destination.

- **Wrong plugin version** — Check the [lockfile and loaded plugin](update-recovery.md).
  After backing up local edits, run `:Lazy restore` or target one plugin,
  for example `:Lazy restore bufferline.nvim`. Restart after completion.
- **Damaged plugin** — Find its folder in `:Lazy`. Close Neovim, move
  only that checkout **outside** the plugin directory, then start online
  and restore the locked version. [Repair lazy.nvim itself](update-recovery.md#recover-an-incomplete-lazynvim-checkout)
  if the manager cannot start.
- **Missing tool** — Read `:checkhealth config` and `:MasonLog`. Fix the
  reported prerequisite before [retrying the package](troubleshooting.md#a-selected-tool-is-missing).
- **Broken parser** — With [build tools](../getting-started/setup-reference.md#for-automatic-parser-builds)
  available, run `:TSInstall! lua` to rebuild the Lua parser, then restart.
  Substitute your language. To remove one, use `:TSUninstall lua`.
  To keep it absent, remove it from `tools.parsers` and set
  `tools.parsers_on_demand = false`, or [disable automatic builds](../configuration/tooling-configuration.md#preview-cleanup-before-removing-packages).

## Before moving files

1. [ ] **Identify the profile.** In the affected profile, record the [actual folder paths](install-update-uninstall.md#where-things-live).
   Check `:set directory? undodir? viewdir? shadafile?` and `:echo $SCOPER_STATE_DIR`
   for custom locations. Treat shared locations and symlink targets separately.
2. [ ] **Save edits.** Check `:ls!` for buffers marked `+`. Write each change
   you need, including drafts and hidden buffers. A session cannot
   recover an unwritten draft. Close all Neovim instances using these
   folders, including those in other tabs, IDE terminals and multiplexers.
   On Windows this also releases files held by Mason tools and the LSP log.
3. [ ] **Check recovery files.** Review `nvim --clean -r` and any custom swap
   directories. [Recover unsaved work](swap-files.md#recover-unsaved-work)
   and close the recovery editor before continuing. Keep any swap whose
   contents or owner you cannot identify.
4. [ ] **Verify your backup.** Copy important folders to a private backup **outside** the profile.
   Include config (hidden files, `local.lua` or `local.json`), data
   (the complete sessions folder, breakpoints, scopes and marks) and
   state (undo, views and history). Include custom stores separately.
   If data and state share a path, back it up once. Open the backup
   and check for `init.lua`, `lazy-lock.json` and a familiar saved session
   if you use sessions. Keep the copy until you have verified the result.

### Move a folder aside

Use Explorer, Finder or your file manager to rename a folder in place.
For the terminal equivalent, open its **parent** directory. These examples
rename just the folder `nvim`. Substitute the actual folder name, such
as `nvim-data` on Windows. Check the parent and choose an **unused**
backup name first. Moving into an existing directory can nest the backup.

| Shell | Show location and hidden entries | Rename one folder |
| --- | --- | --- |
| Bash, Zsh or Fish | `pwd` then `ls -la` | `mv -i "nvim" "nvim.before-change"` |
| PowerShell | `Get-Location` then `Get-ChildItem -Force` | `Rename-Item -LiteralPath ./nvim -NewName nvim.before-change -ErrorAction Stop` |
| Command Prompt | `cd` then `dir /a` | `ren "nvim" "nvim.before-change"` |

List the folder again **before** restarting. The backup name should exist
beside the other folders and the old name should be absent. Stop on any
error. To reverse a rename, close Neovim and move any newly
created folder aside under another unused name. Rename the backup to
its original name. Keep a separate copy of any work created during the trial.

## Clear generated caches

- [ ] [Close the editors](#before-moving-files). Move **only**
  `stdpath('cache')` aside. Confirm the old cache is under its backup name.
- [ ] Start Neovim and retry the action that failed. Generated files,
  including Scoper's cached databases, rebuild as needed. Some build
  inputs may need downloading again.
- [ ] Confirm the original problem is gone before deleting the old cache.
  If it persists, [check the plugin or config](troubleshooting.md) before
  removing anything else.

Keep data and state in place. Clearing cache cannot change plugin versions,
repair a setting or free space used by installed packages.

## Reset a profile

Use this only if a clean runtime is necessary. Make sure you have
internet access and build tools or a [matching seed](offline-seed.md)
to reinstall dependencies. [Back up your work](#before-moving-files).

- [ ] **Keep the config.** Rename **data**, **state** and **cache** to unused
  backup names. Skip missing folders and move each distinct path only once.
  Confirm the original `init.lua` is still in place. Leave external stores alone.
- [ ] **Test without old state.** [Restore the tested plugins](install-update-uninstall.md#restore-the-tested-plugins)
  online or install your seed before opening the editor offline. Sessions,
  breakpoints, scopes and recovery history in the backups will be absent
  from the fresh profile. Try the exact action that used to fail.
- [ ] **Recover what you need.** Close Neovim before copying selected
  [saved state](state-files.md) back. Reopen the project and confirm your
  layout or breakpoints returned. To undo the reset, close Neovim and
  reverse the renames as a set.

## Uninstall

**Installed with an offline kit?** Use [`kit.py uninstall`](offline-install.md#update-check-or-undo)
from the transfer folder. It moves the kit aside for review. Leave your
regular Neovim profile alone.

**Used the [profile launcher](install-update-uninstall.md#runtime-path-expansion)?**
Check the physical paths before moving any files. For example, run
`:lua =vim.uv.fs_realpath(vim.fn.stdpath("config"))` in that editor.
The names in `~/.nvim-profile-paths` or `NVIM_PROFILE_DIR` may lead to
shared XDG folders. Never clear those folders through the links. Remove
only a link you have verified is unused, leaving its target intact.

For a Git, ZIP or manually seeded profile, [back up and close Neovim](#before-moving-files)
first. Use the [rename commands](#move-a-folder-aside) or your file manager.
Choose how much to remove.

1. [ ] **Stop loading the config.** Rename the config folder. For a trial
   profile, stop setting `NVIM_APPNAME` in the launch shell or shortcut.
   Check that the old config path is vacant before restoring anything.
   If you want to keep the data and state, skip step 2.
2. [ ] **Remove this profile completely.** Also move aside its data, state
   and cache folders. Check that no other profile needs them. On Windows,
   data and state usually share `nvim-data`. Verify each moved folder is
   present under its backup name. Leave XDG parents in place.
3. [ ] **Verify before deleting.** To return to a previous installation,
   restore its original folders together first. Open your usual terminal,
   run `nvim` and check `:echo stdpath('config')` and `:echo $MYVIMRC`. Confirm the
   previous config loads, or that `$MYVIMRC` is empty if you intend to run
   without a config. Quit. Once satisfied, delete only the unwanted backups
   using your file manager.

Neovim, Git, Node, fonts and other system tools remain installed. Use
their original package managers only if nothing else needs them.
Leave project files such as `.clangd` and `.vscode/launch.json` alone.
The tree-sitter CLI cache can also be shared with other applications.
