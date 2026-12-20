# Troubleshooting and recovery

| Symptom | First check |
| --- | --- |
| A file saves without formatting or still loses trailing spaces | Check both pause flags, LSP candidates and the independent trim rules in [`:FormatInfo`](../configuration/tooling-configuration.md#inspect-formatting-for-this-file). |
| Ruff reports invalid client settings | Check `lsp.servers.ruff.init_options.settings` in local and project overrides. Remove an empty table or check the [supported editor settings](../configuration/tooling-configuration.md#python-provider-coordination). |
| A local setting has no effect | Restart, run `:ConfigValidate`, then [inspect the winning value](../configuration/customization.md#inspect-a-setting) with `:ConfigInfo`. |
| A shortcut behaves differently in one buffer | [Inspect the active mapping](#which-mapping-is-active) in that buffer. |
| A key or mouse gesture never reaches Neovim | [Check the terminal and multiplexer](#terminal--multiplexer-notes). |
| Startup fails with E282 | [Check for an environment variable in the config path](#startup-reports-e282-for-an-existing-initlua). |
| Scoper commands or builds disappeared | [Check the installed plugin and project root](#scoper-after-an-update). |
| A selected development tool is missing | [Check the Mason entry and PATH](#a-selected-tool-is-missing). |
| Generated files seem stale after an update | [Review the reset options](#clearing-caches) before deleting anything. |
| Someone asks for diagnostics | [Choose a local report and review it](#share-diagnostics). |
| Neovim stopped responding | [Collect evidence and recover](#troubleshooting-hangs). |
| You lost unsaved edits | [Check swap files](swap-files.md#recover-unsaved-work) before clearing any state. |

## A selected tool is missing

Run `:checkhealth config` and search for the Mason name, for example
`/lua-language-server`. If a job is running in this editor, wait for it
in `:Mason`. For a failed job, inspect `:MasonLog`.

- Compare `:echo exepath('lua-language-server')` with
  `command -v lua-language-server` in a Unix shell or
  `Get-Command lua-language-server -All` in PowerShell. Mason usually adds
  its own bin directory to the editor's PATH. A GUI can also inherit a
  different PATH from the one in your terminal.
- For `EBADENGINE` or a skipped npm tool, compare `:echo exepath('node')`
  and **Language runtimes** in `:checkhealth config` with `node --version`
  and `npm --version` in the project shell. Restart from the intended
  version manager environment. [Check the specific release](../configuration/tooling-configuration.md#nodejs-requirements)
  before retrying. If only the update requires a newer Node, keep the
  installed release until you can switch runtimes. A project-local launcher can use different dependencies.
- Fix any missing prerequisites first. On Windows, check the tar path and
  verify that `python --version` or `python3 --version` reports Python 3.
  A Store shortcut can exist without a working interpreter.
- On a connected machine, use `:MasonUpdate` if the registry is unavailable.
  Follow the suggested install or repair command, including the version pin.
  On a disconnected machine use `:ConfigHelp offline` and rebuild the seed
  on the connected host if necessary.
- If the package is installed but the server is absent, open the source
  file, check `:set filetype?` and run `:checkhealth vim.lsp`.

## Which mapping is active?

Start in the affected buffer. Use `:ConfigHelp keymaps` or `<leader>fk` to
find the full action, then check its mode and where it was last set.
If a global binding says `Shadowed global`, look for the winning buffer
number and action on that row. A Visual override can leave the Normal
binding active. Reopen the list after a plugin attaches or detaches.

| Command | What to check |
| --- | --- |
| `:verbose nmap <leader>lh` | Normal mode. An attached LSP client must support inlay hints in this file. Check `:checkhealth vim.lsp`. |
| `:verbose xmap <leader>cf` | Visual mode. Select characters with `v` or lines with `V`. Ctrl-v blocks stay unchanged. |
| `:verbose imap <Tab>` | Insert mode. Enter Insert mode once to load completion, then return to Normal mode to inspect it. |
| `:verbose cmap <Tab>` | Command-line mode. Shell commands use native completion on demand. |

An `@` marker means a buffer-local mapping. Guide entries describe the
context where an action works. For a Git hunk, open a tracked file and check
`:Gitsigns` completion. For a panel, focus it and press F1. See
[context help](../getting-started/context-help.md#why-a-shortcut-appears-or-disappears)
for attachment and plugin help.

## Terminal & multiplexer notes

Try the same key in a terminal outside tmux or Zellij. If it works there,
check which shortcuts the multiplexer handles before they reach Neovim.

### `<C-Space>` and other "modified special key" combos

Neovim can distinguish `<C-CR>`, `<S-CR>`, `<C-Tab>` and similar combinations
only when the terminal sends distinct encodings. Neovim supports CSI-u/parts of
the kitty keyboard protocol and xterm's separate `modifyOtherKeys` mechanism;
these are not interchangeable names for one protocol. Support depends on the
terminal version and its settings, and a multiplexer can intercept the encoding.
See `:help tui-input` and `:help tui-csiu` before choosing mappings that rely on it.

`<C-Space>` needs no protocol in most terminals: they send it as a NUL
byte, which Neovim reads as `<C-Space>`. On the Windows console (and
zellij/tmux running over it), though, Ctrl+Space can arrive as a bare
`<Space>` — i.e. it behaves like `<leader>` — so a mapping on `<C-Space>`
silently does the wrong thing. That's why completion (blink.cmp) is also
reachable through **`<C-n>` / `<C-p>`** in this config, which every terminal
can send. See `docs/cheatsheets/keymaps.html` and the completion section of
`docs/cheatsheets/vs-to-nvim.html`.

To investigate a missing key, compare what Neovim receives with and without your
multiplexer: enter Insert mode and type `<C-v>` followed by the desired key (or
use `:lua print(vim.fn.keytrans(vim.fn.getcharstr()))` and press it). If the key
arrives as another key, changing a Neovim map cannot recover the lost distinction.
Check terminal/multiplexer protocol settings or use the provided alternative map.

### Mouse drag-select and scroll under zellij

With `mouse = "a"` (the default here) Neovim handles the mouse itself. Under
**zellij**, versions and terminal combinations have exhibited these behaviors:

- **Drag-select doesn't auto-scroll symmetrically** — dragging past the top
  or bottom edge scrolls unevenly or not at all.
- **The scroll wheel restarts/clears an in-progress selection** instead of
  extending it.

The config's mouse handling uses `mouse = "a"` with no
wheel or drag remaps, so there's
no custom drag-selection implementation. Compare a session outside the
multiplexer to isolate the layer involved, then try these workarounds:

- Hold **Shift** while selecting to bypass the application's mouse capture
  and use the terminal's own text selection (works in most terminals).
- Disable zellij's mouse mode (dump its config with `zellij setup
  --dump-config`, set `mouse_mode false`) so the terminal handles the mouse
  directly.
- Prefer keyboard motions for scrolling (such as `<C-d>` and `<C-u>`) and
  Visual mode for selection.

These are tracked in zellij's own issue tracker; check there for the current
status before assuming a given version still has them.

## Startup reports E282 for an existing init.lua

When using `nvim -u`, check whether the config path contains a literal
`$NAME` that matches an environment variable. Neovim can expand it before
loading the config, even when the shell passed the path as one argument.
Use a config path without that component. If it occurs in a symlink's name,
passing the resolved target path works.

## Scoper after an update

**Unknown command or duplicate installation.** Open `:Lazy` and look for
`scoper-lua`. The similarly named `scope.nvim` manages tab-local buffers.
Check which Scoper command files Neovim can see.

```vim
:lua =vim.api.nvim_get_runtime_file("plugin/scoper.lua", true)
```

The default installation shows one path ending in
`lazy/scoper-lua/plugin/scoper.lua`. If there are no paths, check
`:messages` for installation errors. Online, use `:Lazy install scoper-lua`
for a missing plugin or `:Lazy restore scoper-lua` for an installed copy at
the wrong revision. Wait for Lazy to finish and restart. Offline, use a
[matching seed](offline-install.md#keeping-a-seed-current).
If multiple copies appear, check personal plugin specs and manual
`runtimepath` additions for an older checkout. Keep a single installation.

**Windows reports no trusted clangd on PATH.** Check `:Mason` for clangd,
`:echo $PATH` for Mason's bin directory and `:lua =vim.lsp.config.clangd.cmd_env`
for a server PATH override. In selected and filtered modes Scoper uses the
first trusted native provider. A `clangd.cmd` entry is normal for Mason.
If the package or its receipt is damaged, reinstall clangd through Mason
and run `:ScoperLspReload`. An offline installation needs the matching
plugin and tool data in its seed. See [clangd discovery](../scoper/scoper-integration-notes.md).

**A saved scope looks empty.** Check **Project** under **Scoper** in
`:WorkspaceInfo`. Return to the original project with `:cd /path/to/project` if needed.
Run `:ScoperScopes` to list saved names. Press `q`, then use `:ScoperUse` to pick one.
If the list still looks wrong, check the [profile and state directory](state-files.md#scoper).
Keep any editor with unsaved scope changes open while you
[resolve the conflict](../scoper/scoper-core-notes.md#persistence-and-conflict-recovery).

**Search or clangd still sees the wrong files.** Check `:ScoperStatus` for
**ON**, then open a fresh `:ScoperFind` or `:ScoperGrep` picker. For clangd,
compare **Explicit build** and **Resolved database** in `:WorkspaceInfo`.
Press `<leader>wp` then `b` to choose another build. If the worker is still
running, `r` refreshes the report and `x` cancels preparation. Regenerate
partial databases and use `:ScoperLspReload` to retry. Check the executable
path if a project-local clangd or companion was ignored.
An explicit [build selection](../scoper/scoper-integration-notes.md#choose-the-source-database)
persists across scope changes.

## Clearing caches

If one feature fails, check the [in-editor alternatives](#in-editor-alternatives-surgical-no-shell)
first. For broader problems after an update, start with level 1. Level 2
also removes logs and history. Level 3 removes installed tools, sessions
and recovery data.

Run this inside Neovim to get the exact paths for your profile.

```vim
:echo stdpath('cache') . "\n" . stdpath('data') . "\n" . stdpath('state') . "\n" . stdpath('log') . "\n" . stdpath('config')
```

With no `XDG_*` or `NVIM_APPNAME` overrides they resolve to:

| Path                | Windows                      | Linux and macOS          | Holds                                                 |
|---------------------|------------------------------|--------------------------|-------------------------------------------------------|
| `stdpath('config')` | `%LOCALAPPDATA%\nvim`        | `~/.config/nvim`         | Your config. **Never delete this.**                   |
| `stdpath('data')`   | `%LOCALAPPDATA%\nvim-data`   | `~/.local/share/nvim`    | Plugins (lazy), Mason packages, installed parsers, sessions and breakpoints |
| `stdpath('state')`  | (same as data)               | `~/.local/state/nvim`    | ShaDa, logs, undo, swap and fold views in this config |
| `stdpath('cache')`  | `%TEMP%\nvim`                | `~/.cache/nvim`          | luac bytecode cache, parser downloads, scoper's compile_commands copies |
| `stdpath('log')`    | `%LOCALAPPDATA%\nvim-data\logs` | `~/.local/state/nvim/logs`    | lsp.log and diagnostic reports                        |

The Unix commands below work in bash, zsh and fish. They target the default paths
in the table: substitute the actual `stdpath()` values if using XDG overrides or
another `NVIM_APPNAME`. Close all Neovim instances using those paths before any
reset, including before deleting Scoper caches referenced by running clangd.

### Level 1 — generated caches

This preserves installed plugins, parsers and Mason tools. Generated Lua/cache
and Scoper files are rebuilt as needed; cached download/build inputs may need
to be fetched again. It does not select different plugin versions.

```powershell
# Windows — quit nvim first.
Remove-Item -Recurse -Force "$env:TEMP\nvim"
```

```sh
# Linux / macOS — quit nvim first.
rm -rf ~/.cache/nvim
```

### Level 2 — cache, selected logs and ShaDa, keep plugins and recovery data

This additionally loses command/register/mark history and the named logs.
Preserve diagnostic evidence first. It does not remove undo, swap, views,
sessions or breakpoints; use the state guide for those individual policies.

```powershell
Remove-Item -Recurse -Force "$env:TEMP\nvim"
Remove-Item -Force "$env:LOCALAPPDATA\nvim-data\logs\*.log*" -ErrorAction SilentlyContinue
Remove-Item -Force "$env:LOCALAPPDATA\nvim-data\shada\*" -ErrorAction SilentlyContinue
```

```sh
rm -rf ~/.cache/nvim
find ~/.local/state/nvim/logs/. ! -name . -prune -type f -name '*.log*' -exec rm -f {} +
find ~/.local/state/nvim/shada -type f -exec rm -f {} +
```

The log command prunes child directories, so it only removes direct log files
and keeps nested undo/swap/view data even when an encoded filename contains
`.log`. `find` can report a directory that has never been created. The quoted
filename pattern avoids shell differences when no logs match.

### Level 3 — nuclear: everything except config

**These commands permanently delete plugins, Mason packages, sessions,
breakpoints, scopes, undo history and swap files.** Back up the data and
state directories first. Run `nvim --clean -r` and [recover unsaved work](swap-files.md#recover-unsaved-work).
Check `:echo &directory` in your configured editor if you use custom swap
locations. Close all editors before deletion.

The next launch needs network access or an [offline seed](offline-install.md)
to reinstall plugins and tools. Building missing parsers or native extensions
requires the usual prerequisites. Your config files remain, so errors in
those files can recur.

```powershell
Remove-Item -Recurse -Force "$env:LOCALAPPDATA\nvim-data"
Remove-Item -Recurse -Force "$env:TEMP\nvim" -ErrorAction SilentlyContinue
```

```sh
rm -rf ~/.local/share/nvim
rm -rf ~/.local/state/nvim
rm -rf ~/.cache/nvim
```

### In-editor alternatives (surgical, no shell)

If you know which feature is affected, try the corresponding action first.

- **Swap files** — `:SwapClean` deletes the leftovers that hold no
  unsaved work; see [docs/workflows/swap-files.md](swap-files.md).
  Undo, ShaDa, sessions and logs have different retention and recovery policies:
  [docs/workflows/state-files.md](state-files.md).

- **Lazy plugin clean / reinstall** — `:Lazy clean` (removes plugins no
  spec uses) or `:Lazy restore` (back to the `lazy-lock.json` commits)
- **Single plugin reinstall** — quit, delete just that plugin's folder
  (`Remove-Item -Recurse -Force "$env:LOCALAPPDATA\nvim-data\lazy\<plugin>"`,
  or `rm -rf ~/.local/share/nvim/lazy/<plugin>`), relaunch
- **Mason packages** — `:Mason` → `X` on a package, or `:MasonUninstallAll`
- **Treesitter parsers** — `:TSUninstall <lang>` then `:TSInstall <lang>`.
  Automatic installation can reinstall selected parsers after a restart or a
  matching file open. To keep one absent, remove it from the startup
  `tools.parsers` list **and** disable `tools.parsers_on_demand`, or disable all
  automatic installation as described in the tooling guide.
- **Sessions** — `:AutoSession delete` for the current project. Behaviours
  worth knowing:
  - By default, starting **with file arguments** (`nvim foo.c`) saves only
    after the work grows to 2+ ordinary file buffers or 2+ tabs. Session policies
    in `local.lua` can change automatic saving and suppression.
  - Home, Downloads, temp directories and filesystem roots are suppressed by
    the shipped policy; see the session guide for pattern/predicate boundaries.
  - Never-written file buffers are excluded from the saved layout without
    discarding their in-memory edits. Write important new buffers to disk;
    session files are not a substitute for saving their contents.
  - Saving while debugging (`:AutoSession save`, switching sessions)
    keeps the debug session running; dap-ui closes for the save and
    reopens. Quitting still terminates the debuggee.
- **shada** (marks, registers, command history) — delete
  `main.shada` in the `shada` folder of `stdpath('state')`
  (`%LOCALAPPDATA%\nvim-data\shada`, `~/.local/state/nvim/shada/`)

### What clearing does and doesn't fix

- **Stale cache** (level 1) fixes weird highlighting after an update,
  treesitter parsers that won't recompile, post-update Lua oddities.
- **Wrong plugin code** — inspect `:Lazy` and use `:Lazy restore` for the
  committed lockfile or an explicit update for a new revision. A targeted
  reinstall is for a damaged checkout; deleting all runtime data is unnecessary.
- **Config logic bugs** can't be cache-cleared away. The problem is in
  `lua/`.

If `Remove-Item` fails with "file in use" on Windows, make sure every
nvim instance (including ones in VS Code's terminal or in tmux) is
closed — Mason binaries and the LSP log are held open while nvim runs.

## Share diagnostics

Start with **`:DiagnosticShare`** in the affected editor. It takes no
arguments and writes a local text file. No diagnostic command uploads a
report or copies it to the clipboard. For this guide inside Neovim, use
`:ConfigHelp diagnostics`.

1. Find the exact file named in the notification. If you missed it,
   use `:messages` locally. Look for **`diagnostic-share_`** in
   `:echo stdpath('log')`. A name starting with `diagnostic_` is a
   detailed dump and can contain private text.
2. Read the summary before sending it. Language choices, tool availability,
   versions and counts can still identify a setup. Remove anything you
   would prefer to keep private. The filename includes a local timestamp.
3. Share only the relevant lines with a short description of what happened.
   Keep the notification, its local path and the log directory private.
   [Delete old reports](state-files.md) when you no longer need them.

| Command | Use it for | What reaches the file |
| --- | --- | --- |
| `:DiagnosticShare` | A first report to someone else | Neovim version, OS family, editor and buffer counts, swap and undo defaults, active LSP and diagnostic totals, selected plugin modules and executable availability. |
| `:DiagnosticDump` | Detailed local investigation | Includes paths, filenames, messages, log tails and launch arguments. Hides DAP environment values, headers and values under sensitive-looking keys. |
| `:DiagnosticDump!` | Inspecting a launch when redaction hides the cause | The same detailed report with DAP redaction disabled. Treat the file as sensitive. |

The summary uses a fixed list of labels. Unrecognized filetypes and LSP
client names count as `other`. Buffer details cover at most the first
4,096 buffers and LSP counts cover at most 256 active clients. A failed
section says `unavailable` without including the error text. Loaded modules
show which selected plugins have been required, not whether setup succeeded.
An executable marked `yes` was found without running it. For a specific
plugin revision or tool version, check locally and decide what to disclose.

The summary never reads message history, LSP log contents, launch settings
or plugin repository details. It includes no source text or individual paths.
It cannot recover a draft. After a crash, [recover unsaved work](swap-files.md#recover-unsaved-work)
before clearing caches. A new report describes the restarted editor.

## Troubleshooting hangs

When nvim becomes unresponsive — frozen for tens of seconds, won't take
input, no cursor blink — the goal is to capture enough state that
someone can tell you what hung. There's a one-shot command baked in:

### `:DiagnosticDump`

Writes a timestamped report to `stdpath('log')` containing:

- nvim version + platform + path roots + cwd
- swap/undo settings, the swap guard and big-file flags, the session file
- recent `:messages` history
- active LSP clients with their root dirs and attached-buffer counts
- every loaded buffer with line count + treesitter-active flag +
  big_file flag (huge buffers with treesitter on are a classic hang)
- swap totals and up to 20 entries classified by `:SwapClean`
- scoper: root, active scope, the clangd cmd last applied, the last
  compile_commands filter result and how the last background run ended
- DAP session state with values under `env`, `environment`, `envVars`,
  `envFile` and HTTP headers redacted. Sensitive keys include `api_key`,
  `clientKey`, `passphrase`, `bearer` and `connectionString`. Matching
  ignores case and separators.
  Launch argument lists hide values after flags such as `--password`,
  `--pass` and `/api-key`, and inline values such as `--api-key=...` and
  `/PASSWORD:...`. The dump also masks strings with URL user information
  or a leading sensitive assignment or header such as `ACCESS_TOKEN=...`
  or `Authorization: ...`. It hides single-string launch arguments
  because shell quoting can obscure value boundaries.
  Other arguments and field names can still contain private text.
  A failed debugger inspection omits the error text.
  `:DiagnosticDump!` skips value redaction. Review either report locally.
- plugin list from lazy.nvim
- up to 64 KiB from the end of each available current and previous LSP log

Each section has a 128 KiB output limit. Long `:messages` histories retain the
newest text. Section and log cuts preserve complete UTF-8 characters, so a
report can use slightly less than the limit. `:DiagnosticDump!` keeps the
same size limits. Debugger values also have traversal
limits of 64 levels, 8,192 fields and 128 KiB of strings per snapshot.
`<cycle>` marks a back-edge in a redacted value. `<truncated>` marks a limit
in either mode. Later sections still appear if one section reaches its limit.

The dump inspects already loaded debugger/plugin-manager state. It does not
activate an unused debugger to collect its section. If either inspection fails,
the report records that failure and continues to the log sections.

Use the dump locally to identify the failing component. Send a reviewed
[`:DiagnosticShare` summary](#share-diagnostics) first. If more detail is
needed, check each excerpt for filenames, messages, source fragments and
credentials, even without `!`. A dump cannot reconstruct the blocked stack
once the editor responds again.

### When nvim is *fully* hung

`:DiagnosticDump` can't run if nvim isn't taking input. The workflow:

1. **Try `<C-c>` first** — interrupts whatever's blocking. If it
   unhangs, immediately run `:DiagnosticDump` while you can.
2. **Open Task Manager / Process Explorer** and look at `nvim.exe`:
   - high CPU → investigate active computation such as parsing or an autocmd loop
   - low CPU → investigate waits or I/O; this alone does not identify the cause
3. **Force-kill nvim**, then restart in the same project.
4. **Run `:DiagnosticDump`** in the fresh nvim. This describes the new process;
   old LSP messages may remain in `lsp.log` or its rotated `lsp.log.old`, but
   startup rotation can replace the older generation. Preserve logs before
   repeated restarts if they matter to the investigation.
5. Share a reviewed summary with a note about the trigger. Mention that
   you restarted Neovim. Keep full reports and logs private.

For especially nasty hangs on Windows, [ProcDump](https://learn.microsoft.com/sysinternals/downloads/procdump)
captures a memory snapshot of the still-frozen process so the call
stacks of every nvim thread are recoverable: `procdump -ma <pid>`.
Capture before killing the process if a native stack is needed. Memory dumps can
contain source code, credentials and other process data; share them privately
only with the intended debugger/support recipient.

### Preemptive verbose logging

If a hang is reproducible, enable verbose LSP logging for this session
before triggering it.

```vim
:lua vim.lsp.log.set_level("debug")
```

Use `"trace"` for full JSON-RPC messages. Once the server writes to the log,
open it with `:log lsp`. Run `:lua vim.lsp.log.set_level("warn")` when done.
Verbose logs can grow quickly and contain source code.

Neovim's own low-level log (rare; useful when nvim itself crashes before
reaching Lua) is `stdpath('log')/nvim.log` — `%LOCALAPPDATA%\nvim-data\logs\nvim.log`
on Windows. To write it somewhere else, e.g. a fresh file for one run,
set `NVIM_LOG_FILE` before launching:

```powershell
# PowerShell
$env:NVIM_LOG_FILE = "$env:TEMP\nvim-debug.log"; nvim
```

```cmd
:: cmd.exe
set NVIM_LOG_FILE=%TEMP%\nvim-debug.log
nvim
```

### Common culprits worth checking yourself first

| Symptom | Likely cause | What to try |
|---|---|---|
| Hang when opening a specific file | huge file + treesitter | open the file with `nvim --clean <file>` to confirm |
| Completion slow or absent | Server/runtime availability, project setup or completion configuration | `:checkhealth vim.lsp`, inspect attached clients and logs; an asynchronous LSP request alone does not establish why the whole UI froze |
| Windows: Mason install fails with "tar: unrecognized option --no-same-owner" | Another tool's `tar` (Git/MSYS, vendor shells) is first on PATH | When Mason loads, Neovim checks its cached copy of System32’s `tar.exe` before putting it first on PATH. Keep `stdpath("data")/tar-shim` free of other files and directory links. Run `:checkhealth config` to check the selected tool. Set `vim.g.windows_tar_shim = false` to opt out. |
| Hang on `:wq` after a long session | Saving a layout with many buffers | Check `:lua print(#vim.api.nvim_list_bufs())` before quitting. Use `:ls!` to see which buffers accumulated. |
| Sluggish typing | treesitter on a huge buffer | check `:DiagnosticDump`'s buffer table for big files with `ts=true` and `big_file=false` (the big-file guard isn't catching it) |
| Slow Git operation in a large repository | Untracked files or a large history | Use `:DiffviewOpen -uno` or `:DiffviewFileHistory --max-count=50`. See [Git review troubleshooting](git-review.md#troubleshooting). |
| Repeated slow native debugger startup on Windows | Symbol loading or another startup bottleneck | Try the per-project [CodeLLDB symbol-loading settings](../configuration/debug-terminal-configuration.md#codelldb-symbol-loading-for-slow-launches), then inspect adapter logs; timing alone does not identify antivirus scanning |
