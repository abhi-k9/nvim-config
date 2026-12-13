# Find help inside a workflow

In a `:ConfigHelp` guide, put the cursor on a relative Markdown link inside
`docs/` and press `gf` to follow it, including a linked heading. Use `b` for
topics or `q` to return to your editor. External URLs stay in the text.

Start with **F1**. Pickers and supported panels open their native key reference.
In other Normal-mode buffers, F1 or `<leader>?` shows local mappings through
which-key. Empty contexts or missing which-key fall back to Neovim help.
Press Space and wait to discover leader groups; `<leader>fk` searches mappings,
`<leader>fc` searches commands and `<leader>fh` searches help topics.

See `:help config-keymaps` for discovery shortcuts. Open `:ConfigHelp keymaps` for the full descriptions in a read-only list. Use `/` to search it.
Which-key shortens long hints to fit its popup.

Search for `indent block` to find `iI` and `aI` (capital I) in Visual or
operator-pending mode. Lowercase `ii` and `ai` select conditionals when a
Tree-sitter parser and conditional queries are available. Indentation
selections also work in plain text.

In `<leader>fk`, type a chord such as `<leader>lr` or `<Space>lr`, an action
such as `stage hunk`, or a mode such as `Terminal`. Results include global
mappings, local bindings from loaded buffers and contextual shortcuts from
the keymap cheat sheet. Enter runs an active Normal-mode binding. On a guide entry
or a binding for another buffer or mode, Enter shows the shortcut and where to use it.

References describe the active context: a Diffview merge layout has different
actions from its file-history panel. Help stays with the plugin rather than a
second hand-maintained list in the configuration.

## Why a shortcut appears or disappears

- **Global** shortcuts such as `<leader>fk` work across buffers. A local
  mapping can take priority in a particular file or panel.
- **Buffer** actions follow the current file. For example, hunk actions appear
  when Gitsigns attaches to a tracked file. On detach, earlier local mappings
  return unless you have since changed the shortcut.
- **Server features** can arrive after attachment. Inlay hints (`<leader>lh`),
  color swatches (`<leader>lc`) and linked tags (`<leader>lt`) appear when a
  server offers them for this file. The shortcuts remain until the last
  provider withdraws support or detaches. Linked editing applies across
  supporting clients. Hints and colors toggle in the current buffer.
