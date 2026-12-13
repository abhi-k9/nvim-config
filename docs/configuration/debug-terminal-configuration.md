# Debugger and terminal customization

Put machine preferences in the optional, untracked `local.lua` at the config
root. It returns a table. Normal Lazy plugin overrides remain available for
layouts, key mappings and plugin options; these policies cover behavior that
needs coordination before an adapter or terminal starts.

```lua
return {
  debug = {
    root = "project",
    launch_file = ".vscode/launch.json",
    pause_pick_thread = true,
    auto_open_ui = false,
    codelldb_terminal = "integrated",
    codelldb_init_commands = {},
    python = function(root)
      return vim.fs.joinpath(root, ".venv", "bin", "python")
    end,
  },
  terminal = {
    lazygit_per_project = true,
  },
}
```

On Windows the example interpreter would normally be
`vim.fs.joinpath(root, ".venv", "Scripts", "python.exe")`. An explicit path is
used as given; this resolver does not install an interpreter or activate a shell.

## Finding debugger and terminal help

In a debugger pane, use F1 or `<leader>?` in Normal mode for the focused
element's local mappings; Space-d discovers the global debugger commands.
DAP UI has no native help-page action, and its available actions vary by element.
The REPL has a separate native command list: type `.help` at its prompt.

`<leader>dx` lists breakpoints in Trouble when its command is available. If
Trouble is disabled or the command fails, it opens Neovim's native quickfix
list instead; a failed command also reports its error. Enter jumps to a listed
breakpoint. Close Trouble with `q`, or native quickfix with `:cclose`. An empty
breakpoint list gives an informational message without opening another pane.
This uses [nvim-dap's existing quickfix export](https://github.com/mfussenegger/nvim-dap/blob/844fb68fb8716fb85e68e133668f4f195ac7aa5f/lua/dap.lua#L987);
it does not change breakpoint persistence or require a debug session.

Inside a terminal, use the running program's help. Esc-Esc enters terminal
Normal mode, where F1 lists local mappings; lazygit has its own `?` keybinding
menu. No global terminal-input help binding intercepts program input. See the
[context-help guide](../getting-started/context-help.md) for the other native references.

## Debug defaults and extension points

| Setting | Shipped behavior |
| --- | --- |
| `debug.root` | `"cwd"`: current window/tab/global cwd at invocation. Also accepts `"project"`, `"scope"`, `"file"`, an explicit path or the shared root callback. |
| `debug.launch_file` | `".vscode/launch.json"`, relative to the resolved debug root. Absolute/home-relative paths are accepted; environment variables stay literal. A function receives `(root, bufnr)` and returns a path or `false`; `false` disables launch-file discovery. |
| `debug.pause_pick_thread` | `false`, unless `vim.g.dap_pause_pick_thread` is already set. Press `<leader>dT` in Normal mode to toggle the live preference. |
| `debug.fallbacks` | `true`: add C/C++/Rust, Python and shell examples without replacing existing user configurations. `false` removes only this module's generated examples. |
| `debug.adapters` | Native nvim-dap adapter definitions/functions keyed by type. Existing adapters survive unless explicitly overridden. A `false` entry disables that adapter and omits its generated fallbacks. |
| `debug.configurations` | Exact per-filetype configuration lists, applied after defaults. An empty list or `false` disables that filetype's configurations. |
| `debug.mimode` | `"lldb"` on macOS, `"gdb"` elsewhere, for cppdbg fallback configurations. |
| `debug.codelldb_terminal` | `"console"`, for the codelldb launch fallback. |
| `debug.codelldb_init_commands` | `{ "settings set target.preload-symbols false" }`, for the generated launch fallback only. Replace with an empty list to omit this tuning; project `launch.json` entries supply their own `initCommands`. |
| `debug.python` | Interpreter path or function `(root) -> path` for the Python fallback's **debuggee**. Otherwise prefer the activated virtualenv/Conda environment, then project `.venv`/`venv`, then PATH. |
| `debug.mason_root` | Use Mason's final configured installation root, falling back to the normal data directory. |
| `debug.configure` | Optional final callback `(dap)` after adapters and configurations have been applied, before a debug command starts. |
| `debug.auto_open_ui` | `true`. Setting it to `false` suppresses automatic opening; manual UI commands still work. |
| `debug.auto_close_ui` | `true`, unless `vim.g.dap_autoclose_ui` was already set. Closing still respects other live debug sessions. |

A failed launch or attach leaves your current panels alone. After the last
session exits, you can reopen the panels with `<leader>du` to inspect output.
Later disconnect notifications from that session leave them open. Terminate also
works with the panel plugin disabled. If opening the panels fails, the launch
response still reaches nvim-dap. Use `:messages` for the panel error.

Saving a layout while debugging temporarily closes visible panels. If you
switch debug sessions or a resize replaces the layouts during that save,
the config leaves the new panels alone. Use `<leader>du` to toggle them.
See [session behavior](search-session-configuration.md#sessions-and-global-buffers).

Pre-set pause/auto-close globals win so existing configuration keeps working.
Set the corresponding settings before DAP loads. Changing the global later also
changes the live toggle. Repeated `require("config.dap").setup()` preserves user
adapters/configurations and avoids stacking pause wrappers or generated fallbacks.
An explicit per-filetype configuration list replaces the entire list, including
generated defaults. Callbacks may run again on repeated setup and should be
idempotent.

To use an adapter outside Mason, supply its native definition. Commands are
executable paths and arguments remain separate list elements:

```lua
return {
  debug = {
    adapters = {
      codelldb = {
        type = "server",
        port = "${port}",
        executable = {
          command = "/opt/debug tools/codelldb",
          args = { "--port", "${port}" },
        },
      },
    },
  },
}
```

Changing `debug.python` changes the program's interpreter, not debugpy's adapter
runtime. Override `debug.adapters.python` to select a different adapter runtime.
Without that override, the debuggee interpreter is chosen from the activated
environment, project `.venv`/`venv`, then PATH (`python`, `python3` on Windows;
`python3`, `python` elsewhere). PATH selection returns a resolved executable path.
Windows Store aliases get a cached, 1.5-second `--version` probe so working
Store installations are accepted and uninstalled shortcuts are skipped. If no
usable candidate remains, the launch asks you to install Python or set
`debug.python`. Explicit paths/resolvers are honored without probing them.
The shipped adapter keeps Python socket attach separate from launch, PID attach
and reverse-listen transports. Windows defaults still spawn native adapter images
and argv directly rather than passing Mason's `.cmd` shims to libuv.

The actual nvim-dap launch provider and `:DapLoadLaunchJSON` use the same root
and source. The command validates/previews; it does not append duplicate entries.
Custom roots bind `${workspaceFolder}` and `${workspaceFolderBasename}` to that
root, including configurations with VS Code input prompts. Other variables and
inputs remain nvim-dap's responsibility. The wrapper resolves effective root/source
settings on every invocation, including trusted project overlays registered after
DAP loads. With no override it delegates to the previous provider, preserving
nvim-dap's normal cwd discovery. Leaving a project restores that behavior without
running setup again. If user code replaces the provider after this module installs
it, repeated setup preserves that later provider; its owner then controls launch
discovery.

Persistent breakpoints use their plugin's cwd contract. A debug-root override
does not relocate breakpoint persistence or third-party session files. Launch
files and Lua callbacks are executable/debugging inputs: use trusted project
files and review adapter commands before launching them.

## Selecting a launch and choosing program input/output

F5 / `<leader>dc` delegates to native Continue when sessions exist. Otherwise it
opens a chooser over nvim-dap's documented `dap.providers.configs`, showing each
configuration's name, adapter/request, program, cwd and adapter command status.
See `:ConfigHelp dap-providers` and `:ConfigHelp dap-adapter` for the native extension points.
Even a single configuration is offered for confirmation. `<leader>da` /
`:DapLaunch` explicitly opens this chooser, including during a live session.
Canceling it starts nothing. Starting a new launch or continuing a session
supersedes earlier launch requests, including providers still looking up
configurations. Each chooser accepts one answer. After cancellation or a failed
selection, reopen the chooser to retry. Changing the source buffer, its filename or effective debug filetype, or the working
directory while discovery or selection is pending cancels that attempt. Retry from
the intended code window.
Accepting a choice returns to that source window before checking a relative
adapter command or invoking native DAP. A picker with its own local cwd therefore
cannot redirect executable lookup. Entering the source window is checked again
in case an autocommand changed its context.

`<leader>dI` / `:DapLaunchInfo` opens full details if long picker labels are
clipped. `/` searches and `q` / Esc closes only the report. Providers are read,
but configuration/field functions, adapter factories, input prompts and variable
expansion are left to native DAP at launch. Literal placeholders remain visible;
computed fields are marked. Inspection does not execute launch-field callbacks,
probe remote adapters or start programs. Custom providers themselves may perform
work, as they do for native configuration discovery.

**Command found** means only that a statically declared adapter command is
executable. It does not establish debugger/runtime compatibility, target existence,
symbols or successful connection. Computed adapter types, dynamic commands/registrations and remote
adapters remain delegated to DAP. Custom adapter cwd/environment overrides are
marked **custom launch context** and left to DAP/libuv; Neovim's own PATH cannot
verify those lookups. Callable configurations can resolve their adapter at launch.
Missing ordinary static commands/adapters stop that
choice with a health/setup hint; adapter availability is rechecked on selection.
Missing plugins, incomplete provider APIs and failed selectors give recovery
messages. A failed selector never auto-launches; `:DapLaunchInfo` still provides
inspection without a picker. These changes are local configuration wrappers;
the original plugin, configuration tables and lockfile remain unchanged.

`:DapEditLaunch` opens the configured launch file in a split without writing it
or creating directories. Save deliberately when ready; `debug.launch_file = false`
is respected. `<leader>dL` / `:DapLoadLaunchJSON` validates/previews that file.
Configured paths are opened literally, including `%`, `#`, `$` and spaces;
the edit command does not expand them as Ex filename expressions.
Use `:DapShowLog` for adapter/runtime errors and `:ConfigHelp debugging` for this
guide. `<leader>wi` / `:WorkspaceInfo` compares the next launch root/file against
the active session and the editor's other directory scopes.

`<leader>dl` (Run Last) and `<leader>dR` (Restart) reuse their existing native
configuration. To apply launch-file edits, finish the session and choose a
configuration again. The richer chooser changes neither launch values nor
native session continuation, Run Last or Restart.

For a quick variable inspection, `<leader>dw` opens the native widgets float.
Its footer shows `q` / Esc; these close just that preview. `<leader>de` uses DAP
UI's separate expression evaluator. Missing widgets give a setup hint rather
than an unhandled require error.

Each string in a launch JSON `args` array is one argument. For example,
`["two words", "say \"hello\"", ""]` passes three arguments, including the empty
string. Relative filenames inside those arguments resolve from the debuggee's
`cwd`.

CodeLLDB's `terminal = "console"` sends program output to the DAP console and
avoids the terminal-launch handshake that caused problems in the tested Windows
setup. The REPL still accepts debugger commands and expressions; typing there
does **not** provide the program's interactive stdin. Use `"integrated"` when
the program needs a terminal, and verify it on your platform. An application
that accepts an input-file argument can also run without interactive stdin;
putting a filename in `args` only works when the application supports it.

`"external"` requests a separate terminal from nvim-dap. Configure
`dap.defaults.codelldb.external_terminal = { command = ..., args = { ... } }`
with a terminal executable and its run-command arguments, for example through
`debug.configure`. Without this client-side definition nvim-dap warns and falls
back to an integrated terminal. See `:ConfigHelp dap-terminal` for the terminal contract.

Keeping DAP UI open with `<leader>dU` preserves visible panels and console
output, not a live debuggee after termination. An ended adapter session cannot
answer new variable/evaluation requests; pause before exit to inspect live state,
or use a core dump when post-mortem inspection is needed.

## CodeLLDB symbol loading for slow launches

For large native programs with substantial debug information, reducing LLDB's
up-front symbol work can shorten startup, including repeated launches on Windows.
The [project launch template](../templates/dap/launch.json.example) includes this
optional tuning in its CodeLLDB launch example:

```json
"initCommands": [
  "settings set target.preload-symbols false",
  "settings set symbols.load-on-demand true"
]
```

Put this field inside the relevant `"type": "codelldb"` configuration in your
project's `.vscode/launch.json`. CodeLLDB runs `initCommands` before creating the
target. The first command disables eager loading of symbol tables. The second
limits expensive debug-info name/type lookups to modules you focus on, enabling
their debug information as needed. This is module-level behavior, not
per-compile-unit loading. It can defer work until later in the session; it does
not guarantee faster launches when the bottleneck is elsewhere.

File/line breakpoints remain supported and help enable the relevant module's
debug information. On-demand loading has lookup tradeoffs until that information
is enabled: function-name breakpoints can miss inline functions or functions
absent from stripped symbol tables; expression type lookups and lookups of globals
absent from those tables can also fail. If a breakpoint or expression regresses,
remove `"settings set symbols.load-on-demand true"` and start a new debug session.
Keep the first command to retain deferred symbol-table loading, or remove the
whole field to use LLDB's defaults.

These commands were accepted by CodeLLDB 1.12.3's bundled LLDB 22.1.8. Support
depends on the LLDB used by the adapter, rather than your Neovim version or the
system `lldb`. If it reports an unknown setting, remove the unsupported command.
During a CodeLLDB session, run `version`, `settings show target.preload-symbols`
and `settings show symbols.load-on-demand` in the DAP REPL to check the actual
debugger and values; the tuned values are `false` and `true` respectively.

The generated `‹fallback› Pick executable (codelldb)` configuration continues to
use only `target.preload-symbols false`. To opt that fallback into both commands,
set `debug.codelldb_init_commands` to the same two strings in `local.lua`.
That list replaces the fallback's commands; it does not merge into project
`launch.json` configurations. Keep this per-project when only some programs
benefit from on-demand loading.

References: [CodeLLDB launch sequence](https://github.com/vadimcn/codelldb/blob/v1.12.3/MANUAL.md#launch-sequence),
[LLDB on-demand symbols and tradeoffs](https://github.com/llvm/llvm-project/blob/llvmorg-22.1.8/lldb/docs/use/ondemand.rst).

## DAP UI fork and toolbar lifecycle

The config uses [abhi-k9/nvim-dap-ui](https://github.com/abhi-k9/nvim-dap-ui),
tracking its `master` branch with the tested revision recorded in `lazy-lock.json`.
The pinned fork fixes control-panel callback accumulation directly in the plugin.
It also retires old client listeners during repeated setup and gives floating
windows their own close callbacks.

The earlier upstream revision registered more `WinClosed`/`BufWinLeave` handlers
on repeated opens: the `DAPUIControls` group grew from 4 to 30 entries over 25
cycles. The fork's [control lifecycle fix](https://github.com/abhi-k9/nvim-dap-ui/commit/a1bbef8)
refreshes the current buffer window without registering handlers on re-entry.
The plugin now owns the lifecycle; the temporary local adapter has been removed.
The separate fixed-width guard below remains in place.

If a script wipes the toolbar buffer, it can call `require("dapui").open()`
immediately to restore the controls.

After pulling this config, start Neovim and run:

```vim
:Lazy restore nvim-dap-ui
```

Then restart Neovim to load the new plugin code. This targeted restore switches
an existing checkout from the old origin to the fork and checks out the lockfile
revision. The same command resolves Lazy's "Origin has changed" message after
this source change. Fresh installations use the fork automatically.

Remove `debug.controls_lifecycle_fix` from an existing `local.lua` if you added
it; the setting is retired and has no effect. For deliberate future updates,
use `:Lazy update nvim-dap-ui`; it follows the fork's `master` branch and updates
the lockfile. See the [review and rollback workflow](../workflows/install-update-uninstall.md#update-and-share-plugin-versions-git-checkout).

Once upstream includes the fixes, change the repository in `lua/plugins/dap.lua`
back to `rcarriga/nvim-dap-ui`, update the lockfile to a fixed upstream revision,
and run the [short native lifecycle check](../development/ci-troubleshooting.md#manual-native-smoke-and-stress-checks).
Keep that regression: it checks toolbar presence, buffer recreation and stable
`DAPUIControls` handler counts without a local controls wrapper.

## Fixed window widths during debugging

The locked DAP UI closes its default left sidebar before the bottom console
strip. Neovim can give that sidebar's 40 columns plus its separator to adjacent
Neo-tree, even with `winfixwidth` enabled. Repeated sessions would grow a
32-column tree to 73, 114, 155 and 196 columns.

The config protects independent fixed-width columns around each DAP UI open,
close and toggle call. Protection uses Neovim's `winfixwidth` option and split
layout, with no plugin-name or filetype list. Neo-tree already sets this option;
other sidebar plugins can participate by setting it on their windows. Run
`:setlocal winfixwidth` in a sidebar to opt in, or `:setlocal nowinfixwidth` to
let that window resize freely. A stack of fixed windows in one column is also
protected. A bottom/top panel sharing its width with a flexible editor follows
that editor's width instead of constraining the entire column.
Compound grids made entirely of fixed windows, with further side-by-side splits
inside the column, retain Neovim's native sizing; restoring their individual
widths can impose conflicting constraints on the shared outer column.

The guard captures live widths per operation, including windows in other tabs,
then restores both unwanted growth and shrinkage. A manual resize between calls
is preserved; there is no fixed 32-column reset or stored session target. Neovim
can clamp restoration on narrow screens, and the next operation uses the actual
width available. It cannot guarantee every preferred width when the screen is
too small for all panels.

DAP UI's own windows are excluded by their layout-owned window IDs, including
custom elements with arbitrary filetypes. DAP UI retains control of its panel
sizes and reset behavior. Floating/external windows, closed/replaced windows and
ordinary flexible editing splits are not width targets. The same protection
applies when session saving temporarily closes the debugger panels.

Saving a session while debugging keeps the program running and restores the
panels that were open. Cleanup tolerates plugins closing additional windows
from their close hooks, so a vanished panel does not interrupt the rest of the
session cleanup.

After updating and restarting, undo any width growth already accumulated by
focusing Neo-tree and running `:vertical resize 32` once (or your preferred
width). Subsequent debugger cycles retain that choice when space permits.

## Shell and lazygit policies

`terminal.shell` now inherits `vim.o.shell` by default on every platform. This
is an intentional change on Windows: installed PowerShell no longer silently
takes precedence over configured cmd. To retain the previous preference, set
`terminal.shell = "legacy"`; it chooses `pwsh -NoLogo` on Windows when available,
otherwise the configured shell. A nonempty string or a zero-argument function
returning a string selects a shell explicitly. A resolver returning `nil` inherits
the configured shell. This is Toggleterm's shell interface, so a string with
shell arguments follows that plugin's parsing rules.

### Find and manage terminals

New shells start in the active working directory, including paths with spaces
or a literal `$NAME`. Reopening a shell keeps its directory and environment.

| Normal-mode shortcut or command | What it does |
| --- | --- |
| `<leader>ts` or `:TermSelect` | Pick by ID, name, shell or command, running or exited state, exit status, visibility and last known directory. |
| `<leader>tp` | Find shells at or below the current [project root](../../lua/config/settings.lua). In a Git review tab this uses the selected worktree. Results group by directory, then ID. |
| `:TermSelect .` or `:TermSelect git_dir` | Limit results to the active directory or Git worktree. To return to another project, supply its path, for example `:TermSelect /work/api`. |
| `<leader>tm` or `:TermManage` | Focus, rename, hide a visible window or confirm a restart of an exited process. Cancel the picker to leave the terminal alone. |
| `:TermSelect!` or `:TermManage!` | Include hidden helpers such as LazyGit. A regular shell with its window closed still appears without `!`. |
| `:3TermFocus` and `:3TermHide` | Open or focus shell 3, then hide its window while keeping the job and output. `:3ToggleTerm` toggles visibility. |
| `:3ToggleTermSetName build` | Give shell 3 a memorable name. `:TermNext` and `:TermPrev` cycle through listed terminals by ID. |
| `:TermNew` | Start a separate shell. |
| `:3TermExec cmd="echo hello world" open=0` | Send a command without changing focus or opening a window. Use `:3TermFocus` to inspect the result. |

The project filter uses the launch directory and directory changes requested
through Toggleterm. It cannot observe a manual `cd` inside a shell. Neither
filtering nor switching projects sends a command to an existing shell.

The host closes ordinary shells on exit. For a custom job with retained
output, inspect or copy it before `:3TermRestart`. This command replaces the
old output once the new job starts. It refuses to replace a running process.
If the replacement fails to launch synchronously, the old output stays
available. Check `:set shell?` and the executable on `$PATH`, then retry.

### Loading, navigation and sessions

The plugin's standalone `commands.register` interface keeps counts, ranges,
bangs and quoted arguments available before the first load. Even `:37TermFocus`
works in a one-line buffer. After upgrading, run `:Lazy restore toggleterm.nvim`
and restart Neovim if the command definitions are missing.

Use `<C-\>` in Normal mode to toggle the float. In a shell, `<Esc><Esc>` or
`<C-\><C-n>` returns to Normal mode. A single Escape reaches the program
after the mapping timeout. Only managed shells get `<C-h/j/k/l>` for split
navigation. LazyGit receives Escape immediately and keeps its own navigation.
Use `<C-\><C-n>` to leave terminal mode there, or `q` to quit LazyGit.

Managed shells are unlisted, so bufferline and scope.nvim can keep their
file lists separate from the terminal picker. Saved sessions exclude live
terminal jobs. Use the picker to return to a running job in the same editor.
Debugger and external tool terminals keep their own lifecycles.

### LazyGit ownership

Numbered shell mappings remain available even if LazyGit was opened first.
The default lazygit policy keeps one process for the session. With
`terminal.lazygit_per_project = true`, each resolved project root gets a separate
handle. In a [Git review](../workflows/git-review.md), the selected worktree
root identifies that handle, even if the editor's global directory points to a
different worktree. Returning to a project toggles its existing process. Each process starts
in the active cwd at its first invocation. A project switch never terminates
an earlier process, and quitting lazygit drops only that process's handle.

## Verification

`tests/debug_policy_spec.lua` covers pre-set choices, repeated setup, adapter
disablement, exact lists, custom launch discovery, workspace substitution,
callable input configurations and provider ownership. `tests/debug_activation_spec.lua`
checks overrides before the real Lazy/DAP activation. Existing Python transport
and Windows adapter tests remain in place. `tests/terminal_policy_spec.lua`
covers shell resolution, project filters and stale LazyGit handles.
`tests/terminal_literal_cwd_spec.lua` uses real processes to check literal paths.
The [native test instructions](../development/testing.md#checking-terminal-integration)
cover first-use counts, repeated toggles and session restoration.
The opt-in native smoke runner checks real DAP UI toolbar presence, buffer
recreation and stable control-handler counts; it does not require launching a
debuggee. The fork carries its own focused control-lifecycle regression tests.

References: [nvim-dap configurations and providers](https://github.com/mfussenegger/nvim-dap/blob/master/doc/dap.txt),
[nvim-dap VS Code launch support](https://github.com/mfussenegger/nvim-dap/blob/master/lua/dap/ext/vscode.lua),
and [Toggleterm configuration](https://github.com/abhi-k9/toggleterm.nvim#setup).

## Saved breakpoints

Breakpoint mappings retain ordinary, conditional, hit-count and logpoint data.
See [breakpoint persistence](../workflows/breakpoint-persistence.md) for project ownership,
legacy import, atomic storage, concurrent-editor conflicts and recovery.
