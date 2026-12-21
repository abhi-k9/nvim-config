# Neovim configuration

Use Neovim to search a project, review Git changes and resume a saved layout
on Windows, macOS or Linux. For C and C++ projects, you can also select a
compilation database for clangd and debug with breakpoints.

[Install](#install) · [First session](#first-session) · [Update](#upgrading-an-older-checkout) · [Guides by task](#guides-by-task) · [Developer walkthrough](docs/development/contributing.md) · [Upgrade notes](CHANGES.md)

## Install

Start with **Neovim ≥ 0.13.0**, **Git** and internet access. Check
`nvim --version` and `git --version` in the terminal you use for editing.
[Install missing tools](docs/getting-started/setup-reference.md#per-platform-install-recipes)
or choose an offline kit.

| Your setup | Recommended next step |
| --- | --- |
| New to Neovim | [Install with Git](docs/workflows/install-update-uninstall.md#clone-directly-into-neovims-config-folder) for easy updates. Pick your shell on Windows, macOS or Linux. |
| Already use Neovim | [Try a separate profile](docs/workflows/install-update-uninstall.md#try-it-next-to-your-current-config) and keep your current setup. |
| Prefer a packaged release | [Verify and install the release ZIP](docs/workflows/release-archives.md). Plugins download separately. |
| No internet on the destination | [Build an offline kit](docs/workflows/offline-install.md) on a matching machine. |

Add **ripgrep** (`rg`) for project text search. We recommend **Node.js 24 LTS**
with npm for the default web, Python and Bash tools. Other
[language prerequisites](docs/getting-started/setup-reference.md#per-language-quick-guide)
can wait until you need them.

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
| Maintain or remove this setup | [Update](#upgrading-an-older-checkout) · [Housekeeping](docs/workflows/maintenance.md) · [Uninstall](docs/workflows/maintenance.md#uninstall) |
| Recover work or undo an update | [Recover unsaved edits](docs/workflows/swap-files.md#recover-unsaved-work) · [Roll back](docs/workflows/install-update-uninstall.md#roll-back) · [Troubleshooting](docs/workflows/troubleshooting.md) |
| Make a first change | [Trace a shortcut and run its test](docs/development/contributing.md) · [Layout, plugins and keymaps](docs/configuration/config-reference.md) |
| Maintain a plugin integration | [Integration ownership](docs/development/architecture.md#integration-ownership) · [Dependency audit](docs/development/plugin-updates.md#dependency-audit) · [Node requirements audit](docs/development/plugin-updates.md#verify-node-requirements) · [Benchmarks](docs/development/performance.md#paired-editor-measurements) |

[Browse all guides](docs/README.md)

## Upgrading an older checkout

Read the [upgrade notes](CHANGES.md) and save your work. For a
[Git checkout](docs/workflows/install-update-uninstall.md#update-an-installed-git-checkout),
pull the config, then run `:Lazy restore` and restart to match the tested
plugin versions. For a [release ZIP](docs/workflows/release-archives.md#update-to-a-new-zip)
or [offline kit](docs/workflows/offline-install.md#update-check-or-undo),
use the instructions for that installation method.
