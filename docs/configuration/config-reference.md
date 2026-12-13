# Configuration reference

[Layout](#layout) · [Plugin list](#notable-extras-beyond-a-minimum-setup) · [Keymap conventions](#keymap-conventions) · [Common tweaks](#common-tweaks) · [Health checks](#health-checks)

## Customization

Copy the [Lua template](../templates/nvim/local.lua.example) or the
[data-only JSON template](../templates/nvim/local.json.example) to
`local.lua` or `local.json` beside `init.lua`. If you already have personal
settings, merge the entries you want into your existing file. Both files are
Git-ignored. Restart after editing. Startup reads Lua first and selects JSON
only when Lua is absent. See the [customization guide](customization.md)
for examples, precedence and project settings.

To show scope exclusions in Neo-tree, use `:ScoperMarkersToggle`. To hide
excluded entries, use `:ScoperFilterToggle`. Both start off and can be set
independently in your [explorer preferences](search-session-configuration.md#optional-scoper-markers-in-neo-tree).

Scoper keeps search scope, selected build database and clangd mode separate.
The existing automatic filtered behavior remains the default; explicit
`disabled`, `native`, `selected` and `filtered` modes are documented in
[docs/scoper/scoper-integration-notes.md](../scoper/scoper-integration-notes.md).
`:ScoperDatabase` selects a build independently of scope, and `:ScoperReload`
resolves the project root again and reloads saved state. See
[Scoper recovery](../scoper/scoper-core-notes.md) before using `:ScoperReload!`
to discard unsaved scope edits.

## Layout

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
│   ├── development/          tests, CI and native smoke checks
│   ├── cheatsheets/          printable HTML references and generated keymap index
│   └── templates/            settings to copy into an editor or project
├── .editorconfig             portable whitespace/charset baseline (all editors)
├── .gitattributes            LF line endings in every checkout (stylua + sh need them)
├── .gitignore               machine-local settings stay untracked
├── .luacheckrc               luacheck config
├── stylua.toml               stylua config
├── .githooks/                tracked git hooks (pre-commit → luacheck + stylua + doc-sync)
├── .github/workflows/dependencies.yml  Weekly read-only dependency report
├── .github/workflows/release.yml  Package and verify a tagged draft release
├── .github/workflows/ci.yml  CI: luacheck, stylua, doc-sync, specs (nvim 0.13.0; scoper also on Windows)
├── Makefile                  local checks, tests and hooks (see docs/development/testing.md)
├── scripts/
│   ├── check-docs.sh             checks the tree, keymaps, commands, version floor, templates and health
│   ├── keymap-index.py           regenerate searchable guide rows from keymaps.html
│   ├── ci-run.py                 stream CI output and annotate bounded failure details
│   ├── portable-smoke.py         isolated native smoke/stress runner with process deadlines
│   ├── terminal-parity.py        opt-in terminal comparison using installed test plugins
│   ├── audit-dependencies.py      check plugin docs and pins, fingerprint checkouts and report fork divergence
│   ├── update-ci-actions.py       explicitly refresh immutable action pins
│   ├── offline-seed.py           pack / install plugins + Mason tools + parsers for an offline machine
│   └── offline-seed-check.lua    what this install would still download (used by offline-seed.py)
├── CHANGES.md                changelog (recent entries, newest first)
├── lazy-lock.json            plugin commit pins (`:Lazy restore` / `:Lazy update`)
└── README.md
```

## Notable extras beyond a minimum setup

A minimal LSP+treesitter config gets you syntax highlighting and `gd`,
but the day-to-day experience leans heavily on a few small additions.
Each is documented in its file and easy to remove if you don't want it.

| Plugin                            | Why                                                          | File              |
|-----------------------------------|--------------------------------------------------------------|-------------------|
| `saghen/blink.cmp`                | Completion engine. LSP without one is half-useful.           | `completion.lua`  |
| `mason-org/mason.nvim` | Manages the tool registry and packages on PATH. | `mason.lua` |
| `neovim/nvim-lspconfig` | Language server settings, capabilities and attach behavior. | `lsp.lua` |
| `stevearc/conform.nvim` | Runs configured formatters and optional format-on-save. | `formatting.lua` |
| `abhi-k9/mason-tool-installer.nvim` | Installs selected non-server packages. Preview cleanup with `:MasonToolsClean --dry-run`. | `mason.lua` |
| `mason-org/mason-lspconfig.nvim`  | Enables selected LSP configurations after the client defaults load. | `mason.lua` |
| `nvim-lualine/lualine.nvim` | Global statusline with a compact layout below 80 columns, LSP progress at 80+ and the active Scoper scope at 100+. | `ui.lua` |
| `abhi-k9/auto-session` | Atomic session writes, validation and restart coordination. [Session settings](search-session-configuration.md#sessions-and-global-buffers) | `session.lua` |
| `abhi-k9/trouble.nvim` | List panels. `[q` / `]q` use the open list in this tab or navigate quickfix without loading Trouble. | `trouble.lua` |
| `abhi-k9/scope.nvim`              | Per-tab buffer groups for Bufferline and session restore. | `ui.lua`          |
| `abhi-k9/scoper-lua`             | Named search scopes and compilation database selection for clangd. | `scoper.lua`      |
| `nvim-mini/mini.surround`         | `gzaiw"`, `gzrb)`, etc. — surround verbs on the `gz` prefix (moved off `s`, which flash owns — keeps flash jumps delay-free). | `editor.lua`      |
| `nvim-mini/mini.align`            | `ga=` column-aligns selected lines on a delimiter.           | `editor.lua`      |
| `saghen/blink.indent` | Scope guides and `[i` / `]i` jumps. In Visual mode or after an operator, `iI` selects the block and `aI` includes its borders. Tree-sitter keeps `ii` / `ai` for conditionals. | `editor.lua` |
| `abhi-k9/todo-comments.nvim`      | Highlights and jumps to comment markers. Ripgrep also searches strings.          | `editor.lua`      |
| `rafamadriz/friendly-snippets` | VS Code snippets for Blink and Neovim’s built-in snippet engine. | `completion.lua` |
| `abhi-k9/nvim-dap-virtual-text`  | Inline variable values at end-of-line while stopped (VS-style inline values). | `dap.lua`         |
| `abhi-k9/neogen`                  | `<leader>cd` to scaffold a doc-comment for the function under the cursor (doxygen for C/C++, conventional style for other langs). | `neogen.lua`      |
| `abhi-k9/persistent-breakpoints.nvim` | Validated, atomic DAP breakpoint persistence with legacy import. | `dap.lua` |
| `XXiaoA/atone.nvim`               | `<leader>u` opens a visual undo-tree pane with TreeSitter-highlighted diff preview and persistent node marks. | `atone.lua`       |
| `folke/lazydev.nvim`              | Real completion + hover for the whole `vim.*` API and `require`d plugin modules while editing this config; feeds lua_ls on demand. | `lazydev.lua`     |
| `MeanderingProgrammer/render-markdown.nvim` | In-buffer rendering of Markdown (headings, bullets, code blocks, tables). `:RenderMarkdown toggle`. | `editor.lua`      |
| `folke/snacks.nvim` | Smooth scrolling and optional local-image rendering. `:ImageOpen [path]` previews when opted in and supported; `:ImageOpen!` uses the system viewer. | `images.lua` |

To disable one locally, add `{ "owner/repository", enabled = false }` under
`plugins` in `local.lua`. `:Lazy clean` can remove disabled plugin checkouts.

## Keymap conventions

`<Space>` is leader. Press it once and pause to see the available shortcuts in `which-key`.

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
pane with its buffer unchanged. Use `<leader>cso` / `<leader>cst` / `<leader>csb`
to replace the entire result with OURS / THEIRS / BASE. BASE requires four
panes. In a review, `<leader>e` focuses the files panel and `<leader>gt`
toggles it. Buffer shortcuts under `<leader>b` remain available.

Save lives on **`<C-s>`** (works in normal, insert, and visual mode) so
`<leader>w` can stay a pure prefix — chording `<leader>w` no longer
incurs the which-key disambiguation delay. `<leader>W` still saves all.
`<C-s>` is guarded on `buftype`, so in a non-file buffer (neo-tree,
Trouble, a terminal, …) it's a silent no-op instead of an `E382` error.

F5 / `<leader>dc` continues an existing debugger session or opens a launch chooser
with program, cwd and adapter command status. `<leader>da` / `:DapLaunch` explicitly
chooses a launch; `<leader>dI` / `:DapLaunchInfo` opens full details without starting
one. `:DapEditLaunch` opens the configured launch file in a split. Missing debugger
plugins or commands give recovery hints; command presence alone does not verify a
working debugger. See [debugging](debug-terminal-configuration.md).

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
See `:ConfigHelp todo-comments.nvim.txt`.

### Jump labels and editing keys

Flash uses the [abhi-k9/flash.nvim fork](https://github.com/abhi-k9/flash.nvim).
After pulling this change into an existing installation, run
`:Lazy restore flash.nvim` and restart Neovim to load the pinned fork.
The `f`, `F`, `t`, `T`, `;` and `,` motions stay native. Flash selects the
exact Treesitter node range by default. To yank whole C/C++ function definitions
with `yS`, set `opts.treesitter.linewise.function_definition = true` in your
local Flash plugin spec and select the enclosing function.

In a `/` or `?` search, Ctrl-s toggles jump labels. After a paste, let the
scroll finish and type the displayed label. Esc cancels the search.

To delete through the next colon, type `ds:<Enter>`. Move to a similar line
and press `.` to repeat. The repeat uses the confirmed pattern and count
from the new cursor. It stops if it would have to wrap or reverse direction.
Remote operations and other labeled targets can still require a choice.

A few standalone motions worth knowing right away:

- `s` / `S`  — flash jump (`s` + one char, then the label; `S` treesitter node picker; surround lives on `gz` so `s` stays delay-free)
- `gza` / `gzd` / `gzr` — surround add / delete / replace (mini.surround)
- `<A-j>` / `<A-k>` — move the current line (normal) or the selected lines (visual) down / up, re-indented (visual `J` stays join-lines)
- `gcc` / `gc{motion}` / `gc` (visual) — toggle comment (Neovim's built-in commenting, `:h commenting`)
- `]h` / `[h` — next / prev git hunk
- `]d` / `[d` — next / prev diagnostic (Neovim's built-in maps; the config opens the diagnostic float after each jump)
- `]e` / `[e` — next / previous error in this buffer. For example, `2]e` jumps forward two errors.
- `]f` / `[f` — next / prev function (treesitter)
- `]k` / `[k` — next / prev class (treesitter; `]c`/`[c` are left to Vim's diff-mode)
- `gd` / `gr` — go to definition (direct jump) / references (opens the Trouble panel or uses native LSP references if Trouble is disabled)
- `K` — peek a closed fold, else LSP hover, else Vim's own `K` ('keywordprg')
- `<C-\>` — toggle floating terminal
- `<C-o>` / `<C-i>` — jumplist back / forward (browser-style stack: a new jump after `<C-o>` discards the forward entries; see `jumpoptions` in options.lua)
- `<leader>fE` — searchable edit locations across loaded, listed file buffers in all tabs; current file first, newest first within each file (no global timestamps)
- `<leader>fC` — searchable edit locations in the current file (no Git needed); searches current line text, not historical contents
- `<leader>fj` — searchable jumplist for the current window; type a filename or line text, then Enter to jump

## Common tweaks

- **Change colorscheme**: set `ui.colorscheme = "habamax"` (or another
  installed theme) in `local.lua`. Use a Catppuccin Lazy `opts` override for
  its flavour. See [editing/UI policies](editing-ui-configuration.md).
- **Format on save** is off by default. Set `editing.format_on_save = true`.
  Pause it with `:FormatToggle` for one buffer or `:FormatToggle!` globally.
  See [save policies and custom callbacks](tooling-configuration.md#opt-into-format-on-save).
  Core trimming has its own setting, `editing.trim_whitespace`.
- **Big-file threshold**: files larger than `vim.g.big_file_size` bytes
  (default 1 MiB) use manual folding. You can still create a fold with
  `:1,3fold`. The config skips automatic fold providers, Treesitter highlighting,
  regex syntax, swap, LSP attachment and whitespace trimming for these buffers.
  Set it in your own config or live: `:let g:big_file_size = 5000000`.
- **Treesitter parsers on demand**: opening a filetype whose parser isn't
  installed builds it in the background (needs the tree-sitter CLI; once
  you install its CLI, compiler, curl, and tar, the next buffer starts the build).
  A failed build is retried after 5 minutes at the earliest.
  `vim.g.treesitter_auto_install = false` turns that off.
- **Plugin versions**: the committed `lazy-lock.json` records the tested plugin
  revisions. `:Lazy update` moves them forward and rewrites that file.
  `:Lazy restore` uses the lockfile currently on disk; it does not recover an
  older lockfile from Git. To undo an update, restore your desired lockfile from
  Git or a backup first, then run `:Lazy restore`. See the
  [rollback steps](../workflows/install-update-uninstall.md#roll-back).
  To share deliberate updates, use the
  [review/test/commit/push recipe and lockfile conflict recovery](../workflows/install-update-uninstall.md#update-and-share-plugin-versions-git-checkout).
  CI's plugin cache is keyed on the lockfile.
- **DAP UI source**: uses [`abhi-k9/nvim-dap-ui`](https://github.com/abhi-k9/nvim-dap-ui)
  with its native lifecycle fixes. See the [fork migration and update instructions](debug-terminal-configuration.md#dap-ui-fork-and-toolbar-lifecycle).
- **Tooling health reminder**: an informational prompt appears on first
  interactive use, then every 30 days when you start or refocus Neovim.
  Set `globals.tooling_reminder_days = 7` in `local.lua` for weekly
  reminders, or `0` to disable them. The timestamp persists in Neovim's state
  directory across restarts. The reminder always points to `:checkhealth config`,
  including when no skipped tooling was recorded during startup.
- **Choose LSPs/parsers**: set `tools.servers` / `tools.parsers` in `local.lua`;
  lists replace the defaults, and `{}` disables config-owned provisioning.
  See [tool selection](tooling-configuration.md) for extension, pins,
  auto-enable policy and prerequisite handling. `:TSInstall <lang>` remains manual.
- **Reduce motion** by setting `ui.reduced_motion = true` in
  `local.lua`. To disable just scrolling, override `snacks.nvim` with
  `opts = { scroll = { enabled = false } }`.
- **Re-enable implicit system clipboard**: by default this config keeps
  Vim's unnamed register separate from `"+"` so `dd` / `cc` / `x` don't
  clobber the OS clipboard — at the cost of needing `"+y` / `"+p` for
  clipboard access. To restore the convenient-but-leaky `clipboard =
  "unnamedplus"` behaviour, set `options.clipboard = "unnamedplus"` in
  `local.lua`.
- **Per-project Lua (`exrc`)**: **off by default**; explicitly pre-set options
  survive. To opt in, set `options.exrc = true` in `local.lua`. Neovim then uses
  its `:trust` mechanism for `.nvim.lua` / `.nvimrc` / `.exrc` discovery, including
  ancestor directories. Trusted files execute with the editor's full access;
  approve only code you have reviewed. `:trust ++remove` revokes the current
  file's trust. For project behavior registered from your own trusted local
  configuration, see [project overlays](customization.md#project-context-and-trust).
- **Disable in-buffer Markdown rendering**: `:RenderMarkdown toggle`, or add
  `{ "MeanderingProgrammer/render-markdown.nvim", enabled = false }` under
  `plugins` in `local.lua`.

## Health checks

Run `:checkhealth` for a top-down view. Start with this config's own check:

- `:checkhealth config` — this config's own check; run it first. It covers,
  **Neovim** (the version floor), **Core prerequisites** (`git` and conditional
  parser-build requirements: compiler, tree-sitter CLI 0.26.1+, download/extraction
  tools), **Runtime state
  directories** (swap, and undo when `undofile` is on, must be writable),
  **Search & pickers** (`rg`, `fd`), **Optional image previews**
  (opt-in state, ImageMagick and available system opener), the **C/C++ toolchain**
  (`clangd`, `clang-format`, `clang-tidy`), **Language runtimes** (`node`,
  Python 3 as `python3` or `python`, Rust tools where selected),
  **Dev & test tooling**, and **Mason-managed servers /
  formatters / debug adapters** (deferred to `:checkhealth mason` rather
  than duplicated here), and **Optional tooling skipped on this machine**
  (automatic installs/builds and server runtimes skipped by prerequisite checks).
  It flags what's missing or the wrong version, and
  notes when `'exrc'` is on (project `.nvim.lua` files run once `:trust`ed).
  Intentional opt-outs and prerequisite skips are distinguished from usable
  installed tools. See [tool selection](tooling-configuration.md).
  (Implemented in `lua/config/health.lua`.)

Useful single-plugin variants:

- `:checkhealth lazy`
- `:checkhealth nvim-treesitter`
- `:checkhealth mason`
- `:checkhealth telescope`
- `:checkhealth vim.lsp`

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
| `:restart` | auto-session (`ZR` runs `:restart!`) | `!` skips Neovim's own session. AutoSession [waits up to five seconds](../workflows/state-files.md#sessions) for the outgoing editor before restoring. |
| Progress in the default statusline (`vim.ui.progress_status()`) | lualine.nvim | Lualine’s `lsp_status` component listens to `LspProgress` for servers attached to the current buffer. |
| Incremental selection: `an` / `in`, `]n` / `[n` | — | Used as is; no plugin for it. |
