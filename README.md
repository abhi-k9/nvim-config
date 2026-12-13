# Neovim configuration

Open a project with `nvim .` to find files, search across the project, inspect
Git changes and resume your previous layout. For C and C++ projects, the
config also supports clangd, build databases and debugging with breakpoints.

[Install](#install) · [First session](#first-session) · [Guides by task](#guides-by-task) · [Changelog](CHANGES.md)

## Install

For a first online install, you need **Neovim ≥ 0.13.0**, **Git** and an
internet connection. Check `nvim --version` and `git --version` in the terminal
you plan to use. Add ripgrep (`rg`) for project text search. Compilers, language
servers and debug adapters can wait until you need them.

For a packaged install, download [nvim-config.zip](https://github.com/abhi-k9/nvim-config/releases/latest/download/nvim-config.zip)
and its [SHA-256 checksum](https://github.com/abhi-k9/nvim-config/releases/latest/download/nvim-config.zip.sha256).
[Verify and extract the archive](docs/workflows/install-update-uninstall.md#install-from-a-zip)
before starting Neovim. The archive includes the lockfile. Plugins install separately.

**Already use Neovim?** Try this [side by side with your current config](docs/workflows/install-update-uninstall.md#try-it-next-to-your-current-config)
or [back up your existing installation](docs/workflows/install-update-uninstall.md#if-the-config-folder-already-contains-files).
The clone commands below expect an empty or unused destination. For a machine
without internet, follow the [offline installation guide](docs/workflows/offline-install.md).

**Updating from bundled Scoper?** [Update the config](docs/workflows/install-update-uninstall.md#update-an-installed-git-checkout),
run `:Lazy restore` and restart. Lazy installs [scoper-lua](https://github.com/abhi-k9/scoper-lua).
Your saved scopes and build selection carry over in the same profile and project.
No standalone CLI or state migration is required.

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

## First session

1. From your project directory, run `nvim .`. Let Lazy finish installing
   plugins, then quit with `:qa` and reopen. Type commands beginning with
   `:` inside Neovim and press Enter.
2. Run `:checkhealth config` to see which tools are ready and which optional
   installs were skipped. Use `:Lazy` for plugin installation errors or
   `:MasonLog` for a language-tool installation error.
3. Press Esc to enter Normal mode. **Space** is the leader key. Press it and
   pause to see available shortcuts, or try these keys in sequence.

| I want to… | Keys or command |
| --- | --- |
| Find a file by name | `Space f f`, type part of the name, then Enter |
| Jump to a match on screen | `s`, type part of the match, then its label. Use Ctrl-s during `/` or `?` to [show labels](docs/configuration/config-reference.md#jump-labels-and-editing-keys). |
| Find text across the project | `Space f g` (requires ripgrep) |
| Find TODOs in saved files | `Space x t` for Trouble or quickfix, `Space f T` for Telescope (requires ripgrep) |
| List TODOs in an unsaved buffer | `:TodoLocList current_buffer_only=true` |
| Select an open buffer, including off-screen entries | `Space b s` or click a hidden count on the buffer line |
| Toggle the file tree | `Space e` |
| Preview earlier edits | `Space u`, browse with `j` / `k`, then `q` to leave or Enter to apply a state |
| Edit, save and quit | `i` to edit, Esc to finish, Ctrl-s to save, `:qa` to quit |
| Visit, move or share a buffer between tabs | `Space b o` opens the [tab overview](docs/configuration/editing-ui-configuration.md#tab-and-buffer-overview) |
| Search shortcuts by key or action | `Space f k` or `:ConfigHelp keymaps` |
| Read a guide or load a plugin help topic | `:ConfigHelp` or `:ConfigHelp dap-adapter` |
| Check where Find, Grep or Replace will operate | `:WorkspaceInfo` from the file you're working in |

Upgrading the [TODO search plugin](docs/workflows/install-update-uninstall.md#upgrading-todo-search)?
Save local plugin changes first, run `:Lazy restore todo-comments.nvim`, then restart.

Use `Space w S` to save your layout and `Space w f` to find a saved session.
The [maintained AutoSession fork](https://github.com/abhi-k9/auto-session)
writes the session files. This config supplies the tab, review and panel
behavior. Save edited text separately. If you close every file before
quitting, AutoSession can remove the active layout. Use `:AutoSession disable`
to keep it for next time. See [session recovery](docs/workflows/state-files.md#sessions).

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
| Change settings on this machine | [Personal and project settings](docs/configuration/customization.md) · [Search roots and sessions](docs/configuration/search-session-configuration.md) |
| Update, roll back or recover work | [Install and update guide](docs/workflows/install-update-uninstall.md) · [Recover unsaved edits](docs/workflows/swap-files.md#recover-unsaved-work) · [Troubleshooting](docs/workflows/troubleshooting.md) |
| Understand or contribute to the config | [Layout, plugins and keymaps](docs/configuration/config-reference.md) · [Integration ownership](docs/development/testing.md#integration-ownership) · [Run the checks](docs/development/testing.md#testing) · [Dependency audit](docs/development/testing.md#dependency-audit) · [Benchmarks](docs/development/testing.md#paired-editor-measurements) |

[Browse all guides](docs/README.md)
