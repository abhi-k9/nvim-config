# Customize this configuration

[First change](#make-your-first-change) · [Inspect a setting](#inspect-a-setting) ·
[Which value wins](#load-order-and-override-rules) · [Project overrides](#project-context-and-trust) ·
[Feature guides](#feature-guides-and-inspection)

## Make your first change

- [ ] **Find the active folder.** Run `:echo $MYVIMRC`. For a standard
  installation, expect `init.lua` directly in `:echo stdpath('config')`.
- [ ] **Choose one file** beside `init.lua`. Use [`local.json`](../templates/nvim/local.json.example)
  for data only or [`local.lua`](../templates/nvim/local.lua.example) for
  functions and plugin overrides. Both are optional and ignored by Git.
  Check for an existing file before creating another one.
- [ ] **Set an option.** For a new `local.json`, use the example below.
  For an existing file, add `shiftwidth` to its `options` table. Save
  the file and restart Neovim.

```json
{ "options": { "shiftwidth": 4 } }
```

- [ ] **Check the file loaded.** Run `:ConfigValidate`. The **Machine settings**
  line should name the file you edited and show it loaded. Check the warning
  count and `:messages` for any errors. Press `q` to return.
- [ ] **Check the effect.** Run `:verbose set shiftwidth?` in a new buffer.
  Expect `shiftwidth=4`. If a filetype or project changes the value later,
  the command shows what set it last.

Startup looks for `local.lua` first. It reads `local.json` only if the Lua
file is absent. A broken symlink or an error in `local.lua` stops that lookup.
Check `:messages`, fix the Lua file or remove it to select JSON.

In Lua, return **one table**. When combining examples, merge their keys
inside that table. This example changes the leader keys, indentation and
language server list as well as a plugin option.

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

Treat `local.lua` as trusted code. A failed load discards the returned
settings, but any code that ran before the failure can still have side effects.
Keep personal paths and credentials out of tracked files.

To choose another file, set `vim.g.config_local_file` **before** loading
`init.lua`. The extension `.json` selects JSON. A missing file leaves the
defaults in place. The test harness sets this variable to `false` to skip
personal settings. You can do the same to isolate a startup problem.

```sh
nvim --cmd "let g:config_local_file = v:false"
```

## Inspect a setting

If saving still strips spaces after you set `editing.trim_whitespce` to
`false`, restart and run `:ConfigValidate`. The report suggests
`editing.trim_whitespace`. Check the spelling in your active file, then use
this JSON and restart.

```json
{ "editing": { "trim_whitespace": false } }
```

Run `:ConfigInfo editing.trim_whitespace`. Look for `false (disabled)`,
the source that supplied it, the default `true` and the timing `write`.
Use `:ConfigInfo editing` for the section or `:ConfigInfo` for everything.
Press Tab after a space to complete keys. Search either report with `/`
and close with `q` or Escape.

Both commands inspect the **loaded** profile. They never reload personal
files, run callbacks or activate a plugin to resolve its options. Validation
checks the machine layer and each project matching the global working
directory. It also checks the merged selection for conflicting explicit
tool requirements. Warnings are advisory, including those for an overridden
setting. A bad value can still trigger its consumer's normal fallback or error.
Run `:checkhealth config` for tool availability and `:messages` for load errors.

Project numbers follow application order. In a project label, `.` means the
global working directory and `..` its parent. The closest matching root wins
for a single value. A `+` lists dictionary layers in merge order. A `via`
label identifies a fallback such as `search.root` for `search.grep_root`.
Run the report again after `:cd`. Startup and setup rows describe the inputs
for this directory. Already registered mappings and configured plugins can
still reflect the earlier directory. Use `:verbose set` to check live options.

For privacy, the reports summarize collections and hide custom paths,
commands, arbitrary strings and plugin payloads. They distinguish `false`,
`[]`, `{}` and `null`. Only likely typos are echoed among unrecognized keys.
For an anonymous unknown key, compare the indicated section with the keys
listed by `:ConfigInfo`. Free-form globals, plugin options, server settings and
custom executable names remain open to extensions.

## Load order and override rules

1. Capture explicitly pre-set Neovim options and load the selected personal settings file.
2. Apply `globals`, then shipped options, then captured options and `options`.
3. Register core maps and autocmds using those effective settings.
4. Import shipped plugin specs, then append `plugins` as ordinary Lazy specs.
5. Configure LSP/DAP defaults, apply their overrides, and activate integrations.

After applying `globals`, startup forces offline mode if the environment
contains `NVIM_OFFLINE=1`. Other values leave `globals.nvim_offline` alone.
Check `:lua print(vim.g.nvim_offline)` in the running editor. To resume
online installs, unset the variable, remove any local opt-in and restart.

Options set before startup survive the shipped defaults. A value in
`options` overrides both. Put changes in the returned `globals` or `options`
tables so the loader can apply them at the right step.

When reading a value in Lua, use
`require("config.settings").get("tools.servers", fallback)`. Only a missing
key uses the fallback. An explicit `false`, empty list or function survives.
The loader returns a copy of a table. A list replaces the entire default list,
so include every item you want to keep. To give each field in a dictionary
its own fallback, read the individual keys.

Use JSON booleans such as `false` and arrays such as `[]`. Omitting a key
selects its fallback. JSON `null` is an explicit value. The following checks
run after project settings have been applied and report warnings in `:messages`.

- An invalid `editing.trim_whitespace` skips trimming for the write. An invalid
  `editing.trim_skip_filetypes` falls back to `["markdown", "diff"]`. An empty
  array clears the configurable exceptions.
- Invalid prose filetype or punctuation lists and invalid boolean flags for
  navigation, comment continuation or window equalization use their defaults.
- An invalid [C++ indentation](editing-ui-configuration.md#indenting-long-files),
  log rotation, fold retention or file-launch autosave threshold
  disables that condition. Use `false` to disable it intentionally.

Lazy applies its own merging rules to `plugins`. Use `opts` and `config`
for layout, appearance, keymaps or other plugin options. To disable a plugin,
add a spec such as `{ "abhi-k9/todo-comments.nvim", enabled = false }` to
the `plugins` list.

## Project context and trust

On Windows, Neovim 0.13 resets existing project trust decisions when upgrading
from 0.12. Review the project file again before granting trust.

The settings loader reads only the personal file described above. Neovim
looks for `.nvim.lua`, `.nvimrc` and `.exrc` in the working directory and
its parents if you opt in with `options.exrc = true`. The default is off
unless you explicitly set it before startup. **Review each file before
trusting it.** Trusted files run with all the permissions of your editor.
Use `:trust ++remove` in the file to clear its trust decision. The project
settings below work with `exrc` off.

Lazy independently looks for a project plugin spec named `.lazy.lua` in the
working directory or its ancestors. It uses Neovim's secure file reader to
request trust before executing the spec. This applies even with `exrc` off.

### Apply settings to one project

In `local.lua`, put this call **before** the final `return`. It registers a
project overlay, a set of settings that applies while you work in that directory.

```lua
require("config.settings").for_project("/work/project-a", {
  search = { root = "project", exclude_dirs = { ".git", "generated" } },
  editing = { trim_whitespace = false },
})
```

An overlay matches when the **global** working directory is at or below its
registered root. More specific roots apply last. Dictionaries merge, lists replace, and changing global directory
stops applying overlays whose roots no longer match. Registrations remain stored
and apply again when returning to that root. Use `:cd` to switch projects.
`:lcd` and `:tcd` change the local working directory for a window or tab
while leaving the active project alone.

To check the example above after restarting, substitute your actual paths.

- [ ] In the project, run `:ConfigInfo editing.trim_whitespace`. Expect
  `false` and the matching project in the report.
- [ ] In another project outside that root, repeat the check. The first
  project should disappear from the active layers, even if the value
  happens to be the same.

Startup settings such as leaders,
plugin specs, tool lists, theme and automatic session options need a restart.
Registering a later overlay does not undo already-installed behavior.
To change Scoper modes or database candidates at runtime, use
[`setup()` or `patch()`](../scoper/scoper-core-notes.md#project-identity-and-configuration).
Search and debug commands can recalculate their roots each time they run.

### Choose a working directory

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

On Linux and macOS, a path containing `..` must traverse real directories.
If `repoAlias` points to `other/build`, then `repoAlias/../src` reaches
`other/src`. A missing `repoAlias` stops resolution. These rules apply to
paths returned by callbacks and to `for_project()` registrations too.
Paths without `..` keep their symlink spelling.

Commands that use `require("config.settings").resolve(intent)` choose their
directory when you invoke them. Here `cwd` means current working directory.

| Intent | Root |
| --- | --- |
| `"cwd"` | Current window/tab directory, including `:lcd`/`:tcd` |
| `"project"` | `project.root`, then `scoper.project.root`, then global cwd |
| `"file"` | Current file's parent; unnamed/URI buffers use invocation cwd |
| `"scope"` | Loaded Scoper project root; project root before Scoper loads |
| Path or `function(ctx)` | Relative paths resolve against global cwd. A callback returning `nil` or `false` uses invocation cwd. |

Use `:WorkspaceInfo` to compare the actual directories for the file, project,
searches and next debug launch. Direct plugin commands use their own defaults.

Inspection can temporarily enter a different window with `nvim_win_call`.
For window-directory policy in a custom callback, use `vim.fn.getcwd(0, 0)`;
plain `getcwd()` can still report the process directory in that context.
The shared resolver handles this explicitly. `ctx.cwd` in root callbacks
continues to mean the **global** working directory, as described above.

## Feature guides and inspection

- [Tool selection, executables, LSP and offline completeness](tooling-configuration.md)
- [Scoper state, matching and persistence](../scoper/scoper-core-notes.md)
- [Scoper compilation databases and clangd modes](../scoper/scoper-integration-notes.md)
- [Search, pickers and the file tree](search-session-configuration.md)
- [Automatic sessions and shared buffers](../workflows/sessions.md#control-automatic-sessions)
- [Debug adapters, launch files and terminals](debug-terminal-configuration.md)
- [Large-file swap recovery](../workflows/swap-files.md#editing-large-files)
- [Editing, UI and retention](editing-ui-configuration.md)
- [Optional local-image previews and system-viewer fallback](image-previews.md)
- [Running the configuration tests](../development/testing.md#testing)

Inspect one effective value with
`:lua vim.print(require("config.settings").get("search.root", "cwd"))`.
`:lua vim.print(require("config.settings").info())` shows the local source path
and registered project roots, without dumping arbitrary settings or secrets.
Use `:checkhealth config` for tool readiness, `:ScoperStatus` for scope state,
and the Scoper integration guide for compilation status. When asking for help,
review a [`:DiagnosticShare` summary](../workflows/troubleshooting.md#share-diagnostics)
first. Keep `:DiagnosticDump` local because paths, messages and log tails
can contain sensitive data.

Existing `vim.g` controls (large files, health reminders, swap/tar safeguards,
parser auto-install) remain supported; put them under `globals` in `local.lua`.
For [ordinary updates](../workflows/install-update-uninstall.md#update-an-installed-git-checkout),
use `:Lazy restore` after pulling the config. [Changing the tested pins](../development/plugin-updates.md)
and [updating tools and parsers](../workflows/install-update-uninstall.md#update-tools-and-parsers)
are separate tasks.

For implementation details, see the upstream references on
[Neovim project trust](https://github.com/neovim/neovim/blob/v0.13.0/runtime/doc/options.txt),
[Lazy spec merging](https://lazy.folke.io/spec), and
[clangd database selection/compiler execution flags](https://github.com/llvm/llvm-project/blob/main/clang-tools-extra/clangd/tool/ClangdMain.cpp).
