# Customize this configuration

Copy [`local.lua.example`](../templates/nvim/local.lua.example) to `local.lua` beside `init.lua` and return your
settings in one Lua table. For data-only settings, copy [`local.json.example`](../templates/nvim/local.json.example) to
`local.json` and edit its JSON object. Both personal files are optional and
ignored by Git. Startup selects Lua first and tries JSON only when the Lua
file is absent. If you symlink your settings, a missing link target reports an
error. Repair the link or remove it to select JSON. An error reading or
executing the selected file is reported.
Restart Neovim after changing startup policy.

```lua
return {
  globals = { mapleader = ",", maplocalleader = ";" },
  options = { exrc = false, shiftwidth = 4, spelllang = "en_gb" },
  tools = { servers = { "lua_ls", "pyright", "ruff" } },
  editing = { trim_skip_filetypes = { "markdown", "diff", "text" } },
  plugins = {
    { "nvim-lualine/lualine.nvim", opts = { options = { globalstatus = false } } },
  },
}
```

The file is trusted executable Lua, just like `init.lua`. Keep tokens and machine
paths out of tracked files. To select a specific Lua or JSON file,
set `vim.g.config_local_file` to its filename **before** loading `init.lua`.
Set it to `false` to disable local loading. The test harness does this so a
developer's private configuration cannot change the default regression suite.
A missing file uses defaults. An unreadable file, execution error or non-table
return reports an error and discards returned settings. Executable Lua can have
side effects before failing; those are not rolled back. Prefer returned settings
over direct mutations, and review this file as code.

## Load order and override rules

1. Capture explicitly pre-set Neovim options and load the selected personal settings file.
2. Apply `globals`, then shipped options, then captured options and `options`.
3. Register core maps and autocmds using those effective settings.
4. Import shipped plugin specs, then append `plugins` as ordinary Lazy specs.
5. Configure LSP/DAP defaults, apply their overrides, and activate integrations.

An explicitly pre-set leader or option survives shipped defaults. An `options`
entry wins over a pre-set option. Prefer the returned `globals`/`options` tables
to side effects in `local.lua`; direct option assignments inside that file are
outside the capture/apply contract.

`require("config.settings").get("tools.servers", fallback)` returns the exact
configured value or the fallback when absent. `false`, an empty table, and a
function are meaningful values. Returned tables are copies. Lists replace;
they do not concatenate. Extend a list explicitly when desired. Do not assume
an incomplete dictionary is merged with a caller's fallback dictionary; the
shipped policies read individual leaf settings where that distinction matters.

Use JSON booleans such as `false` and arrays such as `[]`. Omitting a key
selects its fallback. JSON `null` is an explicit value. The following checks
run after project settings have been applied and report warnings in `:messages`.

- An invalid `editing.trim_whitespace` skips trimming for the write. An invalid
  `editing.trim_skip_filetypes` falls back to `["markdown", "diff"]`. An empty
  array clears the configurable exceptions.
- Invalid prose filetype or punctuation lists and invalid boolean flags for
  navigation, comment continuation or window equalization use their defaults.
- An invalid log rotation, fold retention or file-launch autosave threshold
  disables that condition. Use `false` to disable it intentionally.

`plugins` uses Lazy's own merging rules, independently of these setting rules.
Use plugin `opts` and `config` overrides for layout, appearance, keymaps, and
plugin-specific settings; there is no second plugin configuration framework.
To disable a plugin, use a normal spec such as
`{ "abhi-k9/todo-comments.nvim", enabled = false }`.

## Project context and trust

On Windows, Neovim 0.13 resets existing project trust decisions when upgrading
from 0.12. Review the project file again before granting trust.

The settings module never searches a project for Lua or executes project files.
Neovim's `exrc` option controls discovery of project init files such as `.nvim.lua`.
The shipped `exrc` default is false; explicitly pre-set options are preserved.
Opt in with `options.exrc=true`, then review each file before trusting it. A
trusted project file has the same access as the editor process; trust is not
a sandbox. Explicit overlays registered below do not require enabling `exrc`.

Lazy independently looks for a project plugin spec named `.lazy.lua` in the
working directory or its ancestors. It uses Neovim's secure file reader to
request trust before executing the spec. This applies even with `exrc` off.

Trusted code can register a runtime overlay explicitly:

