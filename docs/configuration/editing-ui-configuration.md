# Editing, UI and retention preferences

Put personal preferences in [local.lua](customization.md) beside `init.lua`.
Copy the fields you need into its returned table and restart Neovim. The
example changes several defaults. For a first change, try just the `ui`
table if your terminal displays boxes in place of icons.

[Editing](#content-and-navigation) · [Appearance](#themes-fonts-and-motion) ·
[Scrolling](#scrolling) · [Change markers](#overview-scrollbar) ·
[Tabs and buffers](#tab-and-buffer-overview) · [Diagnostic counts](#bufferline-diagnostic-counts) ·
[Folds](#fold-persistence-and-split-sizing) ·
[Cleanup](#retention)

```lua
return {
  editing = {
    trim_skip_filetypes = { "markdown", "diff", "text" },
    continue_comments = true,
    equalize_windows = false,
    prose_undo = {
      enabled = true,
      filetypes = { "markdown", "text", "gitcommit" },
      chars = { ",", ".", "!", "?", ";", ":" },
    },
  },
  mappings = { navigation = true },
  ui = { colorscheme = "habamax", icons = false, reduced_motion = true },
  retention = { views_days = 30, log_max_bytes = 10 * 1024 * 1024 },
}
```

## Content and navigation

| Setting | Shipped default | Behavior |
| --- | --- | --- |
| `editing.format_on_save` | `false` | Run Conform on eligible writes. See [opt-in, pauses and custom overrides](tooling-configuration.md#opt-into-format-on-save). |
| `editing.trim_whitespace` | `true` | Strip trailing whitespace on save. Accepts a boolean or `function(bufnr)` returning whether to trim the written buffer. Only `true` allows trimming. An error or a non-boolean result warns and leaves whitespace intact. |
| `editing.trim_skip_filetypes` | `{ "markdown", "diff" }` | Replace the filetype exception list. An empty list removes these configurable exceptions. |
| `editing.continue_comments` | `false` | When false, remove `c`, `r` and `o` from the filetype's `formatoptions`. When true, leave the filetype/user's flags alone; this does not force continuation in every filetype. |
| `editing.cpp_cindent_from` | `5000` | First line count at which [C++ indentation](#indenting-long-files) uses Neovim's `cindent()`. Set to `false` to keep Tree-sitter indentation. |
| `big_file.recovery` | `"never"` | [Large-file swap](../workflows/swap-files.md#editing-large-files). Choose `"on_edit"` to checkpoint the first edit or `"always"` to keep native swap from open. |
| `editing.equalize_windows` | `true` | Equalize split sizes when Neovim receives `VimResized`. |
| `editing.prose_undo.enabled` | `true` | Create an insert-mode undo break after configured punctuation in configured prose filetypes. |
| `editing.prose_undo.filetypes` | `{ "markdown", "text", "gitcommit" }` | Replace the list of participating filetypes. An empty list disables participation. |
| `editing.prose_undo.chars` | `{ ",", ".", "!", "?", ";", ":" }` | Replace the list of single-character keys. An empty list creates no punctuation maps. |
| `mappings.navigation` | `true` | Install display-line `j`/`k`, centered `n`/`N`, horizontal Alt-h/Alt-l and the custom scrolling integration. Other editing, window and plugin mappings keep their own normal overrides. |

**Why did my file change when I saved it?** Three settings can affect
whitespace on save. Check them in this order.

1. Look for `trim_trailing_whitespace` in the project's `.editorconfig`.
   When present, Neovim follows that value and the config skips its trim hook.
2. Check `editing.trim_whitespace` and the filetype exceptions above.
   Use `:setlocal filetype?` to see which filetype applies.
3. Check [format on save](tooling-configuration.md#opt-into-format-on-save).
   [`:FormatInfo`](tooling-configuration.md#inspect-formatting-for-this-file) shows which trimming rule applies.
   `:FormatToggle` controls Conform independently of trimming.

The config's trim hook skips binary, read-only, nonmodifiable, special and
large-file buffers. It always skips `filetype=diff`. Running `:diffthis` on
a C++ buffer leaves the filetype as `cpp`, so normal trimming still applies.
Background writes trim the buffer being saved and preserve your active view.

To skip a directory, give the trim hook a function. This one preserves trailing
spaces in files under `generated`.

```lua
return {
  editing = {
    trim_whitespace = function(bufnr)
      return not vim.api.nvim_buf_get_name(bufnr):match("[/\\]generated[/\\]")
    end,
  },
}
```

Prose punctuation mappings are buffer-local. A later filetype or policy change
removes only the mappings that this configuration installed and still owns.
Independent buffer-local replacements are preserved. Like the original default,
a mapped punctuation character does not trigger an insert abbreviation for that
character. Each listed `chars` item must be a single character, not a key notation
such as `<CR>`.

Saving to a new filesystem path automatically creates its parent directories,
including when `:write other/path.txt` targets a different name from the current
buffer. Range writes and appends such as `:1,3write exports/part.txt` and
`:1,3write! >> logs/notes.txt` also create parents without trimming the source.
Virtual paths are left to their providers: URI schemes such as `oil://`,
`git+ssh://` and `provider-name://` do not create local directories. Windows drive
paths continue to use normal directory creation.

### Indenting long files

In a buffer with `filetype=cpp`, Enter, `o`, `O` and `=` can ask Tree-sitter
to find indentation rules across the entire syntax tree. From 5,000 lines
onward the config calls Neovim's built-in `cindent()` instead. It can align
continuations, templates and case labels differently. Existing text stays
as written until you edit or reindent it.

The check uses the line count at each indentation request. Shrink the file
below the threshold and the next request uses Tree-sitter again. Highlighting,
text objects, folds, clangd, hints and swap keep their own settings. The
[large-file byte limit](../workflows/swap-files.md#editing-large-files) still applies.
On a reread above that limit, the config clears its own Tree-sitter
indent expressions. Use `:setlocal indentexpr?` to check for a custom one.

Use `:ConfigInfo editing.cpp_cindent_from` and `:verbose setlocal indentexpr?`
to check your settings. To keep Tree-sitter at every size where it is available,
put `cpp_cindent_from = false` in the `editing` table of `local.lua`. To switch
earlier or later, set a line count of at least 1. A custom C++ indent expression
takes precedence. Without a matching indent query, Neovim keeps the filetype's
indenter. See the [C++ measurements](../development/performance.md#measure-indentation-in-long-files).

### Split or join arguments

Place the cursor inside a call, initializer or table and press `gS`.
For example, `f(a, b)` splits into a call with one argument per line.
Press `gS` again inside it to join. For a precise target use characterwise
Visual mode and include both brackets, for example `va(gS`. Use `u` to undo.

mini.splitjoin matches balanced parentheses, brackets, braces and simple
quoted strings with Lua patterns. It cannot parse all escaped quotes,
comments or templates. The shortcut declines likely C-family angle brackets
and common comment markers, which can also skip valid expressions. Inspect
the result before saving. It skips large-file mode and special buffers.
See `:ConfigHelp mini.splitjoin` for the plugin reference.

### Comments and snippets

Use `gcc` on a line or `gc` with a motion or Visual selection. Neovim reads
Tree-sitter query metadata and injected languages where available. For example,
a Lua code block in Markdown uses `--` with both parsers active. Otherwise
check the buffer default with `:setlocal commentstring?`.

Blink reads the friendly-snippets collection and offers its definitions
alongside language-server completions. Neovim expands the selected snippet.
Use Ctrl-e to dismiss the menu without inserting a suggestion. Accept
with Ctrl-y, then use Tab and Shift-Tab to move between placeholders. Neogen
uses the same native jumps for `<leader>cd`. Escape ends the snippet session.
If Neovim rejects a simple nested default, Blink retries with the outer
placeholder containing the default text. For example, accept `ase` in Python
and advance past the expected and actual values. The last selection includes
the comma and quoted message. Backspace removes that whole optional argument.
The retry only flattens a single-use inner field. It skips escaped snippets
and preserves linked fields and the final cursor stop (`$0`). If expansion
still fails, use separate numbered stops in your own snippet.

Place the cursor on a declaration before pressing `<leader>cd`. In Lua,
`local greet = function(name) end` gets a parameter annotation and
`local count = 1` gets a type annotation. For a multiple assignment, put
the cursor on the name or function you want to document. Shared punctuation
leaves the line unchanged. Split the assignment if both functions need
their own comments.

Lua functions get one `@return` for any value returned in their own scope,
including `return nil` inside a loop or conditional. Bare exits and returns
inside callbacks are ignored. An attached documentation block stays intact.
Use Tab and Shift-Tab to move through the description, parameters, varargs
and return value. Press Escape, then `u` to undo a fresh insertion.

Python docstrings omit exceptions and yields from nested definitions.
Move an inline Python body onto an indented line before generating a docstring.
For JavaScript and TypeScript, select a single binding in a declaration.
An attached JSDoc or TSDoc comment prevents a second insertion.

For a CUDA kernel or device function, use `<leader>cd` to insert Doxygen.
The `cuda` parser installs on demand when enabled. With automatic installation
off, run `:TSInstall cuda` and wait for it to finish. A missing parser leaves
the buffer unchanged.

On a TypeScript interface or object alias, `:Neogen declaration` lists type
parameters and direct fields. A nested object or callback gets one entry.
Methods have their own `:Neogen func` comments. Unions and intersections keep
a summary and any generic parameters. TSX uses the same rules with the `tsx`
parser. For a C# record or struct, `:Neogen class` includes primary constructor
parameters. Use `:Neogen type` on an enum member.

See `:ConfigHelp neogen-usage`. Use `:InspectTree` to check the parser.
Type `:Neogen ` followed by Tab to
list the targets for this filetype. For example, use `:Neogen class` inside a
method to document its enclosing class.

See `:help vim.snippet` for the native API. If you use custom LuaSnip snippets
or mappings, migrate those overrides or configure that engine separately.

## Themes, fonts and motion

`ui.colorscheme` defaults to `"catppuccin"`. The Catppuccin variants, such as
`"catppuccin-latte"`, use the same plugin. A stock scheme, such as `"habamax"` or
`"retrobox"`, disables that plugin and activates the stock scheme during plugin
configuration. Bufferline falls back to its generic highlights; lualine retains
its existing `theme = "auto"`. Other themes should be added and activated with a
normal Lazy spec in `plugins`; `ui.colorscheme` does not install a theme plugin.

`ui.icons` defaults to `true`. Set it to `false` for an ordinary terminal font:
shared diagnostic, Git and fold indicators use ASCII, the statusline and
Bufferline omit file icons, and which-key uses text key
labels. Markdown retains code/table rendering with plain heading markers and
raw checkbox/link/quote text. Ordinary Unicode borders and third-party UI text
can still appear. The devicons plugin may remain installed as a dependency;
font portability does not require removing shared dependencies.

Each named file split uses one row for Neovim's `winbar`. It shows the filename
and `[+]` for unsaved changes. Use `:file notes.txt` to name a draft without
writing it. All its file splits update immediately, including those in other
tabs. To reclaim the row, set `ui.winbar = false`
in your local settings. Diffview labels and debugger controls keep their own bars.

The global statusline uses the full editor width across splits. Below 80 columns
it prioritizes the mode, filename, modified flag, macro recording and cursor
position. Widen the editor to restore the relative path, Git and diagnostic
counts, file details, LSP progress and position percentage. At 100 columns or
more, left-click the Scoper scope or [build label](../scoper/scoper-integration-notes.md#choose-the-source-database)
to open the panel. Right-click it to [inspect saved commands](../scoper/scoper-integration-notes.md#inspect-compilation-commands)
for the active file.
Use `<leader>wp` or `<leader>ci` at any width. When space runs out,
Neovim clips Git details first, then diagnostics and the beginning of long
paths. Look for `[+]` on modified files and `[-]` on read-only files.

LSP progress follows the servers attached to the current buffer. A spinner
beside a server name means work is in progress. A check mark or `done` means
the server finished reporting work. Switching colorschemes during active
work can reset these indicators. A server may still be busy even when its
spinner disappears. See the [reproduction notes](../development/integration-checks.md#checking-lualine-progress-after-a-theme-change).

Theme, icon, motion, global/tab buffer ownership and navigation-map decisions are
startup settings. Restart Neovim after changing them; registering a trusted
project overlay after plugins have loaded does not undo existing plugin hooks.
Content-editing policies are checked when their corresponding events run.
Layout, glyph and folding-provider refinements remain ordinary plugin `opts`
overrides rather than separate configuration keys.

## Scrolling

Press **Ctrl-d** or **Ctrl-u** in Normal or Visual mode to move half a page
and center the cursor. Repeating the same key extends the destination.
Reversing direction mid-scroll starts from the intended destination,
so you can press Ctrl-d then Ctrl-u without waiting for the animation.
Try `5<C-d>` to move five lines. Neovim remembers that distance for later
half pages in this window. Use `:setlocal scroll=0` to restore half a window.

Use `zt`, `zz` or `zb` to place the current line near the top, middle or
bottom. Neoscroll animates these alignments and the centered half pages.
Ctrl-f and Ctrl-b animate to Neovim’s native page destinations, including counts and rapid reversals. Ctrl-e and Ctrl-y scroll
one line. Select mode and picker shortcuts keep their own behavior.

Large files in big-file mode move immediately. Terminal, prompt and
`nofile` buffers skip Neoscroll animations. The [overview scrollbar](#overview-scrollbar)
and [image previews](image-previews.md) have independent controls.

Choose a startup setting in `local.lua` and restart after making changes.

- Set `ui.reduced_motion = true` to keep centered half pages without animation
  and show a static dot for LSP progress. The default is `false`.
- To turn off only scroll animations, add `{ "abhi-k9/neoscroll.nvim", enabled = false }`
  to your `plugins` list. Remove any old Snacks scroll override to avoid
  running two animation providers.
- Set `mappings.navigation = false` to leave navigation keys, including
  half pages, to Neovim.

Run `:checkhealth neoscroll` in a regular file to check the active mappings.

## Overview scrollbar

Press **Space w b** in Normal mode to toggle the right-hand overview for
this editor. Pause after **Space w** for the which-key hint. The overview
starts on and follows the active split. It appears when the file extends
beyond the window. The shaded segment shows the visible region. Positions
use file lines, so folding and wrapping can make the scale approximate.

| Mark | Meaning | Next action |
| --- | --- | --- |
| `+` / `~` / `-` | Start of an addition, change or deletion (green, yellow or red in the default theme) | Check the comparison below |
| `*` | Latest edit location (blue), even after a save | Press `g;` for an older edit or `g,` for a newer one |
| `E` / `W` | Diagnostic error or warning | `<leader>fD` to list diagnostics in this buffer |
| `=` | Highlighted search match | `n` / `N` to move, Escape to clear highlighting |

**Which changes am I seeing?**

- **Git files** follow Gitsigns, normally comparing the buffer to the index.
  Saving can leave marks in place. Staging a hunk clears its unstaged mark.
  Use `]h` / `[h` to visit hunks and `<leader>gp` to preview one in the
  active split. Move the cursor to dismiss the preview.
  See [Git comparisons](../workflows/git-review.md#choose-the-comparison).
- **Standalone text files** show edits since the last read or successful
  save of that file. Try changing a line, pressing `u`, then Ctrl-r. The
  mark disappears and returns. Saving clears the change marks. Writing a
  copy keeps them. During typing they update on idle or leaving Insert mode.
  Use `:ScrollViewNext saved` and `:ScrollViewPrev saved` to visit these
  right-edge marks.
- **The star** follows Neovim's last change mark (`'.`) in either case.
  Entering Insert or Replace mode and pressing Escape without typing
  leaves it in place. It can remain after undo or save. For the full
  undo tree, use `<leader>u`.

**When does a standalone comparison start?**

- **New file.** Open a missing file with `:edit notes.txt`, or start with
  `:enew` and use `:file notes.txt` for a path that does not exist. You can
  type before or after naming it. The first `+` marks the start of the added
  lines, even if the parent directory is missing.
- **Rename.** Changing a named buffer's path with `:file` drops the old
  comparison. Repeating the same name with `:file %` keeps it. Giving a
  draft an existing path does not read the file. Read it or save it
  successfully to start a comparison.
- **Uncertain path.** A dangling symlink, a literal `file://` name or a path
  Neovim cannot check gives no empty baseline, even if `:edit` reports a new
  file. The star still tracks edits. Reading through a working symlink
  gives the usual comparison.
- **Save.** A successful `:saveas` starts from the text written to the new
  name. Writing a copy never starts or resets a comparison. A failed or
  cancelled write keeps the comparison if the name stays the same.
- **Startup and visibility.** Hiding the buffer or toggling the bar keeps
  the comparison. New drafts named before the UI attaches still show
  additions. If an existing file already has unsaved edits when the UI
  attaches, its original text is unavailable until a fresh read or save.
  Unloading the buffer or attaching Gitsigns ends the comparison. After
  detaching Gitsigns, read or save the file again.

Each row has room for one mark. Errors take priority over warnings, then
changes, search matches and finally the star. The bar yields to text and
the cursor. Mouse bindings and left gutter signs stay unchanged.

Use `:ScrollViewToggle` for the whole bar. To hide just the star, run
`:ScrollViewToggle latestchange`. Other groups are `saved` (standalone
edits), `gitsigns`, `diagnostics` and `search`. Toggling a group changes
visibility only. To start hidden, merge the following into `local.json`
or set `ui = { scrollbar = false }` in the table returned by `local.lua`.
Restart Neovim. The shortcut still works. `:ConfigInfo ui.scrollbar` reports
the startup preference.

```json
{ "ui": { "scrollbar": false } }
```

Panels, terminal buffers, floats, virtual documents and files in large-file
mode have no bar. Loading a large file in the background leaves the active
split's bar alone, even when both files share a filetype.
ScrollView also limits sign processing to 20,000 lines and
1,000,000 bytes by default. A longer ordinary file can show just the viewport.
If the bar is missing after updating, run `:Lazy restore` and restart. When
installing offline, use a seed built with the updated lockfile.

## Tab and buffer overview

Open `<leader>bo` or `:ScopeList!` to see one row per tab membership.
The first column is the tab number, with `*` on your current tab. A `+`
marks unsaved edits, `=` means the same buffer belongs to several tabs
and `h` means no window in that tab displays it. Use `:ScopeList` to
read long paths at full width.

Move with `j` and `k`. Enter visits the owning tab and focuses an existing
split when possible. Press `m` to move a file or `c` to share its edits,
then select a destination and press Enter. Moving a tab's only listed
buffer shares it to keep the source usable. Press Esc to cancel, `r` to
refresh, `?` for help or `q` to close.

In an editing split, press Ctrl-W then `T` to move the window to a new
tab. If another split in the original tab still shows the same file, both
tabs keep it. Edits remain shared.

Use `<leader>fb` for this tab’s buffers and `<leader>fB` for all tabs.
In either picker, press Tab to mark buffers. Ctrl-d or Alt-d closes clean
buffers, Alt-s saves, Alt-x saves and closes, and Alt-r discards edits by
reloading from disk. Press F1 for the available actions. See
[batch confirmations](search-session-configuration.md#context-help-and-buffer-actions).
In the all-tabs picker, Enter follows the owner and Ctrl-W opens the file
here too. Reopen the picker if tabs
change or a session loads before you select a file. Scope ignores stale
selections. The overview and its mapping are disabled in
`sessions.global_buffers` mode.

## Buffer navigation

Press `[B` to move the current buffer left and `]B` to move it right.
Each tab remembers its own order, even if both tabs show the same files.
For example, move C left in A B C. After reordering files in another tab,
return to the first and press `<leader>2` to open C. Sort commands also
apply to the current tab. Pins stay with a buffer wherever it appears.
Set `sessions.global_buffers = true` before startup to share one list and
one order across all tabs.

Press `<leader>bs` or click a hidden count to open `:BufferLineSelect`.
The list includes off-screen buffers and collapsed groups in the active
scope. Jump positions follow pins and sorting. Directory names and buffer
numbers distinguish duplicate labels. The list also marks pins and unsaved
changes. Use `<leader>bj` to jump by a visible letter and `<leader>bJ` to
close by letter. Esc cancels.

`<leader>1` through `<leader>9` match the superscripts. `<leader>0` goes
to the last entry. Use H and L to cycle. Right-click or press `<leader>bm`
for the action menu. A newer menu supersedes a pending action. If the source
window changes buffers before the action runs, reopen the menu to try again.
Pinning keeps focus in the original window. If a pin changes while the menu
is open, the old action leaves the newer choice alone. Opening a file from
a sidebar or floating preview uses an editor window in the same tab. If
that window switches files as it gains focus, retry from the intended split.
The icon-free profile uses thin separators and ordinary `<` and `>` arrows.

### Closing a file shared by several tabs

Closing a buffer removes it from every tab that shares it. For example,
open A and then Shared in one tab, B and then Shared in another. Press
`<leader>bd` on Shared in the first tab. The first tab returns to A and
the second to B. Focus stays in the first tab. The same rule applies to
Bufferline and the [buffer pickers](search-session-configuration.md#context-help-and-buffer-actions).

Each affected split prefers its alternate buffer (`#`) if it still belongs
to that tab. Otherwise it shows the most recently used loaded file or draft
in the tab. Panels and files selected for closing are skipped. If nothing
qualifies, the affected splits in that tab share a new empty buffer.
With `sessions.global_buffers = true`, all tabs choose from the global list.

`<leader>bd` skips unsaved files. Use `<leader>bD` only if you intend to
discard the current edits. If an autocmd changes the text, name or output
options (such as line endings) while windows switch, the close fails.
The draft may now be hidden. Check `:ls!`,
open it with `:buffer N` using its buffer number and review it before retrying.

`<leader>bP` keeps pinned buffers. Use `<leader>bo` to inspect which tabs
share a file before closing it. A window with `'winfixbuf'` cannot switch
buffers. It closes when possible, and the buffer stays open if a window
still needs it.

## Bufferline diagnostic counts

`ui.bufferline_diagnostic_cache` defaults to `true` and selects the maintenance
fork's supported `diagnostics_cache` option. It caches exact native diagnostic
counts by buffer and namespace. It reads the workspace once,
then refreshes only changed buffers on the next eligible redraw. Repeated
`DiagnosticChanged` events coalesce. Wiping a buffer drops its cached counts.
The first redraw after session restore refreshes counts for surviving buffers
because session loaders can suppress diagnostic events.
Namespace, buffer and global enable/disable changes remain live because redraws
check each group's enabled state without scanning individual diagnostics.

Error, warning, info and hint counts use the same glyphs as the statusline.
The badge takes the highest severity color. Filenames and pins retain their
theme colors. To color the whole label again, override the plugin option
`diagnostics_highlight_name = true` in your Lazy spec.
Insert/replace mode keeps the previous counts unless Neovim's diagnostic
`update_in_insert` setting permits updates. Other diagnostic providers delegate
to Bufferline's original getter.

To compare counts with caching disabled, merge this setting into `local.lua`
and restart. [The UI spec](../../lua/plugins/ui.lua) passes the setting to
Bufferline. The fork implements the cache, resets it when setup runs again
and tests the counting rules. The config tests check that the integration
leaves Bufferline's diagnostic getter in place.

```lua
return { ui = { bufferline_diagnostic_cache = false } }
```

Close-unpinned (`<leader>bP`) reads a fresh ordered list and checks every
pin before closing anything. Unknown pin state cancels the operation.
The default policy skips unsaved edits and preserves splits in one batch.
The menu and close-unpinned mapping honor a replaced or disabled
`close_command`. Only `<leader>bD` explicitly discards edits.

### Narrow windows and saved order

When the active tab label no longer fits, compact mode shows the active
filename and adds its number, modified marker and diagnostics as space permits.
The numbered buffer jumps keep their usual targets. Restoring a session also
reapplies saved pins and custom order after the session loader recreates
hidden buffers from scope.nvim’s per-tab groups.

### Migrating saved pins

Back up your sessions before switching Bufferline versions. When moving from
upstream Bufferline to this config's fork, re-pin files from ambiguous
comma-separated records and save the session again. A single legacy filename
restores directly. Re-save sessions created before Neovim 0.12 as well.

To roll back, restore the matching config and plugin lockfile together, run
`:Lazy restore` and restart Neovim. Upstream reads the old pin format. Restore
your session backup or re-pin the files you want to keep.

## Fold persistence and split sizing

UFO tries LSP first. Its fallback is Tree-sitter when the parser has a
folds query, or indentation otherwise. Python and Vim script use
indentation directly. Automatic providers skip the `git` filetype, special
buffers and large files. In a large file you can still create a manual
fold with `:1,3fold` and toggle it with `za`. Large files skip saved views.

Fold headers measure tabs from their position in the line, even across
syntax highlights. In narrow splits the count appears on its own. If
the full number cannot fit, only the fold marker is shown when it fits.

Use `zM` to close all folds and `zR` to open them
without changing `'foldlevel'`. With the shipped settings, `zr` also opens
all folds. If you set `close_fold_kinds_for_ft` in UFO's options, `zr`
closes ranges of the specified kinds again when the provider labels them.
For example, an `imports` filter can keep an import block closed while you
open the rest of a file.

Use `zf` on a Visual selection to add a manual fold. Press `K` on a closed
fold to [preview nested blocks](../getting-started/context-help.md#editing-debugging-and-external-programs).

Editing the source dismisses its preview. Press `K` on the closed fold to
preview the updated text. Attaching a hover-only language server leaves
closed folds alone. After a parser or folding query finishes installing,
UFO can choose it on the next provider update. Use `:UfoInspect` to check
which provider supplied the current ranges.

If you maintain a custom `folds.scm`, mark each fold with `@fold` or name
the range `"fold"` in `#make-range!`. Keep helper captures used by predicates
or range endpoints. UFO no longer turns those helpers into extra folds.

For a custom fold provider in `local.lua`, return ranges directly, a
`vim.async` task that produces them, or a promise from `require("ufo.promise")`.
Load the module inside the provider so UFO can still load on demand.
See `:ConfigHelp ufo.txt` and search for `ufo-promise`.

Open and closed states are saved per file in native view files, independently
of sessions. Restoring folds preserves the live cursor and scroll. Modified
buffers skip both saving and loading views. Views older than the source file
are skipped.

Windows showing the same file share one saved view. When a session restores
several splits, each starts from that view and keeps its own cursor and
scroll position. Use `zo` to open a fold in one split and leave it closed
in another. The view loads once. Pausing after that first keystroke keeps
your choice, even if the language server supplies folding ranges later.

`editing.equalize_windows` controls what happens when the terminal resizes.
The `<leader>wm` zoom toggle restores split sizes if the layout is unchanged.
If you added, removed or exchanged splits, leaving zoom equalizes them.
Debugger panel width protection has its own
[fixed-column contract](debug-terminal-configuration.md#fixed-window-widths-during-debugging).

## Retention

`retention.views_days` defaults to `90`. Set a finite positive number of days to
change the cutoff, or `false` to disable cleanup. The first eligible exit prunes
expired native view files directly inside the configured `viewdir`. Unrelated
files and directories are preserved. The next scan is due 24 hours later.

`retention.log_max_bytes` defaults to `20 * 1024 * 1024`. Set a finite positive
byte count or `false`. Rotation runs once at startup before LSP clients open the
log. A larger existing `lsp.log` is renamed to `lsp.log.old`, retaining one prior
generation. A failed rename leaves the existing log in place. Changing this
setting takes effect at the next startup. Rotation does not coordinate live
writers in other Neovim instances: a Unix writer can continue in the renamed
file; Windows may refuse the rename while a writer has it open.

## Validation and references

If you tried the `ui` example at the top, restart and check the result
in an ordinary file.

- [ ] Run `:ConfigValidate`. Check the selected personal file and resolve
  any new warnings. `:ConfigInfo ui.icons` should show `false`.
- [ ] Run `:echo g:colors_name`. Expect `habamax` with that example.
  If a different theme loads, check the active project and theme overrides.
- [ ] Open a file longer than the window. With the default overview enabled,
  the right edge shows the visible region. Toggle `<leader>wb` twice to
  see it disappear and return.

### Regression coverage

`tests/editing_policy_spec.lua` exercises false/empty/predicate policies,
background-buffer writes, EditorConfig and safety guards, comment continuation,
preservation of independent prose mappings, and filesystem versus virtual write
destinations. `tests/cpp_indent_spec.lua` checks indentation, overrides and
threshold crossings. `tests/native_snippets_spec.lua` checks first-use expansion,
Escape and Doxygen tab stops. `tests/retention_policy_spec.lua`
uses disposable files for disabled/custom retention. `tests/ui_policy_spec.lua`
also starts the full configuration with a real override file, a stock scheme,
no icons, reduced motion and global buffers, then loads the deferred UI plugins.

The underlying contracts are documented in Neovim's
[`formatoptions`](https://neovim.io/doc/user/change/#fo-table),
[`EditorConfig`](https://neovim.io/doc/user/editorconfig/),
[`viewdir`](https://neovim.io/doc/user/options/#'viewdir') and
[`nvim_buf_call`](https://neovim.io/doc/user/api/#nvim_buf_call()) references,
and the [lualine](https://github.com/nvim-lualine/lualine.nvim),
[bufferline](https://github.com/abhi-k9/bufferline.nvim) and
[which-key](https://github.com/abhi-k9/which-key.nvim) configuration documentation.
