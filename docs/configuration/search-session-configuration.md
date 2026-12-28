# Search roots, pickers and the file tree

Run `:WorkspaceInfo` in the file you're working on. Compare **Window cwd**
(the working directory for this window), **Global cwd**, **Configured project
root** and **Ordinary search roots**. Use `q` to return to the file.

- If a search runs in the wrong folder, check [search roots](#roots-and-visibility)
  and [directory changes](#changing-directories-after-startup).
- Before replacing across files, [check the preview and the result](#check-a-project-replacement).
- If a file is missing from Neo-tree, check [visibility settings](#roots-and-visibility)
  and the [optional scope filter](#optional-scoped-only-neo-tree-view).
- For tab membership, autosave or restoring your layout, see
  [save and restore sessions](../workflows/sessions.md).
- For batch actions, see [the buffer picker](#context-help-and-buffer-actions).
  For slow searches, see [picker settings](#picker-responsiveness).
- To revisit changes, [search edit locations](#search-edit-locations-without-git).

The example below searches for files from the project root, greps from
the current directory and keeps the file tree closed at startup. Copy
only the fields you need into [local.lua](customization.md), then restart.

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
Run `:ConfigInfo search.alternate` to see which value won. For example,
`via search.hidden` means the shared setting supplied that flag. An explicit
`false` or empty exclusion list takes precedence over inherited values.
Neo-tree controls its own symlink handling and ignores `search.explorer.follow_links`.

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
`always_show` names. Use `/` for the filename filter or `#` for fuzzy
matching. In `#`, each word is a literal subsequence and words can match
in any order. For example, `test c++` matches `C++ [test].cpp`. Replacing
or clearing a query cancels that tree's search. Escape clears the filter.
Shift-Enter keeps it, including when you switch tabs. Press `/` again
to edit it. Searches in other trees run independently.

Press `P` to preview a file. Neo-tree shows unsaved edits from loaded
buffers. For unopened files it reads up to 64 KiB and shows up to 200
lines. Binary data containing a NUL byte gives an empty text preview.
Escape closes the preview. The [upgrade steps](../workflows/update-recovery.md#neo-tree)
cover switching an existing checkout to the maintained fork.

Both file pickers can use extended fzf operators such as `!test cpp$` with
the optional compiled Telescope sorter. It works without the `fzf` executable.
If the build is unavailable, Telescope's Lua sorter still supports fuzzy
search, with different case, ranking and operator behavior.
Scoper's native `:find` fallback uses Vim patterns rather than the fuzzy syntax.

**Before replacing text**, compare `replace_root` with `:pwd`. Grug-far
normalizes paths against the active window's directory and can use it again
later. If the two directories differ, the config refuses to start a
replacement. Change to the intended directory first.

`<leader>sf` requires a saved file. It refuses newlines or trailing whitespace
in the filename and literal `$NAME` in either the path or the working directory.
Grug-far can expand a variable before making the path relative, so a file
with the same name in a different folder could receive the replacement.
If only the directory triggers the warning, use `:lcd` to choose a directory
without that pattern, check `:pwd` and try again. Verify **Paths** and keep
the working directory stable through the replacement. If the file path
itself triggers the warning, edit the file directly.

Use Grug-far's own options to filter replacements. The file and grep
visibility settings apply only to searches.

## Changing directories after startup

[Read WorkspaceInfo](#read-workspaceinfo) · [What changes after cd](#what-changes-after-cd) ·
[Resume a layout](../workflows/sessions.md#return-to-a-project)

Check the global directory before saving a layout. A local window or tab
can search somewhere else.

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

### Read WorkspaceInfo

Press `<leader>wi` or run `:WorkspaceInfo` in the affected file. Press
`r` to refresh from that same split, `h` for this guide and `q` or Esc
to close. If the window closed or now shows another buffer, open a new
report in the file you want to inspect.

| Question | What to compare |
| --- | --- |
| Why did a search move? | Compare **Window cwd**, **Tab cwd**, **Global cwd**, the configured root and visible Neo-tree roots. Closed trees stay closed. |
| Why is Replace unavailable? | Under **Ordinary search roots**, compare the Replace path with **Window cwd**. Change to the intended directory before opening grug-far. |
| Why is a path missing? | Check the Scoper project, scope and rule for this file. An exclusion wins over an include. Use `:ScoperExplain <path>` for another file. |
| Is clangd attached to the expected project? | Compare the selected database and preparation status with attached servers and their roots. A database can be ready while server activation is off. [Check effective flags separately](tooling-configuration.md#inspect-build-flags). |
| What happens on save? | Check the filetype, Tree-sitter state, large-file restrictions and [formatting summary](tooling-configuration.md#inspect-formatting-for-this-file). |
| Which breakpoints will I use? | Under **Debugger**, check **Breakpoint profile** after persistence has loaded. Use `:PBProfileCurrent` to check before opening a file, or [inspect the saved entries](../workflows/breakpoint-persistence.md#inspect-and-repair-breakpoints) with `<leader>dq`. |
| Which program will run? | Compare the next debug root and launch file with the active session's name, adapter, program and working directory. Arguments and environment tables stay private. |

If **Recovery** says **swap path unavailable**, save your edits to a new
file with `:write {new path}` before closing. Even an active swap may lack
the latest edits. See [swap recovery](../workflows/swap-files.md).

The report leaves optional plugins unloaded. It defers custom search,
project and debugger callbacks to the action that uses them. A value
marked `computed on invocation` can change when you start the command.
Reading Scoper status can pick up a pending global directory change and
apply the new project's LSP policy. Use `:ScoperShow` and `:checkhealth config`
for more detail.

### What changes after cd

| Component | Effect of changing global cwd |
| --- | --- |
| Neo-tree | Its bound filesystem tree follows the directory change. Tree navigation can itself set a tab-local cwd, as above. |
| Scoper | Loads the new project's saved scope/build state and reconciles automatic clangd integration. A subdirectory is a separate project unless a root resolver keeps the enclosing project fixed. |
| Telescope file and grep mappings | New pickers resolve the active cwd at invocation. Reopen an existing picker after switching. |
| Language servers | Discover roots independently for files. A cwd change does not turn an existing client into a client for another project; old buffers can retain old clients. |
| Debugger | Newly selected launches use the new default debug root/launch file. Active sessions and Run Last retain their captured configuration. |
| Terminal/lazygit | New jobs start at invocation cwd. Existing jobs retain their cwd/environment; the default lazygit handle is reused across projects. |
| Sessions | AutoSession leaves the layout alone by default (`cwd_change_handling` is off). Save or restore a layout explicitly. |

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
- After updating, inspect unused plugins in `:Lazy`. [Back up local edits](../workflows/maintenance.md#before-cleaning-plugins)
  before using `:Lazy clean` to remove **all** unused checkouts, including `fzf-lua`.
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

A save or reload skips a row if its text, name or output settings (such as
line endings or BOM) change while you confirm or process earlier rows.
It also skips a file deleted, replaced or changed on disk during that time.
A named new file can still be created if it was missing when you began.
If a later save changes an earlier Alt-x buffer, that buffer stays open.
Check the skipped rows and `:messages` before trying again.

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
If a read hook interrupts the reload, the buffer keeps your draft and its
encoding, BOM and line endings. Newer edits made by a hook take precedence.
Even after a successful read, a `+` means there are edits to review before
closing. A failed read can leave the buffer read-only. Save to a new path
with `:write path` if you need a separate copy.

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

Disabled scoping ignores both lists. Enabled scoping with empty includes
searches the whole project. Exclusions always win while scoping is enabled.
`g:scoper_follow_links` defaults to on for Telescope Find. Grep uses
ripgrep's default and skips directory links.
[Restricted replacement](../scoper/glob-cheatsheet.md#grug-far-ripgrep-engine)
is unavailable because Grug-far can change directories between preview and write.

## Selector and explorer ownership

The config leaves `vim.ui.select` to Neovim or your own provider. For the
`<leader>xf` diagnostics filter, finish the selection in the same window and
buffer. A late choice after switching files is ignored. Reopen the menu in
the intended file.

The native menu shows numbered choices for code actions and `:ConfigHelp`.
Type the number and press Enter, or submit an empty response to cancel.
This menu has no fuzzy filtering or preview. You can open a known guide
directly, for example `:ConfigHelp quickstart`. The old `selector.provider` setting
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

Use the [session guide](../workflows/sessions.md) to choose a named layout,
[control autosave](../workflows/sessions.md#control-automatic-sessions) or
[share buffers across tabs](../workflows/sessions.md#tabs-and-panels).
If a session is missing after a move, [check its saved name](../workflows/state-files.md#missing-or-conflicting-names).

## Check a project replacement

Use a small, reversible change first. Run the checks from the window where
you intend to start the replacement.

- [ ] **Save and check the root.** Open `:WorkspaceInfo`. Under **Ordinary
  search roots**, **Replace** should point to the intended directory and
  match **Window cwd**. If the paths differ, [correct the directory](#changing-directories-after-startup)
  and recheck. Find and Grep can use different roots.
- [ ] **Check the preview.** Press `<leader>sr` and enter the search and
  replacement. Wait for the results to settle. Check a known match,
  its replacement and every affected path. If a path or count surprises
  you, stop and review the search pattern and file filters.
- [ ] **Apply only the reviewed change.** In grug-far Normal mode `\r`
  applies the replacement to **all** matches. For edits you made directly
  in the results, use the [line or file sync keys](../getting-started/quick-start.md#edit-and-review).
- [ ] **Check the files on disk.** Read a changed file from disk and check
  the intended lines. In Git, review `git diff` and `git status --short`
  against the changes you started with. Verify that unrelated files
  stayed untouched before staging anything.

## Verification

`tests/search_policy_spec.lua` checks literal exclusion boundaries with real
ripgrep, dynamic roots, false/empty values, explorer hooks, manual
sessions, thresholds and global-buffer guards. `tests/scoper_telescope_spec.lua`
uses real Telescope jobs for file/glob includes. Scoper's
`tests/picker_query_spec.lua` verifies native results and captured fzf predicates;
the existing picker suite covers cwd confinement, quoting and replacement refusal.

See the [native sorter syntax](https://github.com/nvim-telescope/telescope-fzf-native.nvim/blob/b25b749b9db64d375d782094e2b9dce53ad53a40/README.md)
and [search backend checks](../development/integration-checks.md#checking-search-backends).
