# Troubleshooting and recovery

| Symptom | First check |
| --- | --- |
| Lazy cannot start or reports a migration in progress | Read `:messages`, then `:ConfigHelp manager` for [backup and recovery](install-update-uninstall.md#if-migration-stops). |
| A file saves without formatting or still loses trailing spaces | Check both pause flags, LSP candidates and the independent trim rules in [`:FormatInfo`](../configuration/tooling-configuration.md#inspect-formatting-for-this-file). |
| Ruff reports invalid client settings | Check `lsp.servers.ruff.init_options.settings` in local and project overrides. Remove an empty table or check the [supported editor settings](../configuration/tooling-configuration.md#python-provider-coordination). |
| A local setting has no effect | Restart, run `:ConfigValidate`, then [inspect the winning value](../configuration/customization.md#inspect-a-setting) with `:ConfigInfo`. |
| A shortcut behaves differently in one buffer | [Inspect the active mapping](#which-mapping-is-active) in that buffer. |
| A key or mouse gesture never reaches Neovim | [Check the terminal and multiplexer](#terminal--multiplexer-notes). |
| Startup fails with E282 | [Check for an environment variable in the config path](#startup-reports-e282-for-an-existing-initlua). |
| C++ errors disagree with the build | [Compare the recorded command and effective flags](../configuration/tooling-configuration.md#inspect-build-flags). |
| C++ navigation stalls | [Check the restart state](../scoper/scoper-integration-notes.md#slow-clangd-shutdown-and-restart-recovery) or [trace a slow hover](#slow-c-hover-or-noisy-clangd-logs). |
| Scoper commands or builds disappeared | [Check the installed plugin and project root](#scoper-after-an-update). |
| A selected development tool is missing | [Check the Mason entry and PATH](#a-selected-tool-is-missing). |
| Generated files seem stale after an update | [Review the reset options](#clearing-caches) before deleting anything. |
| Someone asks for diagnostics | [Choose a local report and review it](#share-diagnostics). |
| Neovim stopped responding | [Collect evidence and recover](#troubleshooting-hangs). |
| A saved layout or Git review is missing | [Check the session files](state-files.md#sessions) and [automatic session settings](sessions.md#control-automatic-sessions). |
| Searches operate in the wrong project | [Compare directories in WorkspaceInfo](../configuration/search-session-configuration.md#read-workspaceinfo) before changing roots. |
| You lost unsaved edits | [Check swap files](swap-files.md#recover-unsaved-work) before clearing any state. |

## A selected tool is missing

Run `:checkhealth config` and search for the Mason name, for example
`/lua-language-server`. If a job is running in this editor, wait for it
in `:Mason`. For a failed job, inspect `:MasonLog`.

- Compare `:echo exepath('lua-language-server')` with
  `command -v lua-language-server` in a Unix shell or
  `Get-Command lua-language-server -All` in PowerShell or
  `where lua-language-server` in Command Prompt. Mason usually adds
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
  On a disconnected machine check the [kit](offline-install.md#update-check-or-undo)
  or [manual seed](offline-seed.md#keeping-a-seed-current) and rebuild on the connected host if necessary.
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
| `:verbose omap iI` | Operator-pending mode. Open a file first to load blink.indent. Compare `:verbose xmap iI` for Visual mode. Lowercase `ii` selects a Tree-sitter conditional. |
| `:verbose imap <Tab>` | Insert mode. Enter Insert mode once to load completion, then return to Normal mode to inspect it. |
| `:verbose cmap <Tab>` | Command-line mode. Shell commands use native completion on demand. |

An `@` marker means a buffer-local mapping. Guide entries describe the
context where an action works. For a Git hunk, open a tracked file and check
`:Gitsigns` completion. For a panel, focus it and press F1. See
[context help](../getting-started/context-help.md#why-a-shortcut-appears-or-disappears)
for attachment and plugin help.

If `<leader>ch` or `<leader>lS` is missing in C++, confirm clangd is
attached to this buffer with `:checkhealth vim.lsp`. For the wrong build,
inspect `:ScoperShow` and select the database with `b`. For missing Trouble
rows, reset with `<leader>xf`. For missing `gS`, check `:Lazy` for
`mini.splitjoin` and rebuild an older offline seed if needed.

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
If a matching directory exists, startup can even succeed with the wrong
config. Use the [profile launcher](install-update-uninstall.md#runtime-path-expansion)
from the checkout you intended to start. It prepares the paths before
Neovim reads the config. You can keep the existing files where they are.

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
the wrong revision. Wait for Lazy to finish and restart. Offline, update the
[kit](offline-install.md#update-check-or-undo) or [seed](offline-seed.md#keeping-a-seed-current).
If multiple copies appear, check personal plugin specs and manual
`runtimepath` additions for an older checkout. Keep a single installation.

**Windows reports no trusted clangd on PATH.** Check `:Mason` for clangd,
`:echo $PATH` for Mason's bin directory and `:lua =vim.lsp.config.clangd.cmd_env`
for a server PATH override. In selected and filtered modes Scoper uses the
first trusted native provider. A `clangd.cmd` entry is normal for Mason.
Online, repair a damaged package or receipt with `:MasonInstall --force clangd`
(include `@VERSION` for a pin), then run `:ScoperLspReload` in managed
mode. Offline, bring matching plugin and tool data from the connected host. See [clangd discovery](../scoper/scoper-integration-notes.md).

**No exact compile command.** Run `:WorkspaceInfo` to verify the selected build.
Use `<leader>cI` to inspect a source file that includes the header. After
regenerating the database, press `r` in the view. See `:ConfigHelp compile`.

**A saved scope looks empty.** Check **Project** under **Scoper** in
`:WorkspaceInfo`. Return to the original project with `:cd /path/to/project` if needed.
Run `:ScoperScopes` to list saved names. Press `q`, then use `:ScoperUse` to pick one.
If the list still looks wrong, check the [profile and state directory](state-files.md#scoper).
Keep any editor with unsaved scope changes open while you
[resolve the conflict](../scoper/scoper-core-notes.md#persistence-and-conflict-recovery).

**Reload misses a client.** Compare the project in `:WorkspaceInfo` with
the attached root in `:checkhealth vim.lsp`. Short and expanded Windows
paths can identify the same directory. Check for a missing directory, a
retargeted link or a nested Git checkout. After correcting the root, run
`:ScoperReload`, check the selected build and run `:ScoperLspReload`.

**Search or clangd still sees the wrong files.** Check `:ScoperStatus` for
**ON**, then open a fresh `:ScoperFind` or `:ScoperGrep` picker. For clangd,
compare **Explicit build** and **Resolved database** in `:WorkspaceInfo`.
Press `<leader>wp` then `b` to choose another build. If the worker is still
running, `r` refreshes the report and `x` cancels preparation. Regenerate
partial databases and use `:ScoperLspReload` to retry. Check the executable
path if a project-local clangd or companion was ignored.
An explicit [build selection](../scoper/scoper-integration-notes.md#choose-the-source-database)
persists across scope changes.

**clangd appears stuck after reload.** Save your edits and look for
**clangd restart** in `:WorkspaceInfo`. If the old client is still registered,
wait for exit. A successful shutdown reply or exit log can precede a stall.
Press `r` in `:ScoperShow` to refresh. If the old client has exited and
there is no replacement, let any database refresh finish before retrying
`:ScoperLspReload`. Follow the
[shutdown recovery guide](../scoper/scoper-integration-notes.md#slow-clangd-shutdown-and-restart-recovery).
Keep index files intact and avoid killing other editors' language servers.

## Clearing caches

Start with the symptom. Clearing a cache cannot restore a lost file,
change plugin versions or correct a setting.

| Symptom | Try first |
| --- | --- |
| One plugin or parser fails | [Repair just that component](maintenance.md#repair-one-component) |
| Wrong plugin version after updating | [Check the lockfile and plugin source](update-recovery.md#verify-plugin-versions) |
| Generated files appear stale | [Move the profile cache aside](maintenance.md#clear-generated-caches) and retry |
| ShaDa error on exit or unexpectedly large logs | [Repair history](state-files.md#shada-marks-registers-history) or [review logs](state-files.md#logs) |
| Need to free space | [Review unused plugins, tools and old state](maintenance.md#routine-housekeeping) |
| Need to isolate a persistent problem | [Try a separate profile](install-update-uninstall.md#try-it-next-to-your-current-config) before [resetting the original](maintenance.md#reset-a-profile) |

If Windows reports a file in use, close all editors and terminals using
that profile, including IDE terminals. Mason executables and the LSP
log can remain open. [Recover unsaved work](swap-files.md#recover-unsaved-work)
before moving state.

## Share diagnostics

Start with **`:DiagnosticShare`** in the affected editor. It takes no
arguments and writes a local text file. No diagnostic command uploads a
report or copies it to the clipboard. For this guide inside Neovim, use
`:ConfigHelp diagnostics`.

1. [ ] **Identify the summary.** Find the exact file named in the notification. If you missed it,
   use `:messages` locally. Look for **`diagnostic-share_`** in
   `:echo stdpath('log')`. A name starting with `diagnostic_` is a
   detailed dump and can contain private text.
2. [ ] **Review the contents.** Read the summary before sending it. Language choices, tool availability,
   versions and counts can still identify a setup. Remove anything you
   would prefer to keep private. The filename includes a local timestamp.
3. [ ] **Check the excerpt.** Include only the relevant lines with a short
   description of what happened. Confirm no private paths or logs remain.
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
  `envFile`, `environmentFile`, `environmentVariables` and HTTP headers redacted. Sensitive keys include `api_key`,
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

`:DiagnosticDump` needs an editor that accepts input. Stop as soon as
you regain control.

- [ ] **Try Ctrl-c.** If the editor responds, save your work and run
  `:DiagnosticDump`. Check `:messages` for the saved report path.
- [ ] **Identify the stuck process.** Use Task Manager or Process Explorer
  on Windows, Activity Monitor on macOS or `top` on Linux. Confirm the
  process belongs to the frozen editor. High CPU may indicate a loop.
  Low CPU can mean a wait. Neither reading identifies the cause by itself.
- [ ] **Protect unsaved work.** Force quitting can lose edits. If you must
  terminate the editor, stop only that process, confirm it exited and
  [check for recoverable work](swap-files.md#recover-unsaved-work).
- [ ] **Check the new session.** Restart in the same project. A new
  `:DiagnosticDump` describes the restarted editor. Earlier messages may
  remain in `lsp.log` or `lsp.log.old`. Preserve them before further
  restarts can rotate them away.
- [ ] **Review before sharing.** Check that your [summary](#share-diagnostics)
  describes the trigger and mentions the restart. Keep full reports
  and logs private.

For especially nasty hangs on Windows, [ProcDump](https://learn.microsoft.com/sysinternals/downloads/procdump)
captures a memory snapshot of the still-frozen process so the call
stacks of every nvim thread are recoverable: `procdump -ma <pid>`.
Capture before killing the process if a native stack is needed. Memory dumps can
contain source code, credentials and other process data; share them privately
only with the intended debugger/support recipient.

### Slow C++ hover or noisy clangd logs

Try `K` on a symbol outside a closed fold. Check `:WorkspaceInfo` for
the attached client and `:ClangCompileInfo` for the intended build. Note
whether typing and redraws still work during the wait, whether completion
and definitions also stall, and whether indexing has finished.

For one reproduction, [enable verbose clangd output](../configuration/tooling-configuration.md#clangd-logging-and-position-encoding)
and inspect `:log lsp`. Neovim labels stderr chunks as errors. Inside
each chunk, `I[` marks clangd information and `E[` marks an error.
Match the request number in `<-- textDocument/hover` to `--> reply:textDocument/hover`.
If a reply is missing, check for cancellation and whether other requests
continue to complete. Keep the log private and restore the normal setting.

### Preemptive verbose logging

For a reproducible hang, enable Neovim client logging for this session
before triggering it. This leaves clangd’s own `--log=error` unchanged.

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
| Hang when opening a specific file | File size, highlighting or an attached tool | Compare with `nvim --clean "path/to/file"`. If that works, inspect file size and active features in `:WorkspaceInfo`. A clean launch changes several settings at once. |
| Completion slow or absent | Server/runtime availability, project setup or completion configuration | `:checkhealth vim.lsp`, inspect attached clients and logs; an asynchronous LSP request alone does not establish why the whole UI froze |
| Windows: Mason install fails with "tar: unrecognized option --no-same-owner" | Another tool's `tar` (Git/MSYS, vendor shells) is first on PATH | When Mason loads, Neovim checks its cached copy of System32’s `tar.exe` before putting it first on PATH. Keep `stdpath("data")/tar-shim` free of other files and directory links. Run `:checkhealth config` to check the selected tool. Set `vim.g.windows_tar_shim = false` to opt out. |
| Hang on `:wq` after a long session | Saving a layout with many buffers | Check `:lua print(#vim.api.nvim_list_bufs())` before quitting. Use `:ls!` to see which buffers accumulated. |
| Sluggish typing | treesitter on a huge buffer | check `:DiagnosticDump`'s buffer table for big files with `ts=true` and `big_file=false` (the big-file guard isn't catching it) |
| Slow Git operation in a large repository | Untracked files or a large history | Use `:DiffviewOpen -uno` or `:DiffviewFileHistory --max-count=50`. See [Git review troubleshooting](git-review.md#troubleshooting). |
| Repeated slow native debugger startup on Windows | Symbol loading or another startup bottleneck | Try the per-project [CodeLLDB symbol-loading settings](../configuration/debug-terminal-configuration.md#codelldb-symbol-loading-for-slow-launches), then inspect adapter logs; timing alone does not identify antivirus scanning |