```lua
require("config.settings").for_project("/work/project-a", {
  search = { root = "project", exclude_dirs = { ".git", "generated" } },
  editing = { trim_whitespace = false },
})
```

Overlays match the **global** working directory and its descendants, most
specific last. Dictionaries merge, lists replace, and changing global directory
stops applying overlays whose roots no longer match. Registrations remain stored
and apply again when returning to that root. This models one active project.
An `:lcd`/`:tcd` changes invocation cwd without changing project identity. It
does not activate a different project overlay. Startup settings such as leaders,
plugin specs, tool lists, theme and automatic session options need a restart.
Registering a later overlay does not undo already-installed behavior.
Scoper modes and database candidates are plugin setup settings; after changing
them at runtime, call its explicit `setup()`/`patch()` API. Its shared project
root resolver and the documented invocation-time search/debug roots remain
dynamic.

`project.root` may be a path or `function(ctx)` returning a path. The context
contains `cwd` (global directory), `filename`, and `bufnr`. Relative paths resolve
against the global directory. Paths preserve literal `$`, `%`, `#`, and POSIX
backslashes; a standalone `~` path component at the start selects the home directory.
If a configured `project.root` callback returns `nil` or `false`, the shared
project root is the global cwd. The shared resolver consults `scoper.project.root`
only when the `project.root` setting is absent. Scoper’s own root callback
receives the global cwd string.
On Windows use fully qualified drive/UNC paths. Drive-relative `C:folder` roots
are rejected; both `/folder` and `\folder` use the global cwd's drive and require an explicit
fully qualified path when that cwd is on a UNC share.

Commands choose their context at invocation through
`require("config.settings").resolve(intent)`:

| Intent | Root |
| --- | --- |
| `"cwd"` | Current window/tab directory, including `:lcd`/`:tcd` |
| `"project"` | `project.root`, then `scoper.project.root`, then global cwd |
| `"file"` | Current file's parent; unnamed/URI buffers use invocation cwd |
| `"scope"` | Loaded Scoper project root; project root before Scoper loads |
| Path or `function(ctx)` | Relative paths resolve against global cwd. A callback returning `nil` or `false` uses invocation cwd. |

This resolver does not change third-party cwd contracts automatically. See the
feature guides for supported boundaries.

Inspection can temporarily enter a different window with `nvim_win_call`.
For window-directory policy in a custom callback, use `vim.fn.getcwd(0, 0)`;
plain `getcwd()` can still report the process directory in that context.
The shared resolver handles this explicitly. `ctx.cwd` in root callbacks
continues to mean the **global** working directory, as described above.

## Feature guides and inspection

- [Tool selection, executables, LSP and offline completeness](tooling-configuration.md)
- [Scoper state, matching and persistence](../scoper/scoper-core-notes.md)
- [Scoper compilation databases and clangd modes](../scoper/scoper-integration-notes.md)
- [Search, selector, explorer and sessions](search-session-configuration.md)
- [Debug adapters, launch files and terminals](debug-terminal-configuration.md)
- [Editing, UI and retention](editing-ui-configuration.md)
- [Optional local-image previews and system-viewer fallback](image-previews.md)
- [Running the configuration tests](../development/testing.md#testing)

Inspect one effective value with
`:lua vim.print(require("config.settings").get("search.root", "cwd"))`.
`:lua vim.print(require("config.settings").info())` shows the local source path
and registered project roots, without dumping arbitrary settings or secrets.
Use `:checkhealth config` for tool readiness, `:ScoperStatus` for scope state,
and the Scoper integration guide for compilation status. `:DiagnosticDump`
still requires review before sharing: paths, messages, and log tails can contain
sensitive data.

Existing `vim.g` controls (large files, health reminders, swap/tar safeguards,
parser auto-install) remain supported; put them under `globals` in `local.lua`.
No version policy changes: use `:Lazy update`/`:Lazy restore` for plugins,
Mason's update commands for selected tools, and the explicit CI action updater
for immutable action pins.

Upstream contracts checked for this implementation:
[Neovim project trust](https://github.com/neovim/neovim/blob/v0.13.0/runtime/doc/options.txt),
[Lazy spec merging](https://lazy.folke.io/spec), and
[clangd database selection/compiler execution flags](https://github.com/llvm/llvm-project/blob/main/clang-tools-extra/clangd/tool/ClangdMain.cpp).
The feature guides link additional backend contracts and state their limits.
