# Scoper project, scope and state contracts

Use `<leader>wp` (`:ScoperShow`) to inspect a project. If you are setting up
your first scope, [try a small example](../getting-started/quick-start.md#scope-a-large-project).
For development, start with the [scoper-lua plugin spec](../../lua/plugins/scoper.lua).
The similarly named `scope.nvim` handles tab-local buffers.

| Question | Where to look |
| --- | --- |
| Which project owns my saved state? | [Project root](#project-identity-and-configuration) in `:ScoperShow` |
| Why did a file appear in a search? | [Membership rules](#search-membership) and `:ScoperExplain` |
| What should a plugin read when the scope changes? | [Snapshots and events](#snapshots-revisions-and-events) |
| Why are my edits visible only in this editor? | [Save results and conflict recovery](#persistence-and-conflict-recovery) |
| Which database does Scoper select? | [Build selection](#selecting-a-build) and [integration mode](scoper-integration-notes.md#configure-the-integration) |

## Project identity and configuration

Without an override, the project is the **global** working directory (`:cd`).
Scoper has one active project per editor. Changing a window or tab directory
with `:lcd` or `:tcd` leaves that project, its state file and its filtered
database cache in place.

Lazy already calls `setup()` with the [host defaults](../../lua/plugins/scoper.lua).
To give Scoper its own project root, merge this example into your
[`local.lua`](../configuration/customization.md) and restart.

```lua
return {
  scoper = {
    project = {
      root = function(global_cwd)
        return vim.fs.root(global_cwd, { { ".git", "CMakeLists.txt" } }) or global_cwd
      end,
    },
  },
}
```

`scoper.project.root` accepts a path or a function of the global directory.
The nested list gives both markers equal priority, so the nearest directory
containing either wins. With a flat list, Neovim checks every ancestor for
`.git` before it tries `CMakeLists.txt`.

The host's top-level [`project.root`](../configuration/customization.md#project-context-and-trust)
receives a context table instead. Scoper uses the shared resolver when its own
setting is absent. A Scoper resolver returning `nil`, `false` or an empty string
uses the global directory. Resolvers run in the main editor and
workers receive captured serializable inputs. Scoper reads a declarative
[.scoper.json](scoper-project-config.md) at the configured root; it never executes
project-local Lua configuration.

Each `setup(options)` call resolves [settings in precedence order](scoper-project-config.md#precedence-and-supported-settings)
from scratch. Dictionaries merge. Lists replace earlier values, even when
empty. Use `patch(options)` to keep the existing local settings and change
only selected options. Both calls preserve the current project's in-memory
state. A change to `default_excludes` applies to future scopes. For a failed
save, see [conflict recovery](#persistence-and-conflict-recovery).

Inspect `require("scoper").config` for effective configuration and
`require("scoper").status_snapshot()` for a copied runtime status. Use
`:ScoperShow` for a readable panel containing project, revision, persistence and
database information. The workspace mapping `<leader>wp` opens it. Press
`s` to switch scope, `b` to choose a build or `i` to inspect a command.
The [statusline](scoper-integration-notes.md#choose-the-source-database) uses
`require("scoper").build_status()` for the most recently resolved file and
its compact label. Scope and freshness come from the event-time snapshot.
The `<leader>wi` report shows
the source window's inclusion rule and any exclusion that vetoed it.
The optional Neo-tree filter and markers share up to 8,192 file decisions
per captured scope. A scope change or toggle discards the cached decisions.
A local `:tcd` keeps the current project. If you follow it with a global
`:cd` to the same directory, Neo-tree checks the project before filtering
its first scan or drawing the root label, even if Neovim skips `DirChanged`.
If `ScoperChanged` fires during a match, the adapter discards the pending
filter result or label. The next refresh uses the new scope. To check a
missing file, compare `:ScoperShow` with the tree root and use
`:ScoperExplain` on the file.

## Search membership

To include a literal directory named `lib[ab]`, pass its absolute path
while it exists. A relative `lib[ab]` is a class pattern for `liba` or
`libb`. Use `:ScoperExplain` to check a representative file.

Relative include globs start at the literal project directory. For example,
`src/**/*.c` still searches only `src` in a project named `repo[ab]`.

See the [glob cheatsheet](glob-cheatsheet.md) for patterns and Scoper/Grug-Far examples.
In Neo-tree, enable markers to see excluded entries, or filtering to hide them.
Both options use the same scope rules. [Scope markers](../configuration/search-session-configuration.md#optional-scoper-markers-in-neo-tree) · [Scoped-only view](../configuration/search-session-configuration.md#optional-scoped-only-neo-tree-view)

Includes accept directories, individual files and globs. For example:

```vim
:ScoperAdd src/ include/public.h tests/**/*.cpp
:ScoperExclude **/generated/**
:ScoperStatus
```

If the status is OFF, run `:ScoperToggle` to enable filtering. An ON scope
already uses the new patterns.

Run `:ScoperExplain` on the current file or pass a path relative to the
project root. For example, `:ScoperExplain src/generated/a.cpp` shows
which rule excluded the file even when `src` is included. If the file
is in scope but missing from search, check the picker's hidden-file and
ignore settings. The host's `search.telescope.exclude_dirs` applies to its
ordinary search shortcuts. Scoper has a separate exclusion list, which
includes `**/node_modules/**` by default. [Search settings](../configuration/search-session-configuration.md)

`ScoperAdd` completes ordinary file/directory prefixes from the loaded project,
including after a window-local directory change. Its no-argument directory prompt
uses the same glob guard. Once the argument contains
glob syntax (`*`, `?`, `[` or `{`), automatic and Tab completion return no
filesystem suggestions. This avoids recursive scans while typing `**/*.cpp`;
Enter still stores the glob unchanged. A debounce would only postpone the
synchronous filesystem scan, so completion skips glob expansion instead.

Command-line paths with spaces use Vim escaping (`my\ dir`). Includes added by
the user expand `~` and environment variables, are stored relative to the
project when possible, and are deduplicated by path identity. Missing paths
remain selected with a warning, so a generated directory can appear later.
Excludes remain glob strings; invalid patterns are refused. Excludes match
project-relative paths for includes inside the project. For an outside include,
relative excludes use that include's directory or a glob's deepest literal
ancestor. If several outside includes admit the same file, an exclusion from any
of their bases wins. External searches apply those rules to each result and may
scan more candidates. Symlinks retain their logical spelling; they are not canonicalized to
their target. Backend link-following policy remains a separate choice.

**Disabled scoping is unrestricted** and ignores exclusions. When enabled,
empty includes admit everything but exclusions always take precedence. An
exclude-only scope searches the project minus those paths; compilation-database
filtering applies the same predicate to all entries, including outside files.

The shared `scoper.scope` module is stateless:

```lua
local Scope = require("scoper.scope")
local matches = Scope.compile({ include = { "src/**/*.c" }, exclude = {} }, root)
local query = Scope.query({ include = { "src/**/*.c" }, exclude = {} }, root, true)
```

`compile()` captures an exact `matches(path)` predicate. `query()` returns:

| Field | Meaning |
| --- | --- |
| `restricted` | Whether the scope imposes include/exclude restrictions. |
| `roots` | Existing file/directory search roots; `nil` for unrestricted queries. |
| `matches`, `in_scope` | The same captured exact membership predicate. |
| `excludes` | A copy of active excludes; empty for unrestricted queries. |
| `missing` | Includes without an existing literal search root. |

`compile()` evaluates the supplied definition directly: empty includes admit
every path before applying excludes. `query()` returns an unrestricted predicate
and no roots only when disabled or both lists are empty. Exclude-only queries
use the project root as their search root. Use `query()` for search adapters.

A file contributes its own path. A glob contributes its deepest complete literal
ancestor; glob expansion never triggers an unbounded discovery walk. Search
adapters apply the exact predicate as well as the bounded roots. A restricted
query with no usable roots is refused instead of silently searching the whole
project. The CDB filter uses the same matcher. `State.active_dirs()` remains a
directory-only compatibility accessor; new adapters use `State.query()`.

Search roots bound where a backend looks, but a glob's literal ancestor can
contain out-of-scope files. Exact filtering constrains returned results, not
filesystem access by the search tool. Scoping is a selection policy rather
than an access-control boundary.

## Snapshots, revisions and events

`require("scoper").snapshot()` returns a deep-copied view:

```lua
{
  root = "/project",
  scope = "default",
  revision = 12,
  enabled = true,
  definition = { include = { "src" }, exclude = {} },
  database = "/build/compile_commands.json", -- nil when not selected in state
  result = { applied = true, persisted = true, reason = "saved" },
  unsaved = false,
}
```

Mutating this snapshot cannot change live state. `scoper.state.context()` supplies
the comparison identity (`root`, `scope`, `revision`, `database`) for delayed
operations. Revision increases monotonically for accepted changes and project
loads, including changes to a scope that keeps the same name. Scope-sensitive
management selectors cancel if their captured revision changes while they are
open. Search pickers instead retain the exact query captured when opened;
changing the active scope does not retarget an already-open picker.

The existing `User ScoperChanged` event has `args.data` containing:

- `root`, `scope`, `revision`, `database`: the new context;
- `reason`: for example `scope`, `enabled`, `database`, `load`, `refresh` or
  `restore_unsaved`;
- `changed`: the affected categories (`scope`, `enabled`, `database`, `project`);
- `persistence`: a copied result with `applied`, `persisted`, `reason`, optional
  `error`.

Consumers should capture snapshots and use supported mutators. The old mutable
`State.state`, `active_scope()` and `scope(name)` accessors remain for compatibility;
direct writes through them do not participate in revision tracking and are not
the supported integration API. Existing `build_matcher()` delegates to the
stateless matcher.

## Persistence and conflict recovery

Scoper saves the active scope, include and exclude lists, enabled flag and
build selection in [per-project state](../workflows/state-files.md#scoper).
The enabled flag and build selection apply to the project across all its
named scopes. The optional `.scoper.json` file supplies [project defaults](scoper-project-config.md).

In scoper-lua, `session.lua` tracks edits and revisions. `state.lua` connects
that session to Neovim notifications and events. `store.lua` handles the
on-disk schema, backups, content comparisons and atomic writes.
Saved state includes `schema_version = 1`. Files without a version migrate on their next successful
save. An unsupported schema is never overwritten; Scoper keeps the current project state on a failed reload, uses defaults
on first load, and reports `unsupported_schema` until an explicit reload can read supported
data. Keep the original file or upgrade Scoper instead of deleting unfamiliar
fields to force a save.

The state root must be a JSON object. Arrays (including `[]`), scalars and
empty files and malformed JSON follow the corruption-recovery path: preserve a uniquely named
`.corrupt-*` backup before using defaults. If that backup cannot be created,
saves stay blocked until a successful explicit reload. An empty object `{}` is
valid and receives the normal defaults; unknown object fields remain intact.

Mutators preserve their legacy count/boolean returns and add a result at the
end. For example, `State.add_paths()` returns `count, missing, result`,
`remove_paths()` returns `count, result`, and `new_scope()` returns
`accepted, error, result`. `clear_active()`, `set_enabled()`, `toggle()` and
`set_database()` return a result directly. `State.save()` remains
`saved, result`. With explicit arguments, public
`scoper.add/remove/exclude/remove_exclude/new/use/clear/toggle/select_database`
return the result; batch `delete` returns `{ deleted, errors, outcomes }` with
each named result. No-argument selector forms are asynchronous and return `nil`
before a choice is made; use the resulting state event or invoke an explicit
mutator when the caller needs a synchronous outcome.

| Result | Meaning |
| --- | --- |
| `applied=true, persisted=true, reason="saved"` | The in-memory change was saved. |
| `applied=true, persisted=false, reason="conflict"` | The other writer's state is intact; this editor retains its changes. |
| `applied=true, persisted=false, reason="io_error"` | The change is session-local; fix the cause and retry saving. |
| `reason="unsupported_schema"` | The store uses an unsupported schema and saves are blocked. |
| `applied=false, reason="unchanged"` | A count-based mutation did not change the scope. |
| `applied=false, reason="invalid"/"exists"/"missing_scope"/"last_scope"` | The request was refused. |
| `applied=false, reason="unsaved"` | Reload would discard local changes. |

`persisted` tells you whether that operation reached disk.
`snapshot.unsaved` tells you whether this editor still has pending edits.
Use these fields in code so a wording change in a notification cannot
break your integration. An accepted edit still emits the change event
when saving fails, so local search and clangd can reflect it immediately.

Cooperating editors serialize compare-and-publish using an owner-marked lock.
Scoper checks for a dead writer only when the lock records the local hostname.
If a lock belongs to another host, or predates hostname tracking, confirm the
writer has stopped before removing a leftover lock directory. Use separate
Neovim data directories for containers with the same hostname and separate PID
namespaces.

If another editor saved first, Scoper refuses a stale write. When this
editor has no pending edits, it refreshes before the next change or the
next Find, Grep or Replace query. Otherwise it keeps local edits in memory,
even when you switch projects. Returning to the project restores those
edits and the original saved version used for comparison.
**Exiting the editor loses any unsaved scope changes.**

`:ScoperReload` resolves the configured root again, even if cwd has not changed.
Switching roots loads the new project's settings and state. At the same root,
it reloads saved state and protects unsaved edits. Use `:ScoperConfigReload`
to reread settings there.

`:ScoperReload!` discards unsaved edits in the current project. If the reload
itself changes roots and recovers edits in the destination project, Scoper
protects them even on that forced call. Inspect `:ScoperShow` and preserve any
work you need before repeating the command.

### Reconcile two editors

- [ ] Keep the editor with unsaved changes open. In `:ScoperShow` confirm
  the project root and record your changed rules and build selection
  outside the editor. Compare them with the other editor’s saved version.
- [ ] Stop editing the project in the other instance. Only after preserving
  the changes you need, run `:ScoperReload!` to discard the stale local
  version. Check that `:ScoperShow` now shows the saved project and scope.
- [ ] Reapply the wanted changes. Confirm there is no save warning, then
  check the result from a fresh editor in the same profile and directory.
  If another conflict appears, keep the unsaved editor open.

The API for the forced reload is `require("scoper").reload({ force = true })`. Retrying
`require("scoper.state").save()` after an ordinary I/O failure can persist local
changes; a conflict requires an explicit reload and reconciliation. `State.load()`
is retained as a lower-level, unconditional compatibility operation; callers
that need discard protection should use `reload()`.

## Selecting a build

| Intent | Command |
| --- | --- |
| Select a build | `:ScoperDatabase /external/build/compile_commands.json` |
| Inspect the current selection and integration status | `:ScoperDatabase` |
| Inspect saved commands for a source file | `:ScoperCompileInfo [path]` or [use the shortcuts](scoper-integration-notes.md#inspect-compilation-commands) |
| Clear the saved selection | `:ScoperDatabase!` |

The path is project-wide and persists independently of the named scope. A missing
database may be selected before a build generates it. Clearing selection returns
to the configured resolver/candidates; it does not delete source or cache files.
See [Scoper integration](scoper-integration-notes.md) for selection precedence,
modes, source refresh and compiler-execution trust.

## Verification

The regression suite covers legacy state I/O and simultaneous native writers,
snapshot isolation, revisions/events, explicit reload, newer-schema refusal,
failed-save project switching, setup versus patch semantics, file/glob query
plans, outside roots and logical symlinks. From the config repository root, run the locked plugin's specs.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run_scoper.lua tests/state_contract_spec.lua
nvim --headless --noplugin -u NONE -i NONE -l tests/run_scoper.lua tests/scope_query_spec.lua
```

For Neovim's directory and event behavior, see
[`getcwd()`](https://neovim.io/doc/user/vimfn/#getcwd()),
[`DirChanged`](https://neovim.io/doc/user/autocmd/#DirChanged) and
[`nvim_exec_autocmds()`](https://neovim.io/doc/user/api/#nvim_exec_autocmds()).

## Search and database performance

Scoped grep reuses the membership decision for consecutive hits with the same
parsed filename. The cache lives with the picker’s scope snapshot. Each matching
line keeps its own text and coordinates.

For nested in-project ripgrep operands such as `src` and `src/detail`, the
picker skips the child during the parent walk and still passes the child as an
explicit search root. This avoids duplicate hits and preserves access to an
explicitly included directory under an ignore rule. External operands, literal
paths that require fzf to change its working directory, and custom finder
commands that Scoper cannot safely extend retain their original traversal.

Compilation-database filtering reuses a bounded set of decoded and normalized
working directories, including when commands from several builds alternate.
It preserves command order and duplicate entries for each source file.

The scope matcher checks simple directory exclusions such as `**/target/**`
together in one pass over the relative path. This excludes `src/target/a.c`
while still admitting a file named `src/target` under the same include rules.
For large literal include lists, it indexes project-relative roots and checks
whole path components. For external files it evaluates every admitting root,
since the same exclusion can have a different relative path under each root.
Telescope Find reuses normalized paths when checking a row for a `.git`
component under a known root.
