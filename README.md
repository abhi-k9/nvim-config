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
| Profile folder contains brackets or a literal `$NAME` | [Start with the profile launcher](docs/workflows/install-update-uninstall.md#runtime-path-expansion) to avoid loading files from a matching folder. |
| Prefer a packaged release | [Verify and install the release ZIP](docs/workflows/release-archives.md). Plugins download separately. |
| No internet on the destination | [Build an offline kit](docs/workflows/offline-install.md) on a matching machine. |

Add **ripgrep** (`rg`) for project text search. We recommend **Node.js 24 LTS**
with npm for the default web, Python and Bash tools. Other
[language prerequisites](docs/getting-started/setup-reference.md#per-language-quick-guide)
can wait until you need them.

## First session

Use the [offline launcher](docs/workflows/offline-install.md#2-install-on-the-offline-machine)
for a kit. For an online install, start `nvim` and
[check which config loaded](docs/getting-started/setup-reference.md#first-launch)
before opening your project.

- [ ] **Wait for installs.** Check `:Lazy` for failed tasks. Once installs
  finish, quit with `:qa` and reopen with `nvim .` in your project
  (use the same launcher or profile). Expect no plugin errors.
- [ ] **Check your setup.** Run `:checkhealth config`. Look for any blockers
  affecting [tools you use](docs/configuration/tooling-configuration.md#reading-the-mason-health-report).
  Optional tools can wait. Use `:MasonLog` for a failed package install.
- [ ] **Try a shortcut.** In an editing window press Esc, then Space and
  pause. The shortcut menu should appear. Space is the default leader,
  so `<leader>ff` means Space, then `f` twice.

| First actions | Keys or command |
| --- | --- |
| Find a file or search project text | `Space f f` or `Space f g` (text search needs ripgrep) |
| Toggle the file tree or switch buffers | `Space e` or `Space f b` |
| Edit, save and quit | `i` to edit, Esc to finish, Ctrl-s to save, `:confirm qall` to review unsaved changes before quitting |
| See diagnostics for this file or the workspace | `Space x X` or `Space x x`. Press `?` inside the list. |
| Check recorded compiler flags | `Space c i` for this file, `Space c I` for another, or right-click the build label · [Read the saved command](docs/scoper/scoper-integration-notes.md#inspect-compilation-commands) · [Check what clangd used](docs/configuration/tooling-configuration.md#inspect-build-flags) |
| Switch header/source or inspect a symbol with clangd | `Space c h` or `Space l S` |
| Filter diagnostics or reopen quickfix history | `Space x f` or `Space x h` |
| Manage [breakpoint profiles](docs/workflows/breakpoint-persistence.md#breakpoint-profiles) | `Space d s` to choose a profile, `Space d q` to list its breakpoints, `:ConfigHelp profiles` for a walkthrough |
| Get help | F1 for the focused panel, `Space f k` to search shortcuts or `:ConfigHelp` to read a guide |

**Save edits before saving a layout.** `Space w S` saves the layout and
`Space w f` finds saved sessions. Closing every file before quitting can
remove the active layout. Use `:AutoSession disable` to keep it. See
[named sessions, restarts and recovery](docs/workflows/sessions.md).

## Guides by task

| I want to… | Start here |
| --- | --- |
| Learn the editor | [Everyday workflows](docs/getting-started/quick-start.md) · [Coming from Visual Studio](docs/getting-started/visual-studio-migration.md) · [Printable cheatsheets](docs/README.md#reference) |
| Work on a project | [Search and replace](docs/getting-started/quick-start.md#find-files-text-and-symbols) · [Git reviews and conflicts](docs/workflows/git-review.md) · [Debugging](docs/getting-started/quick-start.md#build-and-debug) |
| Set up a language | [Tool selection](docs/configuration/tooling-configuration.md) · [External Clang files](docs/configuration/tooling-configuration.md#external-clang-files-per-project) · [C++ builds and project scopes](docs/README.md#scoper-and-large-projects) |
| Customize the editor | [Personal and project settings](docs/configuration/customization.md) · [Feature guides](docs/README.md#configuration) |
| Find out why something happened | `:WorkspaceInfo` for project paths, `:FormatInfo` for saves or `:ConfigValidate` for settings. [Troubleshooting](docs/workflows/troubleshooting.md) |
| Share a troubleshooting summary | Run [`:DiagnosticShare`](docs/workflows/troubleshooting.md#share-diagnostics) and review the file before sending it. Keep detailed dumps local. |
| Recover or maintain this installation | [Unsaved edits](docs/workflows/swap-files.md#recover-unsaved-work) · [Housekeeping](docs/workflows/maintenance.md) · [Uninstall](docs/workflows/maintenance.md#uninstall) |
| Make a change to this repository | [First contribution](docs/development/contributing.md) · [Development guides](docs/README.md#development) |

[Browse all guides](docs/README.md) or try `:ConfigHelp search mapping active`
in Neovim. Press Enter on **Which mapping is active?** to check a shortcut
in your own setup. Press `q` to close the guide.

## Upgrading an older checkout

Read the [upgrade notes](CHANGES.md) and save your work. For a
[Git checkout](docs/workflows/install-update-uninstall.md#update-an-installed-git-checkout),
pull the config and [restore the tested plugins](docs/workflows/install-update-uninstall.md#restore-the-tested-plugins).
That checklist covers upstream Neo-tree and Lazy checkouts before
`:Lazy restore` and restart.
If you manage parsers manually, run `:TSUpdate` and check
`:checkhealth nvim-treesitter`. For a [release ZIP](docs/workflows/release-archives.md#update-to-a-new-zip)
or [offline kit](docs/workflows/offline-install.md#update-check-or-undo),
use the instructions for that installation method.
