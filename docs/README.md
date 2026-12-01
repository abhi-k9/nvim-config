# Using this Neovim config

Start with [installation](workflows/install-update-uninstall.md), then try the
[first session](quick-start.md#first-session). Inside Neovim, press Space and
wait to see available shortcuts. Use `:ConfigHelp` to read a guide in the editor.

| I want to… | Guide |
| --- | --- |
| Open files, edit, build and debug | [Everyday workflows](quick-start.md) |
| Find the equivalent of a Visual Studio feature | [Visual Studio migration](visual-studio-migration.md) |
| Look up a shortcut or discover what a panel can do | [Keymap sheet](cheatsheets/keymaps.html) · [Help inside a feature](context-help.md) |
| Change defaults on this machine | [Customization and example settings](customization.md) |
| Change project, search ignored files or restore a session | [Search, directory roots and sessions](search-session-configuration.md) |
| Limit search or clangd to part of a project | [Scoper project setup](scoper-project-config.md) · [Glob patterns](glob-cheatsheet.md) · [Build database selection](scoper-integration-notes.md) |
| Set up a debugger or choose a terminal shell | [Debugging and terminals](debug-terminal-configuration.md) |
| Configure language tools or format on save | [Tooling](tooling-configuration.md) · [C++ project templates](templates/cpp/README.md) |
| Change fonts, themes, folds or image previews | [Editing and appearance](editing-ui-configuration.md) · [Image previews](image-previews.md) |

## Installation and recovery

- [Update plugins, resolve a lockfile conflict, roll back or uninstall](workflows/install-update-uninstall.md)
- [Run with missing development tools](limited-environments.md) or [prepare an offline installation](workflows/offline-install.md)
- [Recover a swap file](workflows/swap-files.md) or [locate undo history, sessions and logs](workflows/state-files.md)
- [Recover saved breakpoints or resolve a conflict between editors](breakpoint-persistence.md)

## Reference

- [Prerequisites, platform recipes and first-time setup checklist](setup-reference.md)
- [Repository layout, plugins, keymaps and health checks](config-reference.md)
- [Terminal input, caches and troubleshooting hangs](troubleshooting.md)
- [Running tests and contributing changes](testing.md)
