# Install, update and uninstall (Windows, Linux, macOS)

Neovim expects `init.lua` directly inside its config folder. Plugins,
language tools and saved work live in separate data, state and cache folders.
Check [where those folders are](#where-things-live) before replacing a setup.

| Goal | Start here |
| --- | --- |
| Keep your current installation and try this one | [Use a separate Neovim profile](#try-it-next-to-your-current-config) |
| Install from Git or contribute changes | [Clone into the config folder](#clone-directly-into-neovims-config-folder) |
| Install a packaged release | [Verify and extract the zip](#install-from-a-zip) |
| Set up a machine without internet | [Prepare an offline installation](offline-install.md) |
| Update an existing installation | [Git checkout](#update-an-installed-git-checkout) or [release zip](#update-to-a-new-zip) |
| Test new plugin versions for the shared config | [Review and update the lockfile](#update-and-share-plugin-versions-git-checkout) |
| Remove this setup | [Back up your work and uninstall](#uninstall) |

Use PowerShell on Windows and Bash or Zsh on Linux and macOS. In Fish,
run `bash` first for examples containing variable assignments.

For the complete default language toolchain, check `node --version` and
`npm --version` in your launch shell. We recommend Node.js 24 LTS.
After an upgrade, compare installed and target requirements in
`:checkhealth config` before requesting tool updates.

## Where things live

| What | Windows | Linux and macOS |
|------|---------|-----------------|
| Config (`stdpath('config')`) | `%LOCALAPPDATA%\nvim\` | `~/.config/nvim/` |
| Data: plugins, Mason, parsers, sessions, breakpoints, scopes (`stdpath('data')`) | `%LOCALAPPDATA%\nvim-data\` | `~/.local/share/nvim/` |
| State: undo, swap, views, ShaDa, logs (`stdpath('state')`) | same folder as data | `~/.local/state/nvim/` |
| Cache: Lua bytecode, scoper's compile_commands copies (`stdpath('cache')`) | `%TEMP%\nvim\` | `~/.cache/nvim/` |

`XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME` and `XDG_CACHE_HOME`
move these folders, including on Windows. `NVIM_APPNAME` selects a
[separate profile](#try-it-next-to-your-current-config). Run this command
inside Neovim to see your actual paths.

```vim
:echo stdpath('config') . "\n" . stdpath('data') . "\n" . stdpath('state') . "\n" . stdpath('cache')
```

## Clone directly into Neovim's config folder

Install the [prerequisites](../getting-started/setup-reference.md#prerequisites), then quit Neovim
before replacing an existing config. These commands use the default app name,
`nvim`. If you set `NVIM_APPNAME` or override Windows `XDG_CONFIG_HOME`, use
the path shown by `:echo stdpath('config')` instead.

**Linux (CachyOS and Ubuntu) and macOS — bash/zsh:**

```bash
mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}"
git clone https://github.com/abhi-k9/nvim-config.git "${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
```

**Windows — PowerShell:**

```powershell
git clone https://github.com/abhi-k9/nvim-config.git "$env:LOCALAPPDATA\nvim"
```

The final argument specifies the destination. Without it, Git creates a
`nvim-config` subfolder in the current directory. The destination can already
exist, but it must be **empty**, including hidden files.

### If the config folder already contains files

Move it to a timestamped backup, then clone into its former path. Choose a
different backup name if that name already exists. These commands preserve
the old config; they do not remove plugins, sessions or other data folders.
When switching from another distribution/plugin manager, also follow the
data/state/cache backup advice in step 2 of the zip instructions below.

**Linux (CachyOS and Ubuntu) and macOS — bash/zsh:**

```bash
nvim_config="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
mv "$nvim_config" "$nvim_config.backup-$(date +%Y%m%d-%H%M%S)" &&
  git clone https://github.com/abhi-k9/nvim-config.git "$nvim_config"
```

**Windows — PowerShell:**

```powershell
$config = Join-Path $env:LOCALAPPDATA "nvim"
Move-Item -LiteralPath $config -Destination "$config.backup-$(Get-Date -Format yyyyMMdd-HHmmss)" -ErrorAction Stop
git clone https://github.com/abhi-k9/nvim-config.git "$config"
```

If you already have `nvim/nvim-config/init.lua`, this procedure preserves
that nested clone in the backup. To reuse it instead of downloading again,
move the entire nested `nvim-config` folder to a temporary location, rename
the outer `nvim` folder as a backup, then move the clone back as `nvim`.
Moving the whole clone preserves hidden files such as `.git`.

Verify that `init.lua`, `lua/` and `lazy-lock.json` sit
directly inside the config folder, rather than inside `nvim-config/` or
another `nvim/` subfolder. Start Neovim and check:

```vim
:echo stdpath('config')
```

Then continue with the [first-time setup checklist](../getting-started/setup-reference.md#first-time-setup-checklist), step 3.

## Install from a zip

Download **nvim-config.zip** and **nvim-config.zip.sha256** from the same
[release](https://github.com/abhi-k9/nvim-config/releases/latest). Verify the
download in the folder containing both files before extracting it.

On Linux run `sha256sum -c nvim-config.zip.sha256`. On macOS run
`shasum -a 256 -c nvim-config.zip.sha256`. Both should report `nvim-config.zip: OK`.
In PowerShell use the following check.

```powershell
$expected = ((Get-Content -Raw .\nvim-config.zip.sha256) -split '\s+')[0]
if ((Get-FileHash .\nvim-config.zip -Algorithm SHA256).Hash -ne $expected) {
    throw "Checksum mismatch. Stop and download both files again."
}
```

The extraction commands below assume an archive whose top-level folder is
`nvim/`. GitHub's **Code → Download ZIP** and automatic source archives normally
use `nvim-config-main/` or a tag-derived name instead. Extract those into a
temporary folder, then move/rename the extracted repository folder to the
config destination after backing up the old one. Preserve hidden files and
check that `init.lua` is directly inside the final config folder. Do not extract
an unknown archive layout over an existing configuration.

To package a tested checkout for this layout, run
`git archive --format=zip --prefix=nvim/ -o ../nvim-config.zip HEAD` from
the repository root. Choose an unused output filename. For a tagged release,
replace `HEAD` with the tested tag. Git packages the files committed at that
revision, including its plugin lockfile. Offline dependencies travel separately
in the seed built against that lockfile.

1. Install the [prerequisites for your platform](../getting-started/setup-reference.md#per-platform-install-recipes).
2. If you already have a Neovim config, move it out of the way. If it came
   from another setup (a distribution, packer, vim-plug), move its data,
   state and cache aside too, so old plugins don't mix with these. Check that
   each backup destination is unused before moving anything. Moving into an
   existing backup directory can nest the old config one level deeper.

   ```powershell
   Move-Item "$env:LOCALAPPDATA\nvim" "$env:LOCALAPPDATA\nvim.bak"
   Move-Item "$env:LOCALAPPDATA\nvim-data" "$env:LOCALAPPDATA\nvim-data.bak"   # other setups only
   ```

   ```sh
   mv ~/.config/nvim ~/.config/nvim.bak
   mv ~/.local/share/nvim ~/.local/share/nvim.bak      # other setups only
   mv ~/.local/state/nvim ~/.local/state/nvim.bak      # other setups only
   mv ~/.cache/nvim ~/.cache/nvim.bak                  # other setups only
   ```

3. Extract the zip into the parent folder (replace the file name with yours):

   ```powershell
   Expand-Archive .\nvim-config.zip -DestinationPath $env:LOCALAPPDATA
   # or, with the tar built into Windows 10+:  tar -xf nvim-config.zip -C $env:LOCALAPPDATA
   ```

   ```sh
   mkdir -p ~/.config
   unzip -q nvim-config.zip -d ~/.config
   ```

   `unzip` comes with macOS. On Linux, if it's missing, install it
   (`sudo pacman -S unzip`, `sudo apt install unzip`, `sudo dnf install unzip`),
   or use `bsdtar -xf nvim-config.zip -C ~/.config` or
   `python3 -m zipfile -e nvim-config.zip ~/.config`. The Python one doesn't
   keep executable bits: afterwards run
   `chmod +x ~/.config/nvim/.githooks/pre-commit ~/.config/nvim/scripts/offline-seed.py`.

   Check that you have `~/.config/nvim/init.lua` (or
   `%LOCALAPPDATA%\nvim\init.lua`) and not `nvim/nvim/init.lua`.
4. Start `nvim` and follow the [first-time setup checklist](../getting-started/setup-reference.md#first-time-setup-checklist).

### Try it next to your current config

`NVIM_APPNAME` runs a second config with its own data, state and cache, and
leaves your current setup untouched:

```powershell
$dest = Join-Path $env:LOCALAPPDATA 'nvim-new'
if (Test-Path -LiteralPath $dest) { throw "Choose an unused config name" }
$stage = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
Expand-Archive .\nvim-config.zip -DestinationPath $stage -ErrorAction Stop
Move-Item -LiteralPath "$stage\nvim" -Destination $dest -ErrorAction Stop
Remove-Item -LiteralPath $stage   # now empty
cmd /d /c 'set "NVIM_APPNAME=nvim-new" && nvim'
```

```sh
(
  set -e
  parent="${XDG_CONFIG_HOME:-$HOME/.config}"
  dest="$parent/nvim-new"
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    echo "Choose an unused config name" >&2
    exit 1
  fi
  mkdir -p "$parent"
  stage=$(mktemp -d "$parent/.nvim-stage.XXXXXXXX")
  unzip -q nvim-config.zip -d "$stage"
  mv "$stage/nvim" "$dest"
  rmdir "$stage"
  env NVIM_APPNAME=nvim-new nvim
)
```

Its folders are then `nvim-new`, `nvim-new-data` (Windows) or
`~/.local/share/nvim-new` and so on. Everything in these docs applies with
`nvim` replaced by `nvim-new`, and `scripts/offline-seed.py` follows the
config folder's name by itself. To make it permanent, set `NVIM_APPNAME` in
your shell profile (`set -gx NVIM_APPNAME nvim-new` in fish's
`config.fish`), or rename the folders to `nvim`.

### Recover an incomplete lazy.nvim checkout

If startup reports an incomplete lazy.nvim checkout, close editors using that
data directory and move the exact checkout named in the message to a backup
location. Start Neovim again with Git and network access to reinstall the
manager at its locked revision. On an offline system, restore the manager
from a compatible [offline seed](offline-install.md).

## Update an installed Git checkout

1. Save your work and quit Neovim. Open a shell in the config repository,
   run `git status` and preserve any local config or plugin edits.
2. With a clean checkout on the branch you normally follow, run
   `git pull --ff-only`. If Git reports a lockfile conflict, follow the
   [lockfile recovery steps](#pull-blocked-by-local-lockfile-changes).
3. Start Neovim without opening a file. Let any missing plugins install.
   Run `:Lazy restore` once for the entire lockfile, wait for completion and
   restart. The targeted restore commands below are for individual repairs.
   Use `:Lazy update` only when you intend to
   [change the shared versions](#update-and-share-plugin-versions-git-checkout).

Automatic installs preserve an existing lockfile, even if some checkouts
still have older versions. An earlier install may already have recorded
those old commits. If the expected updates are missing, close Neovim and
review `git diff HEAD -- lazy-lock.json`. Back up any local changes before
[recovering the committed pins](#pull-blocked-by-local-lockfile-changes).
Then start Neovim, run `:Lazy restore` and restart.

After restarting, try `<leader>bs` to choose a buffer, `:ScopeList!` to
inspect tab membership in tab-local mode and `:TermManage` to manage
existing shells. If a command is missing, check the corresponding plugin
in `:Lazy` before changing your mappings.

**Bundled Scoper.** Lazy installs `abhi-k9/scoper-lua`.
Keep the same project root and Neovim profile. Existing scopes and build
selections load from `stdpath('data')/scoper` without conversion. Leave
`SCOPER_STATE_DIR` unset to keep that default. After restarting, check
the project, scope, and selected database in `:ScoperShow`. For missing
commands or unexpected defaults, see [Scoper after an update](troubleshooting.md#scoper-after-an-update).
Offline users need a new [seed](offline-install.md#keeping-a-seed-current)
containing the locked plugin.

**Folding.** If your checkout still has the older UFO, start Neovim without
opening a file, run `:Lazy restore nvim-ufo` and restart before opening
folded files. Check [custom fold captures](../configuration/editing-ui-configuration.md#fold-persistence-and-split-sizing)
if ranges disappear. UFO works without `promise-async`. If your own plugins
or settings still import `promise` or `async`, declare their dependency or
[migrate your fold provider](../configuration/editing-ui-configuration.md#fold-persistence-and-split-sizing)
before removing the old checkout. Review all entries in `:Lazy` before
running `:Lazy clean`.

**AutoSession.** Before upgrading, back up the complete sessions directory,
including any `.vim.diffview.json`, `x.vim` and `.shada` companions. Close
other editors using it. Preserve local plugin edits and run
`:Lazy restore auto-session`, then restart. The directory and session names
stay the same for current layouts. Check the [legacy migration guidance](state-files.md#sessions)
before restoring older filenames. Check for exactly one runtime copy with
`:lua =vim.api.nvim_get_runtime_file("lua/auto-session/init.lua", true)`.
Verify the file actually in use with
`:lua =debug.getinfo(require("auto-session").auto_save_session, "S").source`.
In that plugin checkout, `git remote get-url origin` should identify
`abhi-k9/auto-session`. Compare `git rev-parse HEAD` with both
`lua/plugins/session.lua` and `lazy-lock.json`. Rebuild offline seeds after
restoring the fork online.

**Rollback** requires the previous config and dependency together. Restore
your previous config revision with its matching lockfile, then run
`:Lazy restore auto-session` and restart. For example, the config before
the empty-session policy upgrade used `38ae867`. That revision lacks the
new suppression and window callbacks. Changing only the plugin can leave
automatic cleanup unprotected. Test with a copy of your sessions first.

**Neogen and Mason Tool Installer.** Save any local plugin edits before
running `:Lazy restore neogen mason-tool-installer.nvim`. Restart Neovim
and verify both plugins show the `abhi-k9` owner in `:Lazy`. Update any
local plugin overrides to use the new owner too. Offline users should
rebuild their seed after restoring online. Existing Mason tools stay in
place. No cleanup is needed for the upgrade. Before any later cleanup,
[preview the affected packages](../configuration/tooling-configuration.md).

**Plenary.** Preserve local plugin edits first. Run `:Lazy restore plenary.nvim`
and restart Neovim. This updates the plugin used by Telescope and the host
test runner. Standalone Scoper manages its own test dependency. For offline use,
rebuild the [plugin seed](offline-install.md) with the matching lockfile
after restoring online.

**Bufferline.** If it reports `component is not implemented yet` during a restore,
save your files and quit the editor completely. An open editor can still have
the previous renderer in memory while loading newly installed modules. If the
error recurs on a fresh launch, run `:Lazy restore bufferline.nvim`, wait for
completion and restart. Use `:lua =vim.api.nvim_get_runtime_file("lua/bufferline.lua", true)`
to check for duplicate installations if it persists.

### Upgrading TODO search

Save any edits in the old plugin checkout first. Lazy replaces the checkout
when its origin changes. Run `:Lazy restore todo-comments.nvim` and restart.
After opening a file, use
`:lua =debug.getinfo(require("todo-comments.search").search, "S").source`
to locate the loaded search module. In its directory check `git remote get-url origin`
for `abhi-k9/todo-comments.nvim` and compare `git rev-parse HEAD` with
`lazy-lock.json`. Rebuild offline seeds online after the restore.
For rollback, restore the old config and matching lockfile together,
repeat the restore and restart. Keep Plenary for Telescope and Neo-tree.

## Update and share plugin versions (Git checkout)

The committed `lazy-lock.json` is the shared plugin-version baseline. Commit an
intentional, reviewed update when you want everyone to use those revisions.
An incidental lockfile rewrite during installation does not establish that the
new versions have been tested. These commands apply to Linux, macOS and Windows
with Git available; run them from the config repository, on `main`, with push
access to `origin`.

Before starting a new plugin update, save/commit existing work and use
`git pull --ff-only` to start from the current configuration. If you already
updated plugins locally, review/preserve that lockfile before pulling; see the
conflict cases below.

In Neovim, run `:Lazy update`, or target one plugin, for example
`:Lazy update snacks.nvim`. Wait for the update to finish. Run
`:checkhealth config` and relevant plugin health checks, then exercise your
usual editing, search, LSP and debugging workflows. Quit all Neovim instances
before reviewing/committing so another instance cannot rewrite the lockfile.

Review, validate, and publish the deliberately updated versions:

```sh
git status
git diff HEAD -- lazy-lock.json
make ci
git add -- lazy-lock.json
git diff --cached -- lazy-lock.json
git commit --only -m "Update tested Neovim plugin versions" -- lazy-lock.json
git push origin main
```

Run the commit/push commands after reviewing the diff and passing validation.
`--only` keeps unrelated staged files out of this commit. If the lockfile has
no changes, no new commit is needed. A `:Lazy restore` before committing would
reinstall the versions in the current on-disk lockfile; it does not recover the
previous Git version.

`make ci` needs the development/test tools described in the
[testing instructions](../development/testing.md#testing). If your machine cannot run
those checks, record what you verified and create an update branch before
committing, for example `git switch -c update-plugin-lock`. Follow the review,
add and commit steps above, then use `git push -u origin HEAD` in place of
`git push origin main`. Open a pull request and require CI before merging into
`main`. For a protected main branch, push an update branch to `origin` if allowed.
If you have no write access to that repository, push to your fork instead (for
example, after configuring a `fork` remote, use `git push -u fork HEAD`) and open
a pull request against the original repository. Inspect the
GitHub Actions result after pushing; one working local session does not verify
all plugins/platforms. A rejected push needs integration with upstream and a
fresh review/test of the resulting pins; do not force-push over it.

### Pull blocked by local lockfile changes

First run `git status` and close Neovim. If there is **no merge/rebase in
progress** and you want to discard your local plugin-version choices, restore
only this file and pull:

```sh
git restore --source=HEAD --staged --worktree -- lazy-lock.json
git pull --ff-only
```

This discards both staged and unstaged lockfile edits. Save a copy first if
those plugin choices matter; other files remain untouched. Then reopen Neovim
and run `:Lazy restore` to install the pulled revisions.

### Resolve an existing lockfile merge conflict

If `git status` shows an **in-progress merge or rebase**, the usual choice is
the repository's tested pins. The following assumes the pull fetched
`origin/main`; it replaces local choices in this file with that version:

```sh
git restore --source=origin/main --staged --worktree -- lazy-lock.json
```

Resolve any other conflicted files, then run **one** continuation command for
the operation reported by `git status`:

```sh
git merge --continue
```

Or, for a rebase:

```sh
git rebase --continue
```

Reopen Neovim and run `:Lazy restore`. If you wanted to retain local updates,
save a copy before resolving and reapply those updates deliberately afterward,
then review/test/commit the resulting lockfile using the recipe above. Using an
explicit `origin/main` source avoids the differing meaning of “ours/theirs”
during a rebase. This lockfile records plugins; Mason tools, parsers and pinned
GitHub Actions have their own update mechanisms.

### Forks and compatibility checks

Lazy follows each spec’s branch, version range or explicit commit. Blink selects
release tags. The plugins below have explicit commits
that stay in place during `:Lazy update`. For an intentional change, update
the corresponding spec and `lazy-lock.json` together.

| Plugin | Spec |
|---|---|
| auto-session | `lua/plugins/session.lua` |
| Bufferline | `lua/plugins/ui.lua` |
| Diffview+ (`dlyongemallo/diffview-plus.nvim`) | `lua/plugins/git.lua` |
| Plenary | `lua/plugins/finder.lua` |
| Scoper | `lua/plugins/scoper.lua` |

The standalone Scoper suite manages its own Plenary revision.

| Dependency | Contract to verify before switching source or removing a workaround |
|---|---|
| auto-session fork | [Check the fork writer and host hooks](../development/testing.md#checking-an-auto-session-upgrade), retry a failed deletion in Telescope and restore an active review after restart. |
| Scope fork | Check `:ScopeList!` with a shared file and a modified draft. Verify the [session integration](../configuration/search-session-configuration.md#sessions-and-global-buffers) restores hidden files and leaves global-buffer mode alone. |
| Bufferline fork | Check numeric labels against jump targets after pinning, `is_pinned(bufnr)`, diagnostic caching, and compact rendering. Restore a session with hidden buffers, a custom order and a pinned filename containing a comma. [Migration and rollback](../configuration/editing-ui-configuration.md#migrating-saved-pins) |
| TODO comments fork | Check timestamps, comment jumps and [location-list ownership](../development/testing.md#checking-todo-marker-matches). |
| Plenary fork | Run [the Telescope path spec](../../tests/plenary_filesystem_spec.lua) with the [host runner](../development/testing.md#install-the-test-runner), then run `make ci`. It checks real file entries and preview contents, including POSIX symlinks and literal punctuation. |
| scoper-lua | Run `make test` and `make test-scoper`. Check scoped search, build selection and clangd reloads. |
| nvim-ufo fork | Open a folded buffer and peek a fold with `K`. |
| which-key fork | Press Space and check the leader groups. Pause after `v` and verify the statusline changes before you move. Check [mode triggers and contextual help](../development/testing.md#changing-a-fork-integration). |
| DAP UI fork | Verify repeated open/close, immediate reopen after a control-buffer wipe and floating-window cleanup. Test the separate fixed-width guard independently. [Lifecycle checks](../configuration/debug-terminal-configuration.md#dap-ui-fork-and-toolbar-lifecycle) |
| DAP virtual text fork | Check current-frame inline values and the optional all-frames mode. Deliver a delayed variables response after switching sessions and verify the focused session’s values stay visible. |
| Persistent breakpoints fork | Before switching, verify that the candidate reads existing project stores, preserves all breakpoint fields, rejects stale writes, exports pending edits with `:PBExport`, and reports failed clears. Back up the stores before a trial. [Storage and recovery](breakpoint-persistence.md) |
| Toggleterm fork | Start `:3TermFocus` from a one-line buffer before loading Toggleterm. Check `<leader>tp` in a linked worktree, `<leader>tm` with one shell, and [terminal lifecycle tests](../development/testing.md#checking-terminal-integration). |
| Diffview+ | Check working-copy pinning, worktree overview, selected-line history and merge help. Reopen a saved review in a fresh editor and verify the index pane contains the staged text. |
| Trouble fork | Run the Trouble lifecycle spec. Check that a single reference stays visible, closing the source window allows reopening the panel, and a late result leaves the reopened list intact. |
| Neo-tree | The optional Scoper filter wraps the renderer’s `show_nodes`. Replace the wrapper when a supported filter hook can preserve mixed directories, nested files and toggle restoration. Run the Scoper explorer spec against the candidate. |

## Update to a new zip

A config-only ZIP update preserves both the data and state directories.
Back up `stdpath('data')` for sessions, breakpoints and Scoper scopes.
Back up `stdpath('state')` for ShaDa and default undo history. If you use a
custom undo directory, check `:set undodir?` and include that location in
your backup.

1. Quit every Neovim instance, including ones in other terminals, tmux or
   zellij, and IDE terminals.
2. Extract the new ZIP into a staging folder beside the active config. Check
   its layout before moving the old config to `nvim.bak`. These examples
   assume a packaged ZIP with the `nvim/` prefix. For XDG overrides or
   another app name, use the config path printed by `:echo stdpath('config')`.

   ```powershell
   $config = Join-Path $env:LOCALAPPDATA "nvim"
   $backup = "$config.bak"
   if (Test-Path -LiteralPath $backup) { throw "Move the existing config backup aside first" }
   $stage = Join-Path (Split-Path -Parent $config) ([guid]::NewGuid().ToString())
   Expand-Archive -LiteralPath .\nvim-config.zip -DestinationPath $stage -ErrorAction Stop
   if (!(Test-Path -LiteralPath "$stage\nvim\init.lua" -PathType Leaf) -or
       !(Test-Path -LiteralPath "$stage\nvim\lazy-lock.json" -PathType Leaf)) {
     throw "Unexpected ZIP layout in $stage"
   }
   Move-Item -LiteralPath $config -Destination $backup -ErrorAction Stop
   try {
     Move-Item -LiteralPath "$stage\nvim" -Destination $config -ErrorAction Stop
   } catch {
     Move-Item -LiteralPath $backup -Destination $config -ErrorAction Stop
     throw
   }
   Remove-Item -LiteralPath $stage
   ```

   ```sh
   (
     set -e
     config="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
     if [ -e "$config.bak" ] || [ -L "$config.bak" ]; then
       echo "Move the existing config backup aside first" >&2
       exit 1
     fi
     stage=$(mktemp -d "${config%/*}/.nvim-stage.XXXXXXXX")
     unzip -q nvim-config.zip -d "$stage"
     if [ ! -f "$stage/nvim/init.lua" ] || [ ! -f "$stage/nvim/lazy-lock.json" ]; then
       echo "Unexpected ZIP layout in $stage" >&2
       exit 1
     fi
     mv "$config" "$config.bak"
     if ! mv "$stage/nvim" "$config"; then
       mv "$config.bak" "$config"
       exit 1
     fi
     rmdir "$stage"
   )
   ```

3. Copy your machine-specific `local.lua` and `local.json` from the backup if
   you use them. Compare any other edits before carrying them over so the new
   defaults and lockfile stay intact:

   ```sh
   git diff --no-index ~/.config/nvim.bak ~/.config/nvim
   ```

   On Windows, use `git diff --no-index "$env:LOCALAPPDATA\nvim.bak" "$env:LOCALAPPDATA\nvim"`.
   Or open single files side by side with `nvim -d old new`.
4. Start `nvim`. Missing plugins install when network/Git are available; selected
   Mason tools and parsers provision when their prerequisites exist. Skipped
   optional work remains visible in `:checkhealth config`. Then bring the plugins
   in line with the new config:
   - `:Lazy restore` checks out exactly the commits in the new
     `lazy-lock.json` (the set this release was tested with). Follow it with
     `:Lazy clean` to remove the plugins the new config dropped.
   - Or `:Lazy sync` updates plugins within their configured revision constraints, removes the
     dropped ones, and rewrites `lazy-lock.json`.

   `:MasonToolsUpdate` updates the Mason tools, and `:TSUpdate` the parsers.
   Explicit Mason version pins remain requests for those versions; remove or
   change a pin deliberately when moving to a new tool version. The immutable
   GitHub Action pins are separate from local plugin/tool versions; refresh
   them with `python3 scripts/update-ci-actions.py` and review the diff.
5. Run `:checkhealth config` and check the [upgrade notes](../../CHANGES.md)
   for settings that need manual changes.
6. Keep `nvim.bak` until you have verified the new setup and copied any
   personal settings you want to keep.

On a machine without internet, steps 1–3 are the same. For step 4, build a
new seed online and install it as the last section of
[offline-install.md](offline-install.md) describes.

### Roll back

For a plugin-only update, `:Lazy update` / `:Lazy sync` has rewritten the current
lockfile. `:Lazy restore` alone follows that new file. Recover the desired
`lazy-lock.json` from a backup or Git first. If `HEAD` contains the wanted tested
lockfile, `git restore --source=HEAD -- lazy-lock.json` restores it from the config
repository root; this discards local changes to that file, so save a copy first
if you want to keep the newer selection. Then run `:Lazy restore` and restart.
If the update was committed, select the earlier known-good revision instead.

For a **zip update**, first verify that `nvim.bak/init.lua` is your previous
config and that the destination `nvim.new` is unused. Quit Neovim, move
the new config aside, and rename `nvim.bak` back to `nvim`. Online, start
Neovim and run `:Lazy restore` to restore the old plugin pins. Offline,
[restore the matching seed](offline-install.md#roll-back-a-seed) before
starting the editor.

```powershell
Move-Item "$env:LOCALAPPDATA\nvim" "$env:LOCALAPPDATA\nvim.new" -ErrorAction Stop
Move-Item "$env:LOCALAPPDATA\nvim.bak" "$env:LOCALAPPDATA\nvim"
```

```sh
config="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
mv "$config" "$config.new" && mv "$config.bak" "$config"
```

## Uninstall

1. Quit every Neovim instance. On Windows, Mason's tools and the LSP log are
   locked while Neovim runs, so the delete fails otherwise.
2. Optional: check for swap files that still hold unsaved work
   (`nvim --clean -r`, see [swap-files.md](swap-files.md)). Keep the
   sessions folder if you might come back.
3. Before deleting anything, use the same environment and app name you normally
   launch with to list the actual config, data, state and cache paths:

   ```sh
   nvim --headless -u NONE -i NONE -c 'lua for _, k in ipairs({"config","data","state","cache"}) do print(k, vim.fn.stdpath(k)) end' -c quit
   ```

   The examples below use default paths. With XDG overrides or a second
   profile, substitute the paths just reported. Keep backups and other profiles
   outside the folders you remove.

   ```powershell
   Remove-Item -Recurse -Force "$env:LOCALAPPDATA\nvim", "$env:LOCALAPPDATA\nvim-data"
   Remove-Item -Recurse -Force "$env:TEMP\nvim" -ErrorAction SilentlyContinue
   ```

   ```sh
   rm -rf ~/.config/nvim ~/.local/share/nvim ~/.local/state/nvim ~/.cache/nvim
   ```



Outside these folders, the config leaves only:

- the tree-sitter CLI's own cache (`%LOCALAPPDATA%\tree-sitter\`,
  `~/.cache/tree-sitter/`). Other tree-sitter users share it, so remove it
  only if nothing else needs it.
- files you copied from `docs/templates/` into your projects
  (`.clang-format`, `.clangd`, `.vscode/launch.json`, …).
- the prerequisites (ripgrep, fd, node, the tree-sitter CLI, …). Remove
  them with the package manager you installed them with.

Neovim itself is uninstalled separately (winget, scoop, pacman, brew, …).
