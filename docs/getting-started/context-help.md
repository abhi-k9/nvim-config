# Find help inside a workflow

If you know what you want to do, search for the action. If you are already
inside a tool, ask that tool for its keys.

| I want to… | Try |
| --- | --- |
| See actions for this file or panel | Press F1. In a supported panel this opens native help. In other Normal-mode buffers F1 and `<leader>?` list local mappings, with Neovim help as a fallback. |
| Explore related actions | Press Space and wait for the which-key menu. |
| Find a shortcut by name | `<leader>fk` searches mappings. Use `:ConfigHelp keymaps` for full descriptions and `/` to search that list. |
| Look up a command or help topic | `<leader>fc` finds commands and `<leader>fh` finds help topics. |
| Check a manager upgrade | `:ConfigHelp manager` explains the saved checkout, origin check and rollback. It works without plugins. |
| Read a walkthrough | `:ConfigHelp` opens the topic list. In a guide press `gf` on a relative Markdown link to follow it inside `docs/`, `b` for topics or `q` to return to your editor. External links stay in the text. |

[Check overrides](#why-a-shortcut-appears-or-disappears) ·
[Guides and plugin help](#read-a-guide-or-inspect-the-workspace) ·
[Pickers and panels](#pickers-panels-and-reports) ·
[Editing and debugging](#editing-debugging-and-external-programs)

See `:help config-keymaps` for a short reference. The which-key popup can
shorten long descriptions to fit the window.

Pause after `v` or `d` and the statusline can update while which-key waits
for a motion. For linewise (`V`) and blockwise (`Ctrl-V`) selections, hints
stay hidden until you type a prefix with more choices. Press Esc or Ctrl-C to cancel
a pending operator. The next motion should move the cursor normally.

Search for `indent block` to find `iI` and `aI` (capital I) in Visual or
operator-pending mode. Lowercase `ii` and `ai` select conditionals when a
Tree-sitter parser and conditional queries are available. Indentation
selections also work in plain text.

In `<leader>fk`, type a chord such as `<leader>lr` or `<Space>lr`, an action
such as `stage hunk`, or a mode such as `Terminal`. Results include global
and local mappings plus contextual shortcuts from the keymap cheat sheet.
Both the picker and `:ConfigHelp keymaps` show full descriptions.
They omit the temporary prefix mappings that open which-key. If these are
the only local mappings, F1 and `<leader>?` open Neovim help. Look at
the mode and the label before using a shortcut.

| Label | What it means in the window where you started |
| --- | --- |
| `[Active global]` | This binding applies in the indicated mode. |
| `[Active buffer #N]` | Buffer N supplies the binding for this mode. |
| `[Shadowed global]` | The row names the local action that wins. Another mode may still use the global action. |
| `[Other … buffer #N]` | A different loaded buffer has this mapping. Similar entries for the same filetype show a count and one example buffer. |
| `[Guide]` | A documented shortcut for a particular context, even if the tool is closed. |

A file and line, when available, identify the script or Lua callback.
In the picker, Enter runs only a binding that was active in Normal mode
and still matches in the original window and buffer. Other rows show
details. If the mapping or window changes, reopen the picker to refresh it.

The focused pane matters. For example, in Diffview+ the merge result and
file history panel offer different actions. Press F1 in the pane you plan
to use.

## Why a shortcut appears or disappears

- **Global** shortcuts such as `<leader>fk` work across buffers. A local
  mapping can take priority in a particular file or panel.
- **Window shortcuts** appear under Space w. Press `b` there to toggle the
  overview. `:ConfigHelp scrollbar` explains Git and saved-file changes,
  the latest edit marker and the startup setting.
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

Use `<leader>h` to choose a guide or type `:ConfigHelp ` and press Tab to
complete a topic. To jump directly to a guide, try `:ConfigHelp git`.

For machine and project settings, start with `:ConfigValidate`. Type
`:ConfigInfo ` and press Tab to choose a section or setting. Use `/` to
search either report and `q` or Escape to close. See
[how to read the results](../configuration/customization.md#inspect-a-setting).

| Task | Topics |
| --- | --- |
| Start using Neovim | `quickstart`, `navigation`, `buffers`, `scrollbar`, `help`, `keymaps` |
| Set up your environment | `install`, `launcher`, `manager`, `offline`, `tools`, `migration` |
| Work on a project | `workspace`, `compile`, `git`, `debugging`, `breakpoints`, `profiles` |
| Compare `:DiagnosticShare` with the detailed dumps | [`diagnostics`](../workflows/troubleshooting.md#share-diagnostics) |
| Adjust the config | `customization`, `formatting`, `images` |
| Recover work or diagnose problems | `recovery`, `swap`, `troubleshooting` |
| Browse titles and headings | `search` |

Try `:ConfigHelp search mapping active` to match both words in any order.
Use `:ConfigHelp search` for the full outline. Move to a result with `/`
or the cursor keys and press Enter or `gf` to read the section. For example,
`:ConfigHelp search project-root templates` finds the [C++ templates](../templates/cpp/README.md).

Try following a checklist in the editor.

- [ ] Run `:ConfigHelp search first launch`. Select **First launch** in the
  setup reference and press Enter. The guide opens at the checklist.
- [ ] Place the cursor on the **profile and folder layout** link and
  press `gf`. You should land on **Where things live**.
- [ ] Press Ctrl-o. The cursor returns to the link. Press `q` to return
  to editing. The boxes are reminders in this read-only view.

The reader opens a read-only copy without starting a language server or
installing parsers. Use `/` to search and Ctrl-d / Ctrl-u to scroll.
Place the cursor on a link label or its target. Press `gf` to follow a
relative Markdown link inside `docs/`. Open HTML sheets, source files and
web links separately.

- Ctrl-o goes back and Ctrl-i goes forward. Each split keeps its own
  cursor, scroll position and history. Following another link after going
  back replaces the forward history in that split.
- If a guide changed since your search, Enter looks for the heading again.
  If it has disappeared, the current view stays open. Run
  `:ConfigHelp search` again to refresh the list.
- Press `b` to close this view and choose another topic, or `q` / Esc to
  close just the focused copy. Reports recenter when you resize the editor.
  Short footers use `^O` and `^I` for Ctrl-o and Ctrl-i.

For plugin references listed below, type `:ConfigHelp ` and press Tab, or run
an exact tag such as `:ConfigHelp dap-adapter`. This loads the provider and
opens native help. Use `:helpclose` to return. Direct `:help` can report E149
before a lazy plugin has loaded. In a native help window, `q` closes the
split. If `:only` left help as the sole window, `q` returns to a loaded
editing alternate or opens an empty buffer. It leaves unsaved work intact.

If a plugin is installed but its tag is missing, check the plugin’s
`doc/` folder under the checkout shown in `:Lazy`. A manual copy can omit
the generated `tags` file. If the help text is present and `tags` is missing,
run `:helptags` with that plugin’s documentation directory, then retry the
topic. For example, with the default Lazy directory, run these commands
for Diffview+.

```vim
:execute 'helptags ' .. fnameescape(stdpath('data') .. '/lazy/diffview-plus.nvim/doc')
:ConfigHelp diffview.txt
```

If a search or launch uses the wrong directory, press `<leader>wi` or run
`:WorkspaceInfo` in the affected window.

- [ ] Compare the window, tab and global directories. Check the actual
  Find, Grep and Replace roots against your intended folders.
- [ ] Check the Neo-tree roots, attached servers and debugger settings.
  Under Scoper, look for the expected build and the rule that includes
  or excludes this file.
- [ ] Press `r` to refresh. You should still see the original window’s
  details. Press `h` for the directory guide or `q` / Esc to close.

The report reads loaded plugins only. It lists missing information without
changing directories or starting a debugger. If a topic picker fails,
`:ConfigHelp` opens the quick start. Use `:ConfigHelp debugging` to bypass
the picker, or `:DapLaunchInfo` to inspect launch choices without running one.
If the docs folder is missing, restore it or use `:help`.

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
| Files, buffers, grep, symbols, diagnostics and sessions (Telescope) | F1 in either picker mode; `g?` / `?` in Normal mode; Ctrl-/ or Ctrl-_ while typing. Buffer pickers show mark, save, reload and close keys. | F1 again or another action dismisses the overlay. Esc closes the picker. Query/selection stay intact. |
| Neo-tree files, buffers and Git-status views | F1, `g?` or `?`; native help reflects the source. `<leader>be` switches buffers/files. | Esc cancels help. Pressing an action key in help runs that tree action. `<leader>e` toggles the tree. |
| TODO comments | `:ConfigHelp todo-comments.nvim.txt` explains markers and search options. `:TodoLocList current_buffer_only=true` includes unsaved edits. | Use `:lclose` for the location list and `:cclose` for quickfix. |
| Trouble diagnostics, TODO and quickfix lists | F1, `g?` or `?`. | Native help shows close keys; `q` in the main list closes that list. |
| Diffview+ merge result | Pause after `<leader>cs` in Normal mode for [whole-file choices](../workflows/git-review.md#replace-the-whole-result). Finish in the same pane or press Esc to cancel. | The next-parameter swap stays available in the ordinary editing tab. Show BASE with `g<C-x>` before using `<leader>csb`. Confirming a deleted side removes the file and stages deletion. |
| Diffview+ diffs, conflicts, history, options and worktrees | F1 or `g?` opens native help. `:ConfigHelp git` opens the [review guide](../workflows/git-review.md). Other tags include `diffview.txt`, `diffview-commands`, `diffview-conflict-versions` and `gitsigns`. | `q` / Esc closes help. `<leader>gD` returns from a review, as does `q` in the file, history or worktree list. |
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
Alt-a marks all matches and Alt-u unmarks matches. Alt-s saves, Alt-x saves
and closes, Alt-r discards edits and reloads, and Ctrl-d or Alt-d closes
clean buffers. Confirm each row or all remaining marks, including hidden
ones. Cancel leaves the entire selection untouched.

Telescope's native help is a compact, current-mode overlay. Long lists can be
clipped on small terminals; use mapping/help search for a larger reference.
An extension with its own title/layout can override the default F1 border hint.
Help still applies unless that picker supplies its own mapping.

## Editing, debugging and external programs

While typing or running an external program, use the controls for that
mode. To see Neovim's local mappings, return to Normal mode first.

| Workflow | Discovery path | Useful distinction |
| --- | --- | --- |
| C++ indentation | Check `:ConfigInfo editing.cpp_cindent_from` and `:help cindent()`. | [Native indentation](../configuration/editing-ui-configuration.md#indenting-long-files) starts at 5,000 lines by default. Tree-sitter motions and selections remain available. |
| Attached LSP actions and Git hunks | Normal-mode F1 / `<leader>?` lists attached mappings; Space-l / Space-g opens leader hints. `:checkhealth vim.lsp` and `:Gitsigns` completion inspect availability. | Mappings and server/tool capabilities are separate. |
| Completion and snippets | Ctrl-n/Ctrl-p opens/selects; Ctrl-y accepts; Ctrl-e dismisses. Ctrl-space shows the menu or toggles documentation; Ctrl-b/Ctrl-f scroll visible documentation. See `:ConfigHelp blink-cmp.txt`. | Tab and Shift-Tab move through native placeholders. Escape ends the snippet session. See `:help vim.snippet`. F1 is not captured globally in Insert mode. |
| Debugger panes | F1 / `<leader>?` in Normal mode lists the focused element's mappings; Space-d shows debugger commands. See the [debugger guide](../configuration/debug-terminal-configuration.md). | DAP UI has no native help-page action. Expand/open/edit/remove actions differ by element. |
| Saved breakpoints | Use `<leader>ds` to manage profiles and `<leader>dq` to inspect the active one. `:ConfigHelp breakpoints` covers [switching and recovery](../workflows/breakpoint-persistence.md). | `:ConfigHelp persistent-breakpoints` opens the command and Lua API reference. |
| Debug REPL | Type `.help` at its prompt for native commands; `:ConfigHelp dap.repl.open()` describes the API. | REPL command help is separate from debugger-pane keymaps. |
| Terminal | Esc-Esc enters terminal Normal mode, then F1 / `<leader>?` lists local mappings. See `:help terminal-input`. | Running programs receive their own input. Their `--help`, `help`, `man` or `?` commands depend on the program. |
| Lazygit (`<leader>tg`) | Use lazygit's own `?` keybinding menu. | External program configuration/version controls that help; Neovim does not intercept its key. |
| Argument lists (`gS`) | `:ConfigHelp mini.splitjoin` opens the pattern and selection reference. | Use `u` to undo the edit. |
| Alignment (`ga` / `gA`) | Use `gA` for preview and wait for mini.align's helper status; `:ConfigHelp MiniAlign-modifiers-builtin` lists modifiers. | This character-input workflow gets no injected global help chord. |
| Documentation comments | Use `<leader>cd` on a declaration. See `:ConfigHelp neogen-usage` and complete `:Neogen ` with Tab. | Check the buffer parser with `:InspectTree`. CUDA needs `cuda` and TSX needs `tsx`. |
| Jump labels / structural jumps | Use Ctrl-s during `/` or `?` to toggle Flash labels. Esc cancels. Repeat a confirmed local edit with `.`. See `:ConfigHelp flash.nvim.txt` and global mapping search. | Pick the label in the desired split for `s` or `yR`. The latter yanks a syntax node and returns here. `S` labels the active split only. |
| Fold preview | `K` peeks a closed fold. Elsewhere it tries LSP hover, then native keyword lookup. See `:ConfigHelp ufo.txt`. | Tab switches focus. In either window, `]f` previews a child and `[f` returns to its parent. In the preview, Enter jumps to the selected line and `q` dismisses the preview without opening the fold. |
| Quickfix/location lists | `:help quickfix`, or F1 / `<leader>?` for existing local mappings. `[q` and `]q` move through quickfix unless a Trouble list is open in this tab. | Use `:cclose` for quickfix or `:lclose` for a location list. |
| Formatters and optional tools | `:FormatInfo` previews decisions. `:ConformInfo` loads Conform. `:checkhealth config` compares installed and target Node requirements under **Language runtimes**. | Inspection does not imply every optional tool is installed. |

## Portability and customization

On macOS, try Fn+F1. If a terminal or system shortcut intercepts F1, use
the alternatives listed above. In Normal mode `<leader>?` shows local
mappings. Literal `?` and `g?` still work as text in search prompts.

A plugin's buffer-local F1 mapping takes priority over the global mapping.
Custom Lazy `opts` can change these defaults. Use `:verbose nmap <F1>`
inside the affected pane to find the active mapping.