- **Guide** rows describe shortcuts even when their panel or plugin is closed.
  To check the active mapping in the right mode, use
  [the mapping checks](../workflows/troubleshooting.md#which-mapping-is-active).

In the command line, Tab and Shift-Tab complete or move through suggestions.
For shell commands and filters such as `:!` and `:%!`, Tab requests native
completion on demand. Shift-Tab steps back in an open wildmenu. Ctrl-Z
also invokes native completion.

## Read a guide or inspect the workspace

`<leader>h` / `:ConfigHelp [topic]` reads the existing Markdown guides in a
read-only floating window. With no topic, choose from a menu; Tab completion
also supports direct commands. Topics are `quickstart`, `navigation`, `buffers`,
`workspace`, `debugging`, `git`, `keymaps`, `help`, `tools`, `images`, `install`, `offline`, `migration` and `customization`.
`/` searches the document, `b` returns to topics, and `q` / Esc closes the reader.
Narrow windows shorten the footer. The same keys work at every width.
Short reports expand to fit wrapped lines. Use `Ctrl-d` / `Ctrl-u` to scroll
when the text exceeds the window height.
The source document stays untouched. References skip FileType provisioning, so
reading a guide does not install parsers or start a language server for it.

For plugin references listed below, type `:ConfigHelp ` and press Tab, or run
an exact tag such as `:ConfigHelp dap-adapter`. This loads the provider and
opens native help. Use `:helpclose` to return. Direct `:help` can report E149
before a lazy plugin has loaded.

`<leader>wi` / `:WorkspaceInfo` shows the source window’s cwd and the roots used by
Find, Grep and Replace. It also compares tab and global cwd, visible Neo-tree roots,
Scoper's scope/build state, attached language-server roots and debugger context.
When filtering is on, look under Scoper for the rule that includes or excludes
the source file, or an indication that no include matched.
Its footer offers `r` to refresh the original source window and `h` for the
directory guide. `q` / Esc closes only that report. Plugins are queried only
when loaded; missing/unsupported APIs and resolver failures are reported.
The report does not change roots, start a debug session or load optional plugins.

These commands work in a minimal editor. A failed optional selector falls back
to the quick-start reader; `:ConfigHelp debugging` bypasses selection entirely.
If the docs folder is absent, restore it or use `:help`. Debug launch selection
has a separate guard: a failed selector never chooses a launch automatically and suggests
`:DapLaunchInfo`, which needs no picker.

## Pickers, panels and reports

Buffer-menu actions return to their source window before choosing a suitable
file pane. Opening a new menu cancels a pending selection. The action also
stops if its target disappears, you switch tabs, or the source window closes,
moves to another tab or starts showing another buffer.
The copy actions use the buffer's current filename, including a rename made
while the menu was open. An unnamed buffer shows a message and leaves the clipboard alone.
Reopen the menu in the intended tab to retry.

If you disable Trouble, `gr` uses Neovim’s LSP references action and
`<leader>xt` sends TODO markers to quickfix. Use `:help quickfix` for
navigation and list commands.

| Feature / entry point | Help / hints | Return to work |
| --- | --- | --- |
| Files, buffers, grep, symbols, diagnostics and sessions (Telescope) | F1 in either picker mode; `g?` / `?` in Normal mode; Ctrl-/ or Ctrl-_ while typing. Buffer pickers advertise mark/close keys. | F1 again or another action dismisses the overlay. Esc closes the picker. Query/selection stay intact. |
| Neo-tree files, buffers and Git-status views | F1, `g?` or `?`; native help reflects the source. `<leader>be` switches buffers/files. | Esc cancels help. Pressing an action key in help runs that tree action. `<leader>e` toggles the tree. |
| TODO comments | `:ConfigHelp todo-comments.nvim.txt` explains markers and search options. `:TodoLocList current_buffer_only=true` includes unsaved edits. | Use `:lclose` for the location list and `:cclose` for quickfix. |
| Trouble diagnostics, TODO and quickfix lists | F1, `g?` or `?`. | Native help shows close keys; `q` in the main list closes that list. |
| Diffview+ merge result | Pause after `<leader>cs` in Normal mode for [whole-file choices](../workflows/git-review.md#replace-the-whole-result). Finish in the same pane or press Esc to cancel. | The next-parameter swap stays available in the ordinary editing tab. Show BASE with `g<C-x>` before using `<leader>csb`. |
| Diffview+ diffs, conflicts, history, options and worktrees | F1 or `g?` opens native help. `:ConfigHelp git` opens the [review guide](../workflows/git-review.md). The overview marks ambiguous paths **BLOCKED**. For brackets open a file there directly and use `<leader>gd`. For environment-variable warnings use Git in the intended checkout. Other tags include `diffview.txt`, `diffview-commands`, `diffview-conflict-versions` and `gitsigns`. | `q` / Esc closes help. `<leader>gD` returns from a review, as does `q` in the file, history or worktree list. |
| Atone undo tree and side diff (`<leader>u`) | F1, `g?` or `?` opens the action reference. | `q` / Esc / Ctrl-c closes help only. In the centered diff (`gd`), `q` closes just the preview unless you mapped it yourself. In the tree, `q` / Ctrl-c closes Atone panes. Enter **reverts the buffer** to the selected undo node. |
| Buffer action menu (`<leader>bm`) | Each action has a name; the footer advertises close keys. | `q` / Esc closes the menu; Enter or a numbered action performs the selected operation. |
| Debug launch details (`<leader>dI`) | Read program/cwd, adapter command status and provider; `/` searches. | `q` / Esc closes the report; no session starts. |
| Debug value preview (`<leader>dw`) | Its footer advertises close keys. | `q` / Esc closes only that native value float, preserving code windows. |
| Optional image preview (`:ImageOpen path`) | Footer shows close/system-viewer actions; `:ConfigHelp images` explains setup and limits. | `q` / Esc closes this preview; `e` closes it and requests the system viewer. `:ImageOpen!` requests the system viewer directly. |
| Mason (`<leader>cm`) | `g?` opens full native help; Normal-mode F1 lists local mappings. | Use the native help/close keys shown there. |
| Lazy (`:Lazy`) | `?` opens native help; Normal-mode F1 lists local mappings. | Native `?` toggles help; `q` closes Lazy. |
| grug-far replacement (`<leader>sr`) | Normal-mode `g?` opens native help; F1 lists local mappings. | `q` / Esc closes help. Fields remain editable; replacement is a separate action. |
| Scoper status (`:ScoperShow`) | Footer advertises `q` / Esc. Named close mappings appear in the config's F1 / `<leader>?` reference. | `q` / Esc closes the read-only report. The footer works in standalone Scoper without which-key. |
| Scoper remove/delete selectors | Telescope F1 or Normal-mode `g?` lists the controls. | Tab marks and Enter confirms. The plain fallback uses its `(done)` row. |
| Code actions, `:ConfigHelp` and other `vim.ui.select` dialogs | The native numbered menu accepts a number followed by Enter. | Submit an empty answer to cancel. A custom selector may provide its own controls. |

In file and grep results, Tab or Shift-Tab toggles a mark. Alt-q opens the
marked rows in quickfix and Ctrl-q opens all results. Enter opens only the
highlighted row. In the [buffer pickers](../configuration/search-session-configuration.md#context-help-and-buffer-actions),
Ctrl-d or Alt-d closes marked buffers and skips unsaved edits.

Telescope's native help is a compact, current-mode overlay. Long lists can be
clipped on small terminals; use mapping/help search for a larger reference.
An extension with its own title/layout can override the default F1 border hint.
Help still applies unless that picker supplies its own mapping.

## Editing, debugging and external programs

These workflows already have useful discovery paths. They do not need a new
input-mode F1 handler or custom help window.

| Workflow | Discovery path | Useful distinction |
| --- | --- | --- |
| Attached LSP actions and Git hunks | Normal-mode F1 / `<leader>?` lists attached mappings; Space-l / Space-g opens leader hints. `:checkhealth vim.lsp` and `:Gitsigns` completion inspect availability. | Mappings and server/tool capabilities are separate. |
| Completion and snippets | Ctrl-n/Ctrl-p opens/selects; Ctrl-y accepts; Ctrl-e dismisses. Ctrl-space shows the menu or toggles documentation; Ctrl-b/Ctrl-f scroll visible documentation. See `:ConfigHelp blink-cmp.txt`. | Tab and Shift-Tab move through native placeholders. Escape ends the snippet session. See `:help vim.snippet`. F1 is not captured globally in Insert mode. |
| Debugger panes | F1 / `<leader>?` in Normal mode lists the focused element's mappings; Space-d shows debugger commands. See the [debugger guide](../configuration/debug-terminal-configuration.md). | DAP UI has no native help-page action. Expand/open/edit/remove actions differ by element. |
| Debug REPL | Type `.help` at its prompt for native commands; `:ConfigHelp dap.repl.open()` describes the API. | REPL command help is separate from debugger-pane keymaps. |
| Terminal | Esc-Esc enters terminal Normal mode, then F1 / `<leader>?` lists local mappings. See `:help terminal-input`. | Running programs receive their own input. Their `--help`, `help`, `man` or `?` commands depend on the program. |
| Lazygit (`<leader>tg`) | Use lazygit's own `?` keybinding menu. | External program configuration/version controls that help; Neovim does not intercept its key. |
| Alignment (`ga` / `gA`) | Use `gA` for preview and wait for mini.align's helper status; `:ConfigHelp MiniAlign-modifiers-builtin` lists modifiers. | This character-input workflow gets no injected global help chord. |
| Jump labels / structural jumps | Use Ctrl-s during `/` or `?` to toggle Flash labels. Esc cancels. Repeat a confirmed local edit with `.`. See `:ConfigHelp flash.nvim.txt` and global mapping search. | F1 is not an extra character-input handler inside Flash. |
| Fold preview | `K` peeks a closed fold. Elsewhere it tries LSP hover, then native keyword lookup. See `:ConfigHelp ufo.txt`. | Tab switches focus. In either window, `]f` previews a child and `[f` returns to its parent. In the preview, Enter jumps to the selected line and `q` dismisses the preview without opening the fold. |
| Quickfix/location lists | `:help quickfix`, or F1 / `<leader>?` for existing local mappings. `[q` and `]q` move through quickfix unless a Trouble list is open in this tab. | The ordinary list gets no new custom help page. |
| Formatters and optional tools | `:ConformInfo`, `:checkhealth config` and command completion show configured/available integrations. | Inspection does not imply every optional tool is installed. |

## Portability and customization

F1 may require Fn+F1 on macOS, and terminal/system shortcuts can intercept it.
Use the native alternatives above. Ctrl-Shift-? is not required: legacy terminals
can encode it as Backspace/Delete. Literal `?` and `g?` remain normal text in
search prompts; new generic discovery mappings apply only in Normal mode.

Buffer-local plugin bindings take precedence over generic F1. Local Lazy `opts`
overrides remain authoritative. Diffview's F1 actions reuse the locked plugin's
native help callbacks, retaining each layout's target; Atone uses its documented
help-key lists. Scoper's native picker references work without this host config.
There is no global plugin dispatcher or per-keystroke help rendering.
