# Your first change to the config

Start with a shortcut you can try, follow it to the Lua code and run one
test. The example below uses the workspace report. It shows which directories
Neovim and the search tools use, even when optional plugins are unavailable.

For personal preferences, see [local settings](../configuration/customization.md).
For changes to the shared defaults, work from the repository root. You need
Neovim 0.13.0 or newer and Git. If you already have a Neovim setup, use a
[separate profile](../workflows/install-update-uninstall.md#try-it-next-to-your-current-config)
to try the config interactively.

## Follow a shortcut from keypress to output

Open a file in this checkout with the config active. Press Esc, then
`Space w i`, or run `:WorkspaceInfo`. Compare **Window cwd** and **Global cwd**.
Here, `cwd` means current working directory. Press `q` to close the report.

1. [ ] **Find the mapping.** Run `:verbose nmap <leader>wi` in Neovim or
   `git grep -n WorkspaceInfo -- lua` in a terminal.
   [keymaps.lua](../../lua/config/keymaps.lua) binds the keys to a command.
2. [ ] **Find the command.** [commands.lua](../../lua/config/commands.lua)
   registers `:WorkspaceInfo`. Running it calls `require("config.workspace").show()`.
   Neovim resolves that module name to [lua/config/workspace.lua](../../lua/config/workspace.lua).
3. [ ] **Choose where to edit.** In that file, `snapshot()` collects data from
   the original window. `lines()` turns the data into text. `show()` opens
   the [read-only viewer](../../lua/config/readonly.lua) and binds refresh
   to the same source window. To change a label, start in `lines()`.
   To investigate a wrong directory, start in `snapshot()`.
4. [ ] **Check the result.** The [workspace tests](../../tests/workspace_info_spec.lua)
   use `:lcd` to give one window its own directory. The window directory
   should change while the global directory and default project root stay
   the same. This distinction matters when you search from another split.

## Run just that test

Start with the small fixture below. It uses a temporary project and runs
without downloading plugins. It should print `Portable source-window context fixture passed`.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/fixtures/window_context.lua
```

For the full config's workspace tests, run the following command from the
same directory. It works in PowerShell, Command Prompt and Unix shells.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/workspace_info_spec.lua
```

Look for successful cases and zero failures and errors in the test
summary. If the runner stops before listing cases, check the setup
error first. A missing dependency can prevent the test from starting.

Save your files before running the test. [The runner](../../tests/run.lua)
copies the config from disk into a temporary directory, including your
uncommitted changes. It ignores personal settings. The first run needs
network access to install pinned plugins into a separate test cache. If the
runner reports stale checkouts, follow the [test cache instructions](testing.md#verify-test-dependencies-after-a-fork-update).

## Understand startup

[init.lua](../../init.lua) lists the startup steps in execution order.
The order explains why moving a `require` can change when a plugin loads.

| Stage | What to look for |
| --- | --- |
| Profile selection | The [optional launcher](../workflows/install-update-uninstall.md#runtime-path-expansion) prepares names before Neovim opens `init.lua`. [runtime_path.lua](../../lua/config/runtime_path.lua) quotes each directory for the first Lua import. |
| Settings and options | [settings.lua](../../lua/config/settings.lua) captures options set before startup and reads the local config. [options.lua](../../lua/config/options.lua) sets defaults, including the leader key. Startup reapplies earlier options and then the local `options` table. |
| Core editor behavior | [Keymaps](../../lua/config/keymaps.lua), [event handlers](../../lua/config/autocmds/init.lua) and [commands](../../lua/config/commands.lua) register before the plugin manager starts. Keep optional plugin imports inside callbacks when possible. |
| Plugin setup | [lazy.lua](../../lua/config/lazy.lua) checks the manager, then imports [plugin specs](../../lua/plugins/) and applies local overrides. Follow the [installation and migration paths](architecture.md#plugin-manager-boundaries) when debugging startup. |
| After startup | [health_reminder.lua](../../lua/config/health_reminder.lua) schedules reminders for interactive sessions. Run `:checkhealth config` to inspect the current setup. |

## Pick checks for your change

| Change | What to check |
| --- | --- |
| Lua code or comments | Run `make check` for Luacheck and StyLua. Use the [direct commands](testing.md#run-without-make) if you don't have Make. |
| Shortcut | Look in both [global mappings](../../lua/config/keymaps.lua) and the relevant [plugin spec](../../lua/plugins/). Update the [keymap guide](../cheatsheets/keymaps.html), then regenerate its search index with `python3 scripts/keymap-index.py`. |
| Guide or help topic | Run `make check-docs`. For a topic listed in [guides.lua](../../lua/config/guides.lua), check the exact heading and run the [focused guide tests](integration-checks.md#verify-guides-and-shortcuts). |
| Plugin or fork | Check the repository in the spec and the revision in [lazy-lock.json](../../lazy-lock.json). Run `python3 scripts/audit-dependencies.py offline --resolve scope.nvim` with the plugin's lockfile name. See the [dependency audit](plugin-updates.md#dependency-audit). |

### Check a guide change

- [ ] Follow the steps in a disposable profile. Each step should name
  something the reader can observe, such as a path, a message or a
  changed file. Give a safe stopping point before replacing data.
- [ ] Run `make check-docs`. Expect `docs in sync` and passing guard
  tests. Check any skipped comparisons that affect your change.
- [ ] Open a changed topic with `:ConfigHelp` or find its heading with
  `:ConfigHelp search`. Follow local links with `gf` and return with
  Ctrl-o. Check that the reader lands on the intended headings.

For a different feature, use the [integration table](architecture.md#integration-ownership)
to find the relevant module and the [testing guide](testing.md#testing) to
choose a wider check.
