# Neovim configuration

Use Neovim to search a project, review Git changes and resume a saved layout
on Windows, macOS or Linux. For C and C++ projects, you can also select a
compilation database for clangd and debug with breakpoints.

[Install](#install) · [First session](#first-session) · [Guides by task](#guides-by-task) · [Developer walkthrough](docs/development/contributing.md) · [Upgrade notes](CHANGES.md)

## Install

For a first online install, you need **Neovim ≥ 0.13.0**, **Git** and an
internet connection. Check `nvim --version` and `git --version` in the terminal
you plan to use. Add ripgrep (`rg`) for project text search. Compilers, language
servers and debug adapters can wait until you need them.

**Already use Neovim?** Try this [side by side with your current config](docs/workflows/install-update-uninstall.md#try-it-next-to-your-current-config)
or [back up your existing installation](docs/workflows/install-update-uninstall.md#if-the-config-folder-already-contains-files).
The clone commands below expect an empty or unused destination.

Choose one installation method.

- **Git checkout** works well if you plan to contribute or update with Git. Follow the instructions for your shell below.
- **Release archive** includes the config and lockfile. Download [nvim-config.zip](https://github.com/abhi-k9/nvim-config/releases/latest/download/nvim-config.zip) and its [SHA-256 checksum](https://github.com/abhi-k9/nvim-config/releases/latest/download/nvim-config.zip.sha256), then [verify and extract the archive](docs/workflows/install-update-uninstall.md#install-from-a-zip). Plugins install separately.
- **No internet on the destination?** [Build an offline kit](docs/workflows/offline-install.md) on a matching Windows, Linux or macOS machine. Choose Core, C++ or Full and optionally include Neovim. For an existing profile, follow the [manual seed and privacy guidance](docs/workflows/offline-install.md#manual-seed-for-an-existing-profile).

### Windows · PowerShell

If you need Neovim or Git, install the missing packages with WinGet, then open
a new terminal. These two package commands also work in Command Prompt.

```powershell
winget install --id Neovim.Neovim --exact
winget install --id Git.Git --exact
```

Clone into the default config directory. If you set `NVIM_APPNAME` or
`XDG_CONFIG_HOME`, substitute the directory shown by `:echo stdpath('config')`
in Neovim in either Windows example.

```powershell
git clone https://github.com/abhi-k9/nvim-config.git "$env:LOCALAPPDATA\nvim"
```

### Windows · Command Prompt (cmd.exe)

```cmd
git clone https://github.com/abhi-k9/nvim-config.git "%LOCALAPPDATA%\nvim"
```

### macOS and Linux · Bash or Zsh

On macOS with Homebrew, run `brew install neovim git ripgrep`. On Linux, use
your distribution’s packages (for example, `sudo apt install git ripgrep` on
Debian or Ubuntu). If its Neovim package is
older than 0.13.0, use a [Neovim release](https://github.com/neovim/neovim/releases).

```bash
git clone https://github.com/abhi-k9/nvim-config.git "${XDG_CONFIG_HOME:-$HOME/.config}/${NVIM_APPNAME:-nvim}"
```

### Linux or macOS · Fish

Ask Neovim for the config directory so the command also works with a custom
profile or XDG location.

```fish
set config_dir (nvim --headless -u NONE -i NONE +'lua io.write(vim.fn.stdpath("config"))' +qa)
and git clone https://github.com/abhi-k9/nvim-config.git "$config_dir"
```

For the default web, Python and Bash tools, use **Node.js 24 LTS** with
npm. You can start Neovim without either. See
[Node requirements by tool](docs/configuration/tooling-configuration.md#nodejs-requirements).

## First session

1. From your project directory, run `nvim .`. Let the plugin manager
   (Lazy) finish installing plugins. Type `:qa` and press Enter to quit,
   then run `nvim .` again.
2. Run `:checkhealth config`. Look for the package name in the
   [Mason section](docs/configuration/tooling-configuration.md#reading-the-mason-health-report).
   It shows missing tools, external commands and installation blockers.
   Use `:Lazy` for plugin errors or `:MasonLog` for a failed tool install.
3. Press Esc to enter Normal mode. **Space** is the default leader key.
   Press it and pause to see available shortcuts. In the guides,
   `<leader>ff` means press Space, then `f` twice.

| I want to… | Keys or command |
| --- | --- |
| Find a file by name | `Space f f`, type part of the name, then Enter |
| Jump to a match on screen | `s`, type part of the match, then its label. Use Ctrl-s during `/` or `?` to [show labels](docs/configuration/config-reference.md#jump-labels-and-editing-keys). |
| Find text across the project | `Space f g` (requires ripgrep) |
| Review diagnostics in Trouble | `Space x x` for the workspace or `Space x X` for the current buffer. Press `?` in the list for its keys. |
| Find TODOs in saved files | `Space x t` for Trouble or quickfix, `Space f T` for Telescope (requires ripgrep) |
| Search a draft for TODOs | `:TodoLocList current_buffer_only=true` or [collect results in the background](docs/configuration/config-reference.md#todo-markers) |
| Select an open buffer, including off-screen entries | `Space b s` or click a hidden count on the buffer line |
| [Save, close or reload several buffers](docs/configuration/search-session-configuration.md#context-help-and-buffer-actions) | `Space f b` for this tab or `Space f B` for all tabs. Mark rows with Tab and press F1 for actions. |
| Toggle the file tree | `Space e` |
| Preview earlier edits | `Space u`, browse with `j` / `k`, then `q` to leave or Enter to apply a state |
| Edit, save and quit | `i` to edit, Esc to finish, Ctrl-s to save, `:qa` to quit |
| Visit, move or share a buffer between tabs | `Space b o` opens the [tab overview](docs/configuration/editing-ui-configuration.md#tab-and-buffer-overview) |
| See shortcuts for the current buffer or panel | F1 opens context help. `Space ?` lists local mappings or opens Neovim help. |
| Check active shortcuts and overrides by mode | `Space f k` or `:ConfigHelp keymaps` |
| Find guide headings or recover work | `:ConfigHelp search [words]` or `:ConfigHelp recovery` |
| Read a guide or load a plugin help topic | `:ConfigHelp` or `:ConfigHelp dap-adapter` |
| Find out why formatting did or didn't run | `:FormatInfo` in the source buffer · [Formatting decisions](docs/configuration/tooling-configuration.md#inspect-formatting-for-this-file) |
| Move through a long file | Use Ctrl-d or Ctrl-u for a [centered half page](docs/configuration/editing-ui-configuration.md#scrolling), or `zt`, `zz` and `zb` to reposition the current line |
| Locate changes across a file | `Space w b` toggles the [overview scrollbar](docs/configuration/editing-ui-configuration.md#overview-scrollbar) for Git hunks, standalone edits and the latest change |
| Check where Find, Grep or Replace will operate | `:WorkspaceInfo` from the file you're working in |

**Save your work and your layout separately.** Use Ctrl-s to write the
current file, `Space w S` to save the layout and `Space w f` to find a saved
session. Closing every file before quitting can cause
[AutoSession](https://github.com/abhi-k9/auto-session) to remove the active
layout. Use `:AutoSession disable` to preserve the saved layout.
`Space w D` deletes the **directory** layout even while a named layout is
active. To delete a named layout, use `:AutoSession delete NAME`.
Use the saved spelling, including spaces. For example,
`:AutoSession restore one two` and `:AutoSession restore one%20two` request
different layouts. See [session recovery](docs/workflows/state-files.md#sessions).

Save edits before pressing `ZR`. It runs `:AutoSession restart` to reopen
the exact named or directory layout. A skipped or failed save leaves the
current editor open. For a native restart without AutoSession, use `:restart`.

## Guides by task

| Task | Where to go |
| --- | --- |
| Learn the editing, Git and debug workflows | [Everyday workflows](docs/getting-started/quick-start.md) · [Coming from Visual Studio](docs/getting-started/visual-studio-migration.md) |
| Review Git changes and resolve conflicts | [Diffview+ workflows](docs/workflows/git-review.md) · `:ConfigHelp git` |
| Select tools separately from formatter and server settings | [Tool selection](docs/configuration/tooling-configuration.md) · [Mason defaults](lua/plugins/mason.lua) · [Offline checks](docs/workflows/offline-install.md) |
| Set up a language or build parsers | [Prerequisites and platform recipes](docs/getting-started/setup-reference.md) · [Installing the tree-sitter CLI](docs/getting-started/setup-reference.md#installing-the-tree-sitter-cli) · [Language tools](docs/configuration/tooling-configuration.md) |
| Inspect scope membership, edit rules or choose a C++ build | `<leader>wp` opens `:ScoperShow` · `<leader>wi` opens `:WorkspaceInfo` |
| Limit search to part of a project | [Try a named scope](docs/getting-started/quick-start.md#scope-a-large-project) · [Share project defaults](docs/scoper/scoper-project-config.md) |
| Work in a large C++ project | [Build database selection](docs/scoper/scoper-integration-notes.md) · [Debugging and terminals](docs/configuration/debug-terminal-configuration.md) |
| Check a local setting or project override | `:ConfigValidate` finds likely mistakes. `:ConfigInfo editing.trim_whitespace` shows which setting wins. |
| Change settings on this machine | [Personal and project settings](docs/configuration/customization.md) · [Search roots and sessions](docs/configuration/search-session-configuration.md) |
| Edit a large file safely | [Choose swap recovery or use `:BigFileSwap` for one buffer](docs/workflows/swap-files.md#editing-large-files) |
| Ask for troubleshooting help | Run [`:DiagnosticShare`](docs/workflows/troubleshooting.md#share-diagnostics) and review the local summary before sending it. Use `:ConfigHelp diagnostics` for the report options. |
| Update, roll back or recover work | [Install and update guide](docs/workflows/install-update-uninstall.md) · [Recover unsaved edits](docs/workflows/swap-files.md#recover-unsaved-work) · [Troubleshooting](docs/workflows/troubleshooting.md) |
| Make a first change | [Trace a shortcut and run its test](docs/development/contributing.md) · [Layout, plugins and keymaps](docs/configuration/config-reference.md) |
| Maintain a plugin integration | [Integration ownership](docs/development/testing.md#integration-ownership) · [Dependency audit](docs/development/testing.md#dependency-audit) · [Node requirements audit](docs/development/testing.md#verify-node-requirements) · [Benchmarks](docs/development/testing.md#paired-editor-measurements) |

[Browse all guides](docs/README.md)

## Upgrading an older checkout

Save local config and plugin edits before [updating the checkout](docs/workflows/install-update-uninstall.md#update-an-installed-git-checkout).
Startup installs missing plugins. To align existing plugins with the new
lockfile, start Neovim without a file, run `:Lazy restore` and restart.

See the [upgrade notes](CHANGES.md) for tool changes and offline updates.
Lazy installs [scoper-lua](https://github.com/abhi-k9/scoper-lua). Saved scopes
and build selections carry over in the same profile and project.
