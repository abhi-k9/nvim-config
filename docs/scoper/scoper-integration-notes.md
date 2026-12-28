# Scoper and compilation databases

A compilation database (`compile_commands.json`) tells clangd how your
project builds each source file. Generate it with your build system first.
Scoper can select one build and prepare a filtered copy while leaving the
original database intact.

1. Open `:ScoperShow` and check the project root. Scope paths and relative
   database paths start there.
2. Press `b` to [choose a build](#choose-the-source-database), such as Debug
   or Release. That choice applies across all named scopes in the project.
3. Check the database path and entry counts in the panel. Press `r` to
   refresh. If clangd needs the whole build while you search a smaller
   scope, [set the integration mode](#configure-the-integration) to `selected`.

[Choose a mode](#configure-the-integration) · [Refresh a build](#refresh-startup-and-ownership) ·
[Inspect commands](#inspect-compilation-commands) · [Verify the build](#inspect-and-verify) · [Restart recovery](#slow-clangd-shutdown-and-restart-recovery)

## Configure the integration

Lazy loads [scoper-lua](https://github.com/abhi-k9/scoper-lua) at startup.
This configuration enables automatic filtering and sets `scoper.executable = false`
by default. A headless Neovim process prepares the database. No CLI is needed.
This setting also skips automatic executable discovery through
`SCOPER_EXECUTABLE` and `PATH`. To opt into a [companion worker](https://github.com/abhi-k9/scoper-lua/blob/0a1ea6df90b6ddf11fbfff138cd0bc4a48584437/docs/neovim.md#standalone-companion-and-shared-state),
set `scoper.executable` to the absolute path of a trusted, compatible Scoper
CLI in your personal settings. If the executable is missing or incompatible,
Scoper falls back to Neovim. Remove the setting and restart to return to the
default worker.

The following `local.lua` example deliberately chooses `selected` mode to keep
the full build available to clangd even when searches are restricted. To
filter the build too, use `filtered`. The root resolver prefers the enclosing
Git checkout and falls back to a CMake project. Adjust the paths for your machine.

```lua
return {
  project = {
    root = function(ctx)
      return vim.fs.root(ctx.cwd, { ".git", "CMakeLists.txt" }) or ctx.cwd
    end,
  },
  scoper = {
    lsp = {
      mode = "selected",
      -- Optional: explicit argv. Otherwise an existing clangd argv is inherited,
      -- with { "clangd" } as the fallback.
      cmd = { "/opt/llvm/bin/clangd", "--log=error" },
      -- Base flags remain separate from compiler-execution trust.
      clangd_args = { "--background-index", "--clang-tidy" },
      query_drivers = { "/opt/toolchain/bin/aarch64-linux-gnu-g++" },
    },
    compilation_database = { path = "out/debug/compile_commands.json" },
  },
}
```

Direct plugin users pass the `scoper` table to `require("scoper").setup()`.
`project.root` there is a path or `function(cwd)`; the host's top-level
`project.root` receives the richer settings context shown above. The host shares
its project resolver with Scoper when no Scoper-specific root is supplied.

| `lsp.mode` | Command/database behavior | Automatic integration |
| --- | --- | --- |
| `"disabled"` | Releases owned configuration; manual reload does nothing. | Off |
| `"native"` | Leaves existing clangd configuration and its native database discovery untouched. | Off |
| `"selected"` | Points clangd at the selected complete database; search scope has no effect. | On |
| `"filtered"` | Uses an immutable filtered copy while scope is enabled and has includes or exclusions; otherwise uses the selected full database. | On |

With no explicit mode, legacy `lsp.clangd=true` means automatic filtered
integration. `lsp.clangd=false` keeps automatic integration off, while explicit
`:ScoperLspReload` and `clangd_cmd()` remain available for compatibility. This
legacy manual behavior differs from the explicit `"disabled"` mode. Switching to
`"disabled"` or `"native"` cancels outstanding managed reloads, including manual
requests, even if integration is enabled again before preparation finishes.

With the shipped defaults, turning `:ScoperToggle` OFF stops filtering.
Clangd keeps running and uses the complete selected database. A saved or
configured build still takes priority over the database at the project root.
If Go to Definition still fails, check that clangd is attached and the
database entries contain valid paths and compiler flags. Indexing the
larger set of files can take time.

`lsp.clangd_args`, `extra_args` and `query_drivers` append to an inherited or
explicit argv. In managed modes the executable must accept clangd options directly. Selecting a database replaces an existing
compilation-directory flag with one or two leading dashes and a joined or separate
value. `cmd_env`,
`cmd_cwd`, detached behavior and other server configuration remain intact. A
custom function-valued `cmd` can remain entirely under user ownership through
native/disabled mode; selected/filtered integration requires explicit argv.

The host normally supplies `clangd --log=error` before Scoper appends
its flags. A custom `cmd` supplies the whole base command. Use a single
[logging override](../configuration/tooling-configuration.md#clangd-logging-and-position-encoding)
when checking which compilation database the server loaded.

Scoper's default `clangd_args` are `--background-index`, `--clang-tidy`,
`--completion-style=detailed` and `--header-insertion=iwyu`. These server
options can repeat flags already in the inherited command. Set
`clangd_args = {}` when the existing command should supply all base flags, or
provide a replacement list deliberately. List replacement affects that option,
not the inherited command itself. A managed compilation-directory argument takes
precedence over `.clangd`'s `CompileFlags.CompilationDatabase` search setting;
other `.clangd` configuration, including added compiler flags, still applies.

**Review `query_drivers` before enabling it.** Clangd may run any matching
compiler to discover system headers. Prefer exact paths to trusted
executables. If you need globs, use one per list entry. Scoper rejects a
comma inside an entry because clangd would treat it as a separate permission.

In selected and filtered modes, Scoper resolves a bare `clangd` with any
extra flags at each launch. An explicit absolute command wins. Otherwise
Scoper searches absolute entries in the server's `cmd_env.PATH` or the
editor's current PATH, in order. It skips workspace executables and links
into the workspace.

On Windows, Scoper recognizes a loaded Mason installation at its configured
bin directory. It prefers a native `clangd.exe` there, then uses the current
installation receipt to find the package's native executable behind
`clangd.cmd`. Scoper leaves the wrapper and both environments alone.
A missing or invalid receipt leaves later PATH entries eligible. A running
client keeps its executable until restart. Use `:ScoperLspReload` after a
package change, including an upgrade from another editor.

For **no trusted clangd on PATH**, check the
[plugin revision and server path](../workflows/troubleshooting.md#scoper-after-an-update). Keep
`query_drivers` empty unless you intend to authorize compiler queries separately.

## Choose the source database

At 100 columns or wider the global statusline shows the enabled scope and
the selected build independently. Left-click either to open `:ScoperShow`
and press `b` to choose a build. Right-click to [inspect the active file](#inspect-compilation-commands).
On a narrow screen use `<leader>wp` and `<leader>ci`.

| Label | Meaning |
| --- | --- |
| `dir:Debug` | Scoper selected a `compile_commands.json` inside a directory named `Debug`. The name alone cannot establish the compiler's build type. |
| `db:release.json` | A named database. Two files in the same folder can represent different builds. |
| `DB:root` or `DB:external` | The conventional database is at the project root, or the selected file is outside the project. |
| `DB:selected` | The label is too long or contains characters unsuitable for the statusline. |
| `DB:saved` | In `native` or `disabled` mode, a saved `:ScoperDatabase` choice is available for inspection. Scoper does not verify the file or direct clangd to use it in these modes. |
| `DB:?` or `DB:!` | Discovery is ambiguous, or the selection is missing, invalid or stale. Check `:ScoperShow` for details. |

On POSIX a backslash is part of the name. For example, a build folder
named `out\Debug` can show `DB:selected` because the label cannot display
that character. Check the full path in `:ScoperShow`.

With no selection the build hint stays blank. The label refreshes on Scoper
changes, writes to `compile_commands.json` or the selected JSON file in
Neovim, and clangd attachment. After an external change, check the panel
for current details. Redrawing the bar uses a cached label. A pending
right-click is ignored if the window, buffer or filename changes before
the inspector opens.

If your build generates `out/debug/compile_commands.json`, run
`:ScoperDatabase out/debug/compile_commands.json` from Neovim. The path is
relative to the Scoper project root. Open `<leader>wp` (`:ScoperShow`) and
press `b` to choose a discovered build or enter a custom file or directory.
The panel shows the resolved database, preparation state and entry counts.
Press `r` to refresh, `x` to cancel running preparation or `q` to close.
Use `<leader>wi` (`:WorkspaceInfo`) for the saved choice alongside the
effective source. Both reports are snapshots.
`:ScoperDatabase!` clears the saved choice and resumes configured discovery.
It leaves the original file intact.

The host also supports [external Clang files](../configuration/tooling-configuration.md#external-clang-files-per-project)
per project. `:ClangFormatFile` and `:ClangTidyFile` keep their own selections
when the build changes. `:ClangTidy` uses the original build for a standalone
check. These commands belong to this Neovim config.

Resolution order is the persisted explicit build selection (if any), then a
configured resolver/path, then candidates:

```lua
compilation_database = {
  -- A file or directory; relative paths resolve against the project root.
  path = "/external/build/debug/commands.json",
  -- Alternatively, an ordered priority list ({} disables discovery):
  -- candidates = { "out/debug", "generated/cdb/compile_commands.json" },
  -- Alternatively, a main-editor callback returning a path or false:
  -- resolver = function(snapshot) return choose_build(snapshot.root) end,
}
```

Callbacks receive a copy of the project state and run in the editor.
Keep them cheap and stable for the same project and build. A resolver
takes precedence over `path`. Return a path to select it, `nil` to try
candidates or `false` to stop. Without a resolver, `path=false` stops discovery. A
missing explicit file is reported without silently falling back to another
configuration. There is no automatic recursive scan. Built-in candidates are
`compile_commands.json`, `build/compile_commands.json`,
`out/compile_commands.json`, and sorted immediate `cmake-build-*` directories.
Directory links matching that name are eligible, and aliases of the same database
count once. Discovery reads in batches and stops at 4,096 entries or 256 candidates, including
the three fixed locations. Exceeding either automatic limit returns no selection
and a reason asking for an explicit path; it does not truncate the list and
silently choose a build. An explicit path bypasses scanning. A configured list
also has a 256-entry maximum and is validated as configuration. An explicit
ordered list establishes priority. New explicit modes
refuse ambiguous default discovery; legacy boolean integration retains its
previous first-match priority. Set a path to resolve ambiguity.

For a large project directory or slow filesystem, selecting a known database
also avoids enumerating the root's entries during discovery. Status and command
preparation share a resolution within each operation; independent operations
still resolve afresh so changed build selections and resolver results remain
visible. This does not add a persistent discovery cache.

clangd accepts a directory containing `compile_commands.json`. If a selected
source has another filename, Scoper publishes a full immutable copy named
`compile_commands.json` in its cache. For a renamed source, full and filtered copies have separate cache
keys, so toggling Scoper can reuse the appropriate result. Filtering preserves each kept
entry's original arguments, command, directory and other fields, including
relative-file semantics. An include containing only headers can produce zero
translation units; status reports the kept/total counts. Scoper invents no
compiler standard or header-to-source relationship.

See [state and scope contracts](scoper-core-notes.md) for persistence
conflicts and the project-state schema.

## Inspect compilation commands

Open this guide with `:ConfigHelp compile`. In a named source buffer press `<leader>ci`, right-click the statusline
scope or build, or press `i` in `:ScoperShow`. The current-file command
`:ClangCompileInfo` delegates to `:ScoperCompileInfo`. No running language
server is required.

Use `<leader>cI` (capital I) to start `:ScoperCompileInfo` with the cursor
ready for a path. Press Tab to complete it and Enter to inspect. For example,
`:ScoperCompileInfo src/main.cpp` checks a project-relative file without
opening it. Absolute paths work too. Escape spaces with a backslash.

| What to check | How to read the result |
| --- | --- |
| Recorded command | Cycle through entries with `]c` and `[c`. Compare the working directory, defines and include paths in database order. Switching entries changes only the view. |
| Scope and preparation | A recorded file can be excluded from a filtered build. In `selected` mode search exclusions leave the build intact. `pending` means there is no current copy, and `stale` means an older one remains. Check `:ScoperShow` for progress. |
| No exact entry | For a header, check an including source. Clangd can borrow a command or use fallback flags. For a missing or ambiguous build, choose one with `b` in `:ScoperShow`. |
| Flags clangd actually used | Compare the record with [clangd's command for the file](../configuration/tooling-configuration.md#inspect-build-flags). Multiple entries, header inference and `.clangd` rules can change the result. The default error-only log usually omits the command. |

Search the visible entry with `/`. Press `r` to reread the database and
`q` or Esc to return. Inspection never runs a command, expands variables,
reads response files or starts preparation. Treat parsed flags as hints.

**Keep flags and paths private.** `yc` copies the argument array when
available, otherwise the command string, to the unnamed register. It can
sync to your clipboard. `:DiagnosticShare` omits the commands. Review logs,
full dumps and screenshots separately.

## Refresh, startup and ownership

The adapter watches the selected source's parent directory to notice atomic
replacement. Changes are debounced (`lsp.debounce_ms=500` by default).
`FocusGained` compares file identity/timestamps as a fallback for unavailable
watchers. `lsp.watch=false` disables the filesystem watcher while retaining that
focus check. `:ScoperLspReload` is always available in selected/filtered and legacy
manual modes. It intentionally requests a restart; automatic reloads avoid one
when output and argv are unchanged. Scoper restarts only the active project's
clangd clients and preserves its existing graceful-exit/duplicate-client guards.

Windows 8.3 aliases, directory symlinks and junctions can identify the
same running project. A nested Git checkout or linked worktree keeps its
own server. An external generated source can be in scope without giving
Scoper control of another checkout. For a rootless client, configure a root
marker or use `startup = "prepare"` so Scoper can check the buffer first.
Keep logical include paths consistent with the compilation database.

The default `lsp.startup="fallback"` starts immediately with an intact previous
filtered output, or the full selected database on a cold cache miss, then refreshes
in a worker. A source with a custom filename needs a cache copy first; until it
is ready, fallback startup retains native discovery and reports that condition
instead of pointing clangd at a directory containing a differently named file. Status distinguishes pending versus ready output. For strict first
attachment use:

```lua
lsp = { mode = "filtered", startup = "prepare", prepare_timeout_ms = 5000 }
```

This gates `vim.lsp.enable()` through its asynchronous root callback while
preparing the filtered database. The same `startup="prepare"` policy is supported
in selected mode and waits for a required full copy, or immediately accepts a
canonical selected database. Concurrent buffers share preparation. A delayed root callback is ignored if the
buffer has been deleted or the integration has been reconfigured. Scope/build
changes retry preparation within the original timeout budget. The editor
stays responsive. If preparation fails, times out, or has no usable filtered
output, the buffer stays unattached and reports the reason; retry with
`:ScoperLspReload` after correcting it. This strict policy never falls back to
expensive synchronous filtering on worker startup failure. Ordinary compatibility
reloads can instead filter in the main editor after a worker failure and warn
once; that fallback can pause the UI on a large database. The editor checks the
worker reply and the published file’s generation before passing its path to clangd. A timed-out worker may still
finish its immutable cache object for a later retry. Native/manual client start
APIs that bypass `vim.lsp.enable()` are outside this startup gate's contract.

The synchronous compatibility API also checks its captured project, scope and
database selection after cold filtering. A changed context retries once; repeated
changes return no filtered directory. Callers can then use the current unfiltered
selection rather than hand clangd an obsolete filtered build.

`setup()` disposes old automatic listeners/watchers before configuring the new
integration. The host also reconciles final `lsp.servers.clangd` options before
activation through `require("scoper.lsp").reconfigure()`, without reloading scope
state. Disposal restores command/root providers only while they still
match Scoper's owned values, preserving later user replacements. Global cwd,
project, scope revision and build-selection checks prevent obsolete asynchronous
results from restarting a new context's clients. Those checks remain active
through graceful-exit polling, before any buffer is reattached. Workers sort JSON object keys before hashing the filtered database. Identical
commands retain their object path across workers, including argument order.
Old immutable cache objects are
retained because another editor may still read them; close relevant editors
before manually removing `stdpath("cache")/scoper`.

## Inspect and verify

For a project using a compilation database, open an ordinary C++ source
file included in the selected build.

- [ ] Run `:ScoperShow`. Check the project and resolved source against the
  database your build generated. If a different build wins, [check the saved selection](#choose-the-source-database).
- [ ] In filtered mode, refresh with `r` after preparation finishes.
  Check that the retained entry count makes sense for the scope.
  If it is unexpectedly zero, use `:ScoperExplain` with the source path
  and inspect the matching rule.
- [ ] Close the panel. If clangd should be active, run `:checkhealth vim.lsp`
  in the source file. Look for an attached clangd client. Try `gd` on
  a project symbol whose definition depends on the selected build.
  If preparation succeeded but navigation fails, [check client startup](../workflows/troubleshooting.md#scoper-after-an-update).

`require("scoper").status_snapshot().lsp` (or
`require("scoper.lsp").status()`) returns a copy with mode, selected source and
provenance, freshness, reason, kept/total counts, worker outcome/timing, startup
state and effective argv. `:ScoperShow` and `:DiagnosticDump` present this public
state. Status snapshots are safe to modify without changing live integration.

Targeted tests cover explicit/external/nested/ambiguous builds, arbitrary source
filenames, unchanged original entries, inherited argv/environment, compiler trust,
source replacement/focus refresh, ownership restoration, prepare completion and
timeout. Existing tests cover malformed/changing sources, immutable publication,
relative compilation entries, cache integrity, asynchronous races and selective
restart behavior.

Primary interface references:

- [clangd compilation databases](https://clangd.llvm.org/design/compile-commands#compilation-databases)
- [clangd compile-command design](https://clangd.llvm.org/design/compile-commands)
- [clangd system headers and query-driver trust](https://clangd.llvm.org/guides/system-headers)
- [Neovim asynchronous LSP roots](https://neovim.io/doc/user/lsp/#lsp-root_dir())
- [libuv filesystem-event caveats](https://docs.libuv.org/en/v1.x/fs_event.html)

### Concurrent database requests

Equivalent requests in the same editor can share a running worker. Each
request checks its own project, source and output before using the result.
Switching builds during preparation supersedes obsolete work. Closing the
editor cancels outstanding workers. Delayed clangd launches stay with the
project that prepared their command.

The [worker benchmarks](https://github.com/abhi-k9/scoper-lua/blob/0a1ea6df90b6ddf11fbfff138cd0bc4a48584437/docs/cdb-performance.md)
separate cold preparation, cache hits, worker memory and time to the first
database-dependent diagnostic for both worker types.

### Interrupted database writes

If a generator temporarily writes partial JSON, automatic preparation keeps
the active client attached. Finish the build and retry with `:ScoperLspReload`.
A stale status can also indicate that a cached object was removed.
An unchanged automatic refresh keeps the warm client.
See the [paired benchmarks](https://github.com/abhi-k9/scoper-lua/blob/0a1ea6df90b6ddf11fbfff138cd0bc4a48584437/docs/scale.md)
for mixed project and external generated sources.

### Slow clangd shutdown and restart recovery

Open `:WorkspaceInfo` or `:ScoperShow` to check the restart state. For
example, **Client #42 · exit sent · registered** means Neovim sent the
exit notification and still lists client 42. The number identifies a
client in this editor. Never use it to signal an operating-system process.

By default Scoper gives Neovim five seconds for a graceful stop, then
observes exit for up to fifteen more seconds. Neovim can terminate the
transport at the first deadline, which can interrupt index writes. Repeated reloads during shutdown share the
same stop. A `stalled` report means polling has ended. Scoper keeps the
project free of duplicate launches and can resume once after a delayed
managed exit. It checks that the old process exited and Neovim removed the
client before requesting a replacement. If exit happens during a database
refresh, that refresh retains the buffers and uses the latest selection.
Switching projects drops the old targets.

If a reload warns that Scoper cannot execute an absolute clangd path, the
running client stays active. Correct the path and retry `:ScoperLspReload`.

Save edits and inspect `:checkhealth vim.lsp`. Refresh the panel with `r`.

| Restart state | Next step |
| --- | --- |
| `stopping`, `exiting` or `stalled` | Wait for exit and deregistration. If the client remains, check `:messages` and the exact editor and process. Avoid duplicate launches, repeated force stops and deleting live index files. |
| `refreshing` or `waiting_for_database` | Finish generating the selected database. If service has not resumed after exit and refresh, retry with `:ScoperLspReload`. |
| `attaching` or `attached` | Check the replacement client ID. Scoper waits up to `exit_timeout_ms` for initialized clients on eligible buffers. |
| `unattached`, `exited` or `failed` | Check initialization errors in `:messages` and the selected build. Correct the problem and retry with `:ScoperLspReload`. |
| `idle` | Check automatic activation and buffer eligibility in `:WorkspaceInfo`. |

The [standalone clangd reproduction](https://github.com/abhi-k9/scoper-lua/blob/0a1ea6df90b6ddf11fbfff138cd0bc4a48584437/docs/clangd-shutdown.md)
explains why a successful exit log can precede a stalled shutdown.

Files in large-file mode intentionally stay detached. Scoper skips them
during restart verification, including hidden files. A reread below the
size limit makes the buffer eligible again. An optional Lua
`scoper.lsp.reattach_filter(buf)` can exclude additional buffers from
restart checks. It does not control initial attachment.

Configure `scoper.lsp.shutdown_timeout_ms` and `scoper.lsp.exit_timeout_ms` in
personal host settings, or `settings.lsp` in `.scoper.json` (integer milliseconds,
1–600000 each). See [Scoper startup and refresh](https://github.com/abhi-k9/scoper-lua/blob/0a1ea6df90b6ddf11fbfff138cd0bc4a48584437/docs/neovim.md#startup-and-refresh) for details.
A Windows forced-stop exit notification alone is not proof of a clangd crash.
Neovim also logs clangd stderr at ERROR even when the embedded clangd message is
informational (`I[...]`); investigate actual `E[...]` messages separately.
