# Using this Neovim config

For a new install, [choose an installation method](workflows/install-update-uninstall.md).
Once Neovim opens, press Space and pause to see shortcuts. Use `:ConfigHelp` to
read guides in the editor. If you're here to change the config, start with
the [developer walkthrough](development/contributing.md).

## Getting started

- [Install with Git](workflows/install-update-uninstall.md#clone-directly-into-neovims-config-folder), [try a separate profile](workflows/install-update-uninstall.md#try-it-next-to-your-current-config) or [install a release ZIP](workflows/release-archives.md)
- [Build an offline kit](workflows/offline-install.md) or [copy a customized profile](workflows/offline-seed.md)
- [First editing session](getting-started/quick-start.md#first-session) and [everyday workflows](getting-started/quick-start.md)
- [Prerequisites and platform recipes](getting-started/setup-reference.md) and [working with missing tools](getting-started/limited-environments.md)
- [Git reviews, worktrees and merge conflicts](workflows/git-review.md)
- [Coming from Visual Studio](getting-started/visual-studio-migration.md)
- [Finding help inside a picker, panel or terminal](getting-started/context-help.md)

## Configuration

| I want to… | Guide |
| --- | --- |
| Set personal defaults or configure a project | [Customization](configuration/customization.md) · [Example settings](templates/nvim/) |
| Change search roots, explorer settings or session behavior | [Search and file tree](configuration/search-session-configuration.md) · [Sessions](workflows/sessions.md) |
| Set up a debugger or choose a terminal shell | [Debugging and terminals](configuration/debug-terminal-configuration.md) · [Launch template](templates/dap/launch.json.example) |
| Configure language tools or format on save | [Tooling](configuration/tooling-configuration.md) · [C++ project templates](templates/cpp/README.md) |
| Change fonts, themes, folds or image previews | [Editing and appearance](configuration/editing-ui-configuration.md) · [Image previews](configuration/image-previews.md) |

## Scoper and large projects

- [Try a named scope](getting-started/quick-start.md#scope-a-large-project) from the editor with `:ConfigHelp navigation` and `/ScoperNew`.
- [Choose include and exclude patterns](scoper/glob-cheatsheet.md) or [share defaults in `.scoper.json`](scoper/scoper-project-config.md).
- [Select a build for clangd](scoper/scoper-integration-notes.md#choose-the-source-database) or [configure the database worker](scoper/scoper-integration-notes.md#configure-the-integration).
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
beside them when copying them offline.

- [Keymaps](cheatsheets/keymaps.html) · [Plugins](cheatsheets/plugins.html) · [Workflows](cheatsheets/workflows.html) · [Debugging](cheatsheets/debugging.html)
- [Visual Studio to Neovim](cheatsheets/vs-to-nvim.html) · [Clang tools](cheatsheets/clang-tools.html) · [Template settings](cheatsheets/clang-settings-reference.html) · [C++ diagnostics](cheatsheets/cpp-diagnostics.html)

## Development

- [Find the code behind a feature, fork integration or shortcut](development/architecture.md#finding-the-code-behind-a-feature)
- [Run tests, lint and formatting checks](development/testing.md#testing)
- [Check plugin sources and pinned revisions](development/plugin-updates.md#dependency-audit) or [share a tested plugin update](development/plugin-updates.md)
- [Reproduce Diffview+ integration issues](development/diffview-notes.md)
- [Diagnose a CI failure or run native smoke checks](development/ci-troubleshooting.md)
