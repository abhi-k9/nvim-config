# Install, update and uninstall

**New installation?** We recommend Git for easy updates. If you already
use Neovim, [try a separate profile](#try-it-next-to-your-current-config)
first. You can keep both installations.

| Task | Instructions |
| --- | --- |
| Install online | [Git](#clone-directly-into-neovims-config-folder) · [Release ZIP](release-archives.md) |
| Update | [Git](#update-an-installed-git-checkout) · [ZIP](release-archives.md#update-to-a-new-zip) · [Tools and parsers](#update-tools-and-parsers) |
| Work offline | [Build a kit](offline-install.md) · [Update an installed kit](offline-install.md#update-check-or-undo) · [Copy an existing profile](offline-seed.md) |
| Undo or repair an update | [Roll back](#roll-back) · [Resolve a conflict or repair a plugin](update-recovery.md) |
| Free space or remove a profile | [Housekeeping](maintenance.md) · [Reset](maintenance.md#reset-a-profile) · [Uninstall](maintenance.md#uninstall) |

Run `nvim` and `git` commands in your terminal. Type commands starting
with `:` inside Neovim and press Enter. To return here, run `:ConfigHelp install`.
Use `gf` on a Markdown link within `docs/` and Ctrl-o to go back.
Open external links and the repository's upgrade notes in a browser.

Use the boxes as a checklist. If a result differs, stop at that step
and check the cause before continuing. The in-editor guide is read-only.

**Unsure how you installed it?** If you start the editor with the
`nvim-offline` launcher, use the [kit commands](offline-install.md#update-check-or-undo).
Otherwise, check the [config folder](#where-things-live) for a hidden
`.git` folder or file next to `init.lua`. Its presence indicates a Git
checkout. If you unpacked a release there, use the [ZIP update](release-archives.md#update-to-a-new-zip).

## Try it next to your current config

Open a **new terminal**. Pick an unused name, such as `nvim-new`. Run one
line for your shell. Keep using this terminal for the trial.

| Shell | Use this profile for this terminal |
| --- | --- |
| Bash or Zsh | `export NVIM_APPNAME=nvim-new` |
| Fish | `set -gx NVIM_APPNAME nvim-new` |
| PowerShell | `$env:NVIM_APPNAME = 'nvim-new'` |
| Command Prompt (cmd.exe) | `set "NVIM_APPNAME=nvim-new"` |

- [ ] **Confirm the profile.** With [Neovim and Git installed](../getting-started/setup-reference.md#required),
  run `nvim --headless -u NONE -i NONE -c "echo stdpath('config')" -c qa`.
  The last folder should be `nvim-new` or your chosen name. If you see
  `nvim`, repeat the selection in this terminal.
- [ ] **Check for existing work.** Inspect the [profile paths](#where-things-live).
  Pick another name if the config, data or state already holds a setup.
  Explicit overrides such as `SCOPER_STATE_DIR` can still share files.
- [ ] **Install once.** Choose one command below for default XDG locations.
  For a custom location use the full printed path. For a ZIP, [install the staged folder there](release-archives.md#install-from-a-zip)
  instead. Check that `init.lua` sits directly in the trial folder.

| Shell | Clone into the trial profile |
| --- | --- |
| Bash, Zsh or Fish | `git clone https://github.com/abhi-k9/nvim-config.git "$HOME/.config/$NVIM_APPNAME"` |
| Windows PowerShell | `git clone https://github.com/abhi-k9/nvim-config.git "$env:LOCALAPPDATA\$env:NVIM_APPNAME"` |
| Command Prompt | `git clone https://github.com/abhi-k9/nvim-config.git "%LOCALAPPDATA%\%NVIM_APPNAME%"` |

- [ ] [Verify the first launch](../getting-started/setup-reference.md#first-launch)
  in this terminal. In a second, unchanged terminal, check that your
  usual profile still opens.

Repeat just the profile selection line in a new terminal to use the trial
again. To keep the choice, add the line to your shell startup file or set
the user environment variable on Windows.

## Clone directly into Neovim's config folder

1. [ ] **Check prerequisites.** `nvim --version` should show 0.13.0 or newer.
   `git --version` should print a Git version.
   [Install prerequisites](../getting-started/setup-reference.md#per-platform-install-recipes)
   if needed. An online install downloads plugins on first launch.
2. [ ] **Locate the config.** Run this in any shell, even if normal startup
   fails. Expect one directory for your chosen profile. If the path
   surprises you, check [which profile is active](#where-things-live).

   ```sh
   nvim --headless -u NONE -i NONE -c "echo stdpath('config')" -c qa
   ```

3. [ ] **Clone once.** If the folder contains anything (including hidden files),
   [stop and back it up](#if-the-config-folder-already-contains-files).
   Run **one** command below. For a separate profile, XDG overrides or any
   path that differs from the default, replace the quoted destination with
   the full path printed in step 2. Keep the quotes.

   **Linux and macOS · Bash, Zsh or Fish**

   ```sh
   git clone https://github.com/abhi-k9/nvim-config.git "$HOME/.config/nvim"
   ```

   **Windows · PowerShell**

   ```powershell
   git clone https://github.com/abhi-k9/nvim-config.git "$env:LOCALAPPDATA\nvim"
   ```

   **Windows · Command Prompt**

   ```cmd
   git clone https://github.com/abhi-k9/nvim-config.git "%LOCALAPPDATA%\nvim"
   ```

4. [ ] **Verify the clone.** Open the printed folder. You should see `init.lua`,
   `lua/`, `lazy-lock.json` and a hidden `.git` at the same level.
   If they are one folder too deep, [correct the layout](#if-the-config-folder-already-contains-files)
   before starting Neovim.
5. [ ] **Launch and check.** Follow the [first launch checklist](../getting-started/setup-reference.md#first-launch).
   When `:Lazy` opens and the installs finish, [try editing a file](../getting-started/quick-start.md#first-session).

### If the config folder already contains files

If this is already a checkout of this config, [update it](#update-an-installed-git-checkout).
To replace another setup, save your files and close all editors using
that profile. [Back up the profile](maintenance.md#before-moving-files).
Move the old config aside. When changing distributions or plugin managers,
also move its data, state and cache aside to keep old plugins separate.

If you cloned into `nvim/nvim-config/` by mistake, move the **whole** nested
clone to a temporary location, including the hidden `.git` directory.
Back up the outer folder and put the clone at the printed path. Continue
at step 4. There is no need to download it again.

## Where things live

Use the same terminal and profile throughout. On any platform, run this
in Neovim to see the actual folders. If startup fails, open `nvim -u NONE -i NONE`
first. XDG settings can change these defaults even on Windows.

```vim
:lua for _, k in ipairs({"config", "data", "state", "cache", "log"}) do print(k, vim.fn.stdpath(k)) end
```

| Folder | Windows default | Linux and macOS default |
| --- | --- | --- |
| Config and local settings | `%LOCALAPPDATA%\nvim` | `~/.config/nvim` |
| Data (plugins, tools, sessions, scopes) | `%LOCALAPPDATA%\nvim-data` | `~/.local/share/nvim` |
| State (undo, swap, views, history) | Same as data | `~/.local/state/nvim` |
| Cache (generated files) | `%TEMP%\nvim` | `~/.cache/nvim` |

Logs normally live under `logs` inside state. [Saved state](state-files.md)
lists individual files, retention settings and recovery options.

## Update an installed Git checkout

1. [ ] **Protect local changes.** Read the [upgrade notes](../../CHANGES.md). Save your work and close every
   Neovim using this profile. Keep a [backup](maintenance.md#before-moving-files)
   of personal settings, saved state and any edits inside plugin checkouts.
2. [ ] **Confirm the checkout.** Open a terminal beside the config’s `init.lua`. Use
   the [actual path](#where-things-live) if it differs from these defaults.

   | Shell | Go to the default checkout |
   | --- | --- |
   | Bash, Zsh or Fish | `cd "$HOME/.config/nvim"` |
   | Windows PowerShell | `Set-Location -LiteralPath "$env:LOCALAPPDATA\nvim"` |
   | Command Prompt | `cd /d "%LOCALAPPDATA%\nvim"` |

   Run these checks before pulling. Expect the config folder, the remote
   and branch you follow (usually `abhi-k9/nvim-config` and `main`) and a
   clean working tree. Record the last command’s commit ID outside the
   checkout for [rollback](#roll-back).

   ```sh
   git rev-parse --show-toplevel
   git remote get-url origin
   git status
   git rev-parse HEAD
   ```

3. [ ] **Pull the config.** Run `git pull --ff-only`. Expect a fast-forward
   or an already up-to-date message. Check `git status` again for a clean tree.
   If Git stops, [resolve the problem](update-recovery.md) before opening Neovim.
4. [ ] **Restore and verify.** [Restore the tested plugins](#restore-the-tested-plugins).
   Run `:ConfigValidate` in a familiar project. Check that your personal
   settings file loaded if you use one. Keep your backup until you have
   tried your usual workflows.

## Migrate the plugin manager

This config uses [abhi-k9/lazy.nvim](https://github.com/abhi-k9/lazy.nvim)
for safer Git operations, reliable shutdown and lockfile protection. Its
reviewed `main` commit is in `lazy-lock.json`. A fresh online profile
checks out that commit before loading the manager. Only a missing lockfile
falls back to `main`. Recover an unexpectedly missing lockfile first.
If you link the lockfile from another directory, check that the target
exists and is readable. A broken link stops installation so you can
repair it without losing the pin. If startup reports an invalid lockfile,
[compare it with the matching revision](update-recovery.md#verify-plugin-versions)
and restore the intended file before retrying. Deleting it loses the pin.

1. **Close all editors using the profile.** Back up your configuration and
   local plugin edits. Pull the config or unpack the new release. For an
   [offline kit](offline-install.md#update-check-or-undo), update the whole kit.
   Online, check for [changed plugin origins](update-recovery.md#verify-plugin-versions)
   before starting, especially [Neo-tree](update-recovery.md#neo-tree).
2. **Start one editor online** with Git available. A clean, detached
   `https://github.com/folke/lazy.nvim.git` checkout at `306a0552` or
   `bd97f994` is saved under `lazy-upstream-306a0552` or
   `lazy-upstream-bd97f994` in the data folder. This includes its generated
   help index. A verified download takes its place in `lazy/lazy.nvim`.
   Expect one manager in `:Lazy`. An existing maintained checkout stays in place.
3. **Restore and restart.** Run `:Lazy restore`, wait for completion and
   quit. Start Neovim again. Already loaded Lua code stays in memory until exit.
4. **Verify the installation.** Use `:lua print(vim.fn.stdpath("data") .. "/lazy/lazy.nvim")`.
   Open a fresh terminal in that folder, outside any Git hook or editor.
   The installer clears repository overrides such as `GIT_CONFIG` for its
   child processes. An inherited override can redirect your own checks.

   ```sh
   git config --get remote.origin.url
   git rev-parse HEAD
   git status --short
   ```

   Expect `https://github.com/abhi-k9/lazy.nvim.git`, the full `lazy.nvim`
   commit from the config's `lazy-lock.json` and no pending changes.
   `:lua print(debug.getinfo(require("lazy").plugin_state, "S").source)`
   should point inside this folder. `:Lazy` and `<leader>L` still open the dashboard.

### If migration stops

Read `:messages` and open `:ConfigHelp manager` even without plugins.
Use [the actual profile paths](#where-things-live). If a directory contains
brackets or a dollar sign, check [runtime path expansion](#runtime-path-expansion).

- **Unrecognized checkout.** Inspect the three Git results above, `git remote -v`
  and `git status --ignored`. Older versions, development branches, extra files,
  links and worktrees need review. Close editors and preserve the whole
  checkout outside the `lazy` directory. For a linked checkout, keep the
  target intact and use a separate profile or Git's worktree tools.
  Start online with the manager path vacant, then repeat steps 3 and 4.
  Reapply personal changes only after review. Never reset a custom remote.
- **Download failed or profile is read-only.** Keep the existing installation.
  Retry in a writable profile with Git and connectivity, or install a matching kit.
- **Interrupted migration.** Close all writers. Inspect `lazy-migration.lock`
  in the data folder, any `lazy.nvim.tmp-*` directory, the manager and
  the upstream backup. Preserve them before moving a stale guard or partial
  checkout aside. Leave a complete replacement in place. If the destination
  is empty, restart online and verify the new download. Keep any previous
  backup outside the plugin root.
- **Rollback across the migration.** With all editors closed, move the
  maintained checkout to a separate backup, [restore the earlier config and lock](#roll-back)
  and return the matching upstream backup to `lazy/lazy.nvim` before launching.
  Check the original origin and revision, then restore plugins and restart.

### Runtime path expansion

Open this section with `:ConfigHelp launcher`. If Neovim already loaded
the wrong config, close it and run the launcher from the intended checkout.

**Using a filesystem without directory links?** Spaces, Unicode, commas,
`#` and `%` work directly, as does `|` on Unix. For a standard profile
you can start `nvim` normally. If the state path contains a comma, use
the launcher to keep Neovim 0.13's default log under `stdpath("log")`.
Otherwise Neovim can write `nvim.log` into the current project. An explicit
`NVIM_LOG_FILE` takes precedence. To run a particular checkout and make sure
the launcher never creates a symlink or junction, run this from the
directory containing `init.lua` (use `py -3` on Windows).

```sh
python3 scripts/nvim-profile.py --no-links
```

Put `--no-links` first, followed by any Neovim options and files. If a
directory needs an alias, the launcher stops before starting the editor
or creating folders. It names the affected setting. For a link-free setup

1. Use a checkout folder named `nvim` or the value of `NVIM_APPNAME`.
   Changing the app name also selects different data, state and cache.
2. Use absolute config, data, state and cache paths without glob syntax
   or dollar signs, for example `work-ab` in place of `work [ab]`. Check
   the default homes too. On Windows, the default cache uses `TEMP`.
3. To change an existing location, close all editors and
   [back up the profile](maintenance.md#before-moving-files) first. The launcher never
   copies or moves a profile. Keep old links while tools still use them.

This option controls the launcher's own links. It leaves existing links
and plugin-specific installation requirements alone.

**Why some names still need a link.** Neovim 0.13 can expand a name twice.
It may expand a defined `$NAME` before reading `init.lua`. Later, native
searches such as `:runtime` can treat `work [ab]` as a pattern and find
files in `work a`. The shell's quotes cannot prevent either lookup. If the
manager detects a defined variable, it stops before cloning or migrating.

To keep those paths, run the [profile launcher](../../scripts/nvim-profile.py)
without `--no-links`. It starts the checkout containing the
script. You need Python 3.9+ and `nvim` on PATH. No packages, manual
links or changes to shell startup files are needed. Keep your usual
`NVIM_APPNAME` and data, state and cache settings. Pass filenames and
editor options after the script. The launcher supplies `-u` itself.

From the directory containing `init.lua`, run `python3 scripts/nvim-profile.py`
or `py -3 scripts/nvim-profile.py` on Windows. To keep your project as
the working directory, use the full script path. The following examples
also set a custom data home. Omit that setting for standard data locations.

In Bash or Zsh, for a config in `work [ab]/config/nvim` with plugins in
`work [ab]/data/nvim/lazy`, open the current directory with

```sh
XDG_DATA_HOME="$HOME/work [ab]/data" python3 "$HOME/work [ab]/config/nvim/scripts/nvim-profile.py" .
```

On Windows, if both `nvim` and `nvim-data` are under `C:\work [ab]`, use
a new PowerShell window and run

```powershell
$env:XDG_DATA_HOME = 'C:\work [ab]'
py -3 'C:\work [ab]\nvim\scripts\nvim-profile.py' .
```

Use single quotes around a literal `$NAME` in either shell.
To check the result, run `:lua =vim.api.nvim_get_runtime_file("lua/config/settings.lua", true)`.
Expect exactly one file. Use the same launch command on each restart.

**How it works.** Before starting Neovim the launcher gives ambiguous
profile directories stable, plain names using private symlinks on Unix
or local directory junctions on Windows. A checkout whose folder name
differs from `NVIM_APPNAME` gets a separate config home containing a
link to the checkout. Only the editor and its children see the adjusted
XDG paths. Edits, installs and updates still write to the original files.
Existing manual links and normal `nvim` launches keep working.

**Storage and recovery.** The launcher verifies each link before use.
It keeps them under `~/.nvim-profile-paths` because installed tools can
remember these names. If your home path also contains special characters,
set `NVIM_PROFILE_DIR` to a plain absolute path under an existing private
parent outside the profile trees. Use a local filesystem that supports
links. On Unix the directory must belong to you and have mode `0700`.
If the launcher reports an unexpected entry, leave it untouched and
inspect the target before proceeding. Never delete files through a link.

Use absolute XDG paths and one plain folder name for `NVIM_APPNAME`.
The launcher covers the config, data, state and cache homes. It does
not rewrite filenames, additional runtime directories or system paths.
The [offline kit](offline-install.md) checks its actual destination, so
choose a plain physical folder for a kit.

## Restore the tested plugins

For offline installs, use the [matching kit](offline-install.md#update-check-or-undo)
or [seed](offline-seed.md#keeping-a-seed-current). For an online update, use
the same terminal and profile as the installation.

- [ ] **Check old checkouts first.** If you used upstream Neo-tree,
  [move it aside](update-recovery.md#neo-tree) with all editors closed. Lazy preserves
  plugins whose origin differs from the configured fork.
- [ ] **Restore once.** If you still use `folke/lazy.nvim`, follow the
  [manager migration](#migrate-the-plugin-manager). It includes the restore
  and restart. Otherwise start `nvim` without a file, wait for missing plugins
  to install and run `:Lazy restore`. Wait for tasks to finish without errors,
  quit with `:qa` and restart.
- [ ] Run `:checkhealth config`. Check that your usual tools are available.
  Open a familiar project and try a shortcut you use, such as `<leader>ff`.
  You should see files from that project.

If Lazy cannot start, [repair its checkout](update-recovery.md#recover-an-incomplete-lazynvim-checkout).
If a plugin still behaves differently, [compare its commit](update-recovery.md#verify-plugin-versions)
with the matching entry in `lazy-lock.json`.

Startup installs missing plugins. `:Lazy restore` also aligns existing
checkouts with `lazy-lock.json` on disk. `:Lazy update` can change that file, and
`:Lazy sync` can also remove unused plugins. Neither is a routine
config update. [Changing shared plugin versions](../development/plugin-updates.md)
is a separate maintainer task.

## Update tools and parsers

These are optional online operations. Check `:checkhealth config` for
prerequisites before updating. We recommend Node.js 24 LTS with npm for
the default Node-based tools.

| Goal | In Neovim | How to check |
| --- | --- | --- |
| Install missing selected non-server tools | `:MasonToolsInstall` | The requested packages appear as installed in `:Mason`. |
| Also update eligible tools | `:MasonToolsUpdate` respects explicit pins. | Compare versions in `:Mason` with your pins. |
| Update an individual language server | In `:Mason` select its package and press `u`. Check [version pins](../configuration/tooling-configuration.md#conditions-version-pins-and-offline-installs) first. | Restart and check `:checkhealth vim.lsp` in a matching source file. |
| Refresh Mason's package catalog | `:MasonUpdate` refreshes metadata only. | Wait for the refresh to finish. Check `:MasonLog` for errors. |
| Refresh installed parsers | `:TSUpdate` with the [build prerequisites](../getting-started/setup-reference.md#for-automatic-parser-builds). Wait for completion and restart. | Open a matching file and run `:InspectTree`. Expect a syntax tree. |

See [tool selection](../configuration/tooling-configuration.md) for details.
[Removing unused packages](maintenance.md) is optional.

## Roll back

Save your work and quit all editors using the profile. Keep the **config
and its matching lockfile** together. Back up current changes first.

- **Git checkout** — In a clean checkout, run `git switch --detach PREVIOUS_SHA`,
  replacing `PREVIOUS_SHA` with the commit recorded before updating.
  Check that `git rev-parse HEAD` now prints that ID. A detached HEAD
  is expected. Return later with `git switch main` or your original branch name.
- **Plugin update only** — Recover the desired `lazy-lock.json` from a
  backup or [the committed version](update-recovery.md#pull-blocked-by-local-lockfile-changes).
- **Release ZIP** — [Restore the previous folder](release-archives.md#roll-back-a-zip).
- **Offline** — [Roll back the kit](offline-install.md#update-check-or-undo)
  or [restore the matching seed](offline-seed.md#roll-back-a-seed).

If the older revision used a different plugin origin, restore the matching
[Lazy backup](#if-migration-stops) or [Neo-tree checkout](update-recovery.md#neo-tree)
with editors closed **before** starting the older config.

For a Git or plugin rollback, follow the restored revision's plugin
instructions. Run `:Lazy restore` against its lockfile, wait for completion
and restart. Check the loaded plugins against that revision. When you
return to the newer branch, [restore its plugins](#restore-the-tested-plugins)
and check your work again.
Mason packages and parsers have their own versions. A Git rollback
does not restore deleted files or saved state.

## First launch from Git

If Git opens Neovim to edit a commit, the installer gives its own Git
commands a separate index. After committing, check `git status` and
`git diff --cached`. Only your remaining changes should appear.

If an older installation left plugin files in the project index or Git
reports missing objects, stop before staging or resetting anything. Back
up the working tree and Git directory, including any alternate index.
Compare `git ls-files` with `git ls-tree -r --name-only HEAD`. Recover
staged work from a known good index or backup before rebuilding an index.
Keep an incomplete manager directory aside until you have verified its
replacement in a fresh editor.
