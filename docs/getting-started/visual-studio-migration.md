# Visual Studio to Neovim: migration and feature reference

If you're moving a C or C++ project from Visual Studio, start by opening,
editing and saving a file. Keep using your existing build command while you
set up navigation and debugging. This guide assumes the shipped settings.
Local overrides in `local.lua` can change the keys and behavior.

[First session](#quick-start-your-first-working-session) ·
[Project model](#the-project-model-you-are-moving-to) ·
[Editing](#editing-completion-and-refactoring) ·
[C++ setup](#c-project-setup) · [Build and test](#build-run-and-test) ·
[Debugging](#debugging) · [Git and sessions](#git-sessions-and-recovery) ·
[Troubleshooting](#when-a-familiar-feature-does-not-work)

Keep the [Visual Studio shortcut cheatsheet](../cheatsheets/vs-to-nvim.html)
open for side-by-side lookup. It assumes Visual Studio's General keyboard
profile. If a binding differs, check Microsoft's
[shortcut reference](https://learn.microsoft.com/visualstudio/ide/default-keyboard-shortcuts-in-visual-studio).
For a shorter introduction in any language, see the
[general quick start](quick-start.md).

## Quick start: your first working session

1. [ ] **Start in your development shell.** On Windows this might be Developer
   PowerShell or the Developer Command Prompt. Run your usual setup script,
   change to the project root and run `nvim .` in that same shell. Press
   `Space w i`. Check that **Global cwd** matches the project directory.
   Press `q` to return.
2. [ ] **Check the setup.** Run `:checkhealth config`. Use `:Mason` to inspect
   missing tools. Resolve blockers for the features you need. You can
   edit files while setting up optional tools.
   See [prerequisites](setup-reference.md#prerequisites).
3. [ ] **Find a file.** Press Esc, then Space, `f`, `f`. Type part of the
   filename and press Enter. Check `:echo expand('%:p')` for the file
   you selected. `Space f g` searches file contents with ripgrep.
   `Space e` toggles the file tree.
4. [ ] **Edit and save.** Press `i` to type, then Esc to return to Normal mode.
   Ctrl+S saves a file and leaves Insert mode. You can also use `:w` to
   write. Expect `:set modified?` to report `nomodified`.
   Leave the file open for the next steps. If you stop here, `:q` closes
   this window and quits Neovim if it is the last one.

Once you can edit, try the next steps as you need them.

5. [ ] **Navigate code.** With a language server attached, use `gd` for a
   definition, `gr` for references and Ctrl+O to go back. `K` opens hover
   help or previews a closed fold. For C++, first check
   [clangd's compilation database](#c-project-setup).
6. [ ] **Build.** Press `Space t h` to open a horizontal shell. Run your usual
   build or test command. Confirm it succeeds and the expected executable
   exists before using F5. Press Esc twice to leave shell input, then
   Ctrl+K to focus the source split above the terminal.
7. [ ] **Debug.** Check the launch file path in `:WorkspaceInfo`.
   Use `:DapEditLaunch` to open it and adapt the
   [launch template](../templates/dap/launch.json.example) for your executable,
   arguments and working directory. Save it and press `Space d L` to preview.
   Return to a source file, press F9 on an executable line to set a breakpoint
   and F5 to choose a [launch](#debugging). When the program reaches that
   line, check for the stopped marker and stack frame. See the
   [first launch checks](quick-start.md#build-and-debug) if it runs past.
8. [ ] **Review and quit.** `Space g d` opens a Git diff. Use `Space g D` to
   return to your file. Confirm the diff contains only intended changes.
   Save important edits, then use `:confirm qall` to
   quit with prompts for unsaved changes. Sessions restore layouts.

## How to read the keys

| Notation | What to press |
| --- | --- |
| `<leader>ff` | Space, then `f`, then `f`, in sequence |
| `<C-s>` | Hold Ctrl and press S |
| `<A-j>` | Hold Alt and press J; terminal forwarding must support it |
| `gd` | `g`, then lowercase `d`, in Normal mode |
| `gD` | `g`, then uppercase `D` |
| `:Command` | Type colon, the command, then Enter |

**Normal mode** interprets keys as commands. **Insert mode** enters text.
**Visual mode** selects text (`v` for characters, `V` for lines). Press Esc
before trying a Normal-mode shortcut.

- Press Space and pause for suggestions. Use `Space f k` to search mappings
  and `Space f c` to search commands.
- Press F1 inside a picker or panel for context help. Other Normal-mode
  buffers show local mappings or Neovim help. Mason and Grug-far also
  accept `g?`. Neo-tree and Trouble accept `g?` or `?`. See the
  [context help guide](quick-start.md#discover-actions-inside-a-feature).
- To practice editing, launch a separate `nvim --clean` and run `:Tutor`.
  This config disables the bundled Tutor plugin during normal startup.

Use the portable leader mapping when a function-key chord does not arrive at
Neovim. Modified keys depend on terminal/multiplexer encoding. See the
[terminal notes](../workflows/troubleshooting.md#terminal--multiplexer-notes).

## The project model you are moving to

In Neovim, project membership, build settings, code navigation and debugging
can each use a different directory. Start with `:WorkspaceInfo` to see which
paths apply to the current window.

| Visual Studio concept | Here | What it controls |
| --- | --- | --- |
| Solution/project files | Your existing build system and files on disk | `.sln`/`.vcxproj` are not imported into an IDE project model automatically |
| Working directory | `:pwd`; change global cwd with `:cd` | Default ordinary searches, launch discovery and session identity depend on cwd |
| IntelliSense project | Attached language server and its root/configuration | Semantic navigation, completion, diagnostics and refactoring |
| Active configuration/platform | Your build command and selected compilation database | The database records compiler options. Choosing one does not build the project or select a debugger launch. |
| Find in Files scope | Ordinary search root/visibility, or a named Scoper scope | Which paths a search considers |
| Startup project/debug settings | Selected DAP configuration | Executable, arguments, runtime cwd, environment and adapter |
| Document tabs | Buffers shown in bufferline | Loaded file contents; a buffer can appear in several windows |
| Window layout | Splits inside a Neovim tab page | Views of buffers; a tab page is a layout, not a document |

Start with one Neovim process per independent project. Scoper has one active
project per editor, and matching `local.lua` project overlays use global cwd.
`:lcd` and `:tcd` change invocation cwd locally without switching Scoper's project
or activating another overlay. Separate tabs do not create independent Scoper
project instances.

After `nvim .`, use `:cd PATH` to switch the global project directory. Neo-tree
sidebar navigation (`.` to set root, Backspace to go up) uses tab-local cwd by
default, so it can move file searches without moving Scoper. Existing buffers,
clients, terminal jobs and debug sessions are not all recreated by `:cd`.
See [directory-switching behavior](../configuration/search-session-configuration.md#changing-directories-after-startup)
for the per-plugin effects and session handling.

Ordinary `Space f f` / `Space f g` searches do not automatically become Scoper
searches. An LSP root is also not a guarantee that grep, terminals, sessions and
debugging share that root. Configure the supported root policies when needed;
see [customization](../configuration/customization.md#project-context-and-trust) and
[search roots](../configuration/search-session-configuration.md#roots-and-visibility).

## Files, buffers and windows

| Familiar action | This configuration |
| --- | --- |
| Go to File / Ctrl+T | `<leader>ff` or `<leader>fvf` for filename-first results with the [alternate exclusions](../configuration/search-session-configuration.md#roots-and-visibility) |
| Recent files | `<leader>fr` |
| Search navigation history | `<leader>fj` searches the current window's jumplist; Enter jumps to the selected location |
| Search edit locations | `<leader>fC` for this file; `<leader>fE` across loaded, listed files in all tabs. No Git required; current line text, not historical contents. |
| Previous / next edit location | `g;` / `g,` within the current file; `:changes` lists locations |
| Open documents list | `<leader>fb` for the current tab; `<leader>fB` for all buffers |
| Solution Explorer | `<leader>e` toggles Neo-tree; `<leader>E` reveals the current file |
| Next/previous document | `Shift+L` / `Shift+H` in Normal mode |
| Pin a document | `<leader>bp`; pinning can reorder the display |
| Close document, keep layout | `<leader>bd`; unsaved buffers are skipped |
| Save / Save All | `<C-s>` / `<leader>W` |
| Split editor vertically/horizontally | `<leader>wv` / `<leader>ws`; focus a code window first |
| Move between splits | `<C-h>` / `<C-j>` / `<C-k>` / `<C-l>` |
| Close the focused split | `<leader>wc` |
| Locate changes in the scroll bar | `<leader>wb` toggles the [overview](../configuration/editing-ui-configuration.md#overview-scrollbar). Saving clears standalone change marks. Git hunks can remain until staged. The blue `*` marks the latest edit. |
| Temporarily maximize a split | `<leader>wm`; press again to restore while the layout is unchanged |

Use `<leader>wc` to close just one split. Use `<leader>bd` to close a file
across all tabs while keeping ordinary splits. Closing a terminal buffer can
stop its job. Use `<leader>bD` only to discard edits you have reviewed.
If closing fails, check `:messages` and `:ls!` for a hidden draft before retrying.

Use `:tabnew` for another layout and `gt` / `gT` to change tab pages. By default,
scope.nvim presents buffers per tab. The same file is still one buffer, so edits
in one view appear in every view. Opening a tab is not an independent copy of a
solution, process environment or debug session.

## Editing, completion and refactoring

### Start with a small editing vocabulary

| Task | Keys |
| --- | --- |
| Insert before cursor / new line below | `i` / `o`, then Escape when finished |
| Change the current word | `ciw`, type replacement, Escape |
| Change text inside parentheses/quotes | `ci)` / `ci"` |
| Delete/copy/paste a line | `dd` / `yy` / `p` |
| Undo/redo | `u` / `<C-r>` |
| Repeat the last change | `.` |
| Comment the current line | `gcc` |
| Comment selected lines | `V`, select lines, then `gc` |
| Move line/selected lines | `<A-j>` / `<A-k>` in Normal/Visual mode |
| Surround a word with parentheses | `gzaiw)` |
| Remove surrounding quotes | `gzd"` |
| Generate a function's documentation comment | `<leader>cd` where Neogen supports the filetype/parser |
| Browse retained undo branches | `<leader>u` opens Atone |

Deletion and copying use Vim registers. This config leaves the unnamed register
separate from the system clipboard. To copy outside the editor, select text and
use `"+y`; use `"+p` in Normal mode to paste from the system clipboard. In Insert
mode, `<C-r>+` inserts that register. These need a working clipboard provider;
check `:checkhealth vim.provider`. Insert-mode Ctrl+C leaves Insert and Ctrl+V
quotes the next key; they are not Visual Studio's copy/paste commands here.

### IntelliSense-style completion

Blink combines language-server, snippet, path and buffer-word suggestions. In
Insert mode, `<C-n>` / `<C-p>` opens or moves through completion; `<C-y>` accepts
and `<C-e>` dismisses. Enter normally inserts a newline. Tab and Shift+Tab
move through Neovim's snippet placeholders. Escape ends the snippet session.
Language-server signatures appear while typing arguments. Use `<leader>lk`
for signature help in Normal mode.

Buffer-word completion can work while a language server is absent. Semantic
completion requires a running server and correct project settings. Installing a
language-server binary alone does not prove it attached to this buffer.

### Semantic navigation and changes

| Visual Studio feature | Here | Boundary |
| --- | --- | --- |
| Go to Definition (F12) | `gd` | LSP/server knowledge of the symbol |
| Go to Declaration (Ctrl+F12 in General profile) | `gD` | Distinct results depend on the language server |
| Go to Implementation | `gI` | Uppercase I; `gi` keeps Vim's resume-Insert behavior |
| Go to Type Definition | `gy` | Server capability |
| Find All References | `gr` | Trouble shows even one result. Close with `q` or `:Trouble lsp_references close`. Disabling Trouble selects native LSP references. |
| File/workspace symbol navigation | `<leader>fs` / `<leader>fS` | Server-provided symbols, not a filename search |
| Quick Info | `K` | Peeks a closed fold first, then hover; it is not Peek Definition |
| Rename symbol | `<leader>lr` | Workspace edits produced by the server |
| Check recorded compiler options | `<leader>ci` / `<leader>cI` | [Current file or another path](../scoper/scoper-integration-notes.md#inspect-compilation-commands). Right-click the build label for the current file. |
| Switch header/source or inspect symbol | `<leader>ch` / `<leader>lS` | Attached clangd in C-family files |
| Reflow arguments | `gS` | Split or join a bracketed list. Review complex syntax before saving. |
| Quick Actions/refactoring | `<leader>la` in Normal/Visual mode | Checks the cursor, then the line if empty. Visual mode uses your selection. |
| Format Document | `<leader>cf` or `<leader>lf` | Conform versus LSP; see below |

For a rename, place the cursor on the symbol, invoke `<leader>lr`, enter the new
name, then review the modified buffers and Git diff before saving. A semantic
rename is different from replacing matching text. Visual Studio refactorings
such as particular extract/move/generate operations are not guaranteed by the
presence of a Code Action menu.

### Formatting and folds

`<leader>cf` runs Conform's configured formatter with LSP fallback. Select
characters with `v` or lines with `V` for a range where supported. Ctrl-v blocks
stay selected and unchanged. `<leader>lf` formats the whole buffer through LSP.
A project's `.clang-format` controls the default style. To use an external file
with Conform, [select it with `:ClangFormatFile`](../configuration/tooling-configuration.md#external-clang-files-per-project).
Different formatter versions can produce different output.

Format-on-save is off by default. Set `editing.format_on_save = true` to
[opt in](../configuration/tooling-configuration.md#opt-into-format-on-save).
Pause it with `:FormatToggle` for one buffer or `:FormatToggle!` globally.
Trailing-whitespace cleanup and EditorConfig settings apply independently.

Use `za` to toggle the fold under the cursor, `zM` to close all folds and `zR`
to open all. By default `zr` does the same as `zR`. If you configure fold
kinds to keep closed, `zr` honors those choices. Use `K` to peek inside a
closed fold. Ordinary splits can open different folds but share one saved
view per file. Modified buffers skip [saving and restoring folds](../configuration/editing-ui-configuration.md#fold-persistence-and-split-sizing).

## Search, replacement and large projects

`/pattern` searches the current buffer; `n` / `N` moves through matches. Use
`<leader>fg` for live project text search, `<leader>fw` for the current word and
`<leader>f/` for a fuzzy search in the current buffer. These are different match
engines; do not assume a fuzzy-finder operator is a regex or a literal path.

For text replacement, open `<leader>sr`, fill Search/Replace and any path/glob
constraints, review matches, then use the grug-far buffer's local action
`\r` to replace (default localleader is backslash). `g?` shows its local help.
`<leader>sf` starts with the current saved file, and `<leader>sw` prefills the word
under the cursor. Replacement can affect many files; save/review the relevant
buffers and inspect the resulting diff. Backend path-expansion checks can refuse
some filenames or a different requested root rather than target another path.

For a large tree, use Scoper's explicit commands:

```vim
:ScoperNew subsystem
:ScoperAdd src/ include/
:ScoperExclude **/generated/**
:ScoperStatus
```

If the status is OFF, run `:ScoperToggle`. Then use `:ScoperFind` or
`:ScoperGrep`. To inspect the stored paths, run `:ScoperShow`.

Replace those example paths with your own. `:ScoperNew` creates and selects a
named scope. Includes can be directories, files or globs; `:ScoperFind` and
`:ScoperGrep` use the captured membership. Disabled scoping is unrestricted. **Empty includes admit everything but still
apply exclusions** when enabled; exclude-only scopes search the project minus
those paths. Restricted Scoper replacement is
refused by the current backend contract.

Scoper's default clangd integration can also filter a selected compilation
database, but that is separate from ordinary file/grep search. Scope membership
does not prevent you opening a file, and is not a security boundary. See
[scope/state contracts](../scoper/scoper-core-notes.md) and
[compilation-database modes](../scoper/scoper-integration-notes.md).

## C++ project setup

### Give clangd the build's real commands

Accurate defines, include directories, language modes and target flags come from
`compile_commands.json`. Opening a `.sln` or `.vcxproj` does not automatically
provide that information to clangd. A compilation database usually lists source
translation units; clangd can infer a header's command from a source file. A
header-only scope can therefore contain no compilation entries.

For a project already using CMake, reuse its documented presets/generator. If it
supports Ninja, this is one possible Debug setup (Ninja and a compiler must be
available; run it in an initialized developer environment on Windows):

```sh
cmake -S . -B out/debug -G Ninja -DCMAKE_BUILD_TYPE=Debug -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
cmake --build out/debug
```

The export option is supported by CMake's Ninja/Makefile generators, not its
Visual Studio generator. For a genuinely MSBuild-only project, use a maintained
project-approved compilation-database exporter or a database supplied by the
build team. Do not assume changing a generator or copying a few include paths
reproduces the original project semantics.

Select the result explicitly when needed:

```vim
:ScoperDatabase out/debug/compile_commands.json
:ScoperShow
```

`:ScoperDatabase` without a path reports status; `:ScoperDatabase!` clears the
saved selection. Debug/Release and platform databases are separate build choices.
Selecting one does not rebuild code, change search includes or choose the
debugger's executable. Use Scoper mode `selected` to keep the complete selected
database independent of search scope, or `filtered` when scope filtering is
intended; configuration examples are in the [integration guide](../scoper/scoper-integration-notes.md).

Check the path and counts in the panel. A changed selection triggers a
managed refresh automatically. For missing headers or wrong types, compare
the saved command (`<leader>ci`) with [clangd's effective flags](../configuration/tooling-configuration.md#inspect-build-flags)
before adding global flags. Keep compiler/SDK
versions and generated headers consistent with your build. `query_drivers` is an
explicit permission for clangd to execute matching compilers, not a generic way
to fix every SDK issue; allow only trusted paths needed by your toolchain.

### Error List and code analysis

| Task | Keys/command |
| --- | --- |
| Next/previous diagnostic | `]d` / `[d` |
| Filter Error List by severity or file | `<leader>xf` |
| Revisit quickfix results | `<leader>xh`, then Ctrl-q to activate a list |
| Workspace diagnostic list | `<leader>xx` |
| Current-buffer diagnostic list | `<leader>xX` |
| Diagnostic picker | `<leader>fd` for the workspace or `<leader>fD` for this file |
| Quickfix/build-output list | `<leader>xq`; `]q` / `[q` moves Trouble/quickfix entries |
| Check attached LSP clients | `:checkhealth vim.lsp` |
| Check external formatter choice | `:ConformInfo` |

Clangd diagnostics are not the authoritative build result. Clangd uses a Clang
frontend even when the project's compiler is MSVC or GCC; supported diagnostics,
extensions and refactorings can differ. Its integrated clang-tidy checks and the
standalone `clang-tidy` command also have different configuration boundaries.
Use `:ClangTidyFile` to choose standalone rules, `:ClangTidy` to check the
saved file and `:lopen` to inspect results.
Use the [C++ template guide](../templates/cpp/README.md) and
[diagnostic reference](../cheatsheets/cpp-diagnostics.html) for placement, suppression
and version-specific settings.

To dismiss the Error List equivalent, toggle `<leader>xx` again or run
`:Trouble diagnostics close`. Inside Trouble, `q` closes, Enter jumps while
keeping the list open, and `o` jumps and closes. Escape returns focus to the
editor without closing the list. After jumping, `:q` may close the file window
instead; a remaining `Diagnostics` statusline label identifies Trouble, not a
stuck Normal/Insert mode.

## Build, run and test

Use your repository's commands, including its environment setup, selected target,
configuration and test filters. For example, if these names exist in your project:

| Project type | Example command, run in a suitable shell |
| --- | --- |
| Existing Visual Studio solution | `msbuild MySolution.sln /m /p:Configuration=Debug /p:Platform=x64` |
| Configured CMake build | `cmake --build out/debug --config Debug` |
| CTest project | `ctest --test-dir out/debug -C Debug --output-on-failure` |
| Python tests | `python -m pytest` using the project's environment |
| Rust project | `cargo test` |

There is no configured Build Solution shortcut, automatic `.sln` target selector
or Test Explorer. F5 starts/continues a debugger; it does not run those build
commands or a VS Code `preLaunchTask`. Run tests in the terminal, apply their
documented filters, and use the output/exit status as usual.

`<leader>th` opens a horizontal terminal; `<leader>tt` opens a float. From terminal
input mode, press Escape twice (or `<C-\><C-n>`) to return to Normal mode, then
use normal window navigation or a terminal toggle. `exit` ends the shell; hiding
the window can leave its process running. New terminal jobs start at invocation
cwd; reopening one retains that job's old cwd.

If you want navigable build errors, configure Neovim's `makeprg` and `errorformat`
for the real command/output, then use `:make` and the quickfix list. The stock
`:make` path is synchronous; test the parser rather than assuming arbitrary
MSBuild/compiler output will populate useful entries automatically.

Environment setup in a child shell cannot modify the already running parent
Neovim, language servers or debugger adapters. For a company setup script that
opens a new configured shell, start Neovim there. Restart existing tools after
changing their environment; opening another terminal panel alone does not update
the editor process's environment.

## Debugging

### Map the startup project to a launch configuration

The adapters supplied by this config include CodeLLDB and cppdbg for native code,
debugpy for Python, and a Bash adapter. CodeLLDB bundles LLDB; cppdbg needs its
appropriate external debugger. A binary with usable debug information and the
adapter's platform support are still required.

Use `:DapEditLaunch` to open the launch file. The default location is
`.vscode/launch.json` under the debug root. Copy your executable path,
arguments and working directory from Visual Studio into a VS Code-style
configuration. Replace `out/debug/app` below with your build output.

```json
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "Native Debug",
      "type": "codelldb",
      "request": "launch",
      "program": "${workspaceFolder}/out/debug/app",
      "cwd": "${workspaceFolder}",
      "args": [],
      "stopOnEntry": false,
      "terminal": "console",
      "windows": {
        "program": "${workspaceFolder}/out/debug/app.exe"
      }
    }
  ]
}
```

Replace the program path and choose the runtime cwd your application needs for
assets/configuration. CodeLLDB's `env` is an object; cppdbg uses different fields.
The [annotated launch template](../templates/dap/launch.json.example) covers those
differences, OS overrides, PID attach, Python and core dumps. For repeated slow
native launches, its optional [symbol-loading settings](../configuration/debug-terminal-configuration.md#codelldb-symbol-loading-for-slow-launches)
can help, with documented breakpoint/type-lookup tradeoffs.

`terminal: "console"` puts output in the debugger console, but that REPL accepts
debugger commands/expressions, not interactive program stdin. Choose `integrated`
when a terminal is needed and verify the behavior on your platform. External
terminal launching needs client configuration; see the
[input/output guide](../configuration/debug-terminal-configuration.md#selecting-a-launch-and-choosing-program-inputoutput).

### Day-to-day debugger controls

| Action | Keys |
| --- | --- |
| Start/select configuration or Continue | F5 / `<leader>dc` |
| Explicitly choose / inspect launch settings | `<leader>da` / `<leader>dI` |
| Edit the configured launch file | `:DapEditLaunch` |
| Pause | F6 / `<leader>dp` |
| Toggle persistent breakpoint | F9 / `<leader>db` |
| Conditional/hit-count breakpoint | `<leader>dB` |
| Log point | `<leader>dP` |
| Step over / into / out | F10 / F11 / `<leader>dO` |
| Run to cursor | `<leader>dC` |
| Terminate / Restart | `<leader>dt` / `<leader>dR` |
| Toggle debug panels / REPL | `<leader>du` / `<leader>dr` |
| Inspect expression / hover value | `<leader>de` / `<leader>dw` in Normal/Visual mode |
| Up/down stack frames | `<leader>dk` / `<leader>dj` |
| List live breakpoints | `<leader>dx` |
| Manage breakpoint profiles | `<leader>ds` or `:PBProfiles` |
| Switch to the previous profile or Default after debugging | `<leader>dS` or `<leader>dD`, respectively |
| Inspect the active profile, including unopened files | `<leader>dq` or `:PBList` |
| Clear live and saved breakpoints in the active profile | `<leader>dX` |
| Exception breakpoint filters | `<leader>dE`, when supported by the adapter |

The UI supplies scopes, stack, breakpoints, watches and console views. Use their
local help/menus when entering expressions. CodeLLDB's default simple evaluator
does not treat every expression as native C++: native function calls need its
`/nat` evaluator where supported. Function evaluation can execute code and alter
the debuggee; start with ordinary variable inspection. The
[debugging cheatsheet](../cheatsheets/debugging.html) covers evaluators, watches,
LLDB commands and watchpoints in detail.

Finish an active session and select a new configuration after editing
`launch.json`. Continue resumes the active session; Run Last (`<leader>dl`) and
Restart reuse its existing configuration. `<leader>dL` validates/previews without
launching. For PID attach, use the template or select the generated CodeLLDB
attach fallback; access rights and OS attach policy still apply.

The launch chooser shows program, cwd and adapter command presence before
launching, including a single choice. Computed fields and placeholders remain
unevaluated until launch. `<leader>dI` opens unclipped details with `q` / Esc to
close; a found command is not a complete debugger readiness check. The small
`<leader>dw` value preview also uses `q` / Esc to close only its float.
Use `<leader>wi` for directory/build/debug context and `<leader>h` /
`:ConfigHelp migration` to read the maintained guides inside Neovim.

Breakpoints can persist across editor starts, but a session file cannot restore
a running debuggee. Keeping panels visible after exit also does not preserve a
live target for new evaluations. MSVC-specific Edit and Continue, debugger visualizers,
diagnostic tools and every PDB scenario are not promised by choosing a DAP adapter.
Test the real compiler/runtime/adapter combination before relying on parity with
Visual Studio.

## Git, sessions and recovery

Use `<leader>gy` on a line or Visual range to copy a [Git permalink](../workflows/git-review.md#link-to-committed-lines).
Use `<leader>gY` to open it. Both refer to committed lines.

For a small change, use `]h` / `[h` to visit hunks, `<leader>gp` to preview and
`<leader>gs` to stage/toggle a hunk. `<leader>gd` opens Diffview; `<leader>gD`
returns to your split. Use `<leader>gi` for staged changes, `<leader>gf` for a
file against a revision and `<leader>gm` for a [branch review](../workflows/git-review.md).
`<leader>gh` shows current-file history, `<leader>gH` repository history,
and `<leader>tg` opens lazygit when that executable is installed. Gitsigns reset
actions discard working-tree changes; review before using `<leader>gr` or
`<leader>gR`. Committing and pushing remain explicit Git/lazygit actions.

Save your edits first. `<leader>wS` saves the active named layout or the
directory layout. `<leader>wr` always restores the directory layout.
Use `<leader>wf` to choose a [saved session](../workflows/sessions.md).
Restore only trusted sessions because Neovim executes the saved script.

Use `u` / `<C-r>` or `<leader>u` for retained undo history. After a crash,
[recover unsaved text](../workflows/swap-files.md#recover-unsaved-work) before
restoring the layout. Compare the draft with the disk copy and save any
needed edits separately. Sessions cannot restore unsaved text. When editing
a [large file](../workflows/swap-files.md#editing-large-files), run
`:BigFileSwap` before typing to opt into crash recovery with the defaults.
[State-file guidance](../workflows/state-files.md) explains paths and retention.

## Customize gradually and recognize the boundaries

Put local preferences in the ignored `local.lua` beside `init.lua`; use normal
Lazy overrides under `plugins` for plugin-specific changes. For example:

```lua
return {
  ui = { reduced_motion = true },
  terminal = { lazygit_per_project = true },
  sessions = { auto_restore = false },
}
```

Restart after changing startup policy. Tool lists replace defaults rather than
append. The [customization guide](../configuration/customization.md) explains extension, trusted
project overlays and root intents. Project-local Lua discovery (`exrc`) is off
by default; opt in deliberately and review code before trusting it.

| Visual Studio capability | What to expect here |
| --- | --- |
| C#/VB IntelliSense and managed debugging | Not supplied by the shipped native/Python/Bash setup; requires separate LSP/adapter configuration |
| Designers, XAML/WinForms visual editing, profilers and enterprise test tooling | No built-in replacement in this config; keep suitable external tools available |
| Solution/project property pages | Edit the actual build system and select matching analysis/debug inputs |
| Shared environment and target selection across every subsystem | Explicit root/build/launch policies; a scope or tab does not synchronize them all |
| VS extensions such as ReSharper or Visual Assist | Some actions overlap LSP/plugins; their complete feature sets and semantics are not implied |

## When a familiar feature does not work

| Symptom | First checks |
| --- | --- |
| Keys type letters instead of acting | Escape to Normal mode; confirm the actual mapping with `<leader>fk` |
| Ctrl/function-key chord behaves differently | Try the leader equivalent; check terminal/multiplexer encoding |
| Semantic navigation/completion is absent | `:checkhealth vim.lsp`, `:Mason`, filetype and project root; other languages can work independently |
| C++ diagnostics disagree with the build | Actual clangd command, selected compilation database, SDK/toolset and generated files |
| Search misses files | Cwd/root policy, gitignore/hidden settings and whether ordinary or Scoper search was invoked |
| F5 launches the wrong binary or uses old settings | Build first; verify program/cwd and finish/reselect after launch-file edits |
| Debuggee waits for input | Console output is not an interactive stdin terminal; review terminal selection |
| A tool cannot find company setup variables | Start Neovim from the initialized parent shell; restart tools after environment changes |

Use `:messages`, the relevant health report, and `:ConformInfo` / `:MasonLog` for
the failing layer. For a support request, review the
[`:DiagnosticShare` summary](../workflows/troubleshooting.md#share-diagnostics).
Keep the detailed `:DiagnosticDump` file local. The [general quick start](quick-start.md)
and [feature-guide index](../configuration/customization.md#feature-guides-and-inspection) provide
the next steps without changing the entire configuration at once.
