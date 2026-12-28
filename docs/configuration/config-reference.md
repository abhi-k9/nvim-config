# Configuration reference

[Layout](#layout) · [Plugin highlights](#notable-extras-beyond-a-minimum-setup) · [Keymap conventions](#keymap-conventions) · [Common tweaks](#common-tweaks) · [Health checks](#health-checks)

## Customization

Copy the [Lua template](../templates/nvim/local.lua.example) or the
[data-only JSON template](../templates/nvim/local.json.example) to
`local.lua` or `local.json` beside `init.lua`. If you already have personal
settings, merge the entries you want into your existing file. Both files are
ignored by Git. Restart after editing. Startup reads Lua first and selects JSON
only when Lua is absent. See the [customization guide](customization.md)
for examples, precedence and project settings.

| Command | What it shows |
| --- | --- |
| `:ConfigValidate` | Advisory checks on loaded settings and matching projects, including whether Lua shadows JSON. |
| `:ClangFormatFile [path]` · `:ClangTidyFile [path]` | [Show or select external rules](tooling-configuration.md#external-clang-files-per-project) for the active project. Append `!` without a path to clear one choice. |
| `:ClangTidy` | Run standalone clang-tidy on the saved C or C++ file. Open its location list with `:lopen`. |
| `:FormatInfo` | [Save decisions and formatter availability](tooling-configuration.md#inspect-formatting-for-this-file) for the source buffer. |
| `:ClangCompileInfo` | [Inspect recorded commands](../scoper/scoper-integration-notes.md#inspect-compilation-commands) for this file. Use `<leader>cI` to start `:ScoperCompileInfo` for another path. |
| `:PBProfiles` | [Create or switch breakpoint profiles](../workflows/breakpoint-persistence.md#breakpoint-profiles). `:PBProfileCurrent` names the active one and `:PBList` shows its entries. |
| `:WorkspaceInfo` | [Directories and build state](search-session-configuration.md#changing-directories-after-startup), attached servers, active breakpoint profile when loaded, tools and swap recovery. |
| `:ConfigInfo [section or key]` | Current source order, selected values, defaults, timing and warnings. Try `:ConfigInfo search.grep_root`. |
| `:DiagnosticShare` | A local [summary for review](../workflows/troubleshooting.md#share-diagnostics). Use `:ConfigHelp diagnostics` for the differences from `:DiagnosticDump` and `:DiagnosticDump!`. |
| `:ConfigHelp customization` | [Inspection examples and privacy limits](customization.md#inspect-a-setting), startup order and project rules. |

To show scope exclusions in Neo-tree, use `:ScoperMarkersToggle`. To hide
excluded entries, use `:ScoperFilterToggle`. Both start off and can be set
independently in your [explorer preferences](search-session-configuration.md#optional-scoper-markers-in-neo-tree).

Scoper keeps search scope, selected build database and clangd mode separate.
The default `filtered` mode gives clangd a compilation database restricted
to the active scope when available. See [how to choose a clangd mode](../scoper/scoper-integration-notes.md).
`:ScoperDatabase` selects a build independently of scope, and `:ScoperReload`
resolves the project root again and reloads saved state. See
[Scoper recovery](../scoper/scoper-core-notes.md) before using `:ScoperReload!`
to discard unsaved scope edits.

## Layout

To trace a setting from startup to the feature you see in Neovim, start with
[`init.lua`](../../init.lua). It calls
[`config.settings`](../../lua/config/settings.lua) to load your personal
settings, applies options, registers mappings and commands, then starts Lazy.
The Lua module name `config.settings` maps to `lua/config/settings.lua`.

| What you want to find | First place to look |
| --- | --- |
| How a personal setting overrides a default | [Load order](customization.md#load-order-and-override-rules) and [`settings.lua`](../../lua/config/settings.lua) |
| An editor option or a global key | [`options.lua`](../../lua/config/options.lua) or [`keymaps.lua`](../../lua/config/keymaps.lua) |
| A help topic or shortcut description | [Guide destinations](../../lua/config/guides.lua), [live mappings and guide rows](../../lua/config/keymap_picker.lua) and [how to update the index](../development/architecture.md#updating-keymap-help) |
| An action that runs when you open or save a file | [Autocommands](../../lua/config/autocmds/init.lua) and the relevant plugin's event handlers |
| Where a plugin comes from and when it loads | The spec under [`lua/plugins/`](../../lua/plugins) and the [plugin table](#notable-extras-beyond-a-minimum-setup) below |
| The tested revision of a plugin | [`lazy-lock.json`](../../lazy-lock.json) and any explicit `commit` in the spec |
| How to verify a change | [Testing guide](../development/testing.md) |

```
nvim/
├── init.lua                  Entry point
├── lua/
│   ├── config/               settings, commands and shared editor behavior
│   └── plugins/              Lazy plugin specifications
├── tests/                    regression specs and native fixtures
├── doc/                      Neovim help for configuration keymaps
├── docs/
│   ├── README.md             guide index by task
│   ├── getting-started/      prerequisites, first session and editor help
│   ├── configuration/        personal settings, tools and editor behavior
│   ├── scoper/               project scopes, glob patterns and clangd integration
│   ├── workflows/            installation, updates, troubleshooting and recovery
│   ├── development/          code ownership, tests, performance, CI and releases
│   ├── cheatsheets/          printable HTML references and generated keymap index
│   └── templates/            settings to copy into an editor or project
├── .editorconfig             portable whitespace/charset baseline (all editors)
├── .gitattributes            LF line endings in every checkout (stylua + sh need them)
├── .gitignore               machine-local settings stay untracked
├── .luacheckrc               luacheck config
├── stylua.toml               stylua config
├── .githooks/                pre-commit checks for Lua, docs, shortcut index and offline inventories
├── .github/workflows/dependencies.yml  Weekly read-only dependency report
├── .github/workflows/release.yml  Package and verify a tagged draft release
├── .github/workflows/ci.yml  lint, docs and tests on Neovim 0.13.0, including Scoper on Windows
├── Makefile                  local checks, tests and hooks (see docs/development/testing.md)
├── scripts/
│   ├── check-docs.sh             checks the tree, keymaps, commands, version floor, templates and health
│   ├── keymap-index.py           regenerate searchable guide rows from keymaps.html
│   ├── ci-run.py                 stream CI output and annotate bounded failure details
│   ├── cpp_fixture.py            generate disposable C++ projects and compilation databases
│   ├── cpp_process.py            sample and check editor and language server processes
│   ├── cpp_session.py            run optional C++ workloads through portable-smoke.py
│   ├── performance.py            summarize portable reports and compare measured revisions
│   ├── portable-smoke.py         isolated native smoke/stress runner with process deadlines
│   ├── terminal-parity.py        opt-in terminal comparison using installed test plugins
│   ├── audit-dependencies.py      check plugin docs and pins, fingerprint checkouts and report fork divergence
│   ├── audit-node-requirements.py  compare reviewed Node minimums with Mason-selected releases
│   ├── update-ci-actions.py       explicitly refresh immutable action pins
│   ├── nvim-profile.py           start profiles whose directory names Neovim can expand
│   ├── offline-kit.py            build and manage a separate offline installation
│   ├── offline-kit.lua           prepare selected dependencies in an empty profile
│   ├── offline-seed.py           pack / install plugins + Mason tools + parsers for an offline machine
│   └── offline-seed-check.lua    what this install would still download (used by offline-seed.py)
├── CHANGES.md                upgrade notes and links to release history
├── lazy-lock.json            plugin commit pins (`:Lazy restore` / `:Lazy update`)
└── README.md
```

## Notable extras beyond a minimum setup

These are common starting points for changing a feature. Each file name is
relative to `lua/plugins/`. Open `:Lazy` to see the full plugin list.

| Plugin | Purpose | Spec |
| --- | --- | --- |
| `saghen/blink.cmp` | Completion menu and snippets as you type. | `completion.lua` |
| `mason-org/mason.nvim` | Manages the tool registry and packages on PATH. | `mason.lua` |
| `neovim/nvim-lspconfig` | Language server settings, capabilities and attach behavior. | `lsp.lua` |
| `stevearc/conform.nvim` | Runs configured formatters and optional format-on-save. | `formatting.lua` |
| `abhi-k9/mason-tool-installer.nvim` | Installs selected non-server packages. Preview cleanup with `:MasonToolsClean --dry-run`. | `mason.lua` |
| `mason-org/mason-lspconfig.nvim`  | Enables selected LSP configurations after the client defaults load. | `mason.lua` |
| `dstein64/nvim-scrollview` | [Overview scrollbar](editing-ui-configuration.md#overview-scrollbar) for Git hunks, standalone edits, the latest change, diagnostics and search. Starts on at UI attachment unless `ui.scrollbar = false`. | `scrollbar.lua` |
| `nvim-lualine/lualine.nvim` | Global statusline with a compact layout below 80 columns, LSP progress at 80+ and the [Scoper scope and build](../scoper/scoper-integration-notes.md#choose-the-source-database) at 100+. | `ui.lua` |
| `abhi-k9/nvim-ufo` | [Folding and nested previews](editing-ui-configuration.md#fold-persistence-and-split-sizing) with LSP, Tree-sitter or indentation. | `folding.lua` |
| `abhi-k9/auto-session` | Atomic session writes, validation and restart coordination. [Session settings](../workflows/sessions.md#control-automatic-sessions) | `session.lua` |
| `abhi-k9/trouble.nvim` | List panels. `[q` / `]q` use the open list in this tab or navigate quickfix without loading Trouble. | `trouble.lua` |
| `abhi-k9/scope.nvim` | Per-tab membership and session restore. Disabled by `sessions.global_buffers`. | `ui.lua` |
| `abhi-k9/bufferline.nvim` | [Buffer navigation](editing-ui-configuration.md#buffer-navigation), shared pins and independent tab orders. The config enables `tab_local_order` unless `sessions.global_buffers` is true. | `ui.lua` |
| `abhi-k9/scoper-lua`             | Named search scopes and compilation database selection for clangd. | `scoper.lua`      |
| `abhi-k9/flash.nvim` | Jump to a label with `s` or select a syntax node with `S`. | `editor.lua` |
| `nvim-mini/mini.surround` | Add, delete or replace surrounding pairs. For example, `gzaiw"` wraps a word in double quotes. | `editor.lua` |
| `nvim-mini/mini.align` | Select lines and press `ga=` to align on `=`. | `editor.lua` |
| `nvim-mini/mini.splitjoin` | `gS` splits or joins arguments on demand. | `editor.lua` |
| `saghen/blink.indent` | Scope guides and `[i` / `]i` jumps. In Visual mode or after an operator, `iI` selects the block and `aI` includes its borders. Tree-sitter keeps `ii` / `ai` for conditionals. | `editor.lua` |
| `abhi-k9/todo-comments.nvim`      | Highlights and jumps to comment markers. Ripgrep also searches strings.          | `editor.lua`      |
| `rafamadriz/friendly-snippets` | VS Code snippets for Blink and Neovim’s built-in snippet engine. | `completion.lua` |
| `dlyongemallo/diffview-plus.nvim` | [Git review](../workflows/git-review.md), file history and conflict resolution. | `git.lua` |
| `abhi-k9/nvim-dap-virtual-text` | Show variable values at the ends of lines when the debugger stops. | `dap.lua` |
| `abhi-k9/neogen` | `<leader>cd` documents the nearest supported declaration. C, C++ and CUDA use Doxygen. See `:ConfigHelp neogen-usage`. Use `:Neogen func` to target a function. | `neogen.lua` |
| `abhi-k9/persistent-breakpoints.nvim` | `<leader>ds` manages project profiles. `<leader>dq` lists the active collection. See [switching and recovery](../workflows/breakpoint-persistence.md). | `dap.lua` |
| `XXiaoA/atone.nvim`               | `<leader>u` opens a visual undo-tree pane with TreeSitter-highlighted diff preview and persistent node marks. | `atone.lua`       |
| `folke/lazydev.nvim` | Load Lua type information for `vim.*` and plugin modules as you edit this configuration. | `lazydev.lua` |
| `MeanderingProgrammer/render-markdown.nvim` | In-buffer rendering of Markdown (headings, bullets, code blocks, tables). `:RenderMarkdown toggle`. | `editor.lua`      |
| `abhi-k9/neoscroll.nvim` | [Centered half pages, native full pages and line alignment](editing-ui-configuration.md#scrolling) in Normal and Visual modes. | `editor.lua` |
| `folke/snacks.nvim` | Git permalinks and optional local-image rendering. `:ImageOpen [path]` previews when enabled and supported. `:ImageOpen!` uses the system viewer. | `images.lua` |

To disable one locally, add `{ "owner/repository", enabled = false }` under
`plugins` in `local.lua`. `:Lazy clean` can remove disabled plugin checkouts.

## Keymap conventions

`<Space>` is leader. Press it once and pause to see the available shortcuts in `which-key`.
Normal and Visual mappings keep a count and named register across the pause.
For a custom Visual mapping on `<leader>M`, `Vj"a5<leader>M` selects two
lines and passes register `a` and count 5 to the mapping. The count belongs
to the mapping, so the selection still spans two lines.

The popup may abbreviate descriptions. Open `:ConfigHelp keymaps` in the
affected window to inspect full names, modes and local overrides. In the
`<leader>fk` picker, Enter can run an active Normal-mode mapping. A
`[Guide]` row describes a shortcut in its usual context and never runs it.
Use `:ConfigHelp search` to [find a guide by heading](../getting-started/context-help.md#read-a-guide-or-inspect-the-workspace).

| Prefix         | Theme                                    |
|----------------|------------------------------------------|
| `<leader>b`    | buffer                                   |
| `<leader>c`    | code (format, Mason, swap args, doc-gen, context jump) |
| `<leader>d`    | debug (DAP)                              |
| `<leader>f`    | find — Telescope pickers, including [filename-first searches](search-session-configuration.md#roots-and-visibility) under `<leader>fv` |
| `<leader>g`    | git (gitsigns + diffview+)               |
| `<leader>l`    | LSP (rename, format, diagnostics, signature) |
| `<leader>s`    | search / replace (grug-far)              |
| `<leader>t`    | terminal (toggleterm, lazygit)           |
| `<leader>w`    | window + session (pure prefix)           |
| `<leader>x`    | diagnostics / trouble                    |
| `<leader>?`    | show buffer-local keymaps                |
| `<leader>h`    | workflow guides (`:ConfigHelp [topic]`)   |

In Normal mode, `<leader>cs` swaps the next parameter in an editor. In a
Diffview merge pane it opens [whole-file choices](../workflows/git-review.md#replace-the-whole-result)
after a pause. Esc cancels. A delayed choice applies only in the original
pane with both its buffer and LOCAL unchanged. Use `<leader>cso` / `<leader>cst` / `<leader>csb`
to replace the entire result with OURS / THEIRS / BASE. BASE requires four
panes. In a review, `<leader>e` focuses the files panel and `<leader>gt`
toggles it. Buffer shortcuts under `<leader>b` remain available.

Use `<C-s>` to save the current file in Normal, Insert or Visual mode.
The save action skips non-file buffers. Plugins can bind this key locally,
as Neo-tree does for quick jumps.
`<leader>W` saves all files. Lowercase `<leader>w` starts a window or session
shortcut, so you can pause there to see the choices.

F5 or `<leader>dc` continues a debugger session or opens the launch chooser.
Use `<leader>da` or `:DapLaunch` to choose a launch, `<leader>dI` or
`:DapLaunchInfo` to inspect it without running, and `:DapEditLaunch` to edit
the launch file in a split. The chooser shows the program, working directory
and adapter command. A command can exist on disk and still fail to launch.
See [debugger setup](debug-terminal-configuration.md) to diagnose that case.
For the shipped configuration, follow [adapter and launch defaults](../../lua/config/dap_defaults.lua)
through [override handling](../../lua/config/dap.lua) to the [chooser](../../lua/config/dap_launch.lua).

### TODO markers

`]t` and `[t` move between markers in the current buffer. Comment detection
depends on a parser or syntax support. The default jump and highlight limit
is 400 bytes per line. Use `:tnext` and `:tprevious` for the original tag actions.

`<leader>xt` opens Trouble or quickfix. `<leader>fT` opens Telescope.
Both search saved files with ripgrep. To include edits or an unnamed draft,
use `:TodoQuickFix current_buffer_only=true` or
`:TodoLocList current_buffer_only=true`. The latter belongs to the window
where you ran it. These searches include strings and long lines. Each
matching line contributes one result. Use `keywords=FIX,FIXME` to include
both spellings or `keywords=FIXME` to target a later marker on a line.

Add `open=false` to either list command to keep working. Read results with
`:copen` for global quickfix or `:lopen` for the original window's location
list. Switching tabs or buffers also prevents automatic opening. If another
command changes the active or newest list before the search finishes, the
plugin discards the pending results. Run the search again to retry.

From an editing window, `3]q` jumps forward three results and `2[q` jumps
back two. The latest open Trouble panel in this tab supplies the results.
With no panel, the same keys use quickfix without loading Trouble. Inside
a panel, `3]]` and `2[[` move the selection without jumping. They skip
headings and count a multiline result once. A count beyond the last
visible result leaves the selection in place. The fork also offers
`next_file` and `prev_file` for filename headings if you assign your own keys.

An open Trouble quickfix or location panel follows the corresponding
results when the native list opens. Wait for the new rows before using
`[q` or `]q`. If a search finishes in the background without opening the
list, press `r` in Trouble to refresh. `R` toggles automatic refresh.

Quickfix, location lists, Trouble and Telescope keep filenames intact even
when they contain `:12:34:` or a literal newline on POSIX. Telescope escapes
control characters for display. Selecting the match opens the original path.
See `:ConfigHelp todo-comments.nvim.txt`.

### Jump labels and editing keys

Flash uses the [abhi-k9/flash.nvim fork](https://github.com/abhi-k9/flash.nvim).
If you are migrating from upstream Flash, run `:Lazy restore flash.nvim`
and restart Neovim to load the pinned fork.
The `f`, `F`, `t`, `T`, `;` and `,` motions stay native. Flash selects the
exact Treesitter node range by default. To yank whole C/C++ function definitions
with `yS`, set `opts.treesitter.linewise.function_definition = true` in your
local Flash plugin spec and select the enclosing function.

When several splits show the same match, Flash gives it a different label
in each split by default. Press `s`, type part of the target, then press the
label in the split you want to enter. Type more text if the available keys
run out.

Tree-sitter search also distinguishes splits. Type `yR`, part of an
identifier, then the inline label beside the node in the desired split.
Flash yanks that node and returns to the original window. Use `S` to
select a node around the cursor in the active split. Both commands keep
the labels before and after the range.

If Neovim cannot restrict inline text to the intended windows, Flash
uses shared inline labels for that search. See `:ConfigHelp flash.nvim.txt`.

To share labels across splits again and give the current eligible split
priority, add this entry to the `plugins` list in
[local.lua](customization.md) and restart.

```lua
{ "abhi-k9/flash.nvim", opts = { search = { window_labels = false } } },
```

In a `/` or `?` search, Ctrl-s toggles jump labels. After a paste, let the
scroll finish and type the displayed label. Esc cancels the search.

To delete through the next colon, type `ds:<Enter>`. Move to a similar line
and press `.` to repeat. The repeat uses the confirmed pattern and count
from the new cursor. It stops if it would have to wrap or reverse direction.
Remote operations and other labeled targets can still require a choice.

To yank a word from another split, type `yr`, search for the word, choose
its label and type `iw`. To yank a syntax node instead, type `yR`, search
and choose the node's label. The node supplies the range.

Press Esc or Ctrl-C to cancel a pending motion. If the target split closes,
switches buffers or changes text before the motion, choose a fresh match.
Renaming the same buffer is safe. A change already in Insert mode keeps the
edits made so far. Flash returns to your starting split only if it still
shows the original buffer.

With `clipboard=unnamedplus`, the word goes to the clipboard and register `0`.
Start with `"+yr` to keep the previous yank in `0`, or `"ayr` to use
register `a`. Keep `'showcmd'` enabled so Flash can distinguish an explicit
clipboard prefix from Neovim's default. If the prefix is hidden or truncated,
Flash treats the default register as implicit.

| Keys | Action |
| --- | --- |
| `s` / `S` | Type a character and choose a Flash label, or select a Tree-sitter node. |
| `gza` / `gzd` / `gzr` | Add, delete or replace surrounding pairs. Keeping these on `gz` leaves `s` free for Flash. |
| `<A-j>` / `<A-k>` | Move and reindent the current line or Visual selection down or up. Visual `J` joins lines. |
| `gcc` / `gc{motion}` / Visual `gc` | Toggle a comment. See `:help commenting`. |
| `]h` / `[h` | Next or previous Git hunk. |
| `]d` / `[d` | Jump to the next or previous diagnostic and show its message. |
| `]e` / `[e` | Next or previous error in this buffer. For example, `2]e` jumps forward two errors. |
| `]f` / `[f` | Next or previous function. |
| `]k` / `[k` | Next or previous class. `]c` and `[c` stay available for diffs. |
| `gd` / `gr` | Go to definition or show references. References open in Trouble when available, with native LSP as the fallback. |
| `K` | Peek inside a closed fold, show LSP hover information or run `'keywordprg'`, in that order. |
| `<C-\>` | Toggle the floating terminal. |
| `<C-o>` / `<C-i>` | Move back or forward in the jumplist. A new jump after `<C-o>` discards forward entries. |
| `<leader>fE` | Search edit locations across loaded, listed files in all tabs. The current file comes first. Each file lists its newest edits first. |
| `<leader>fC` | Search this file’s edit locations by their current line text. No Git history is needed. |
| `<leader>fj` | Search the current window's jumplist by filename or line text. Press Enter to jump. |

## Common tweaks

Use [one local settings file](customization.md#make-your-first-change).
After restarting, check the effective value with `:ConfigInfo`.

| Goal | Setting or action |
| --- | --- |
| Change the theme | Set `ui.colorscheme = "habamax"` or choose another installed theme. For Catppuccin flavours, see [appearance](editing-ui-configuration.md#themes-fonts-and-motion). |
| Reduce motion | Set `ui.reduced_motion = true`. To keep other animations, [disable just Neoscroll](editing-ui-configuration.md#scrolling). |
| Change formatting on save | Set `editing.format_on_save = true` to opt in. [Pause formatting](tooling-configuration.md#opt-into-format-on-save) with `:FormatToggle` for this buffer or `:FormatToggle!` globally. [Whitespace trimming](editing-ui-configuration.md#content-and-navigation) runs independently. |
| Adjust C++ indentation | [`editing.cpp_cindent_from`](editing-ui-configuration.md#indenting-long-files) selects native indentation at 5,000 lines by default. Use `false` to retain Tree-sitter indentation. |
| Edit a large file | The default threshold is 1 MiB. Set `globals.big_file_size` in bytes before opening. Manual folds such as `:1,3fold` still work when automatic providers pause. [Choose swap recovery](../workflows/swap-files.md#editing-large-files) separately. |
| Choose servers or parsers | `tools.servers` and `tools.parsers` replace their respective defaults. Use `tools.parsers_on_demand = false` to skip first-use builds. See [tool selection and manual installs](tooling-configuration.md#selection-and-merge-rules). |
| Change the health reminder | Set `globals.tooling_reminder_days` to `7` for weekly reminders or `0` to disable them. [The default is 30 days](../getting-started/limited-environments.md#periodic-reminder). |
| Work offline | Set `globals.nvim_offline = true` or `NVIM_OFFLINE=1` to stop automatic downloads. The [offline kit](../workflows/offline-install.md) enables this for you. |
| Check the plugin manager | Use `:ConfigHelp manager` to [verify the maintained fork](../workflows/install-update-uninstall.md#migrate-the-plugin-manager). Startup installs missing plugins and preserves the lockfile. |
| Change plugin versions | Use `:Lazy restore` for the current lockfile. `:Lazy update` can rewrite it. See [rollback](../workflows/install-update-uninstall.md#roll-back), [conflicts](../workflows/update-recovery.md) or [deliberate updates](../development/plugin-updates.md). |
| Change debugger panels | Review [DAP UI settings and migration](debug-terminal-configuration.md#dap-ui-fork-and-toolbar-lifecycle). |
| Run project-local Lua | Enable `options.exrc` only for code you have reviewed. See [trust and project overlays](customization.md#project-context-and-trust). |

- **System clipboard.** The default keeps normal deletes and changes
  separate from the system clipboard. Use `"+y` to copy and `"+p` to paste.
  To share the unnamed register with the system clipboard, set
  `options.clipboard = "unnamedplus"` in `local.lua`. Deletes such as `dd`
  can then overwrite the clipboard.
- **Disable in-buffer Markdown rendering**: `:RenderMarkdown toggle`, or add
  `{ "MeanderingProgrammer/render-markdown.nvim", enabled = false }` under
  `plugins` in `local.lua`.

## Health checks

Run `:checkhealth config` first. Use the section that matches the symptom.
The report distinguishes settings you disabled from tools that could not
start or install. It also reports whether `'exrc'` allows trusted project
files to run.

| Section | What to check |
| --- | --- |
| **Neovim** | The minimum supported editor version. |
| **Core prerequisites** | Git and, when building parsers, a compiler, Tree-sitter CLI 0.26.1+ and download and extraction tools. |
| **Runtime state directories** | The first directory in `'directory'` for swap and, with `'undofile'` on, in `'undodir'` for undo. The check follows symlinks and checks the nearest existing parent for new directories. |
| **Search & pickers** | `rg` and `fd` for content and file searches. |
| **Optional image previews** | Whether previews are enabled, ImageMagick and a system viewer. |
| **C/C++ toolchain** | Optional `clang-tidy`. Find selected `clangd` and `clang-format` packages in the Mason section. |
| **Language runtimes** | [Node.js requirements](tooling-configuration.md#nodejs-requirements) for installed and target releases, npm availability, Python 3 (`python3` or `python`) and Rust tools for selected languages. |
| **Dev & test tooling** | Optional checks for contributors. |
| **Mason-managed servers / formatters / debug adapters** | One entry per configured package, including version pins, disabled entries, external executables, incomplete installs and prerequisites. |
| **Optional tooling skipped on this machine** | Other skipped builds, such as parser installation or the native sorter. |

The check reads local state. Opening the report keeps the language-server
bridge deferred and leaves installation to Mason. An external command can
be useful even when the [Mason requirement](tooling-configuration.md#reading-the-mason-health-report)
is missing. Use `:checkhealth vim.lsp` in the source buffer to check attachment.

Implemented in [`lua/config/health.lua`](../../lua/config/health.lua).
See [tool selection](tooling-configuration.md) to change what is requested.
For a particular plugin, try `:checkhealth lazy`, `:checkhealth nvim-treesitter`,
`:checkhealth telescope` or `:checkhealth vim.lsp`. Run `:checkhealth`
without a name to see all available checks.

## Optional built-in features

- Leave **`'autocomplete'`** off while blink.cmp supplies insert-mode
  completion. Enabling both can show two menus. To try native completion,
  disable the blink spec, set `vim.o.autocomplete = true` and configure
  `'complete'` and `'completeopt'` (see `:help ins-autocompletion`).
- **ui2** changes how Neovim presents messages and the command line.
  The config leaves this experimental UI off. To try it for one session,
  run `:lua require('vim._core.ui2').enable({})` (see `:help ui2`).

### Built-ins that overlap a plugin kept here

| Neovim built-in | Plugin kept | Why the plugin stays |
|----------------------|-------------|----------------------|
| `:Undotree` (after `:packadd nvim.undotree`) | atone.nvim (`<leader>u`) | Atone previews changes and keeps node marks. Moving in the bundled tree changes the attached buffer immediately. |
| `:DiffTool {left} {right}` (after `:packadd nvim.difftool`) | diffview-plus.nvim (`<leader>gd`) | Git-aware: working tree vs index or any revision, file and line-range history, the merge-conflict view. For two plain files or directories `:DiffTool` and `:DiffviewDiffFiles` / `:DiffviewDiffDirs` overlap; either works. |
| `:restart` | auto-session (`ZR` runs `:AutoSession restart`) | AutoSession [verifies the exact layout and companions](../workflows/sessions.md#restart-in-the-same-layout). Plain `:restart` uses Neovim’s temporary layout. |
| Progress in the default statusline (`vim.ui.progress_status()`) | lualine.nvim | Lualine’s `lsp_status` component listens to `LspProgress` for servers attached to the current buffer. |
| Incremental selection: `an` / `in`, `]n` / `[n` | — | Used as is; no plugin for it. |
