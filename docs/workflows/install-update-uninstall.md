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

Check the [profile paths](#where-things-live) before installing. A new
name gives you separate config, data, state and cache folders. Explicit
overrides such as `SCOPER_STATE_DIR` can still share files.

With [Neovim and Git installed](../getting-started/setup-reference.md#required),
run `nvim --headless -u NONE -i NONE -c "echo stdpath('config')" -c qa`.
Confirm it points to the new name. Choose **one** command below for the
default XDG locations. For a custom location, use the full printed path
as the destination. For a ZIP, [install the staged folder there](release-archives.md#install-from-a-zip)
instead.

| Shell | Clone into the trial profile |
| --- | --- |
| Bash, Zsh or Fish | `git clone https://github.com/abhi-k9/nvim-config.git "$HOME/.config/$NVIM_APPNAME"` |
| Windows PowerShell | `git clone https://github.com/abhi-k9/nvim-config.git "$env:LOCALAPPDATA\$env:NVIM_APPNAME"` |
| Command Prompt | `git clone https://github.com/abhi-k9/nvim-config.git "%LOCALAPPDATA%\%NVIM_APPNAME%"` |

After cloning, run `nvim` and follow the [first launch checklist](../getting-started/setup-reference.md#first-time-setup-checklist).
Repeat just the profile selection line in a new terminal to use the trial
again. Close that terminal to return to your normal setup. To keep the choice, add the line
to your shell startup file or set the user environment variable on Windows.

## Clone directly into Neovim's config folder

1. Check `nvim --version` (0.13.0 or newer) and `git --version`.
   [Install prerequisites](../getting-started/setup-reference.md#per-platform-install-recipes)
   if needed. An online install downloads plugins on first launch.
2. Find the destination with this command in **any** of the shells above.
   It works even if your existing config fails to load.

   ```sh
   nvim --headless -u NONE -i NONE -c "echo stdpath('config')" -c qa
   ```

3. If the folder contains anything, [stop and back it up](#if-the-config-folder-already-contains-files).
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

4. Check that `init.lua`, `lua/` and `lazy-lock.json` sit directly inside
   the printed folder. From your project, run `nvim .`. Wait for installs
   and builds to finish, quit with `:qa` and reopen. Run `:checkhealth config`.
   Then [try editing a file](../getting-started/quick-start.md#first-session)
   or [check parsers and language tools](../getting-started/setup-reference.md#first-time-setup-checklist).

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

1. Read the [upgrade notes](../../CHANGES.md). Save your work and close every
   Neovim using this profile. Keep a [backup](maintenance.md#before-moving-files)
   of personal settings, saved state and any edits inside plugin checkouts.
2. Open a terminal **in the config folder**, beside `init.lua`. Use
   the [actual path](#where-things-live) if it differs from these defaults.

   | Shell | Go to the default checkout |
   | --- | --- |
   | Bash, Zsh or Fish | `cd "$HOME/.config/nvim"` |
   | Windows PowerShell | `Set-Location -LiteralPath "$env:LOCALAPPDATA\nvim"` |
   | Command Prompt | `cd /d "%LOCALAPPDATA%\nvim"` |

   Check that the remote and branch are the ones you intend to follow.
   Save any local edits. Record the final command's output as a
   rollback point.

   ```sh
   git remote get-url origin
   git status
   git rev-parse HEAD
   ```

3. On your usual tracking branch with a clean checkout, run `git pull --ff-only`.
   If Git stops, [resolve the problem](update-recovery.md) before opening Neovim.
4. [Restore the tested plugins](#restore-the-tested-plugins). Keep your
   backup until you have tried your normal projects.

## Restore the tested plugins

For an **online** update, start `nvim` without a file. Wait for any
missing plugins to install, run `:Lazy restore` and wait for completion.
Quit and restart. Run `:checkhealth config` and check `:Lazy` for errors.
For offline installs, use the [matching kit](offline-install.md#update-check-or-undo)
or [seed](offline-seed.md#keeping-a-seed-current).

Startup installs missing plugins. `:Lazy restore` also aligns existing
checkouts with `lazy-lock.json` on disk. `:Lazy update` can change that file, and
`:Lazy sync` can also remove unused plugins. Neither is a routine
config update. [Changing shared plugin versions](../development/plugin-updates.md)
is a separate maintainer task.

## Update tools and parsers

These are optional online operations. Check `:checkhealth config` for
prerequisites before updating. We recommend Node.js 24 LTS with npm for
the default Node-based tools.

| Goal | In Neovim |
| --- | --- |
| Install missing selected non-server tools | `:MasonToolsInstall` |
| Also update eligible tools | `:MasonToolsUpdate` respects explicit pins. |
| Update an individual language server | In `:Mason` select its package and press `u`. Check [version pins](../configuration/tooling-configuration.md#conditions-version-pins-and-offline-installs) first. |
| Refresh Mason's package catalog | `:MasonUpdate` refreshes metadata only. |
| Refresh installed parsers | `:TSUpdate` with the [build prerequisites](../getting-started/setup-reference.md#for-automatic-parser-builds). Wait for completion and restart. |

See [tool selection](../configuration/tooling-configuration.md) for details.
[Removing unused packages](maintenance.md) is optional.

## Roll back

Save your work and quit all editors using the profile. Keep the **config
and its matching lockfile** together. Back up current changes first.

- **Git checkout** — In a clean checkout, run `git switch --detach PREVIOUS_SHA`,
  replacing `PREVIOUS_SHA` with the commit recorded before updating.
  Return later with `git switch main` or your original branch name.
- **Plugin update only** — Recover the desired `lazy-lock.json` from a
  backup or [the committed version](update-recovery.md#pull-blocked-by-local-lockfile-changes).
- **Release ZIP** — [Restore the previous folder](release-archives.md#roll-back-a-zip).
- **Offline** — [Roll back the kit](offline-install.md#update-check-or-undo)
  or [restore the matching seed](offline-seed.md#roll-back-a-seed).

After a Git or plugin rollback, [restore plugins](#restore-the-tested-plugins)
and verify your work. Repeat after returning to the newer branch.
Mason packages and parsers have their own versions. A Git rollback
does not restore deleted files or saved state.
