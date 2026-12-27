# Repair an update

Start with the [normal Git update](install-update-uninstall.md#update-an-installed-git-checkout)
or [ZIP update](release-archives.md#update-to-a-new-zip). Use this guide
only for the symptom you see. If the new version is unusable, [roll back](install-update-uninstall.md#roll-back)
before trying a broader reset.

| Symptom | Next step |
| --- | --- |
| Git refuses to pull | [Check for local lockfile edits](#pull-blocked-by-local-lockfile-changes) |
| Git already started a merge or rebase | [Resolve the lockfile conflict](#resolve-an-existing-lockfile-merge-conflict) |
| Lazy cannot start | [Repair an interrupted checkout](#recover-an-incomplete-lazynvim-checkout) |
| A feature changed or disappeared | [Verify plugin versions](#verify-plugin-versions) |
| An offline installation is incomplete | [Recover a kit](offline-install.md#recover-after-an-interruption) or [restore a seed](offline-seed.md#roll-back-a-seed) |

## Pull blocked by local lockfile changes

Quit Neovim and run these from the config repository in any shell.

```sh
git status
git diff HEAD -- lazy-lock.json
```

Check the branch and upstream. A fast-forward refusal can mean the
branches have diverged. Save those commits and reconcile them separately.
Restoring a file cannot resolve diverged history.

If **only the lockfile** is blocking the pull and there is **no merge
or rebase in progress**, save a copy outside the checkout first. To discard
both staged and unstaged changes to that file and return to the version
in `HEAD`, run the following command.

```sh
git restore --source=HEAD --staged --worktree -- lazy-lock.json
```

- [ ] Run `git status --short -- lazy-lock.json`. Empty output means the
  staged and working copies match `HEAD`.
- [ ] For an update, retry `git pull --ff-only`. Expect a fast-forward or
  an up-to-date message. Skip the pull for a plugin-only rollback.
- [ ] Confirm the file contains the revisions you want, then
  [restore the plugins](install-update-uninstall.md#restore-the-tested-plugins)
  and [check the loaded version](#verify-plugin-versions).

## Resolve an existing lockfile merge conflict

Use these steps only when `git status` reports a merge or rebase. Save
your local choices first. If the fetched `origin/main` contains the
tested versions you want, take its lockfile explicitly. This avoids the
different meanings of “ours” and “theirs” during a rebase.

```sh
git restore --source=origin/main --staged --worktree -- lazy-lock.json
```

- [ ] Run `git diff --cached origin/main -- lazy-lock.json`. No output
  means the staged lockfile matches the version you selected.
- [ ] Resolve the remaining conflicts, then check `git diff --cached` and
  `git status`. Continue only when the staged changes look right and no
  paths are unmerged.
- [ ] Use `git merge --continue` or `git rebase --continue` according to
  `git status`. A rebase may stop again. When Git reports no operation
  in progress, confirm the final lockfile and [restore the plugins](install-update-uninstall.md#restore-the-tested-plugins).

Reapply [intentional plugin updates](../development/plugin-updates.md) separately.

## Recover an incomplete lazy.nvim checkout

For a manager upgrade, [inspect the saved checkout and migration guard](install-update-uninstall.md#if-migration-stops)
first. If a lockfile write reports an existing `lazy-lock.json.lock`,
close all writers, preserve both files and compare the main file with
the intended pins. Move the stale sibling aside before retrying.

If startup reports an incomplete lazy.nvim checkout, close editors using that
data directory and move the exact checkout named in the message to a backup
location. Start Neovim again with Git and network access to reinstall the
manager at its locked revision. Offline, repair a [standalone kit](offline-install.md#update-check-or-undo)
with its installer or restore a [manual seed](offline-seed.md#roll-back-a-seed).
In a fresh editor,
`:Lazy` should now show the plugin list without a bootstrap error.

## Verify plugin versions

Startup installs missing plugins and preserves the lockfile. An older
installation may already have saved the wrong commits there.

- [ ] In the config checkout, `git diff HEAD -- lazy-lock.json` should
  print nothing if you use the committed versions. For a ZIP, compare
  with the lockfile from the matching release.
- [ ] Press Enter on the plugin in `:Lazy`. Check the directory, source
  and commit. In **that plugin directory**, `git rev-parse HEAD` should
  match the full commit in the config’s `lazy-lock.json` for that plugin.

If an update stops on local changes, check `git status --ignored`,
`git diff` and `git diff --cached` in that plugin's directory. Lazy
preserves tracked help indexes and refuses to overwrite an ignored file
with an incoming tracked file. Save the entire checkout outside the
plugin root before retrying in a fresh directory.

If Lazy reports an unexpected origin, check the plugin's `git remote -v`
and your overrides. Close Neovim and preserve that checkout outside the
plugin root before reinstalling. Start online and run `:Lazy restore`.
Wait for completion, restart, then try `<leader>bs`,
`:ScopeList!` in tab-local mode and `:TermManage`. Check missing commands
in `:Lazy` before changing mappings. The targeted checks below are for
specific upgrades. Offline, transfer a fresh build from a connected host,
then [update the kit](offline-install.md#update-check-or-undo) or
[install the matching seed](offline-seed.md#keeping-a-seed-current).

### Scoper

Lazy installs `abhi-k9/scoper-lua`.
Keep the same project root and Neovim profile. Existing scopes and build
selections load from `stdpath('data')/scoper` without conversion. Leave
`SCOPER_STATE_DIR` unset to keep that default. After restarting, check
the project, scope, and selected database in `:ScoperShow`. For missing
commands or unexpected defaults, see [Scoper after an update](troubleshooting.md#scoper-after-an-update).
To verify a managed restart, open a source buffer and check
[the restart state](../scoper/scoper-integration-notes.md#slow-clangd-shutdown-and-restart-recovery)
in `:WorkspaceInfo`. A saved build alone does not imply clangd is attached.

### Folding

If your checkout still has the older UFO, start Neovim without
opening a file, run `:Lazy restore nvim-ufo` and restart before opening
folded files. Check [custom fold captures](../configuration/editing-ui-configuration.md#fold-persistence-and-split-sizing)
if ranges disappear. UFO works without `promise-async`. If your own plugins
or settings still import `promise` or `async`, declare their dependency or
[migrate your fold provider](../configuration/editing-ui-configuration.md#fold-persistence-and-split-sizing)
before removing the old checkout. Review all entries in `:Lazy` before
running `:Lazy clean`.

### Neo-tree

The maintained explorer uses `abhi-k9/neo-tree.nvim`. Its default directory is
`lazy/neo-tree.nvim` under the [profile’s data folder](install-update-uninstall.md#where-things-live).
If you use a custom location, press Enter on `neo-tree.nvim` in `:Lazy` to
check the directory before updating. Close all editors using the profile.
In that directory inspect
`git remote -v`, `git status --ignored`, `git branch -vv` and `git rev-parse HEAD`.
Lazy stops on an unexpected origin. It can still load the existing files
at startup, so check the actual checkout before using search.

- **Fresh install or existing fork.** During a config update, return to
  [the full restore](install-update-uninstall.md#restore-the-tested-plugins).
  To repair just Neo-tree, start online without a file, run
  `:Lazy restore neo-tree.nvim`, wait for completion and restart.
- **Upstream or modified checkout.** Move the entire directory outside
  the Lazy plugin root to an unused backup location. Keep its `.git`,
  staged and untracked files, ignored files and local commits together.
  Follow the fresh install steps. Review any edits against the new fork
  before reapplying them. Check local spec overrides for a custom origin.
- **Clean upstream checkout you want to reuse.** If the sole remote is
  `https://github.com/nvim-neo-tree/neo-tree.nvim.git` and you have no
  local work to preserve, record the old revision and run
  `git remote set-url origin https://github.com/abhi-k9/neo-tree.nvim.git`
  in the plugin directory. Follow the restore steps above.
- **Interrupted switch.** With editors closed, check the destination
  again. Leave the backup alone. Move an incomplete checkout aside,
  then retry the fresh install. If only the origin changed, resume
  with the targeted restore.

Compare the new origin and `git rev-parse HEAD` with [the lockfile](../../lazy-lock.json)
and [the spec](../../lua/plugins/explorer.lua). Open the explorer.
`:lua =vim.api.nvim_get_runtime_file("lua/neo-tree.lua", true)` should list
one copy. Check the loaded search code with
`:lua =debug.getinfo(require("neo-tree.sources.filesystem.lib.filter_external").begin, "S").source`.
Both paths should be inside the same checkout.

For rollback, restore the previous config and lockfile together and return
the saved checkout or recorded origin with editors closed. Restore the
matching revision before opening a project. For offline use, build a
[matching kit](offline-install.md) or [seed](offline-seed.md#keeping-a-seed-current)
online first.

### AutoSession

Before upgrading, back up the complete sessions directory,
including any `.vim.diffview.json`, `x.vim` and `.shada` companions. Close
other editors using it. Preserve local plugin edits and run
`:Lazy restore auto-session`, then restart. The directory and session names
stay the same for current layouts. Check the [legacy migration guidance](state-files.md#missing-or-conflicting-names)
before restoring older filenames. Check for exactly one runtime copy with
`:lua =vim.api.nvim_get_runtime_file("lua/auto-session/init.lua", true)`.
Verify the file actually in use with
`:lua =debug.getinfo(require("auto-session").auto_save_session, "S").source`.
In that plugin checkout, `git remote get-url origin` should identify
`abhi-k9/auto-session`. Compare `git rev-parse HEAD` with both
`lua/plugins/session.lua` and `lazy-lock.json`. Rebuild offline seeds after
restoring the fork online.

**AutoSession rollback.** Test with a copy of your sessions first. Restore
the previous config and its matching lockfile together, then run
`:Lazy restore` and restart. An older plugin alone can lack the callbacks
that protect sessions during automatic cleanup.

### Neogen, Mason Tool Installer and Plenary

Check the owner in `:Lazy` and any local overrides.
The config uses `abhi-k9` for Neogen, Mason Tool Installer and Plenary.
To repair only these checkouts, run
`:Lazy restore neogen mason-tool-installer.nvim plenary.nvim` and restart.
Installed Mason tools stay in place. [Preview affected packages](../configuration/tooling-configuration.md#preview-cleanup-before-removing-packages)
before any separate cleanup. Telescope and the host test runner use the
locked Plenary. Standalone Scoper manages its own test dependency.

### Bufferline

If it reports `component is not implemented yet` during a restore,
save your files and quit the editor completely. An open editor can still have
the previous renderer in memory while loading newly installed modules. If the
error recurs on a fresh launch, run `:Lazy restore bufferline.nvim`, wait for
completion and restart. Use `:lua =vim.api.nvim_get_runtime_file("lua/bufferline.lua", true)`
to check for duplicate installations if it persists.

### Upgrading TODO search

If the owner changed, preserve the old checkout outside the plugin root
before starting online. Run `:Lazy restore todo-comments.nvim` and restart.
After opening a file, use
`:lua =debug.getinfo(require("todo-comments.search").search, "S").source`
to locate the loaded search module. In its directory check `git remote get-url origin`
for `abhi-k9/todo-comments.nvim` and compare `git rev-parse HEAD` with
`lazy-lock.json`. Rebuild offline seeds online after the restore.
For [rollback](install-update-uninstall.md#roll-back), keep the config and lockfile together.
