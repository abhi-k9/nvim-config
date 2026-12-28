# Using this Neovim config

[Get started](#getting-started) · [Everyday tasks](#everyday-tasks) ·
[Settings](#configuration) · [Large projects](#scoper-and-large-projects) ·
[Recovery](#installation-and-recovery) · [Cheatsheets](#reference) · [Development](#development)

In Neovim, use `:ConfigHelp` to choose a topic or `:ConfigHelp search` to
find a heading. Add words to narrow the results, for example
`:ConfigHelp search first launch`. Press Enter to read the section.
Inside a guide, `gf` follows Markdown links within `docs/`. Ctrl-o goes back,
Ctrl-i goes forward and `q` closes the focused view. Open template files,
HTML sheets and web links separately.

## Getting started

- [Install with Git](workflows/install-update-uninstall.md#clone-directly-into-neovims-config-folder), [try a separate profile](workflows/install-update-uninstall.md#try-it-next-to-your-current-config) or [install a release ZIP](workflows/release-archives.md)
- [Build an offline kit](workflows/offline-install.md) or [copy a customized profile](workflows/offline-seed.md)
- [Check your first launch](getting-started/setup-reference.md#first-launch) or [verify optional features](getting-started/setup-reference.md#optional-feature-checks)
- [First editing session](getting-started/quick-start.md#first-session) and [everyday workflows](getting-started/quick-start.md)
- [Prerequisites and platform recipes](getting-started/setup-reference.md) and [working with missing tools](getting-started/limited-environments.md)
- [Coming from Visual Studio](getting-started/visual-studio-migration.md)

## Everyday tasks

| I want to… | Try in Neovim | More detail |
| --- | --- | --- |
| Find a command or shortcut | F1 for this view, `Space f k` to search keys | [Help in pickers and panels](getting-started/context-help.md#pickers-panels-and-reports) · [Check an override](workflows/troubleshooting.md#which-mapping-is-active) |
| Find files or text | `Space f f` for files, `Space f g` to grep | [Search and resume](getting-started/quick-start.md#find-files-text-and-symbols) · [Missing files](configuration/search-session-configuration.md#roots-and-visibility) |
| Edit, replace or undo | `Space s r` for project replacements, `Space u` for undo history | [Preview edits](getting-started/quick-start.md#edit-and-review) · [Jump labels](configuration/config-reference.md#jump-labels-and-editing-keys) · [TODOs](configuration/config-reference.md#todo-markers) |
| Manage open files | `Space f b` in this tab, `Space f B` in all tabs | [Batch actions](configuration/search-session-configuration.md#context-help-and-buffer-actions) · [Move or share a buffer](configuration/editing-ui-configuration.md#tab-and-buffer-overview) |
| Review changes | `Space g d` for local changes, `Space g i` for staged changes | [History and worktrees](workflows/git-review.md#history-and-worktrees) · [Resolve conflicts](workflows/git-review.md#resolve-a-conflict-deliberately) · [Scrollbar markers](configuration/editing-ui-configuration.md#overview-scrollbar) |
| Build and debug | F9 for a breakpoint, F5 to start | [First launch](getting-started/quick-start.md#build-and-debug) · [Launch settings](configuration/debug-terminal-configuration.md#selecting-a-launch-and-choosing-program-inputoutput) · [Terminals](configuration/debug-terminal-configuration.md#find-and-manage-terminals) |
| Resume work | Save files, then `Space w S` for the layout and `Space w f` to find it | [Sessions](workflows/sessions.md) · [Restart](workflows/sessions.md#restart-in-the-same-layout) · [Recover a layout](workflows/state-files.md#sessions) |

## Configuration

Start with [one local change](configuration/customization.md#make-your-first-change).
Run `:ConfigValidate` after restarting. Use `:ConfigInfo` to see which
setting won, `:WorkspaceInfo` for paths and `:FormatInfo` for saves.

- **Settings** · [Example files](templates/nvim/) · [Load order](configuration/customization.md#load-order-and-override-rules) · [Project overrides](configuration/customization.md#project-context-and-trust)
- **Editing** · [Whitespace and comments](configuration/editing-ui-configuration.md#content-and-navigation) · [Folds](configuration/editing-ui-configuration.md#fold-persistence-and-split-sizing) · [Large files](workflows/swap-files.md#editing-large-files)
- **Appearance** · [Themes, fonts and motion](configuration/editing-ui-configuration.md#themes-fonts-and-motion) · [Scrolling](configuration/editing-ui-configuration.md#scrolling) · [Images](configuration/image-previews.md)
- **Workspace** · [Search and explorer](configuration/search-session-configuration.md) · [Directory changes](configuration/search-session-configuration.md#changing-directories-after-startup) · [Automatic sessions](workflows/sessions.md#control-automatic-sessions)
- **Tools** · [Servers and parsers](configuration/tooling-configuration.md) · [Format on save](configuration/tooling-configuration.md#opt-into-format-on-save) · [C++ templates](templates/cpp/README.md)
- **Debugging** · [Breakpoint profiles](workflows/breakpoint-persistence.md#breakpoint-profiles) · [Adapters](configuration/debug-terminal-configuration.md#debug-defaults-and-extension-points) · [Launch template](templates/dap/launch.json.example) · [Shell settings](configuration/debug-terminal-configuration.md#shell-and-lazygit-policies)

## Scoper and large projects

- [Try a named scope](getting-started/quick-start.md#scope-a-large-project) from the editor with `:ConfigHelp navigation` and `/ScoperNew`.
- [Choose include and exclude patterns](scoper/glob-cheatsheet.md) or [share defaults in `.scoper.json`](scoper/scoper-project-config.md).
- [Select a build for clangd](scoper/scoper-integration-notes.md#choose-the-source-database) or [configure the database worker](scoper/scoper-integration-notes.md#configure-the-integration).
- [Inspect a source file’s recorded compiler flags](scoper/scoper-integration-notes.md#inspect-compilation-commands) with `Space c i` or `Space c I` for another file. Compare [clangd’s effective flags](configuration/tooling-configuration.md#inspect-build-flags).
- [Find missing commands or scopes after an update](workflows/troubleshooting.md#scoper-after-an-update) or [resolve a save conflict](scoper/scoper-core-notes.md#persistence-and-conflict-recovery).

## Installation and recovery

- Update a [Git checkout](workflows/install-update-uninstall.md#update-an-installed-git-checkout), [release ZIP](workflows/release-archives.md#update-to-a-new-zip) or [offline kit](workflows/offline-install.md#update-check-or-undo)
- [Fix an update or a lockfile conflict](workflows/update-recovery.md) or [roll back](workflows/install-update-uninstall.md#roll-back)
- [Review unused plugins and tools](workflows/maintenance.md), [clear caches](workflows/maintenance.md#clear-generated-caches) or [uninstall](workflows/maintenance.md#uninstall)
- [Recover a swap file](workflows/swap-files.md) or [locate undo history, sessions and logs](workflows/state-files.md)
- [Recover saved breakpoints or resolve a conflict between editors](workflows/breakpoint-persistence.md)
- [Choose a diagnostic report and review it before sharing](workflows/troubleshooting.md#share-diagnostics)
- [Troubleshoot terminal input, caches or editor hangs](workflows/troubleshooting.md)

## Reference

- [Repository layout, plugins, keymap conventions and health checks](configuration/config-reference.md)

Open the printable sheets in a browser. Keep [layout.css](cheatsheets/layout.css)
beside them when copying them offline. Copy the whole `docs/` tree to
keep links to the Markdown guides and templates working.

- [Keymaps](cheatsheets/keymaps.html) · [Plugins](cheatsheets/plugins.html) · [Workflows](cheatsheets/workflows.html) · [Debugging](cheatsheets/debugging.html)
- [Visual Studio to Neovim](cheatsheets/vs-to-nvim.html) · [Clang tools](cheatsheets/clang-tools.html) · [Template settings](cheatsheets/clang-settings-reference.html) · [C++ diagnostics](cheatsheets/cpp-diagnostics.html)

## Development

- [Make a first change](development/contributing.md) or [find the module that owns a feature](development/architecture.md)
- [Run tests and local checks](development/testing.md) or [diagnose CI and run native smoke checks](development/ci-troubleshooting.md)
- [Add a shortcut](development/architecture.md#adding-a-discoverable-shortcut) and [update searchable help](development/architecture.md#updating-keymap-help)
- [Check plugin pins](development/plugin-updates.md#dependency-audit), [review Node requirements](development/plugin-updates.md#verify-node-requirements) or [publish a tested update](development/plugin-updates.md)
- [Verify plugin behavior](development/integration-checks.md) or [check Diffview+](development/diffview-notes.md)
- [Compare editor performance](development/performance.md) or [package a release](development/testing.md#package-a-release)
