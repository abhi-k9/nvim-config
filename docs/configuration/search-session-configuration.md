# Search, selection and session policy

Run `:WorkspaceInfo` in the file you're working on. Compare **Window cwd**
(the working directory for this window), **Global cwd**, **Configured project
root** and **Ordinary search roots**. Use `q` to return to the file.

- If a search runs in the wrong folder, check [search roots](#roots-and-visibility)
  and [directory changes](#changing-directories-after-startup).
- If a file is missing from Neo-tree, check [visibility settings](#roots-and-visibility)
  and the [optional scope filter](#optional-scoped-only-neo-tree-view).
- For tab membership, autosave or restoring your layout, see
  [sessions and global buffers](#sessions-and-global-buffers).

The example below changes the defaults. It searches for files from the
project root, greps from the current directory, turns off automatic session
saves and restores, and shares buffers across tabs. Copy only the fields
you need into [local.lua](customization.md), then restart Neovim.

```lua
return {
  search = {
    find_root = "project",
    grep_root = "cwd",
    replace_root = "cwd",
    hidden = true,
    respect_gitignore = true,
    follow_links = false,
    exclude_dirs = { ".git", "node_modules", ".cache" },
    alternate = { exclude_dirs = { ".git", ".jj" } },
    explorer = { respect_gitignore = false },
  },
  explorer = { auto_open = false },
  sessions = {
    auto_save = false,
    auto_restore = false,
    global_buffers = true,
  },
}
```

## Roots and visibility

By default, file search, text search and replacement use the working
directory of the active window (`"cwd"`). Set `search.root` to change all
three. Use `search.find_root`, `search.grep_root` or `search.replace_root`
to override one action. The config resolves each root when you start
that action.

| Value | Meaning |
| --- | --- |
| `"cwd"` | Active window/tab working directory, including `:lcd` and `:tcd`. |
| `"project"` | Uses `project.root` when configured. Otherwise it uses `scoper.project.root`, with global cwd as the default. |
| `"scope"` | Loaded Scoper project root, falling back to the project root. This does not apply the scope's include/exclude filter. |
| `"file"` | Current file's parent; unnamed/URI buffers fall back to the current working directory. |
| A path or `function(ctx)` | Explicit path/resolver; relative results resolve against the global working directory. The context contains `cwd`, `filename` and `bufnr`. |

Set `project.root` to a path or a function if the global directory is
the wrong starting point. The config does not search parent directories
for repository markers. If both root settings exist, `"project"` follows
`project.root` and Scoper follows `scoper.project.root`. A Scoper resolver
returning an empty string selects the global working directory.

Choosing a search root leaves Neovim's working directory unchanged. Direct
plugin commands such as `:Telescope` use their own options.

On Linux and macOS, Find, Grep and Replace follow symlinks before stepping
up with `..`. See [working directories](customization.md#choose-a-working-directory).
An unresolved parent stops the action. Replace also checks that Grug-far
would start in the selected window's directory. Use `:WorkspaceInfo` to
inspect the resolved roots or errors.

If Scoper status or optional project metadata is temporarily unavailable,
`<leader>fl` starts a fresh grep. Ordinary searches still use their selected
root. A failure resolving that required root continues to stop the search.

If you're searching the right directory but a file is missing, check
`hidden`, `respect_gitignore`, `follow_links` and `exclude_dirs`. Each item
in `exclude_dirs` names a single directory literally. For example,
`.git` excludes a directory named `.git` and keeps `vendor.git`. Lists
replace defaults. Use an empty list to clear extra exclusions. Entries
containing separators or line breaks are ignored.

Use `<leader>ff` for files, `<leader>fg` for live grep and `<leader>fw` for
the word under the cursor. Insert `v` after `f` for alternate visibility.
These searches show the filename first and keep the same root. For example,
`<leader>fvf` can find files under `node_modules` if Git does not ignore them.

Set `search.telescope` for the primary searches, `search.alternate` for
`<leader>fv` and `search.explorer` for Neo-tree. Each setting overrides its
shared `search` value. For compatibility, a missing `search.alternate` field
still reads the corresponding `search.fzf` field before the shared setting.

Use booleans for visibility flags. Invalid types such as JSON `null` or
`"false"` trigger a warning and use the backend default. An invalid
`exclude_dirs` container also falls back to that backend's default list.

The default search profiles differ as follows.

| Search | Hidden | Gitignored | Extra excluded names |
| --- | --- | --- | --- |
| `<leader>ff` | Shown | Hidden | `.git`, `node_modules` |
| `<leader>fg`, `<leader>fw` | Hidden | Hidden | `.git`, `node_modules` |
| `<leader>fvf` | Shown | Hidden | `.git`, `.jj` |
| `<leader>fvg`, `<leader>fvw` | Hidden | Hidden | `.git`, `.jj` |
| Neo-tree | Shown | Shown | `.DS_Store`, `thumbs.db`, `node_modules` |

The search profiles above apply to the listed shortcuts. Raw commands such
as `:Telescope find_files` use Telescope's own options. If you open a file
under `node_modules`, use `<leader>fb` in its tab or `<leader>fB` across
tabs to return to it. The directory exclusion also leaves its diagnostics
visible in `<leader>fd` and `<leader>fD`.

`:ScoperFind` and `:ScoperGrep` use Scoper's own rules. For an explicitly
included directory, check `:ScoperExplain path/to/file` first. A Scoper
exclusion still wins over an include, and the search backend can still
skip hidden or ignored files.

To find a generated file, use `<leader>fa`. It includes ignored files for one
Telescope search using the same root, hidden-file setting, link policy and
directory exclusions as `<leader>ff`.

Link following defaults off for these config-owned ordinary file/grep commands.
Neo-tree's filesystem traversal and search/replace retain their own backend
semantics; the common setting does not promise to change either one. Neo-tree
visibility options and `explorer.auto_open` are read during plugin initialization.
For Neo-tree, `exclude_dirs` supplies `hide_by_name`: it hides matching files as
well as directories. These are filtered entries, not `never_show` entries, so
Neo-tree's `H` toggle can reveal them. They do not limit replacement operations.

If you hide dotfiles, Neo-tree's external search honors explicit
`always_show` names. Clearing or repeating a search can still report
`attempt to compare number with function` in `filter_external.lua`.
A late result can also reopen a closed sidebar and take focus. If that
happens, return to your editing split before typing. For repeated file
searches, use Telescope with `<leader>ff`. [Neo-tree #2132](https://github.com/nvim-neo-tree/neo-tree.nvim/pull/2132)
tracks both issues. See the [cancellation checks](../development/integration-checks.md#verify-neo-tree-external-search)
when updating Neo-tree.

Both file pickers can use extended fzf operators such as `!test cpp$` with
the optional compiled Telescope sorter. It works without the `fzf` executable.
If the build is unavailable, Telescope's Lua sorter still supports fuzzy
search, with different case, ranking and operator behavior.
Scoper's native `:find` fallback uses Vim patterns rather than the fuzzy syntax.

**Before replacing text**, compare `replace_root` with `:pwd`. Grug-far
normalizes paths against the active window's directory and can use it again
later. If the two directories differ, the config refuses to start a
replacement. Change to the intended directory first.

`<leader>sf` requires a saved file. It refuses filenames containing newlines,
trailing whitespace or a literal `$NAME` because Grug-far can reinterpret
the name and target another file. Use Grug-far's own options to filter
replacements. The file and grep visibility settings apply only to searches.

## Changing directories after startup

Use `:cd` to switch the global working directory after `nvim .`. For example:

```vim
:cd C:/work/OtherProject
:pwd
```

On Linux/macOS, substitute the actual directory, such as `/home/me/project` or
`/Users/me/project`. Use Vim filename completion/escaping for paths with spaces.
`:cd ..` moves up and `:cd -` returns to the previous directory.

| Operation | Directory scope | Scoper project with shipped defaults |
| --- | --- | --- |
| `:cd PATH` | Global; clears local cwd for the current window and tab | Follows the global directory, even if the tab already uses that path |
| `:tcd PATH` | Current tab; clears the current window's local cwd | Unchanged |
| `:lcd PATH` | Current window | Unchanged |
| Neo-tree `.` / Backspace | Set selected directory as tree root / navigate up; sidebar cwd is tab-local | Unchanged |

Window-local cwd overrides tab-local cwd, which overrides global cwd. Other
tabs/windows can retain their own local directories after a global change.
`:pwd` shows the active directory; `:verbose pwd` identifies its scope.
`:lua print(vim.fn.getcwd(-1, -1))` prints global cwd, and `:ScoperShow` shows
Scoper's actual project/database state.

If a tab already uses project B, `:cd` to the same absolute path promotes
B to the global directory. Neovim can omit `DirChanged` in this case.
Scoper checks global cwd on the next operation and when Neovim becomes idle.
If a custom root resolver depends on something else that changed, run
`:ScoperReload` to resolve it again. Verify the project with `:ScoperShow`
before changing a build.

`<leader>wi` / `:WorkspaceInfo` reports the source file, window, tab and global
working directories, configured project root and visible Neo-tree roots.
It also shows Scoper's filter state, selected build, resolved clangd database,
preparation status, attached LSP roots and debugging context.
The report also shows unsaved edits, swap status, large-file restrictions,
Tree-sitter highlighting and a [formatting summary](tooling-configuration.md#inspect-formatting-for-this-file).
A requested swap may have no open file yet. If the report says **swap path
unavailable**, save your edits to a new file with `:write {new path}` before
closing the buffer. Even an active swap may lack your latest edits.
See [swap recovery](../workflows/swap-files.md).
Client methods describe current buffer capabilities. Scoper database preparation
and a live clangd attachment are separate checks. For example, a prepared
database can coexist with disabled automatic activation.
It flags different configured and active project directories. Separate root
overrides can make this intentional. With filtering enabled, the Scoper
section also explains whether the source file is in scope. An exclusion
takes precedence over a matching include.
Use `:ScoperExplain <path>` to check another file without opening it.
For ordinary Find, Grep and Replace, the report shows the configured root policy
and resolved path. Actions using the `scope` policy share the same Scoper
snapshot as the build details. The root can differ from the window's
working directory. A search-root callback appears as `computed on invocation`
and runs when you use the command. If the resolved Replace root differs from
the window cwd, the report tells you to change cwd before opening grug-far.
Custom project, debug-root and launch-file callbacks are labeled as computed
when needed. Refresh with `r` after switching the global directory or changing
the file. A closed or replaced source window requires a new report.
Debug context includes the next launch root/file and the active session's name,
type, program and cwd; environment/argument tables are not dumped.
Window cwd and the default debug root are resolved for the original window,
including when it is inactive or in another tab. The report does not substitute
the focused report/picker window's directory for that source context.

Press `r` to refresh the original source window, `h` to read this guide, or
`q` / Esc to close just the report. An unavailable plugin/API is named instead
of failing the whole report. Closed trees' saved roots are deliberately not
queried because asking Neo-tree for fresh state could create it. The report
does not load optional plugins, change cwd or start a debugger. Reading
Scoper status can pick up a pending global directory change and apply the
new project's LSP policy. Keep custom root and launch-file resolvers safe
to call during inspection.
Use `:ScoperShow` and `:checkhealth config` for deeper state and tooling details.

With default root policies, the components respond as follows:

| Component | Effect of changing global cwd |
| --- | --- |
| Neo-tree | Its bound filesystem tree follows the directory change. Tree navigation can itself set a tab-local cwd, as above. |
| Scoper | Loads the new project's saved scope/build state and reconciles automatic clangd integration. A subdirectory is a separate project unless a root resolver keeps the enclosing project fixed. |
| Telescope file and grep mappings | New pickers resolve the active cwd at invocation. Reopen an existing picker after switching. |
| Language servers | Discover roots independently for files. A cwd change does not turn an existing client into a client for another project; old buffers can retain old clients. |
| Debugger | Newly selected launches use the new default debug root/launch file. Active sessions and Run Last retain their captured configuration. |
| Terminal/lazygit | New jobs start at invocation cwd. Existing jobs retain their cwd/environment; the default lazygit handle is reused across projects. |
| Sessions | A directory change does not automatically save one layout and restore another: auto-session's `cwd_change_handling` is off by default. Existing buffers/windows remain. |

These are defaults, not a universal root override. `project.root`,
`scoper.project.root`, search/debug root settings and ordinary plugin overrides
can alter the applicable policy. A tree root, an LSP root and a selected build
database remain separate choices.

For an unrelated project, save edits and explicitly save the old session first
if you want its layout preserved (`<leader>wS`). Select a saved session with
`<leader>wf` when a layout switch is intended. Starting another Neovim process
from the new project's prepared shell also keeps project/environment ownership
separate; changing cwd cannot import a new shell's SDK/setup variables.

## Picker responsiveness

Telescope defaults to width-based path truncation for displayed results. Its `smart`
path formatter compares entries against a growing history of displayed paths;
that work can slow redraws as you browse, even with a healthy native fzf sorter.
Truncation changes only the label: matching, opening and `<C-y>` path copying
still use the original complete path. Normal Lazy `opts.defaults.path_display`
overrides remain available, but enabling `smart` restores that cost.

In Telescope's prompt, the native insertion caret appears after the final
character. Spaces you type retain their normal matching semantics.

Use `:ScoperFind` for a deliberately bounded working set.
`:checkhealth telescope` checks the optional native sorter. Preview and
display costs remain separate from matching.

### Moving from fzf-lua

The uppercase F prefix is free. After the leader, use these replacements.

| Previous keys | Current keys | Action |
| --- | --- | --- |
| `Ff` / `Fg` / `Fw` | `fvf` / `fvg` / `fvw` | Files, live grep and cursor word with filenames first |
| `Fd` | `fD` | Current-buffer diagnostics. Use `fd` for the workspace. |
| `Fb` / `Fr` | `fb` / `fr` | Buffers in this tab and recent files |
| `Fh` / `Fk` / `Fs` | `fh` / `fk` / `fs` | Help tags, keymaps and document symbols |

- Rename `search.fzf` to `search.alternate` when updating local settings.
  `<leader>fl` resumes the last `<leader>fg` or `<leader>fw` search, even if
  you used a filename-first search in between.
- In `<leader>fb`, **Ctrl-x opens a horizontal split**. Use Ctrl-d or Alt-d
  to close selected buffers safely. F1 lists the active mappings.
- Live grep sends the whole prompt to ripgrep as a regular expression.
  Replace the old `needle -- *.cpp` prompt with
  `:Telescope live_grep glob_pattern=*.cpp`, then type `needle`. Raw Telescope
  commands use their own options. Use `:ScoperGrep` for persistent scope rules.
- Use `:Telescope builtin` and `:Telescope resume` in place of `:FzfLua`
  commands. The fzf-specific preview toggles and commands are no longer shipped.
- After updating, review `:Lazy clean` for the unused `fzf-lua` checkout.
  Keep `telescope-fzf-native.nvim` for fast matching. Other tools may still use
  the external `fzf` program.

## Search edit locations without Git

Use `<leader>fC` (capital C) for the current file's change list, or
`<leader>fE` (capital E) across loaded, listed file buffers in all tabs.
Search filenames or current line text, then press Enter to jump to the stored
line and byte column. The jump and change pickers skip stale lines in loaded
buffers. If the selected buffer is renamed or wiped, or the line disappears, the picker
stays open so you can choose another location. Long results wrap. F1 opens help.
Lowercase `<leader>fc` remains the commands picker.

The across-files picker puts the current file first. Changes are newest-first
within each file, not globally chronological: Neovim supplies no global edit
timestamps. `#N` is the position in each file's change list (oldest = 1), so
numbers can repeat across files and remain stable while searching.

These are edit locations, not Git changes or historical file contents. Displayed
text is the current text at each recorded location. Neovim may coalesce edits;
this is not a keystroke log. Unloaded, wiped, unlisted and special buffers are
excluded from the across-files picker. It neither loads closed files nor scans
the disk. Empty change lists produce an empty picker.

Use `g;` / `g,` for older/newer edit locations within a file, or `:changes` to
inspect the native list. For navigation history rather than edits, use
`<leader>fj` or Ctrl-o / Ctrl-i.

## Context help and buffer actions

F1 opens Telescope's native live keymap overlay from either picker mode; `g?`
also opens it from picker Normal mode. Native `?` (Normal) and Ctrl-/ / Ctrl-_
(Insert) remain available. The overlay lists mappings for the current mode,
leaves focus in the prompt and does not alter the query or selection. F1 again
or the next picker action dismisses it. Long lists can be clipped by the native
overlay on small terminals; this is a quick reference, not a scrollable manual.

In file, grep and buffer pickers, Tab toggles a mark and moves down.
Shift-Tab toggles a mark and moves up. In file and grep results, Alt-q sends
the marked rows to quickfix. Ctrl-q sends every result. Both open the list.
Enter opens only the highlighted result.

Open `<leader>fb` for this tab or `<leader>fB` for all tabs. Type part of a
name and mark rows with Tab. With no marks, the action applies only to the
highlighted row. These keys work in both Insert and Normal mode.

| Key | Buffer action |
|---|---|
| Alt-a / Alt-u | Mark / unmark every match for the current query. |
| Alt-s | Save modified files with the usual write checks and formatting hooks. |
| Alt-x | Save and close. Clean files close directly after confirmation. Failed writes and files with further edits stay open. |
| Alt-r | **Discard unsaved edits** and reload the current file from disk. Keep the buffer open. |
| Ctrl-d / Alt-d | Close clean buffers and skip unsaved edits. Closing a terminal stops its job. |

Before saving, reloading or closing, check the filename and choose **Yes**.
With several eligible marks, **Skip** leaves one alone and **All remaining**
includes the current row and the remaining eligible marks in marking order.
**Cancel** (the default) or Esc abandons the whole request, including earlier
Yes answers. Processing starts only after confirmation finishes.
If a later save renames or changes a file already saved by Alt-x, that
buffer stays open. Check its current name and contents before closing it.

Marks survive changes to the query. **All remaining includes hidden marks.**
Clear the query first to review them or press Alt-u with an empty query to
unmark everything. A shared buffer changes in every tab that displays it.
Closing a buffer keeps editor splits where possible and never deletes the file.
Each split [chooses a replacement from its own tab](editing-ui-configuration.md#closing-a-file-shared-by-several-tabs),
even when the picker is open in another tab.

Save and reload actions skip unnamed drafts, read-only files, unloaded
buffers and special buffers. Reload also requires a readable file on disk.
Use `:write path` in an unnamed draft to give it a filename first.

**If Alt-r fails**, the picker keeps your query, highlighted row and marks.
A file deleted, replaced or changed while you confirm is skipped. If a read
hook interrupts the reload, the buffer keeps your draft and its encoding,
BOM and line endings. Newer edits made by a hook take precedence. Check
the modified rows and `:messages` before retrying. A failed read can leave
the buffer read-only. Save to a new path with `:write path` if you need
a separate copy.

`<leader>fB` explicitly shares these actions and hints with Scope's all-tabs
picker while retaining its cross-tab Enter behavior and Ctrl-w action. This
extension is a separate picker and does not automatically inherit ordinary
Telescope buffers-picker configuration. If the Scope extension is unavailable,
`<leader>fB` opens Telescope’s listed-buffer picker and reports the fallback.

Neo-tree's F1 / `g?` / `?` show its native keymaps. `<leader>be` toggles its visible
buffers/filesystem source in the current tab, preferring the focused tree if more
than one exists. Switching back preserves the remembered filesystem root and
window placement; it does not reveal an unrelated current file or change the
global working directory. With no visible tree, the mapping opens buffers view.
There is no separate config-owned source flag, project-root resolver or Scoper
dependency. If entering the tree redirects focus or replaces its buffer, the
switch is cancelled. Inside the tree, `Y` copies the selected node’s filesystem
path. Group headers and unnamed buffers leave the clipboard untouched.
Missing Neo-tree modules or command failures produce a warning.

F1 in Normal mode elsewhere uses the existing which-key local-mapping reference;
native buffer-local F1 mappings take precedence. No new Insert/terminal-mode
binding intercepts terminal input. Mason and grug-far retain `g?`, Lazy retains
`?`, and `<leader>?` remains an alternate local-key reference.

## Scoper picker queries

Scoper searches use the loaded Scoper project root, independently of ordinary
search-root settings. A captured `scoper.scope.query` provides bounded literal
search roots plus the exact inclusion/exclusion predicate used by compilation
database filtering. Includes may be existing directories, individual files or
Neovim glob patterns. A glob searches from its deepest complete literal ancestor
and accepts only matching entries. A scope with no existing roots is refused.

The shipped configuration uses Telescope to filter parsed entries. Scoper
also supports fzf-lua when installed separately. Without that plugin, even a
saved `fzf` preference falls back to Telescope.
Native `:find` and `:vimgrep` fallbacks handle individual files
and filter final results. Without ripgrep, individual-file finding uses the
native fallback because fd accepts directory roots. Picker results keep the scope
captured when the picker opened; editing a scope does not mutate an open picker.

Disabled scoping ignores both lists. Enabled scoping with empty includes searches
the whole project while applying all exclusions; exclusions always win. The existing `g:scoper_follow_links` policy
remains independent and defaults on. Restricted replacement remains refused:
grug-far cannot retain the required per-instance directory and scope contract.

## Selector and explorer ownership

The config leaves `vim.ui.select` to Neovim or your own provider. The native
menu shows numbered choices for code actions and `:ConfigHelp`. Enter the
number and press Enter, or submit an empty response to cancel. This menu
has no fuzzy filtering or preview. You can open a known guide directly,
for example `:ConfigHelp quickstart`. The old `selector.provider` setting
has no effect and can be removed from local overrides.

`explorer.auto_open=false` disables the config-owned startup directory hook.
The startup hook ignores preliminary buffer entries and checks again at VimEnter,
then retires so later file opens do not trigger it. An explicit directory launch
(such as `nvim .`) also opens the sidebar after startup session restoration,
keeping the restored files. The sidebar is the only browser on a fresh launch.
The editing window is empty until you open a file. For older sessions that
left the same directory listing in the only editing window, the config shows
the saved alternate file if available, then another listed file from the tab.
It leaves restored splits alone. An explicit `:edit .` still uses Neovim's
directory browser. If Lazy is open at startup, auto-session waits until you
close that window before restoring the session and sidebar. Bare `nvim` and
later manual restores do not force the sidebar open.

For a directory launch, the deferred open keeps the requested directory even
if cwd changes, but is discarded if you change tabs, replace the directory
buffer, move/close its window or disable automatic opening before it runs.
An unavailable explorer reports a warning. Use `<leader>e` to open it explicitly.
Explorer toggle/reveal mappings remain available. `ui.icons=false` uses ASCII
explorer markers and disables file-icon decoration in the owned Telescope
pickers. Third-party layouts can still be customized with normal plugin options.

## Optional Scoper markers in Neo-tree

The adapter is off by default. Add this to your existing `local.lua` settings
(return one combined table), then restart Neovim:

```lua
return {
  explorer = {
    scope_markers = {
      enabled = true,
      marker = "-",                 -- ASCII; "" hides the symbol
      dim = true,                   -- false preserves filename colours
      highlight = "NeoTreeDimText", -- theme-defined; e.g. "Comment" also works
      show_scope = true,            -- append [scope: NAME] to the tree root
      debounce_ms = 100,
    },
  },
}
```

`explorer.scope_markers = true` enables these defaults; `false` disables the
markers initially. Use `:ScoperMarkersToggle` to switch them on/off for this
editor without opening Neo-tree or changing scope rules. Out-of-scope files display as `- filename` with muted text. Included
files retain Neo-tree's normal colours. Dimming overrides filename git-status
colours on excluded files; the separate git/diagnostic icons remain unchanged.
The actual colour comes from your theme, so it is not necessarily darker on a
light background. Set `dim=false` for symbols alone.

Reloading the explorer configuration applies its current marker default until
you explicitly use `:ScoperMarkersToggle`. A runtime toggle then takes precedence
for the remainder of that editor session. Disabled markers do not request redraws
for scope changes (the independent scope filter may still refresh the tree). An excluded directory used as the tree root shows both its
exclusion marker and the active scope label.

Folders are marked when their subtree is explicitly excluded (for example
`build`, `src/generated/**` or `**/vendor/**`), or cannot overlap any include:

- Include `src/lib`: `src`, `src/lib` and its descendants stay normal; `docs`
  and `src/other` are marked. A literal file include keeps its parent folders normal.
- Include `src/**/*.cpp`: folders below `src` stay uncertain; `docs` is marked.
- Include `**/*.cpp`: every folder may contain a match, so includes alone mark none.
- Empty includes admit everything; only explicit exclusions mark directories.

Glob checks use the complete literal ancestor before the first wildcard. They
do not guess whether a partial component such as `src*` or a brace expression
will match. Exclusions always override inclusions. Mixed/uncertain folders stay
normal, as do folders when the optional public directory predicate is unavailable.
Nothing is hidden, deleted or prevented from opening.
Neo-tree's existing hidden/gitignored filters still apply independently. The
adapter decorates only its filesystem source when the tree root is Scoper's
project root or a descendant. Unrelated roots, buffers/git views, disabled
Scoper and missing plugin APIs retain ordinary rendering. On POSIX, a path
such as `alias/../src` follows the symlink before stepping up. If the parent
cannot be resolved, the tree keeps its ordinary names and visible rows.
For a tree above the project, root it at the project first.

This host-config adapter lives in `lua/config/scoper_explorer.lua`, outside both
plugins. It uses Scoper's public snapshot/matcher API and `ScoperChanged`, plus
Neo-tree's custom name component and redraw API. Scope changes invalidate a
cached matcher and debounce redraws of visible trees; they do not open Neo-tree
or rescan the filesystem. Include regions are computed once per snapshot;
up to 4,096 directory results are cached for repeated redraws. Further paths are
classified without caching. Scope changes discard the cache. Disabled markers
leave ordinary names unchanged.
This is a personal explorer preference, not a `.scoper.json` setting.

## Optional scoped-only Neo-tree view

Use `:ScoperFilterToggle` to show only files in Scoper's **includes minus
excludes**, then run it again to restore the ordinary tree. This is independent
of `:ScoperMarkersToggle`; both options default to off. To enable filtering at
startup, set `explorer.scope_filter = true` in your existing `local.lua` returned
table (or the corresponding boolean in `local.json`). The example templates
include this setting. A runtime toggle takes precedence until you exit Neovim.

- Empty includes mean all files, with exclusions still applied. Exclusions win.
- Only the filesystem source rooted at the active Scoper project or below it is
  filtered. Unrelated/ancestor roots and the buffers/git sources are unchanged.
- Navigation ancestors and mixed/uncertain directories remain visible. Entire
  subtrees are hidden only when proven outside scope, using the directory rules
  above. The tree root always remains. With `**/*.cpp`, a folder can remain even
  if it contains no matching files; the adapter does not recursively scan to find out.
- Neo-tree's own dotfile/gitignore filters still apply. Its show-hidden toggle
  does not bypass scope filtering. Revealing an out-of-scope file does not make
  that file visible while filtering is active; turn the filter off to browse it.
- Missing or disabled Scoper restores normal membership. Missing Neo-tree is
  harmless; toggling stores the preference without opening or loading it.
- This changes the explorer display only: it neither deletes files nor changes
  Scoper rules, search results, open buffers, or clangd configuration.

Filtering uses Scoper's cached predicates on items Neo-tree has already scanned.
Neo-tree has no configurable membership predicate. Only while filtering is
enabled, the host wraps Neo-tree's exported `renderer.show_nodes` function.
Turning the filter off releases the hook and leaves later customizations
intact. Markers alone use the name component. The filter copies the item
structure before pruning; included nested files survive an excluded nesting
parent. Predicate failures leave the incoming tree unchanged. After a temporary
snapshot failure, toggle the filter or markers off and on to retry. Compatibility
with the pinned renderer is covered by a focused integration test.

Toggles and debounced scope changes request a normal Neo-tree refresh to restore
previously hidden entries. This uses Neo-tree's normal filesystem scan; ordinary
redraws add no scans. Other tabs are marked dirty by Neo-tree and refresh when
visited. Scoper changes share the marker debounce interval (100 ms by default).
There is no recursive discovery of unopened folders or added startup scan.
Like markers, this preference belongs in local settings, not `.scoper.json`.

## Sessions and global buffers

Save file contents separately before quitting. Restore only trusted sessions
because Neovim executes the saved script.

| Shortcut | Target |
| --- | --- |
| `<leader>wS` | Save the active named layout, otherwise the global directory layout. |
| `<leader>wr` | Restore the global directory layout. |
| `<leader>wD` | Delete the global directory layout, even while a named layout is active. |
| `ZR` | Save once and [restart into the exact layout](../workflows/state-files.md#sessions). Requires eligible autosave and no unsaved edits. |
| `<leader>wf` | Choose a saved layout. Check the highlighted row before pressing `<C-d>` to delete it. |

For a named layout, include the name in the command. For example,
`:AutoSession save weekly notes` makes `weekly notes` the target of subsequent
saves. `:AutoSession delete weekly notes` deletes it.

| I want to… | Setting in `local.lua` |
| --- | --- |
| Save and restore sessions manually | Set `sessions.auto_save` and `sessions.auto_restore` to `false`. |
| Exclude directories from automatic sessions | Set `sessions.suppressed_dirs` or supply a `sessions.suppress` function. |
| Change when saving starts after launching with filenames | Adjust `sessions.min_files` and `sessions.min_tabs`. Meeting either threshold is sufficient. |
| Share the buffer list across tabs | Set `sessions.global_buffers` to `true` and restart Neovim. |

[AutoSession](https://github.com/abhi-k9/auto-session) is the only writer for
`:AutoSession save`, `<leader>wS`, the Lua API and automatic saves. It saves
the argument lists without changing the current argument or window-local
lists. A restored argument list can reopen files you previously closed.

The fork stages the layout beside the destination, checks the generated
header and closing command, then rechecks the destination under a shared
lock. It refuses symlinks, hard links, special files and read-only targets.
A failed rename leaves the old layout available. When two editors save the
same name, the last successful layout rename wins. A superseded writer
reports failure and discards its pending updates. Extra commands and
optional per-session ShaDa each have their own atomic rename. A later
failure can leave a new layout with older companions.

Use the saved spelling in commands, even on a case-insensitive drive.
For example, saving `one two` creates `one%20two.vim`. Saving the literal
name `one%20two` creates `one%2520two.vim`. AutoSession checks the exact
name first and rejects ambiguous older spellings. Leave encoding, lookup
and migration to the fork. The config registers the review suffix so the
script and matching review follow the same decision.

Avoid naming two layouts `Layout` and `Layoutx`. Neovim automatically sources
`Layoutx.vim` as extra commands for `Layout.vim`. AutoSession blocks a save
or restore when it detects a second session in that slot. See
[session files and recovery](../workflows/state-files.md#sessions) for
resolving a conflict or recovering after a crash.

A manual save temporarily closes debugger panels without stopping the
debuggee. On success, failure or a late autosave veto, the visible layouts
return to their original tabs and focus returns to the editor or panel you
were using. This includes panels left open after debugging. Hidden layouts
stay hidden. Recovery stops during shutdown, when another debug session
takes over or when DAP UI rebuilds its layouts. After a layout change,
use `<leader>du` to toggle the current panels.

`sessions.auto_save` and `auto_restore` default to `true`. Set both to `false`
for manual sessions. Use JSON booleans without quotes. A string such as
`"false"` or a JSON `null` warns and disables the affected automatic action.
Invalid `sessions.global_buffers` values keep tab-local buffers.
`:AutoSession save`, `restore`, `search` and `delete` still work.
AutoSession uses the global working directory to name sessions. Changing
ordinary search roots or Scoper settings leaves those names unchanged.

By default the exact home, Downloads, configured temporary directory paths and
filesystem root are suppressed. Their subdirectories are not automatically
suppressed. Set `sessions.suppressed_dirs` to a list of non-empty path strings
to replace these defaults. Use `{}` in Lua or `[]` in JSON to clear them.
An invalid list warns and retains the defaults.
The config anchors relative entries to the global working directory. It
expands a leading `~` or environment variable first and resolves existing
aliases such as short temporary paths. On POSIX, a path like
`alias/../project/**` follows the symlink before stepping up to its parent.
AutoSession normalizes separators
and matches the entire path. A single `*` stays within one component.
Use `$PROJECT_ROOT/**` for descendants and list `$PROJECT_ROOT` separately
to suppress the root too. The matcher does not walk the directory tree.
Use `sessions.suppress` for literal comparisons when a name contains
environment or glob syntax.

Define `sessions.suppress` in `local.lua` to skip automatic saves,
empty-session cleanup and automatic restore. Return exactly `true` to
suppress an operation. Keep the function free of side effects. For example,
to manage a named layout manually, add this to your settings table.

```lua
sessions = {
  suppress = function(ctx)
    return ctx.session_name == "weekly notes"
  end,
},
```

Explicit save, delete and restore commands remain available.

- `ctx.cwd` is the current window or tab's working directory.
- For an automatic save or empty cleanup, `ctx.session_name` is `nil` for
  a directory session or the logical name for a named session.
- Automatic restore supplies the session's display name.

If you close all files and quit with only blank, unmodified, unnamed
listed buffers, AutoSession can remove the active layout. It must still
match the path and file version this editor saved or restored. A bare
`:cd` cannot authorize deletion of the next directory's session, and a
newer save by another editor survives an empty exit. To keep the previous
layout for this run, use `:AutoSession disable` before quitting.

Use `:AutoSession save weekly notes` to create a named layout. Further
unnamed saves follow that name. Use `:AutoSession restore weekly notes`
or `:AutoSession delete weekly notes` to address it explicitly. Bare restore
and delete target the directory session. Deleting the active layout clears
its name and disables autosave, even if autosave was already off.

AutoSession runs the [session hooks](../development/integration-checks.md#checking-an-auto-session-upgrade)
in this order.

1. `should_autosave` applies the host policy before automatic writes or
   empty cleanup. A filtered request leaves windows untouched and runs
   no save, completion or delete hooks.
2. Before an automatic write, AutoSession keeps modified buffers, terminals,
   readable files and ordinary windows. The host exempts individual Diffview,
   Neo-tree and debugger panes. Both save modes then close unmodified
   `checkhealth` windows. The host's `pre_save_cmds` closes Neo-tree and
   debugger panels and records Scope membership. A preparation error stops
   the save.
3. AutoSession publishes the script. `SessionWritePost` sees its final path,
   even inside an exit or directory-change callback. Diffview+ updates its
   review while AutoSession checks ownership. ShaDa and extra commands
   follow. Collectors receive the logical name, including spaces.
4. After success or failure hooks, `save_complete_cmds` runs once to restore
   panels. A failed companion update leaves the published layout in place.
   Filtered requests and recursive saves never start a second cleanup.

A veto or failure during a mid-session save restores the Neo-tree sources
and debugger layouts the save closed. Each `:Neotree current` view returns
to its own split, even if a save hook moved focus. If a hook closed the
split or put another buffer there, recovery leaves that change alone.
On success the active tab's explorer
stays closed and explorers in other tabs reopen. Panels stay closed on exit.

The command and picker check the selected script and its companions across
pre-delete hooks. If another editor replaced the script, review the new
layout before retrying. A failed deletion leaves the row available for
another Ctrl-D in the same picker. Picker copies create only the layout.
Choose a new name if the destination has extra commands, ShaDa or a
Diffview review beside it.

AutoSession rejects empty scripts and generated sessions missing
their closing command before closing windows. It rechecks the layout and
adjacent commands after preparation and around sourcing. If a file changes
after teardown starts, inspect the partial layout and save your edits
before using `:AutoSession enable` to resume autosaving. Automatic restore still
uses the backend's pre-restore hook for policy. Explicit saves retain
debugger and explorer cleanup and scope serialization.

Restoring a different session in the same editor keeps modified buffers,
including hidden ones. During restore with unsaved edits AutoSession temporarily
disables `'confirm'` so a silent session script cannot accept a write prompt.
If the script tries to re-edit a modified file, Neovim may report E37 and
auto-session may disable autosave after restoring only part of the layout.
Check `:ls!` and resolve the draft before retrying. Save edited contents
before quitting or keep the swap file for recovery.

When launched with file arguments, automatic saving defaults to a minimum of
two listed ordinary named file buffers (including new files) **or** two tabs.
Set `sessions.min_files` and `sessions.min_tabs` to finite numbers of at least
one, or use `false` to disable either condition. An invalid threshold warns and
disables that condition. Both `false` prevent file-argument autosaves.
Normal directory launches retain auto-session's own automatic save rules.

`sessions.global_buffers=true` disables scope.nvim at startup and skips the
scope-specific save/restore adapter. Shared buffers remain visible across tabs;
the all-tabs buffer picker falls back to the ordinary buffer picker. Existing
tab-scoped session metadata is ignored rather than applied as a global buffer
map. Change this setting before startup and restart Neovim. The DAP panel/layout
save protections and dirty-buffer protections remain in effect in either mode.

After switching from the upstream plugin, run `:Lazy restore scope.nvim` and
restart Neovim to load the pinned fork.

The config uses the public session API from the
[pinned Scope fork](https://github.com/abhi-k9/scope.nvim/blob/381e03a8c1c97e0486c434a5dcba2304affd86c7/doc/scope.txt).
Existing `ScopeState` JSON remains readable. Scope loads at startup with
`restore_state = false`. AutoSession applies the map once after rebuilding
the tabs, including on a verified `ZR` restart.

1. On save, `scope.session.serialize_state()` records ordinary named files in
   visual tab order, including hidden files in inactive tabs. The filter
   checks file type and name without requiring `buflisted`, which describes
   only the active tab. The host resets `last_tab` to zero and leaves every
   live visibility flag alone.
2. After auto-session recreates the windows, `deserialize_state()` validates
   every group, skips old terminal URIs through the host filter and resolves
   literal names. Spaces, Unicode, brackets, `%`, `#`, `$` and legal Ex
   separators survive. A background read leaves the file in its owning tab.
3. Even without a saved map, `scope.reconcile()` repairs missing memberships.
   A visible file joins every tab displaying it, once per tab. A hidden file
   without an owner joins the active tab. The host includes preserved unnamed
   drafts and skips one-shot Git messages. Bufferline pins and order are
   restored after this step.

A tab change or nested session can interrupt a restore. If Scope cancels
or raises an error, the config skips the remaining membership and Bufferline
steps. If restoring pins changes the session, the old buffer order is
discarded. Saved breakpoints still refresh independently. Scope keeps edits
made during an interrupted lookup reachable and avoids relisting files
that keep their tab membership.
Malformed metadata warns before changing visibility. Inspect
the layout with `:ScopeList` and save it with `:AutoSession save` once it
looks correct. When Scope is unavailable, ordinary sessions still work and
the next save clears stale metadata.

If you move a file outside Neovim, rename the open buffer too before
saving the layout.

## Verification

`tests/search_policy_spec.lua` checks literal exclusion boundaries with real
ripgrep, dynamic roots, false/empty values, explorer hooks, manual
sessions, thresholds and global-buffer guards. `tests/scoper_telescope_spec.lua`
uses real Telescope jobs for file/glob includes. Scoper's
`tests/picker_query_spec.lua` verifies native results and captured fzf predicates;
the existing picker suite covers cwd confinement, quoting and replacement refusal.

`tests/session_scope_spec.lua` covers literal names, invalid metadata, moved tabs,
reentrant tab changes and missing scope.nvim. The native filesystem fixture
uses the pinned fork to restore real files with literal names and check their
contents and tab visibility. It also runs in Windows CI.
[Scope filename lookup](https://github.com/abhi-k9/scope.nvim/blob/381e03a8c1c97e0486c434a5dcba2304affd86c7/lua/scope/utils.lua)

Backend contracts were checked against the installed locked sources:
[Telescope](https://github.com/nvim-telescope/telescope.nvim),
[Neo-tree](https://github.com/nvim-neo-tree/neo-tree.nvim),
[auto-session](https://github.com/abhi-k9/auto-session), and
[grug-far](https://github.com/MagicDuck/grug-far.nvim).
The pinned [session path matcher](https://github.com/abhi-k9/auto-session/blob/cee6fd085950542feb5dbaac687f58eca6f181ed/lua/auto-session/lib.lua#L620) and
[native fzf syntax](https://github.com/nvim-telescope/telescope-fzf-native.nvim/blob/b25b749b9db64d375d782094e2b9dce53ad53a40/README.md)
explain the matching boundaries described above.
