# Everyday workflows

If you have not installed the config yet, follow the
[install guide](../workflows/install-update-uninstall.md). For a first look,
try opening, editing and saving one file.

- Press Esc to enter Normal mode before using a shortcut.
- `<leader>` means Space. For `<leader>ff` press Space, then `f`, then `f`.
- Type commands that begin with `:` in Neovim and press Enter to run them.
  Run commands that begin with `nvim` in your shell.

[First session](#first-session) · [Find](#find-files-text-and-symbols) ·
[Edit and review](#edit-and-review) · [Debug](#build-and-debug) ·
[Layouts](#keep-a-useful-layout-and-resume-work) · [Scopes](#scope-a-large-project)

## First session

Use a practice project with a file you can safely change. On first launch,
[finish setup](setup-reference.md#first-launch) before trying shortcuts.

- [ ] **Open the project.** In your usual build shell, change to the project
  directory and run `nvim .`. In `:WorkspaceInfo` check that **Global cwd**
  is that directory. Press `q` to return.
- [ ] **Find a file.** Press `<leader>ff`, type part of a filename and press
  Enter. `:echo expand('%:p')` should show the file you chose.
- [ ] **Try an edit.** Press `i`, add some text, then press Esc. Press `u`
  to see it disappear and Ctrl-r to bring it back.
- [ ] **Save.** Press Ctrl-s or run `:w`. Check `:set modified?`. Expect
  `nomodified`. If writing failed, keep the buffer open and fix the error.
- [ ] **Quit and reopen.** Use `:confirm qall` to review unsaved changes
  (`:wa` writes all changed files with writable destinations). Reopen the
  same file. Check that your saved text is there.

With a language server attached, try `gd` on a reference. It should open
the definition. Ctrl-o takes you back. If nothing happens, check
`:checkhealth vim.lsp` in that file.

## Discover actions inside a feature

Press Space and wait for the shortcut menu. In a picker, Neo-tree or Trouble,
F1 shows the keys for that view. In Mason and grug-far, use `g?`.
Try `<leader>fk` to search shortcuts. Check the mode before pressing Enter.
It can run an active Normal-mode action. For a read-only list, open
`:ConfigHelp keymaps` and use `/` to search.

Run `:ConfigHelp quickstart` to read this page inside Neovim. Place the
cursor on [Context help](context-help.md) and press `gf`. Ctrl-o brings you
back to this link. Press `q` to close the guide.

## Find files, text and symbols

| Task | Keys |
| --- | --- |
| Find files / grep project text / grep the cursor word | `<leader>ff` / `<leader>fg` / `<leader>fw` (grep needs ripgrep) |
| Show filenames first with [alternate exclusions](../configuration/search-session-configuration.md#roots-and-visibility) | `<leader>fvf` / `<leader>fvg` / `<leader>fvw` |
| Find diagnostics in the workspace / current buffer | `<leader>fd` / `<leader>fD` |
| [Search within a named scope](#scope-a-large-project) | `:ScoperFind` / `:ScoperGrep` |
| Find a Git-ignored file such as `build/compile_commands.json` | `<leader>fa` includes ignored files for this search. The configured root, hidden-file setting, and directory exclusions still apply. |
| Resume the last `<leader>fg` or `<leader>fw` search | `<leader>fl` restores the query and selected row. A new project, scope or grep root opens a fresh live grep. |
| Recent files / buffers in this tab / buffers in all tabs | `<leader>fr` / `<leader>fb` / `<leader>fB` |
| Visit, move or share buffers across tabs | `<leader>bo` opens the [overview](../configuration/editing-ui-configuration.md#tab-and-buffer-overview). Press `?` for help. |
| Toggle the file tree / reveal the current file | `<leader>e` / `<leader>E` |
| Select an off-screen buffer by name | `<leader>bs` or click a hidden count on the buffer line |
| Switch the tree between open buffers and files | `<leader>be` |
| Find references / symbols in this file / workspace symbols | `gr` / `<leader>fs` / `<leader>fS` |
| Search jumps / edits in this file / edits across loaded files | `<leader>fj` / `<leader>fC` / `<leader>fE` |
| Search in the current file | `/text`, then Enter. Use `n` / `N` for next / previous. |

In the references panel, Enter opens a result and keeps the list. Press `o` to
open the result and close the list. From the file window, use
`:Trouble lsp_references close` to dismiss the list while keeping the file open.

In Trouble, press `p` to preview a result, Ctrl-s to open it in a horizontal
split or Ctrl-v to open it in a vertical split. Filenames such as
`$PROJECT/[test].lua` are literal. The preview uses unsaved edits when the
file is already open. Use `:Trouble resume` in the same tab to return to a
closed list. Each tab keeps its own Telescope results sent to Trouble.

In quickfix (`<leader>xq`) and location lists (`<leader>xL`), Enter follows the
same column rules as `:cc` and `:ll`. For results marked with `vcol=1`,
Neovim 0.13 counts screen cells with eight-column tab stops, even if the
file uses a different tab width. With `vcol=0`, columns count bytes.

To switch projects, use `:cd /path/to/project` (Windows example
`:cd C:/work/OtherProject`). If a search finds files from the wrong project,
use `:WorkspaceInfo` to compare the [directories used by each feature](../configuration/search-session-configuration.md#changing-directories-after-startup).

## Edit and review

- **Completion** — Ctrl-n / Ctrl-p select a candidate in Insert mode. Ctrl-y
  accepts it and Ctrl-e dismisses it.
- **Code actions** — `<leader>lr` renames a symbol and `<leader>la` lists
  actions offered by the language server. In Normal mode it checks the cursor
  first. If no actions are available there, it checks the whole line once.
  You can leave the cursor beside a diagnostic at the end of the line.
  To request actions for a specific selection, use Visual mode first.
- **Format** — `<leader>cf` formats the whole file in Normal mode. For a range,
  select text with `v` or lines with `V` first. A Ctrl-v block stays unchanged.
- **Diagnostics** — `]d` / `[d` visit the next / previous diagnostic. Use
  `]e` / `[e` for errors only. Use `<leader>xX` for the current buffer,
  including an unnamed draft, or `<leader>xx` for the workspace. Both
  mappings toggle the diagnostics panel in this tab. Press `q` to close
  the panel before switching between the two lists.
- **TODOs** — Search saved files with `<leader>xt` or `<leader>fT`.
  For a draft, use `:TodoLocList current_buffer_only=true`.
  See [TODO searches](../configuration/config-reference.md#todo-markers).
- **Replace text** — [Check the target and save your edits](../configuration/search-session-configuration.md#check-a-project-replacement) first.
  `<leader>sf` searches the current saved file and `<leader>sr` opens
  a project search. Wait for grug-far to finish and review **Paths**. Keep
  the working directory fixed. If a literal `$NAME` in the path prevents
  a current-file search, edit that file directly.
  - **One replacement for all matches.** Fill in **Replace**, check the preview
    and press `\r` (backslash, then `r`) in Normal mode.
  - **Different edits per match.** Leave **Replace** empty. On a result, use
    `ciw` to change a word or `cc` to change the whole line. Type the new text
    and press Escape. Use `\l` to sync that line, `\v` for the current file
    or `\s` for all edits. To exclude a result before syncing, press `dd`.
    The source line stays in the file.
- **Compare undo states** — Open `<leader>u`, highlight the first state and
  press `=`. Move to the second state to preview the diff. Enter restores it.
  Use `q` to dismiss a centered preview without applying a state.
- **Overview** — `Space w b` toggles the right-hand [overview scrollbar](../configuration/editing-ui-configuration.md#overview-scrollbar). Outside Git, save to clear change marks. The star follows the latest edit.
- **Git** — `]h` / `[h` visit hunks. `<leader>gp` previews a hunk and
  `<leader>gs` toggles staging. Use `<leader>gd` for the working tree,
  `<leader>gi` for staged changes and `<leader>tg` for LazyGit. See
  [Git reviews and conflicts](../workflows/git-review.md) or `:ConfigHelp git`.

### Filter diagnostics and revisit results

Use `<leader>xf` to choose errors, warnings, both or all severities for
this buffer or all buffers. Finish in the original window and buffer.
Reset returns to all diagnostics in this tab.
Only the Trouble panel changes. Counts, diagnostic sharing, quickfix and
window-local location lists stay intact.

Open `<leader>xh` for nonempty quickfix lists. Enter browses a list in
Telescope. Ctrl-q makes the highlighted list current and opens it at its
saved index. If a file moved, regenerate the list before jumping.
`[q` and `]q` still prefer an open Trouble list.

## Build and debug

Open a horizontal terminal with `<leader>th` and run your usual build command.
For example, `cmake --build out/debug` builds a CMake project already
configured in `out/debug`. Press Esc twice to leave shell input and `i` to
resume it. Use `<leader>ts` or `:TermSelect` to focus or reopen a terminal
by name. Hidden helpers such as LazyGit stay out of this list.

For a first launch, start with no active debug session.

- [ ] **Build** with debug information. Confirm the build succeeded and
  locate the executable it produced.
- [ ] **Configure** the [launch template](../templates/dap/launch.json.example)
  in your project's `.vscode/launch.json`. Check `program` against that
  executable and `cwd` against its intended working directory.
- [ ] **Preview** with `<leader>dL`. Look for `launch.json OK` and your
  launch name. In the source file, `<leader>dI` should list your choice
  and show the expected adapter. Resolve missing commands before launching.
- [ ] **Stop at a breakpoint.** Press F9 on a line the program will reach.
  A marker should appear. Press F5 and confirm the configuration. Expect
  execution to pause on the line and the debugger to show a stack frame.
- [ ] **Step and finish.** F10 steps over and F11 steps into a call.
  Watch the current line change. Continue with F5 or stop with `<leader>dt`.
  After the program exits, inspect its output.

For adapter setup, program input or slow CodeLLDB launches, see
[debugging and terminals](../configuration/debug-terminal-configuration.md).

## Keep a useful layout and resume work

- **Split** the focused window with `<leader>wv` or `<leader>ws`. Ctrl-h/j/k/l move between windows.
- **Close** a saved buffer with `<leader>bd`. This closes it across tabs
  while keeping ordinary splits. Unsaved buffers stay open. Use `<leader>wc`
  to close just the focused split.
- **Manage several buffers** with `<leader>fb` in this tab or `<leader>fB` across
  tabs. Filter by name and mark rows with Tab. Ctrl-d closes clean buffers,
  Alt-s saves, Alt-x saves and closes, and Alt-r discards edits and reloads
  from disk. Confirm each file or choose **All remaining**, including
  marks hidden by a filter. Check `:messages` for skipped files before
  retrying. Press F1 for [all picker keys](../configuration/search-session-configuration.md#context-help-and-buffer-actions).
- **Resume** a project with `nvim .`. To save a session explicitly use
  `<leader>wS`; `<leader>wf` picks a saved session. Save edited files first.
  [Named layouts and automatic sessions](../workflows/sessions.md) preserve
  the layout and file names.
- **Find an unnamed draft after a session restore.** If the original editor
  is still running, use `:ls!` and look for `[No Name]` marked `+`
  (modified). Run `:buffer N` with the number at the start of that row.
  Check the text before saving.
- **Recover edits after a crash.** If the named file has a recoverable swap,
  run `nvim -r "path/to/file"` from the shell. Compare the recovered buffer
  with the file on disk before saving.
  [Compare recovered text and clean up the swap](../workflows/swap-files.md#recover-unsaved-work)

## Scope a large project

Run `:WorkspaceInfo` and check **Project** under **Scoper**. Press `q` to
close the report. In a project with a `src` directory, try these commands one
at a time. Choose an unused name and substitute your own source directory.

```vim
:ScoperNew render
:ScoperAdd src
:ScoperExclude **/generated/**
:ScoperStatus
```

- [ ] `:ScoperStatus` should name `render`. If the status reads **OFF**,
  run `:ScoperToggle` once. Check for **ON** before testing the rules.
- [ ] Use `:ScoperExplain` with a source path and a generated path.
  Expect `In scope` for an ordinary file in `src` and `Out of scope` for
  one in `src/generated/`. Check the reported rule if a path surprises you.
- [ ] Try `:ScoperFind` or `:ScoperGrep`. Look for a known visible file
  under `src` and check that generated files are absent. `<leader>ff`
  and `<leader>fg` still follow your ordinary search settings.

Press `<leader>wp` for `:ScoperShow`. Read the current file decision first.
Press `s` to switch scopes, `a` to add paths, `d` to remove includes or
`e` to exclude. Press `f` to find files, `g` to grep or `q` to close.
Use `:ScoperExplain src/generated/viewport.cpp` to check another path.
At 100 columns or more the statusline shows the enabled scope and selected
build. Left-click the label to reopen the panel. Right-click it or press
`<leader>ci` to [inspect recorded commands](../scoper/scoper-integration-notes.md#inspect-compilation-commands).
Use `<leader>cI` to enter another path.

Run `:ScoperUse render` to select this scope again. To stop filtering, use
`:ScoperToggle` while the scope is enabled. The rules stay saved, and
clangd uses the full selected database with the default settings.

[Pattern examples](../scoper/glob-cheatsheet.md) · [Project settings](../scoper/scoper-project-config.md) · [Choose a build](../scoper/scoper-integration-notes.md#choose-the-source-database) · [Troubleshoot Scoper](../workflows/troubleshooting.md#scoper-after-an-update)

If a feature is missing, start with `:checkhealth config`. For an unattached
language server use `:checkhealth vim.lsp`. For a failed debug launch use
`:DapShowLog`. [Missing tools](limited-environments.md) · [All guides](../README.md)
