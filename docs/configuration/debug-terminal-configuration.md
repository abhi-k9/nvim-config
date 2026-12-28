# Debugger and terminal customization

For your first launch, open the source file, run `:WorkspaceInfo` and check
where Neovim expects the launch file. Use `:DapEditLaunch` to edit it and
`:DapLaunchInfo` to inspect available configurations. Press F9 on an executable
line to set a breakpoint, then F5 to start.

[Launch and program I/O](#selecting-a-launch-and-choosing-program-inputoutput) ·
[Adapters](#debug-defaults-and-extension-points) · [Breakpoints](#saved-breakpoints) ·
[Slow launches](#codelldb-symbol-loading-for-slow-launches) ·
[Source paths](#debugger-source-paths) · [Panel widths](#fixed-window-widths-during-debugging) ·
[Shells](#shell-and-lazygit-policies) · [Manage terminals](#find-and-manage-terminals)

The Debug Adapter Protocol (DAP) connects Neovim to a debugger. An
**adapter** starts or connects to that debugger. A **launch configuration**
selects a program, its arguments and its working directory.

The example below changes several [shipped defaults](#debug-defaults-and-extension-points).
It uses the project root for launch discovery, leaves debugger panels closed
when a session starts and runs a separate LazyGit process per project. Copy
only the settings you want into [local.lua](customization.md) beside `init.lua`.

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

The Python example assumes an existing virtual environment. On Windows use
`vim.fs.joinpath(root, ".venv", "Scripts", "python.exe")`. Omit `debug.python`
to let the config find an interpreter automatically.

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

The debugger joins relative launch filenames to the debug root before
resolving `..`, including filenames returned by a callback. On Linux and
macOS a path with `..` needs a traversable parent directory. The filename
itself can be new. `:DapEditLaunch` opens a buffer without writing the file
or creating directories.

A failed launch or attach leaves your current panels alone. After the last
session exits, you can reopen the panels with `<leader>du` to inspect output.
Later disconnect notifications from that session leave them open. Terminate also
works with the panel plugin disabled. If opening the panels fails, the launch
response still reaches nvim-dap. Use `:messages` for the panel error.

Saving a layout while debugging temporarily closes visible panels. If you
switch debug sessions or a resize replaces the layouts during that save,
the config leaves the new panels alone. Use `<leader>du` to toggle them.
See [session behavior](../workflows/sessions.md#tabs-and-panels).

By default, F6 or `<leader>dp` asks the adapter for threads and pauses the
first one it returns. A newer pause supersedes a pending thread lookup.
If the adapter stops all threads together, choosing a different thread
cannot change that behavior. Use `<leader>dT` to toggle the thread picker.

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

Python debugging involves two interpreters. Set `debug.python` for the
program you are debugging. Override `debug.adapters.python` to change the
runtime that runs the debugpy adapter.

With `debug.python` unset, the generated Python launch looks in the active
virtual environment, then Conda, then `.venv` and `venv` under the debug
root. It finally searches PATH for `python` then `python3` on Windows,
or `python3` then `python` elsewhere.
Windows Store aliases get a cached, 1.5-second `--version` probe so working
Store installations are accepted and uninstalled shortcuts are skipped. If no
usable candidate remains, the launch asks you to install Python or set
`debug.python`. Explicit paths/resolvers are honored without probing them.
The shipped adapter keeps Python socket attach separate from launch, PID attach
and reverse-listen transports. Windows defaults still spawn native adapter images
and argv directly rather than passing Mason's `.cmd` shims to libuv.

The launch picker and `:DapLoadLaunchJSON` use the same root and launch
file. The command parses and previews the file without adding entries.
Custom roots bind `${workspaceFolder}` and `${workspaceFolderBasename}` to that
root, including configurations with VS Code input prompts. The pinned
[nvim-dap variable expander](https://github.com/mfussenegger/nvim-dap/blob/844fb68fb8716fb85e68e133668f4f195ac7aa5f/lua/dap.lua#L359-L393)
uses Neovim’s `%:.` for `${relativeFile}`. Check `:echo expand('%:.')` in
the source window. If `:pwd` differs from the debug root, use `${file}`
for an absolute path. The wrapper resolves effective root/source
settings on every invocation, including trusted project overlays registered after
DAP loads. With no override it delegates to the previous provider, preserving
nvim-dap's normal cwd discovery. Leaving a project restores that behavior without
running setup again. If user code replaces the provider after this module installs
it, repeated setup preserves that later provider; its owner then controls launch
discovery.

[Saved breakpoints](#saved-breakpoints) use their plugin's working directory.
Changing `debug.root` leaves breakpoint and session files in their original
locations. Launch files and Lua callbacks can run programs. Review commands
and use only trusted project files.

## Selecting a launch and choosing program input/output

| Task | Shortcut or command |
| --- | --- |
| Continue an active session, or choose a launch if none is running | F5 or `<leader>dc` |
| Choose a new launch even during a live session | `<leader>da` or `:DapLaunch` |
| Read the full list of choices without launching | `<leader>dI` or `:DapLaunchInfo` |
| Edit the launch file in a split | `:DapEditLaunch` |
| Check the file syntax and preview its entries | `<leader>dL` or `:DapLoadLaunchJSON` |
| Compare the launch root and file with the active session | `<leader>wi` or `:WorkspaceInfo` |

**Choose a launch from a source file.** The picker lists the name, adapter,
request type, program, working directory and adapter command status. Confirm
even a single result. Cancel to leave the current session unchanged. Choosing
again, continuing, running the last configuration, restarting or terminating
via the mappings invalidates earlier choices. A late provider or picker
response cannot start the old launch. Use `:DapLaunch` for a fresh choice.

If the file, buffer, debug filetype or working directory changes while you
choose, reopen the picker from the intended window. Neovim returns there
before checking relative adapter commands and starting DAP. This keeps a
picker's local directory from redirecting executable lookup.

**Inspect a choice.** Use `:DapLaunchInfo` when a label is clipped or the picker
fails. Search with `/` and close the report with `q` or Esc. The report reads
nvim-dap's configuration providers. A custom provider may run code during
discovery. Launch-field functions, prompts, variable expansion and adapter
factories wait until launch. See `:ConfigHelp dap-providers` and
`:ConfigHelp dap-adapter` for the extension points.

**Command found** means Neovim found an executable for the declared adapter
command. The debugger, target program, symbols and connection still need
to work together. DAP handles remote adapters and dynamic commands. Entries
marked **custom launch context** use their own directory or environment,
so Neovim's PATH cannot predict which program will run. Selection checks
static commands again and reports missing adapters. Use `:DapShowLog` for
adapter errors.

**Share a problem.** Review `:DiagnosticShare` first. Keep `:DiagnosticDump`
local. It masks DAP values such as standalone bearer credentials and URLs
with sensitive parameters like `access_token`. Paths, logs and other arguments
can still contain private text. `:DiagnosticDump!` disables DAP redaction.

**Apply changes.** `:DapEditLaunch` opens the configured path literally,
including spaces, `%`, `#` and `$`. It creates no files or directories until
you save. Setting `debug.launch_file = false` disables the edit command.
Run Last (`<leader>dl`) and Restart (`<leader>dR`) reuse the previous
configuration. To pick up file edits, end the session and choose again.

**Inspect a value while paused.** `<leader>dw` opens a preview. Use `q` or
Esc to close just that preview. `<leader>de` opens DAP UI's expression evaluator.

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
remove `"settings set symbols.load-on-demand true"`, save the file, end the
session and select the edited entry with `:DapLaunch`. Restart reuses the old
configuration.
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

## Debugger source paths

If a frame names `sample[1].lua`, inline values and the current breakpoint
belong to that file. Having only `sample1.lua` open leaves it unmarked.
Use the Stacks panel to open the frame. Returning to an existing source
through a `file:` URI keeps your unsaved edits.

Inline values require a loaded buffer, a parser and a locals query. Run
`:checkhealth nvim-dap-virtual-text` in the source buffer to check them.
Use `<leader>dv` to toggle values. On an annotated name, run
`:DapVirtualTextInspect` to see the full value. For a direct Python
attribute or PHP property, put the cursor on the member and run
`:DapVirtualTextShowMember` while paused.

For remote debugging, configure the adapter's source mapping. A positive
`sourceReference` identifies content in the debugger session, even if
the adapter supplies a path that also exists locally.

## DAP UI fork and toolbar lifecycle

The config uses [abhi-k9/nvim-dap-ui](https://github.com/abhi-k9/nvim-dap-ui),
tracking its `master` branch with the tested revision recorded in `lazy-lock.json`.
The plugin owns the toolbar and its window callbacks. If a script wipes
the toolbar buffer, call `require("dapui").open()` to restore it.

In Scopes, press `<CR>` to expand or collapse a scope. Scopes marked expensive
by the adapter start closed. For example, if Registers starts closed, expand it
once and press `F10` to step. Registers stays open and shows the new values.
Use `zR` to expand the next level or `zM` to collapse the tree.

Choices follow each debugger session across frames and panel toggles. Switching
back to a paused session restores its choices. A manual editor session save
reopens only the panels you had visible, in their original tabs. If you
change panels while a save is finishing, that newer choice takes priority.
Restoring the saved editor session
doesn't start a debugger or carry these choices into the next launch.
Keeping the console open after exit with `<leader>dU` still works.

To restore the tested versions or correct an outdated plugin origin, run
`:Lazy restore nvim-dap-ui nvim-dap-virtual-text` and restart Neovim.
Remove the obsolete `debug.controls_lifecycle_fix` from local settings.
For a deliberate plugin upgrade, follow the
[review and rollback workflow](../development/plugin-updates.md)
and [native lifecycle check](../development/ci-troubleshooting.md#manual-native-smoke-and-stress-checks).

## Fixed window widths during debugging

Open the debugger panels with `<leader>du`. The sidebar starts at 40 columns
and the bottom tray at 10 rows. Opening Neo-tree or changing the terminal
size redistributes the available space. The console regains its share when
you close the tree or enlarge the editor.

To change a size, drag the inner border or run `:vertical resize 48` in the
sidebar. Use `:resize 12` in the tray to change its height. Moving the divider
between the REPL and console changes their proportions. Make these adjustments
after a new split settles. DAP UI remembers them across toggles until you
restart or run `:lua require("dapui").open({ reset = true })`.

An explicit `:lua require("dapui").open()` brings missing panes back.
Resizing and saving an editor session leave individually closed panes hidden,
including after the program exits. If a separate window manager sets your
panel sizes, set `opts.restore_layout = false` in your local nvim-dap-ui spec.

Neovim can also give the debugger sidebar's 40 columns plus its separator
to an adjacent Neo-tree window, even with `winfixwidth` enabled.

The pinned DAP UI protects independent fixed-width columns when panels
open, close or toggle. It uses Neovim's `winfixwidth` option and split layout.
Neo-tree already sets this option. To use it in another sidebar, run
`:setlocal winfixwidth` in a sidebar to opt in, or `:setlocal nowinfixwidth` to
let that window resize freely. Set the option on every window in a stack
to protect the shared width. A horizontal tool below a flexible file follows
the file's width. Use `:setlocal winfixheight` to keep the tool's height.
A grid of fixed windows with its own internal dividers keeps Neovim's native
sizing because its leaves may impose competing constraints.

DAP UI reads current sizes in the active tab and tabs with open panels.
It preserves manual adjustments between calls. Neovim can clamp sizes
on narrow screens. The next operation starts from the size that fit.
This protection for fixed editor windows still works with
`restore_layout = false`, which disables automatic panel resizing.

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

Run `:set shell?` to check which shell a new terminal will use. By default,
Toggleterm inherits Neovim's `shell` on every platform, including Windows.
Set `terminal.shell` to a command string or a function with no arguments
that returns a command. Toggleterm parses any arguments in the string.
Returning `nil` keeps Neovim's shell.

To prefer PowerShell on Windows, set `terminal.shell = "legacy"`. This uses
`pwsh -NoLogo` when available and falls back to Neovim's configured shell.

### Find and manage terminals

New shells start in the active working directory, including paths with spaces
or a literal `$NAME`. Reopening a shell keeps its directory and environment.
Relative paths use the invoking window's `:lcd`, then its tab's `:tcd`, then
the global directory. This also applies to commands inside `nvim_win_call()`.

Run `:TermNew dir="%:p:h"` to start beside the current file. For a new
numbered shell, `:4TermExec cmd="git status" dir=git_dir open=0` starts
at the current file's Git worktree root, falling back to the active directory
outside Git. If shell 4 already exists it keeps its own directory.

Every component must exist. `missing/../src` fails when `missing` is absent.
If `alias` points to `other/build`, `alias/../src` reaches `other/src`.
An existing literal directory wins before home or variable expansion,
including in quoted paths. If a shell's tracked directory disappears,
`:TermExec` refuses input. Restore the path or use `:TermNew` in a valid
directory. You can still inspect the old buffer.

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

You can run a numbered command like `:37TermFocus` before opening any
terminal, even in a one-line buffer. If these commands are missing after
an upgrade, run `:Lazy restore toggleterm.nvim` and restart Neovim.

Use `<C-\>` in Normal mode to toggle the float. In a shell, `<Esc><Esc>` or
`<C-\><C-n>` returns to Normal mode. A single Escape reaches the program
after the mapping timeout. Only managed shells get `<C-h/j/k/l>` for split
navigation. LazyGit receives Escape immediately and keeps its own navigation.
Use `<C-\><C-n>` to leave terminal mode there, or `q` to quit LazyGit.

Managed shells are unlisted, so bufferline and scope.nvim can keep their
file lists separate from the terminal picker. Saved sessions exclude live
terminal jobs. Use the picker to return to a running job in the same editor.
Debugger and external tool terminals keep their own lifecycles.

### Reading output and sending code

Press Esc twice in a running shell and move up to read earlier output in
Terminal-Normal mode. You can switch to a file and keep your place. With
two views of the same buffer, leave one at the bottom to watch the job.
Press `G` to resume following in the other, or `i` to return to the program.
Neovim discards the oldest lines at its scrollback limit. A command sent
with `:TermExec` still moves the target view to the bottom.

For a multiline block in IPython, first start it in a numbered shell and
wait for the prompt. For example, use `:3ToggleTerm direction=horizontal`,
run `ipython`, then return to the editor. From a trusted Lua callback you
can send the following block without changing focus.

```lua
require("toggleterm").exec({ "if True:", "    print(42)" }, {
  id = 3, open = false, bracketed_paste = true,
})
```

For a Visual mapping, call
`require("toggleterm").send_lines_to_terminal("visual_lines", false, { args = 3 }, true)`.
The second argument preserves indentation. The fourth requests paste for
this send only. Both forms require a running ID. Neovim adds paste markers
only if the foreground program requested them. With plain input, each line
can execute immediately. Send only code you trust. If Neovim's
`'termpastefilter'` blocks tabs, use spaces in the selection.

### LazyGit ownership

Use `<leader>tg` to toggle LazyGit. The default shares one process across
projects. Set `terminal.lazygit_per_project = true` to give each project its
own process. In a [Git review](../workflows/git-review.md), the selected
worktree identifies the project.

Each process starts in the active working directory and keeps it when you
switch projects. Returning to the project toggles that process again.
Quitting LazyGit closes only that instance. Numbered shell shortcuts remain
available even when you open LazyGit first.

## Verification

Before launching an unfamiliar project, review the command and arguments
it will run. For a first session, follow the [build and debug checklist](../getting-started/quick-start.md#build-and-debug).

- [ ] In the source file, run `:WorkspaceInfo`. Confirm the next debug
  root and launch file belong to this project. Close the report with `q`.
- [ ] For a project launch file, run `:DapLoadLaunchJSON`. Expect
  `launch.json OK` and the intended name, type and request. A successful
  parse alone cannot confirm the program exists.
- [ ] Run `:DapLaunchInfo` from the source file. Check the adapter command,
  program and working directory. Investigate an unavailable adapter before
  using F5. If a session is already running, F5 continues it.
- [ ] For terminal tasks, open `<leader>th`. Run `pwd` in Bash, Zsh or Fish,
  `Get-Location` in PowerShell or `cd` in Command Prompt. Check the
  directory before running a build. Press Esc twice to return to Normal mode.

### Regression coverage

`tests/debug_policy_spec.lua` covers pre-set choices, repeated setup, adapter
disablement, exact lists, custom launch discovery, workspace substitution,
callable input configurations and provider ownership. `tests/debug_activation_spec.lua`
checks overrides before the real Lazy/DAP activation. Existing Python transport
and Windows adapter tests remain in place. `tests/terminal_policy_spec.lua`
covers shell resolution, project filters and stale LazyGit handles.
`tests/terminal_literal_cwd_spec.lua` checks shell destinations, failed
numbered sends, window-local directories and the cwd of a LazyGit fixture.
The [native test instructions](../development/integration-checks.md#checking-terminal-integration)
cover first-use counts, repeated toggles and session restoration.
The opt-in native smoke runner checks real DAP UI toolbar presence, buffer
recreation and stable control-handler counts; it does not require launching a
debuggee. The fork carries its own focused control-lifecycle regression tests.

References: [nvim-dap configurations and providers](https://github.com/mfussenegger/nvim-dap/blob/844fb68fb8716fb85e68e133668f4f195ac7aa5f/doc/dap.txt),
[nvim-dap VS Code launch support](https://github.com/mfussenegger/nvim-dap/blob/844fb68fb8716fb85e68e133668f4f195ac7aa5f/lua/dap/ext/vscode.lua),
and [Toggleterm configuration](https://github.com/abhi-k9/toggleterm.nvim#setup).

## Saved breakpoints

F9 and `<leader>db` toggle a saved breakpoint. The effective working directory
selects the project. Files live under `stdpath("data")/nvim_checkpoints/`.
An active debug session keeps its original project. A failed workspace switch
blocks edits and clear until you return or repair the store.

Use `<leader>ds` (`:PBProfiles`) to select or create a profile after debugging.
Press `<leader>dS` for the previous profile or `<leader>dD` for Default.
Use `<leader>dx` for live signs and `<leader>dq` (`:PBList`) to inspect the
active profile, including unopened files, before clearing it with `<leader>dX`.
Run `:ConfigHelp breakpoints` for the [recovery guide](../workflows/breakpoint-persistence.md)
or `:ConfigHelp persistent-breakpoints` for the plugin's command reference.
