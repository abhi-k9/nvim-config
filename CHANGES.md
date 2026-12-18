# Changelog

Newest first. Entries record their own revision's behavior and evidence; later
changes can supersede earlier defaults or instructions. Use the README and
feature guides for current operation. New entries use one `## YYYY-MM-DD — <title>` heading per
change, with `### Fixed` / `### Changed` / `### Docs` subsections. An item
that a later change undid is marked *(Reverted in …)* where it appears.

## 2026-12-18 — Update Diffview+ session handling

### Changed

- [Diffview+ `1b6da47`](https://github.com/dlyongemallo/diffview-plus.nvim/compare/beaf323...1b6da47)
  stages reviews privately, skips mismatched companions and cancels stale
  restore callbacks. An old temporary file no longer blocks a save.
  AutoSession still checks ownership and publication for managed sessions.
- After pulling, run `:Lazy restore diffview-plus.nvim` and restart Neovim
  before saving reviews with the updated config.

## 2026-12-18 — Detect preview languages from the file being previewed

### Fixed

- [Trouble](https://github.com/abhi-k9/trouble.nvim/pull/6) uses the preview's
  contents to detect the language of an extensionless file. Focusing a shell
  script no longer gives an unrelated Python preview shell highlighting.
- [Plenary](https://github.com/abhi-k9/plenary.nvim/pull/14) closes empty
  profiles, keeps consecutive runs independent and omits the Lua profiler's
  own frames from reports.
- Large-file and LSP log notices now label binary sizes in MiB. The thresholds
  are unchanged.

### Docs

- Clarify when Scope restores tab membership, what session names reach
  suppression rules, which declarations Neogen can document and what
  `:MasonLog` opens.
- Refresh Which-key, Flash, Todo Comments and UFO for maintenance notes and
  issue form corrections. Their runtime behavior is unchanged.

## 2026-12-18 — Clarify parser setup and review behavior

### Changed

- Configure Tree-sitter text objects directly so a setup error is visible
  instead of silently losing selection of the next matching block.

### Docs

- Distinguish installing a missing parser from forcing a rebuild. Clarify
  automatic updates, pairing exclusions and the remaining review path checks.

## 2026-12-18 — Refresh Diffview+, Tree-sitter and autopairs

### Changed

- Diffview+ `beaf323` keeps environment-like directory names literal during
  buffer lookup and preserves diff folds when a language server attaches.
- nvim-treesitter `56b6383` updates parser sources and regenerates older
  ABI 13 parsers during installation.
- nvim-autopairs `d8f648e` handles mixed quotes when pairing brackets and
  preserves user mappings when pairing is disabled for a buffer.

## 2026-12-18 — Audit Mason-selected Node requirements

### Changed

- The weekly dependency report checks the exact npm releases selected
  by Mason and flags changes for [manual review](docs/development/testing.md#verify-node-requirements).
  Offline checks keep the documented minimums aligned with the editor.
  No tool version or installation policy changed.

## 2026-12-18 — Collect processes after Plenary Job shutdown

### Fixed

- [Plenary `4e8c79a`](https://github.com/abhi-k9/plenary.nvim/pull/13) collects
  a child that exits after its pipes close. Its late exit cannot finish a
  new run on the same Job. The separate [Neo-tree cancellation limitation](docs/configuration/search-session-configuration.md#roots-and-visibility)
  remains.

## 2026-12-18 — Align Mason health advice with Node requirements

### Fixed

- `:checkhealth config` now asks you to select a compatible Node runtime
  before installing an incompatible release. It distinguishes an update
  requirement from a problem with the installed release. Offline reports
  point to the seed guide instead of recommending online installation.

## 2026-12-18 — Let Ruff discover project settings

### Fixed

- Python workspaces no longer send an empty list as Ruff's editor settings
  on startup or restart. This removes the invalid client settings warning.
  [Explicit server overrides](docs/configuration/tooling-configuration.md#python-provider-coordination)
  still apply.

## 2026-12-18 — Check Node.js requirements by tool release

### Fixed

- A working `node` command could still be too old for an npm install.
  The tool installer skips pending packages with verified incompatible
  engines. Current packages need no version probe.
- `:checkhealth config` compares the installed and target requirements
  with the Node.js version on PATH. Server version checks are advisory.
  [Choose a runtime and retry](docs/configuration/tooling-configuration.md#nodejs-requirements).

## 2026-12-18 — Refresh eight plugin pins

### Changed

- [Git reviews](docs/workflows/git-review.md#choose-the-comparison) now
  support a continuous Gitsigns patch. Diffview+ hides code lenses during
  comparisons and handles missing executables and vanished directories.
- nvim-lspconfig disables rustup auto-install during Rust project discovery
  and deprecates Taplo. The existing TOML server and formatter remain Tombi.
  Conform uses a visible temporary filename for opt-in `docformatter`.
- Neo-tree honors dotfile exceptions in external search. Devicons adds
  Blyx and iCalendar support. Tree-sitter updates eleven parser revisions,
  and Tree-sitter Context skips Neovim's multicursor marks.

## 2026-12-18 — Retire Taplo compatibility

### Fixed

- An older Taplo installation could still attach alongside Tombi when a
  custom server list omitted both tools. Mason now excludes Taplo from
  automatic activation by default.

### Changed

- Removed Taplo-specific installation checks and formatter inspection.
  Follow the [upgrade guide](docs/configuration/tooling-configuration.md#upgrading-from-taplo)
  to clean up old installations and local overrides.

## 2026-12-18 — Use Tombi for TOML

### Changed

- Tombi replaces Taplo as the default TOML language server and formatter.
  Existing Taplo installations stay on disk. The default profile avoids
  running both servers. [Review the upgrade steps](docs/configuration/tooling-configuration.md#toml-with-tombi)
  for project settings, custom tool lists and offline kits.
- TOML formatting respects nested project settings. Both the server and
  formatter use local and cached schemas to avoid missed early edits and
  save delays during schema downloads.

## 2026-12-18 — Update folding, Bufferline and Plenary

### Changed

- [UFO `274a6f3`](https://github.com/abhi-k9/nvim-ufo/compare/700b8ae...274a6f3)
  discards superseded fold updates, keeps nested previews readable and
  releases preview highlights on teardown. If you wrote a custom Tree-sitter
  folds query, [check its capture names](docs/configuration/editing-ui-configuration.md#fold-persistence-and-split-sizing).
- [Plenary `741f589`](https://github.com/abhi-k9/plenary.nvim/compare/e3f7cfa...741f589)
  keeps callbacks tied to the job that started them and reports incomplete
  test runs. [Bufferline `1167659`](https://github.com/abhi-k9/bufferline.nvim/compare/16982e7...1167659)
  updates the UI tests and documentation. Its renderer is unchanged.
- Run `:Lazy restore bufferline.nvim nvim-ufo plenary.nvim` and restart Neovim.

## 2026-12-18 — Keep generated documentation with the selected declaration

### Changed

- Updated [Neogen to `d3e92c3`](https://github.com/abhi-k9/neogen/compare/ad05bc5...d3e92c3).
  `<leader>cd` keeps nested callback parameters out of C and C++ signatures
  and follows the selected JavaScript or TypeScript binding. It also preserves
  existing documentation and skips unsafe inline Python insertions.
  Run `:Lazy restore neogen` and restart Neovim to use the new pin.

## 2026-12-17 — Keep standalone scrollbar comparisons tied to the right file

### Fixed

- The [overview scrollbar](docs/configuration/editing-ui-configuration.md#overview-scrollbar)
  keeps change marks across `:file %` and ignores writes to a copy. Opening
  a dangling symlink no longer marks the whole buffer as added.
- Drafts named before the UI attaches follow the same rules as drafts
  named later. Startup snapshots respect both ScrollView size limits
  even when the bar starts hidden.

## 2026-12-17 — Show draft additions as soon as the file has a name

### Fixed

- Outside Git, the [overview scrollbar](docs/configuration/editing-ui-configuration.md#overview-scrollbar)
  shows `+` before the first save when `:file` gives an unnamed draft a
  missing path. This works before or after typing. Renaming an existing
  buffer still clears the old comparison.

## 2026-12-17 — Keep replacement swaps recoverable during cleanup

### Fixed

- `:SwapClean` and `:SwapDelete` protect a new editor's recovery file even
  when it takes the approved name at the point of deletion. Unsupported
  filesystems keep the swap. See [interrupted cleanup](docs/workflows/swap-files.md#if-cleanup-was-interrupted)
  if a hidden cleanup folder remains.

## 2026-12-17 — Preserve draft bytes after a failed picker reload

### Fixed

- [Alt-r in either buffer picker](docs/configuration/search-session-configuration.md#context-help-and-buffer-actions)
  restores the draft's write options when a read fails. Newer edits from
  read hooks stay modified. Files changed during confirmation are skipped.
  Reloading marked rows keeps the query, marks and highlighted row.

## 2026-12-17 — Use Scoper's native Windows clangd lookup

### Changed

- [Scoper 12cdf57](https://github.com/abhi-k9/scoper-lua/pull/17) resolves
  Mason's current native clangd at launch. The config no longer inserts
  package directories into the server PATH lookup. Existing installations
  can run `:Lazy restore scoper-lua` and restart. Offline users can install
  a [matching seed](docs/workflows/offline-install.md#keeping-a-seed-current).

## 2026-12-17 — Protect unsaved work, session suppression and offline startup

### Fixed

- The buffer picker keeps the modified flag after a failed write, including
  when a post-write hook edits the buffer and throws.
- Session suppression follows POSIX symlinks before resolving `..`, including
  rules that end in `/**`.
- The offline kit detects pipes and dollar expressions such as `$-` that
  can break startup. Verification now checks the installation path too.

## 2026-12-17 — Follow Windows tool changes at each clangd launch

### Fixed

- [Scoper](docs/scoper/scoper-integration-notes.md) sees the current PATH
  and Mason receipt even after another editor upgrades or removes clangd.
  A bare `clangd` with custom flags uses the same trusted lookup.

## 2026-12-17 — Check offline runtime paths before extraction

### Fixed

- The [offline kit](docs/workflows/offline-install.md) rejects build and
  installation paths that Neovim can split or expand, including commas
  and bracket patterns. The check runs before staging or replacing files.

## 2026-12-17 — Keep the last editor in each workspace tab

### Fixed

- [Session restore](docs/workflows/state-files.md#sessions) keeps the
  selected file after a window close, even with floating scrollbars.
  Removing a sidebar for the save no longer drops its tab or merges groups.
- The directory argument from `nvim .` no longer appears as a phantom file
  in buffer navigation or keeps an otherwise empty session alive.

## 2026-12-17 — Find Mason's native clangd on Windows

### Fixed

- [Scoper](docs/scoper/scoper-integration-notes.md) can use Mason's native
  clangd even when its only launcher on PATH is a batch file. The server
  follows Mason's installation receipt across upgrades. The editor's PATH,
  explicit server settings and workspace executable checks stay intact.

## 2026-12-17 — Resume editing after a directory launch

### Fixed

- [`nvim .`](docs/workflows/state-files.md#sessions) opens one browser and
  leaves the restored file in the editing window. A delayed directory
  takeover no longer replaces files picked from Neo-tree or Telescope.
- Quitting the editing window before the sidebar remembers the file you
  left. Older directory-only layouts can recover files still in the tab.

## 2026-12-17 — Update Diffview+ to b30808e

### Fixed

- Newly saved [Git reviews](docs/workflows/state-files.md#sessions) restore
  without an extra tab when the editing tab already shows the reviewed file.
  Closing a review now preserves the default `scrollopt=ver,jump`.
  [Custom values can still change](docs/development/diffview-notes.md#scrolling-after-a-review).
- `<leader>gw` uses Diffview+'s configured Git executable and reports a
  missing executable or failed discovery through the native command.

### Changed

- In a [modify/delete conflict](docs/workflows/git-review.md#replace-the-whole-result),
  choosing the deleted side asks before removing the working file and
  staging the deletion. The default is **No**. Unsaved edits block deletion.

## 2026-12-17 — Recover interrupted offline kit operations

### Fixed

- [Recover an interrupted install, update or rollback](docs/workflows/offline-install.md#recover-after-an-interruption)
  from the transfer folder with `kit.py recover`. The installer records
  each phase and refuses to overwrite conflicting originals.
- The launcher protects open editors against replacement. Verification
  detects damaged program files even when plugin directories still exist.
  Current kits can update and roll back to first-release installations.

## 2026-12-17 — Install a separate Neovim profile offline

### Changed

- Build a [Core, C++ or Full kit](docs/workflows/offline-install.md) on a
  matching Windows, Linux or macOS machine. Transfer the config, dependencies
  and optional Neovim runtime together. Verify, update, roll back or remove
  the installation with Python or PowerShell.
- Offline mode suppresses automatic downloads while keeping installed tools
  active and missing dependencies visible. Existing manual seeds still work.

### Fixed

- Offline installs redirect standard Mason launchers for CodeLLDB, debugpy,
  LuaLS and the Bash debugger to the destination computer.

## 2026-12-17 — Apply the recent plugin fixes together

### Fixed

- [Upgrading an existing profile](docs/workflows/install-update-uninstall.md#update-an-installed-git-checkout)
  keeps the pulled lockfile intact while installing missing plugins. Run
  `:Lazy restore` once and restart to pick up all the new pins.
- [Alt-x in the buffer pickers](docs/configuration/search-session-configuration.md#context-help-and-buffer-actions)
  keeps a saved buffer open if a later write changes it. Renaming a buffer
  during window replacement also prevents its deletion.
- Open [Trouble panels](docs/configuration/config-reference.md#todo-markers)
  refresh when a TODO search opens a new quickfix or location list.
  Delayed searches preserve newer compiler results and focus.
- The recent Plenary and UFO updates keep Telescope previews on the
  intended file through symlinks and preserve manual folds on large files.
  DAP UI rejects stale breakpoint edits. Toggleterm reuses a surviving
  terminal split when the original window now contains an editor.

## 2026-12-17 — Follow visual columns in quickfix and location lists

### Fixed

- [Trouble](https://github.com/abhi-k9/trouble.nvim/pull/5) now jumps to the
  same character as `:cc` and `:ll` when a tool reports a screen column after a
  tab or a wide character. Previews use the target buffer's current text.

## 2026-12-17 — Document the selected Lua function

### Fixed

- Updated [Neogen to `ad05bc5`](https://github.com/abhi-k9/neogen/pull/8).
  [Generate a comment](docs/configuration/editing-ui-configuration.md#comments-and-snippets)
  with `<leader>cd` on a Lua binding to document its own parameters and
  return paths. Bare exits and nested callbacks no longer add return tags.
  Run `:Lazy restore neogen` and restart Neovim to use the new pin.

## 2026-12-17 — Preserve registers in remote Flash operations

### Fixed

- [Flash](https://github.com/abhi-k9/flash.nvim/pull/11) now preserves
  counts and register choices when replaying an operator in another split.
  With `clipboard=unnamedplus`, a [remote yank](docs/configuration/config-reference.md#jump-labels-and-editing-keys)
  updates register `0` as well as the clipboard.
- [Remote Tree-sitter yanks](https://github.com/abhi-k9/flash.nvim/pull/12)
  finish in the target split even when the scrollbar refreshes the selection.
  Run `:Lazy restore flash.nvim` and restart Neovim to use the new pin.

## 2026-12-16 — Keep buffer replacements in the right tab

### Fixed

- [Closing a shared buffer](docs/configuration/editing-ui-configuration.md#closing-a-file-shared-by-several-tabs)
  now returns each split to a file or draft in its own tab. Closing the last
  eligible file in several tabs gives each tab its own empty buffer.

## 2026-12-16 — Keep saved breakpoints separate after a buffer rename

### Fixed

- Updated [persistent-breakpoints.nvim to `c44398f`](https://github.com/abhi-k9/persistent-breakpoints.nvim/pull/7).
  Renaming a buffer over an unopened file preserves both breakpoint lists.
  See [breakpoint recovery](docs/workflows/breakpoint-persistence.md#lifecycle-and-debugger-contract)
  for how to resolve a conflicting name.

## 2026-12-16 — Save or discard edits from the buffer pickers

### Changed

- In [both buffer pickers](docs/configuration/search-session-configuration.md#context-help-and-buffer-actions),
  Alt-s saves, Alt-x saves and closes, and Alt-r discards edits by reloading
  the file. Alt-a and Alt-u mark and unmark matching rows. F1 lists the keys.
- Confirm one buffer at a time or choose **All remaining**. Cancel backs out
  before anything changes. Ctrl-d and Alt-d still skip modified buffers.

## 2026-12-16 — Show edits outside Git in the overview scrollbar

### Changed

- The [overview](docs/configuration/editing-ui-configuration.md#overview-scrollbar)
  shows standalone changes since the last read or save. Git files keep
  their Gitsigns comparison. A blue `*` marks the latest edit in either case.
  Use `:ScrollViewToggle latestchange` for the star or `<leader>wb` for the bar.

## 2026-12-16 — Protect saved breakpoints across project changes

### Fixed

- Updated [persistent-breakpoints.nvim to `5930ea0`](https://github.com/abhi-k9/persistent-breakpoints.nvim/pull/6).
  After a failed workspace switch, F9 and `<leader>dX` leave the previous
  project's breakpoints intact. Use `:ConfigHelp breakpoints` to inspect,
  export and recover the retained snapshot.
- Prompted commands and mappings cancel if the target changes during input.
  Run `:Lazy restore persistent-breakpoints.nvim` and restart Neovim.

## 2026-12-16 — Protect sessions with percent escapes in their names

### Fixed

- [AutoSession #2](https://github.com/abhi-k9/auto-session/pull/2) fixes
  session lookup in the pinned revision `fab45b5`. Deleting or restoring a missing
  `one%20two` or `one/20two` now leaves `one two` and its Git review intact.
  Run `:Lazy restore auto-session` and restart Neovim to load the fix.
- Follow [session recovery](docs/workflows/state-files.md#sessions) for
  older layouts where a percent sign or Windows dash has multiple meanings.

## 2026-12-16 — See changes across the active file

### Changed

- Added the [overview scrollbar](docs/configuration/editing-ui-configuration.md#overview-scrollbar)
  with Git hunks, errors, warnings and search matches. Press `Space w b`
  to toggle it. Set `ui.scrollbar = false` to start hidden.
- Added `:ConfigHelp scrollbar` and pinned `dstein64/nvim-scrollview`.
  Restore the new plugin before using this version offline.

## 2026-12-16 — Open the exact file from TODO search

### Fixed

- Updated [todo-comments.nvim to `4e6b322`](https://github.com/abhi-k9/todo-comments.nvim/pull/7).
  Quickfix, location lists, Trouble and Telescope now open the right file
  when a POSIX filename contains a newline or a sequence like `:12:34:`.
  Run `:Lazy restore todo-comments.nvim` and restart Neovim to use the fix.

## 2026-12-16 — Check terminal directories before sending commands

### Fixed

- [Toggleterm #10](https://github.com/abhi-k9/toggleterm.nvim/pull/10)
  rejects missing path components before `..` and follows symlinks to
  their actual parents. Quoted literal names and the invoking window's
  working directory now survive command parsing and background launches.
- A rejected `:TermExec` leaves the job and focus intact. The host tests
  verify command destinations and the directory inherited by LazyGit.

## 2026-12-16 — Keep Trouble results on the original file

### Fixed

- Updated [Trouble to `4cfcacc`](https://github.com/abhi-k9/trouble.nvim/pull/2).
  A directory named `$PROJECT` keeps its literal name in TODO results,
  diagnostics and quickfix. Reopening a match after wiping its buffer
  targets the same file.
- Telescope results follow a symlink before stepping through `..`. Scratch
  previews treat brackets in filenames literally and reuse unsaved text.

## 2026-12-16 — Keep debugger values and navigation on the exact source

### Fixed

- Updated [virtual text](https://github.com/abhi-k9/nvim-dap-virtual-text/pull/8)
  and [DAP UI](https://github.com/abhi-k9/nvim-dap-ui/pull/3). A stop in
  `sample[1].lua` no longer annotates or highlights `sample1.lua`. Frame
  navigation preserves edited buffers and honors adapter source references.
- The config suite and portable smoke now check real Lua extmarks and the
  contents of an edited source reopened through a file URI.

## 2026-12-16 — Show Trouble diagnostics for unnamed buffers

### Fixed

- `<leader>xX` now shows diagnostics for the current draft even before it
  has a filename. Refreshing from the panel keeps other drafts separate.
- Trouble uses Neovim 0.13’s URI helpers for references and file reads.
  The host tests follow `gr` to an unsaved UTF-16 location in a file whose
  name includes Unicode, spaces, `%` and `#`.

## 2026-12-16 — Let the statusline follow mode changes while typing

### Fixed

- Updated [which-key to `467c7a1`](https://github.com/abhi-k9/which-key.nvim/pull/10).
  When you pause after `v` or `d`, later `ModeChanged` handlers can refresh
  the statusline before the next key. Interrupting an operator with Ctrl-C
  leaves the next motion free to move the cursor.

## 2026-12-16 — Remember debugger scope choices across steps

### Fixed

- Update [nvim-dap-ui](https://github.com/abhi-k9/nvim-dap-ui/pull/2) so
  expanding Registers once keeps it open across steps and panel toggles.
  Each debugger session gets its own choices. Expensive scopes start closed
  on the next launch. Run `:Lazy restore nvim-dap-ui` and restart Neovim
  to load the pinned fix.

## 2026-12-16 — Limit memory growth during explorer redraws

### Fixed

- Keep generated Neo-tree highlights out of undo history when the file
  tree refreshes repeatedly. Undo and redo in ordinary files are unchanged.

## 2026-12-16 — Check the swap path in WorkspaceInfo

### Fixed

- If an open swap file disappears, `:WorkspaceInfo` now warns that the
  path is unavailable. Save a copy before closing the buffer.

## 2026-12-16 — Track editor performance and resource growth

### Fixed

- Keep timed profiles free of automatic Mason registry refreshes and
  isolate project data between samples. Verify restored file contents
  instead of accepting a delayed explorer draw.

### Changed

- The portable runner records complete samples with `--json-out` and can
  measure another checkout with the same plugin lock. Compare reports
  with `scripts/performance.py`. Stress checks trace callback owners,
  diagnostic buffers, handles, jobs and memory through idle cleanup.
- Enable **performance** in the manual CI workflow to collect five
  cold/warm pairs on Linux, Windows and macOS. Reports are retained for
  30 days. Timings remain advisory.

## 2026-12-16 — Inspect formatting and workspace state

### Changed

- Use `:FormatInfo` to check save eligibility, pauses, formatter order,
  executable availability, LSP fallback and independent whitespace cleanup.
  `:ConfigHelp formatting` explains the preview and its limits.
- `:WorkspaceInfo` now includes formatting, language server capabilities,
  Tree-sitter highlighting, clangd startup and swap status. Both reports
  refresh from the original window. The workspace command leaves custom
  project and launch resolvers for the action that needs them.

## 2026-12-16 — Review a local diagnostic summary before sharing

### Changed

- `:DiagnosticShare` writes a separate summary of editor state, tool availability
  and diagnostic counts. It omits messages, paths, logs and launch settings.
  Review the file before sending it. Nothing is uploaded.
- `:DiagnosticDump` and `:DiagnosticDump!` keep their full troubleshooting
  output, debugger redaction choices and size limits.

### Docs

- Open `:ConfigHelp diagnostics` to [choose a report and review what it reveals](docs/workflows/troubleshooting.md#share-diagnostics).

## 2026-12-16 — Development tool health

### Fixed

- `:checkhealth config` now lists missing Mason requirements, including
  `lua-language-server`, and distinguishes external commands, broken receipts,
  wrong pins, disabled tools, pending jobs and unavailable registry data.
- Opening the health report no longer starts the deferred LSP bridge or
  triggers its registry refresh.

### Changed

- Run up to four executable probes concurrently, share identical probes
  within one report and close active jobs on interruption.

### Docs

- Added [package status and repair instructions](docs/configuration/tooling-configuration.md#reading-the-mason-health-report),
  offline requirements and native test coverage.

## 2026-12-16 — Identify active shortcuts and navigate local guides

### Fixed

- The keymap picker and `:ConfigHelp keymaps` identify active and shadowed
  bindings for each mode. The picker rechecks the source and binding after
  closing. Stale, shadowed and other-buffer entries cannot run.
- After `:help options` and `:only`, `q` returns to an editing buffer or a
  fresh buffer. Modified panels and existing local handlers are preserved.

### Changed

- Use `:ConfigHelp search [words]` to browse guide titles and headings.
  Open `recovery`, `swap` or `troubleshooting` directly. Follow local links
  with `gf`, restore views with Ctrl-o and Ctrl-i, or choose topics with `b`.
  Read-only reports recenter and adjust their hints when the editor resizes.

## 2026-12-16 — Inspect local and project settings

### Changed

- Run `:ConfigValidate` to find misspelled settings, invalid values, conflicting
  tool pins and a `local.json` hidden by `local.lua`. The checks are advisory.
- Use `:ConfigInfo` with an optional section or dotted key to see defaults,
  matching projects, precedence and when a setting takes effect. Both commands
  work before plugin installation and leave callbacks unevaluated.

## 2026-12-16 — Standalone UFO folding

### Changed

- Update `abhi-k9/nvim-ufo` to `0619729` and remove `promise-async` from
  the default install. Run `:Lazy restore nvim-ufo` and restart before
  [cleaning up the old dependency](docs/workflows/install-update-uninstall.md#update-an-installed-git-checkout).
  Existing fold settings and shortcuts still work.

## 2026-12-16 — Choose swap recovery for large files

### Changed

- Large files still skip swap by default. The first unprotected edit warns
  once per read. Use `:BigFileSwap` for the current buffer or choose
  `big_file.recovery = "on_edit"` or `"always"` in personal settings.
- Enabling recovery keeps large-file optimizations active. A late swap
  conflict leaves the draft in memory and warns before you take over.

### Docs

- Added [recovery and retry instructions](docs/workflows/swap-files.md#editing-large-files)
  and a [crash test and paired benchmark](docs/development/testing.md#check-large-file-recovery).

## 2026-12-16 — Follow symlinks before resolving parent directories

### Fixed

- On POSIX, project settings, Scoper, Find, Grep and debugger launches now
  follow the filesystem when a path contains `..`. For example, if `repoAlias`
  points to `other/build`, then `repoAlias/../src` selects `other/src`.
- Refuse replacement when the root cannot be resolved or the directory
  Grug-far would use differs from the selected window's root. Keep ordinary
  symlink names, new launch filenames and session suppression globs intact.

## 2026-12-15 — Use Diffview+ native BASE actions and literal worktree paths

### Changed

- `<leader>cb` takes BASE for the current conflict and `<leader>cB` for all
  conflicts. Both leave the result unchanged if a target lacks ancestor
  markers. Use Git's `diff3` or `zdiff3` style to include them.
- Worktree selection and staged, file and merge-base comparisons preserve
  literal names like `tree [ab]`. The shortcuts still refuse paths that
  expand environment variables or contain literal backslashes on POSIX.

### Docs

- Removed the advice to wait for history entries before closing. Diffview+
  cancels the pending Git log when the view closes.

## 2026-12-15 — Update Diffview+ to 0b02a40

### Changed

- Diffview+ preserves literal worktree roots when opening and restoring
  overview selections. Closing file history cancels pending log streams.
  The configured worktree shortcuts keep their existing path checks.
- Run `:Lazy restore diffview-plus.nvim` and restart Neovim after pulling.

## 2026-12-14 — Update Diffview+ to a64565c

### Changed

- Pin Diffview+ to `a64565c`. Its BASE actions now refuse conflicts with
  missing ancestor markers, and ribbon highlights stay on the intended
  gutter line. The configured `<leader>cb` and `<leader>cB` still show help.
- After pulling, run `:Lazy restore diffview-plus.nvim` and restart Neovim.

## 2026-12-13 — Independent tooling, explorer recovery and native CI

### Fixed

- Restore each in-place Neo-tree view in its own split after a cancelled or
  failed save. Leave replacement buffers and newly focused drafts visible.
- Release the Scoper filter when disabled, including hooks captured by
  subsequent customizations. A full refresh consumes any pending redraw.
- Validate offline seeds against local Mason aliases and receipts without
  starting the LSP bridge. Fail the check if the registry cannot be read.

### Changed

- Keep both package lists in `lua/plugins/mason.lua`. LSP configuration and
  Conform can load independently. Existing settings and shortcuts still work.
- Check shared action pins across workflows, use one Neovim setup action
  on every OS and resolve native fixture sources from the plugin inventory.

### Docs

- Corrected the Python probe guidance and updated the developer ownership
  table, setup and offline guides, plugin reference and workflow cheatsheets.

## 2026-12-13 — Session recovery, plugin boundaries and CI

### Fixed

- Stop replaying Bufferline pins and order after Scope fails. A session
  change during pin restoration also stops the old order from applying.
  Breakpoints refresh independently.
- Skip reopening debugger panels when DAP UI replaces its layouts during a
  save. The same layout number can refer to a different panel after a resize.
- Keep Mason installation independent of Tree-sitter options. Health and
  offline checks still inspect all declared requirements.

### Changed

- Use Scoper's public snapshots for search roots, workspace reports,
  diagnostics and Neo-tree. Reuse one Lazy inventory per health check.
- Share the plugin inventory across documentation and dependency checks.
  CI can reuse locked checkouts across mapping and option edits.

## 2026-12-13 — Large-file redraw

### Fixed

- Stop highlighting started by runtime filetype plugins before the first
  visible redraw of a large file. Hidden reads and later filetype changes
  keep the deferred cleanup.

## 2026-12-13 — Portable benchmarks

### Changed

- Run `python3 scripts/portable-smoke.py --bench 10` for alternating cold
  and warm measurements in isolated editors. The report includes attached
  startup, editing and UI workloads, resources and Mason no-op checks.

## 2026-12-13 — Read-only dependency reports

### Changed

- `make check-dependencies` checks the shipped declarations and lock offline.
  A weekly and manually triggered GitHub report highlights branch drift and
  divergent forks. Only local integrity failures block CI.

## 2026-12-13 — Python health reporting

### Fixed

- `:checkhealth config` identifies a failed custom interpreter probe even
  when Mason can use Python on PATH.

## 2026-12-13 — Mason installation readiness

### Changed

- Current tools skip the Python prerequisite process. Pending installs and
  updates check prerequisites after Mason resolves the requested version.
  Run `:Lazy restore mason-tool-installer.nvim` and restart for this change.

## 2026-12-13 — Flash repeats, search labels and snippet defaults

### Fixed

- [Flash](https://github.com/abhi-k9/flash.nvim/pull/10) repeats a confirmed
  local edit such as `ds:<Enter>` with `.` at a new cursor. Search labels
  refresh when an animated scroll finishes after pasted input. Run
  `:Lazy restore flash.nvim` and restart to pick up both fixes.
- Blink can expand Python's `ase` assertion with the optional message selected
  as one removable argument. The fallback runs only when the native parser
  rejects a simple nested default. Custom expanders keep control.

### Changed

- Use Lazy's public plugin list for optional integrations. Isolate inherited
  option resolution and offline installation checks in `config.plugin_spec`.
  Seed verification reports an error if the plugin list is unavailable.

## 2026-12-13 — TODO searches, Markdown and native feature checks

### Fixed

- The [maintained TODO fork](https://github.com/abhi-k9/todo-comments.nvim)
  keeps timestamped comments in search results and skips Lua strings on
  comment jumps. Save local plugin edits, run `:Lazy restore todo-comments.nvim`
  and restart. Rebuild offline seeds after the upgrade.
- Markdown respects the configured large-file threshold on open and
  reread. A manual buffer disable survives a size change.

### Changed

- Use `:TodoLocList current_buffer_only=true` to search unsaved text.
  Direct TODO list commands can load the provider before the first file.
  `:ConfigHelp todo-comments.nvim.txt` opens the fork's help.
- Remove the TODO plugin's direct Plenary dependency. Other consumers keep
  Plenary. Help uses Lazy's public plugin list and offline checks reuse the
  tool declarations used by startup and health.

### Docs

- Record the [native feature comparisons](docs/development/testing.md#native-feature-comparisons)
  and add coverage for first-use snippets, counted context jumps, Flash
  motions, Markdown and TODO lists.

## 2026-12-13 — Protect declared servers during Mason cleanup

### Fixed

- Switch to the maintained Mason Tool Installer. Preview removals with
  `:MasonToolsClean --dry-run`. Cleanup protects configured language servers
  and stops on unresolved package names.
- Keep unpinned Python tools eligible for updates when the registry cache
  still shows the installed release. Restore the plugin with
  `:Lazy restore mason-tool-installer.nvim` and restart Neovim.

## 2026-12-13 — Generate annotations for the selected declaration

### Fixed

- Use the maintained Neogen fork for `<leader>cd` and `:Neogen`. Lua local
  values and assigned functions get distinct annotations. Python docstrings
  exclude raises and yields from nested functions. Run `:Lazy restore neogen`
  and restart to switch existing installations.

## 2026-12-13 — Restore folds in every session split

### Fixed

- Restore the saved file view even in a split Neovim creates without
  `BufWinEnter`. Each split keeps its own cursor, scroll position and
  subsequent changes to open and closed folds.

### Changed

- Update UFO to request folds on the next editor turn after window setup,
  removing the fixed startup delay.

## 2026-12-13 — Buffer actions and optional panels

### Fixed

- A queued buffer action can no longer take focus from a newer menu or
  split a window that has switched buffers.
- Atone's centered preview borrows `q` only while displayed and leaves
  custom mappings intact.
- A pending LSP detach for a virtual buffer no longer disconnects a later
  attachment to a regular file in the same buffer.
- When Trouble is disabled, `gr` uses native LSP references and `<leader>xt`
  sends TODO markers to quickfix.

### Changed

- `[q` and `]q` navigate quickfix without loading Trouble. An open Trouble
  list in the current tab still takes precedence. Rendering a statusline
  for a buffer with the Trouble filetype also leaves the plugin unloaded.

## 2026-12-13 — AutoSession ownership and empty exits

### Fixed

- Apply session suppression before both automatic writes and empty cleanup.
  An empty exit can still remove the editor's own unchanged layout, but
  leaves another directory's session and newer saves intact.
- Reject replaced restore targets and legacy migrations that would adopt
  unrelated commands or Diffview metadata. Report a failed review update
  even when the layout was already published.

### Changed

- Upgrade AutoSession to `eb95fa8`. The fork now handles window traversal
  while the config identifies the individual review and panel windows to
  keep. See [session recovery](docs/workflows/state-files.md#sessions).

## 2026-12-13 — Fold updates and previews

### Fixed

- Keep closed folds intact when a hover-only language client attaches.
  UFO now cancels obsolete automatic folding requests and rechecks the
  provider after filetype changes or late parser installation.
- Close a preview when its source changes so tracing cannot use stale text.

## 2026-12-13 — TODO marker discovery

### Docs

- Clarified that `]t` / `[t` and project searches can find markers in
  strings, even when only comments are highlighted.

## 2026-12-13 — Undo preview dismissal

### Fixed

- In Atone's centered diff (`gd`), `q` returns to the tree without starting a
  macro or applying the selected edit. Press `q` again to close the tree.
  The fallback leaves ordinary file buffers and existing mappings alone.

## 2026-12-13 — Conditional and indentation selections

### Fixed

- Opening a file no longer replaces Tree-sitter's `ai` / `ii` conditional
  objects. Use `aI` / `iI` (capital I) for indentation with / without border
  lines. Counts still select outer blocks, including `y2iI` for the parent.

## 2026-12-13 — Compact statusline

### Changed

- Below 80 editor columns, Lualine hides secondary details to make room
  for the filename and unsaved-change flag. Split widths alone do not
  trigger the compact layout.
- On a crowded full bar, Git details now share the filename section and
  clip first. Neovim handles long paths without splitting UTF-8 characters.

## 2026-12-13 — AutoSession owns persistence and restart coordination

### Changed

- Updated `abhi-k9/auto-session` to `38ae867`. Run `:Lazy restore auto-session`
  and restart. Roll back the config and pin together.
- Retired the host writer, method overrides and restart wait. The fork
  publishes each file separately, locks changes across editors and reports
  a failed save if a newer layout takes ownership. The config uses one
  completion hook for Neo-tree and debugger recovery.
- On `ZR`, an incoming draft or a five-second timeout skips automatic
  restore and disables autosave. See [recovery steps](docs/workflows/state-files.md#sessions).

### Fixed

- Report a failed Diffview+ review write even after the layout was saved.
  Leave existing review staging files untouched.

## 2026-12-13 — Folding shortcuts and previews

### Docs

- Clarified that `zr` opens all folds by default and honors configured
  fold kinds. Documented `]f` and `[f` for nested previews and Tab for focus.
  Folding providers and shortcut behavior are unchanged.

## 2026-12-13 — AutoSession maintenance update

### Changed

- Updated `abhi-k9/auto-session` to `6335bae`. Run `:Lazy restore auto-session`
  and restart. The fork now handles picker filtering, separator normalization
  and native session validation. The host continues to publish sessions
  and extra commands under its cross-editor lock.

### Fixed

- Named deletion clears manual naming mode, including with autosave off.
  Saves and deletes use absolute paths before running callbacks.
- Deletion protects in-place rewrites and orphaned extra commands. Picker
  copies refuse a destination with a leftover Diffview review.
- Extra-command collectors receive the logical session name. A leading
  environment variable in a suppression pattern resolves before the config
  anchors relative paths.

## 2026-12-13 — Consolidated Telescope shortcuts

### Changed

- Consolidated the finder shortcuts under `<leader>f`. The former uppercase
  prefix is free. Use `<leader>fvf`, `<leader>fvg` and `<leader>fvw` for
  filename-first searches and `<leader>fD` for current-buffer diagnostics.
  `search.alternate` accepts the same settings as the legacy `search.fzf`.
- In `<leader>fb` and `<leader>fB`, Ctrl-x opens a split. Ctrl-d or Alt-d
  closes marked buffers and skips unsaved edits.
- Removed fzf-lua and its external executable requirement. The optional
  compiled Telescope sorter stays. Neovim handles numbered selection menus
  unless you install your own provider. See the [migration guide](docs/configuration/search-session-configuration.md#moving-from-fzf-lua)
  for grep globs, selector changes and cleanup.

## 2026-12-13 — Session migration and recovery

### Changed

- Switched to `abhi-k9/auto-session` at `f7bb6a3`. Run
  `:Lazy restore auto-session` and restart. Telescope now uses the fork's
  deletion result directly, including when resuming a search. The host
  retains its guarded writer for concurrent saves and shutdown events.

### Fixed

- A failed pre-save hook now cancels the save and restores temporarily
  closed panels. Failed extra-command collection keeps the old commands.
- A delayed deletion leaves companions created or replaced by another
  editor during a pre-delete hook alone.
- `ZR` waits for the previous editor's exit save before restoring tabs and
  Git reviews.

## 2026-12-13 — Native editing and window labels

### Changed

- Neovim handles comments and snippet expansion. Blink still offers
  friendly-snippets and Neogen uses the same Tab and Shift-Tab jumps.
  Users with LuaSnip-specific overrides can follow the
  [migration notes](docs/configuration/editing-ui-configuration.md#comments-and-snippets).
- Each file split shows the filename and modified flag in a native window
  bar. Set `ui.winbar = false` to reclaim the row. LSP progress appears
  beside the server name in Lualine.
- Removed nvim-ts-context-commentstring, LuaSnip, Incline and Fidget.
  The 48 remaining plugin revisions are unchanged.

## 2026-12-13 — Project switches and offline release checks

### Fixed

- Neo-tree now observes a global project switch before filtering or showing
  the root marker. Promoting a tab directory with `:cd` could otherwise
  reuse the previous project's Scoper decisions until the next idle event.
- With Git installed, the offline seed builder detects staged and unstaged
  plugin edits and rejects missing checkouts inside a parent repository.
  Back up local changes before restoring the locked plugins.

### Changed

- Diffview+ stays on `dlyongemallo/diffview-plus.nvim` at `fc4438a` during
  `:Lazy update`. The lockfile and all plugin revisions are unchanged.
- Native checks verify Telescope's filtered results and focus on cancel,
  then exercise the configured Bufferline diagnostic cache across Scope
  restores. The redraw probe counts both diagnostic reads and count calls.

## 2026-12-13 — Scoper project switches and four plugin updates

### Fixed

- Scoper follows a tab directory promoted to global cwd even when Neovim
  omits `DirChanged`. Use `:ScoperReload` to resolve a custom root again.
  A forced reload that switches projects protects recovered edits on that call.

### Changed

- [Scoper 692d24e](https://github.com/abhi-k9/scoper-lua/commit/692d24e6bfc03ec92cab57ca43df8bd18e4361b5)
  speeds up picker filtering, shares equivalent database jobs and keeps
  delayed clangd launches tied to their originating project.
- [Bufferline 16982e7](https://github.com/abhi-k9/bufferline.nvim/commit/16982e7fc06dbc7dc35550e88122ddf2e8420319)
  reduces redraw work and refreshes diagnostic counts after session loads.
- [Scope c8e2d33](https://github.com/abhi-k9/scope.nvim/commit/c8e2d3325f85c7ff05b1b390fe9d493fa7f9ae1a)
  protects edits during interrupted restores and avoids unnecessary buffer events.
- [Toggleterm 94fb02f](https://github.com/abhi-k9/toggleterm.nvim/commit/94fb02fbc848a02c35f9c0dca0348b3436076223)
  preserves output on immediate restart failures and cleans up terminal jobs at exit.

## 2026-12-13 — Explorer caching, project checks and session recovery

### Fixed

- Neo-tree now reuses Scoper decisions after moving to a new subtree even
  when the 8,192-entry cache is full. A scope change during filtering
  discards the stale result.
- Session saves stage extra commands privately and verify the winning
  layout before replacing its companion. A failed write leaves the previous
  commands intact. Layout and companion still have separate publication steps.

### Changed

- `:WorkspaceInfo` flags different configured and active Scoper project
  directories. The directory guide covers `:tcd` followed by a global
  switch to the same path.
- Manual probes cover two live clangd clients in separate Git worktrees,
  explorer cache turnover and Bufferline redraws with up to 1,000 buffers.

## 2026-12-13 — Delayed merge choices and literal worktree paths

### Fixed

- A late `o`, `t` or `b` after `<leader>cs` checks the original pane and
  buffer before replacing the result. Without which-key a prompt waits
  for a choice or Esc. Closing the review restores existing local bindings
  for the three whole-file shortcuts.
- Git review shortcuts refuse filenames containing line breaks or a
  literal POSIX backslash that Diffview could interpret as a separator.

### Changed

- The worktree overview marks each ambiguous path **BLOCKED**. The
  activation guard also works while the status column is loading.

## 2026-12-13 — Git review shortcut safety

### Fixed

- Pausing after `<leader>cs` in a merge pane opens whole-file choices without
  swapping parameters. Esc cancels. The same file keeps its editing shortcut
  in a normal tab.
- The worktree overview blocks ambiguous paths on Enter, `o`, `l` and
  double-click. This prevents a literal name like `tree [ab]` from opening
  the sibling `tree a` through the configured shortcuts. Review shortcuts
  also refuse paths containing an expandable `$NAME` component.
- Invalid file history requests leave Diffview unloaded. First-use Visual
  history passes the selected lines to Git.

### Docs

- The Git review guide, keymap search and printable sheets distinguish
  individual conflicts, all conflicts and whole-file replacement. BASE
  replacement requires the four-pane layout.

## 2026-12-13 — Session companions and debugger recovery

### Fixed

- Saving an ordinary layout or deleting a session retires its Diffview+
  review without loading the plugin. Delayed hooks and an older editor
  exiting can no longer replace a newer editor's saved review.
- Command and picker deletion keep the extra commands, optional ShaDa
  and review when the main script cannot be removed. Deletion stops if
  another editor replaces the script during a pre-delete hook. An explicit
  name can no longer delete another layout's extra commands.
- A failed save restores visible debugger layouts to their original tabs
  and returns focus without ending the debug session or opening hidden
  panels. Shutdown skips panel recovery.

### Docs

- Documented session lock recovery, companion ownership and the pinned
  plugin checks for failed writes and concurrent editors.

## 2026-12-13 — Session restore and compact menus

### Fixed

- Saved Git reviews load Diffview+ when the first virtual pane appears.
  Diff panes with a window bar no longer get a duplicate floating label.
- Short fzf selection menus leave room for a single choice, including
  the only running shell. Guide and workspace footers retain the close
  shortcut on narrow screens.
- Session filetype recovery now scans the buffer list once per restore.
  A 1,000-buffer fixture visited 1,000 entries instead of 1,000,000.
- Explorer tests send simulated scope changes only to the explorer,
  preventing unrelated clangd callbacks from running against a test double.

### Docs

- Updated the plugin cheatsheet and upgrade checks. Documented the
  Diffview+ companion file and the extra tab possible for shared files.

## 2026-12-13 — Project terminal picker and reliable shell management

### Fixed

- Numbered commands work on first use in a one-line buffer, including
  quoted background commands. A wiped LazyGit buffer no longer leaves a
  stale handle behind. A late callback cannot close a replacement job.

### Changed

- Updated Toggleterm to `8f8229c52bc2b7c4c3b68e2209f2081cc77b0713`.
  The fork now supplies the lazy command definitions. LazyGit uses direct
  arguments and has a name in the helper list.
- Use `<leader>tp` for project shells and `<leader>tm` to manage terminals.
  `<leader>ts` still lists regular terminals across projects. `:TermHide`
  preserves jobs and `:TermManage!` includes helpers.
- The native smoke check now exercises cold command dispatch and repeated
  focus and hide operations with a live shell.

### Docs

- Updated the terminal guide, keymap search, printable shortcuts, workflows
  and native test instructions.

## 2026-12-13 — Git review and conflict safety

### Changed

- Review staged changes with `<leader>gi`, compare a file with a revision
  using `<leader>gf` and review HEAD from a merge base with `<leader>gm`.
  Revision lookups are asynchronous and ignore stale replies.
- `<leader>gt` toggles the review panel, freeing the buffer prefix.
  Narrow displays use a bottom panel. History omits the remote reachability
  scan for subject colours, and large revision panes limit highlighting.
- Git review tabs use their worktree directory. Per-project LazyGit handles
  follow that worktree. The default remains one process per session.

### Fixed

- Review close keys respect unsaved index edits and return to the original
  split when possible. Git file history handles literal bracketed paths.
- `<leader>cb` and `<leader>cB` explain BASE inspection to prevent accidental
  deletion when markers lack a common ancestor. The overview warns about
  worktree names that can expand to another path.

### Docs

- Open `:ConfigHelp git` for [Git reviews and conflict resolution](docs/workflows/git-review.md).
  Native plugin help and printable shortcuts cover review actions.

## 2026-12-13 — Scoper workspace and build selection

### Changed

- Pin Scoper to [bd2e37b](https://github.com/abhi-k9/scoper-lua/commit/bd2e37b0039be6a7054f8122bf188c0c214379ad) in the spec, lock and test bootstrap.
- Open the Scoper panel with `<leader>wp` or click the active scope in the
  statusline. WorkspaceInfo reports decisive rules, worker progress and
  recovery hints. Neo-tree reuses file decisions until the scope changes.
- Verify filtered rows and client reuse across native clangd build switches.

## 2026-12-13 — Buffer navigation, focus and redraw costs

### Changed

- Updated both Bufferline pins to `05ec8c18828c56ef385cf8e491a5087678c85df8`.
  The renderer measures entries before building visible click regions.
  Native diagnostics check availability once per buffer and source.
- Press `<leader>bs` or click a hidden count to select by name, including
  clipped entries. Letter picks use visible targets. Only the diagnostic
  badge takes the severity color. The icon-free profile uses plain arrows.

### Fixed

- Picker results and left-clicks open files in an editor window while
  preserving a focused Neo-tree or floating preview. Menu pinning uses
  the target ID directly. A new menu cancels an older queued action.
- Close-unpinned reads the live scope before a pending redraw. It retains
  the fast batch path for the standard policy and respects custom handlers.

### Docs

- Updated the keymap index, help, printable guides and UI configuration notes.

## 2026-12-13 — Tab overview and Scope session integration

### Changed

- Use `<leader>bo` in tab-local mode to visit, move or share a file across
  tabs. Press `?` for help. The printable guide and shortcut index include it.
- Pin Scope to `3a7eeb5`. The session adapter now uses Scope's public API
  for filtered capture, literal restoration and membership repair. Existing
  session files remain readable. The host retains the file and draft policy,
  suppression rules and Bufferline restore order.

### Fixed

- Loading a hidden file in the background no longer gives it a second owner.
  Closing its only tab or interrupting a restore keeps modified files and
  unnamed drafts reachable. Session files still contain filenames only.

## 2026-12-12 — Editing safeguards and keymap discovery

### Fixed

- Conform leaves Ctrl-v blocks intact and suggests a character or line
  selection. Invalid trim callbacks warn and allow the write to finish.
  Range writes and appends create missing parent directories.
- Detaching Git or LSP support restores earlier buffer shortcuts and respects
  later remaps. LSP feature toggles and highlights follow capability changes
  across attached buffers.

### Changed

- Set `editing.format_on_save = true` to opt in. The default stays off.
  `:FormatToggle` and `:FormatToggle!` report buffer and global pauses.
  Existing custom Conform save handlers retain control.
- The default 13-server configuration used 8 executable probes and one
  server policy read per pass in a Linux check, down from 43 and 27.
- Which-key uses shorter popup labels. Search and help preserve full actions,
  including the command-line Tab and Shift-Tab mappings.

### Docs

- `:ConfigHelp` completes documented plugin tags and loads their providers
  on demand. The troubleshooting guide shows how to inspect active mappings.
  Documentation checks now compare punctuation suffixes on leader shortcuts.

## 2026-12-12 — Safer recovery and faster Scoper explorer filtering

### Fixed

- Swap inventory, explicit deletion and image opening follow POSIX symlinks
  before traversing a parent directory. Deletion shows the recorded source file.
- Invalid automatic session flags disable the affected action. Malformed
  directory lists keep the default suppression rules.
- Fold cleanup respects literal backslashes on POSIX and rechecks views
  moved aside during a concurrent save.
- Neo-tree discards a scope capture invalidated during provider callbacks.

### Changed

- Explorer filtering skips redundant path normalization for clear descendants.
  Workspace reports read search settings once per refresh.

### Docs

- Added release download and checksum instructions, a repeatable Scoper
  benchmark and a manual workflow for packaging a verified draft.

## 2026-12-12 — Session recovery, search and test coverage

### Fixed

- Restoring a file cut short within the native session header keeps the current layout.
- Invalid search flags use backend defaults. Optional history metadata failures
  leave ordinary Telescope grep usable and start a fresh search on resume.
- Toggling Neo-tree scope filtering or markers retries a failed Scoper snapshot.
- An expired reminder writer can no longer replace its successor's timestamp.

### Changed

- Search reads project overrides once per picker request. The explorer
  copies retained rows without a general table merge.
- Test runners check cached plugins for tracked edits. CI provides the
  tools for picker, formatting and image checks and reports pending cases.

## 2026-12-12 — Plugin refresh and editor integrations

### Changed

- Updated 22 locked plugins, including Bufferline, Plenary and Scoper. Run
  `:Lazy restore` and restart Neovim after pulling. Rebuild offline seeds
  against the new lockfile if you distribute them.
- `:WorkspaceInfo` explains why the active scope admits or excludes the source
  file. Use `:ScoperExplain <path>` for another path.
- `:TermNext`, `:TermPrev` and `:TermNew` load Toggleterm on demand.
  Breakpoint recovery commands also work before opening the first file.

### Fixed

- Conditional breakpoints and logpoints respect Run to Cursor and cancel
  cleanly on Escape or a change of target during a prompt.
- Session restore keeps shared files reachable in every tab displaying them
  and skips redundant checks on retained buffers.
- Numbered terminal commands accept IDs above the current line count on
  first use. Delayed diagnostic popups skip buffers left after a jump.
- The buffer menu fits short screens and keeps the end of long filenames
  visible, including the extension.

### Docs

- Updated the keymap index, cheatsheets and workflow guides with breakpoint
  recovery, terminal commands, scope rules and picker shortcuts.

## 2026-12-12 — Manual session saves and settings safeguards

### Fixed

- `:AutoSession save` and `<leader>wS` use the same staged writer as autosave.
  Saves preserve argument lists and recheck the destination before replacement.
- Restore rejects truncated generated scripts before closing windows.
  Conflicting session and companion names such as `Layout` and `Layoutx`
  are detected on save and restore.
- Malformed trim settings no longer interrupt writes. Diagnostic dump limits
  preserve UTF-8 character boundaries in sections and log tails.

### Changed

- Session validation reads only the script edges. Swap scans share traversal
  and skip account lookups for absolute paths. Test dependency checks run
  up to four local Git processes at a time.

### Docs

- Documented session conflict recovery, invalid settings, whitespace handling
  in diff windows, deferred fold restoration and test coverage.

## 2026-12-12 — Session recovery, search and diagnostics

### Fixed

- Session saves replace the previous layout only after the new script is
  complete. Restoring an empty file leaves the current windows intact.
  A nested restore takes precedence during tab membership recovery.
- Swap cleanup and health checks preserve literal environment-like names
  in stored paths. Overlapping debugger launches discard stale selections.
- Diagnostic dumps bound shared and cyclic debugger values and individual
  sections. Large messages keep their newest text.
- The host test runner refuses cached plugin revisions that differ from
  the source lockfile. Portable smoke runs verify their restored dependencies.

### Changed

- Telescope gets each visibility and symlink option once. Direct file searches
  and fzf retain their own complete argument lists.
- In `:ConfigHelp` guides, `gf` follows local Markdown links and headings.
  Keymap search and help read a generated index including standalone shortcuts.

### Docs

- Added recovery and maintenance instructions, pinned Scoper guide links
  to the installed revision and added checks for guide drift.

## 2026-12-12 — Scoper installation

### Changed

- Lazy installs [scoper-lua](https://github.com/abhi-k9/scoper-lua) at the
  locked revision. Existing commands, mappings, saved scopes and build selections
  carry over. The default database worker still uses headless Neovim.
- Run `:Lazy restore` and restart after updating. Rebuild offline seeds to
  include the plugin. [Update instructions](docs/workflows/install-update-uninstall.md#update-an-installed-git-checkout)
- The host test runner now lives in `tests/run.lua`. `make test-scoper` runs
  the standalone suite from the same locked revision.

## 2026-12-11 — Neovim 0.13

### Changed

- The config and bundled Scoper now require Neovim 0.13.0. CI tests this release.
  Yank highlighting, window resizing, LSP document URIs, buffer-local mappings
  and autocommands use the 0.13 APIs.
- Diffview+ now honors the configured diff algorithm, line matching, whitespace
  flags and split orientation on 0.13. [Diffview+ fix](https://github.com/dlyongemallo/diffview-plus.nvim/commit/5426b98a855c8dd3e983a06ac035d5dc79be938d)
- Snacks 2.32.0 uses the new URI API. Gitsigns uses the current Tree-sitter
  capture API for hunk inspection.
- In Normal mode, `Q` now toggles a native multicursor. In Visual mode it places
  a cursor on each selected line. Use `@a` to replay a macro recorded in
  register `a`. See `:help multicursor`.
- New logs and diagnostic dumps live in the `logs` subdirectory of Neovim's
  state directory. Earlier logs remain in their original location. [State files](docs/workflows/state-files.md#logs)
- Windows users upgrading from 0.12 may be asked to trust project files again.
  [Project trust](docs/configuration/customization.md#project-context-and-trust)

## 2026-12-10 — Buffer menu, report windows and root lookups

### Fixed

- Buffer-menu copy actions use the current filename after a rename. An
  unnamed buffer explains why there is no path to copy.
- Short reports grow to fit wrapped text, including wide characters, up to
  the reader's usual height limit. [In-editor guides and reports](docs/getting-started/context-help.md#read-a-guide-or-inspect-the-workspace)

### Changed

- Search and debugger commands using the default root now read only the
  active window's working directory. Custom root functions still receive the
  global working directory, filename and buffer number.

## 2026-11-29 — November 16–29 configuration changes

This covers 146 commits on `main` across 184 files. The comparison includes
the direct commits and merged pull requests. [Full commit and file history](https://github.com/abhi-k9/nvim-config/compare/ffd07f1...61a5be7)

### Changed

- **Scope and build selection.** Neo-tree can mark excluded files and directories
  or hide them. Both options default off. Project configuration reloads use one
  resolved root, detect concurrent edits and preserve unsaved local scope
  changes. Scoper completes paths from that root even under `:lcd`. [Explorer settings](docs/configuration/search-session-configuration.md#optional-scoper-markers-in-neo-tree) · [Project configuration](docs/scoper/scoper-project-config.md)
- **clangd.** Scoper bounds database discovery, reuses file checks within each
  lookup and detects changes to the selected build. Prepared database copies
  are isolated from later source changes. Deferred startup, shutdown polling
  and retries handle slow exits and obsolete filter results. [Build selection and reload behavior](docs/scoper/scoper-integration-notes.md)
- **Finding and editing.** Telescope can search prior edit locations in the
  current file or across loaded files. The picker keeps each file's history
  numbers and byte columns. Shell commands regain native Tab completion.
  Large-file highlighting and fold restoration respect filetype changes and
  individual splits. [Change history](docs/configuration/search-session-configuration.md#search-edit-locations-without-git) · [Editing and appearance](docs/configuration/editing-ui-configuration.md)
- **Sessions and buffers.** Restoring another project preserves modified buffers.
  Visible files missing from saved tab groups regain membership in the tabs
  displaying them. A directory launch reopens the explorer after session
  restoration. Bufferline shows a compact active label at narrow widths and
  reapplies saved order and pins after hidden buffers are recreated. [Sessions](docs/configuration/search-session-configuration.md#sessions-and-global-buffers)
- **Debugger, terminal and LSP.** Launch selection uses the invoking window's
  directory. Late debugger callbacks no longer reopen panels for a finished
  session. LazyGit uses a separate terminal from numbered shells. LSP cleanup
  releases buffer highlights on final detach and discards obsolete formatting
  replies. [Debugging and terminals](docs/configuration/debug-terminal-configuration.md) · [Tooling](docs/configuration/tooling-configuration.md)
- **Plugins and startup.** Snacks supplies smooth scrolling. The host plugins
  and test suite share the Plenary fork, and standalone Scoper tests check out
  the same revision. Folding, which-key, terminal and debugger integrations
  gained or advanced fork pins. Cold Lazy bootstrap checks out the locked
  manager. [Plugin updates and fork contracts](docs/workflows/install-update-uninstall.md#forks-and-compatibility-checks)
- **Installation and recovery.** Seed writers serialize publication. Install
  verifies and extracts the same open archive, honors overwrite policy during
  promotion and reports incomplete rollback. Native Windows and macOS fixtures
  exercise ZIP update and rollback, seed restoration, a Mason tool and compiled
  parsers. Swap cleanup, log rotation and diagnostic reports also gained file
  and ownership checks. [Offline installation](docs/workflows/offline-install.md) · [CI coverage](docs/development/ci-troubleshooting.md)
- **Local settings.** A data-only `local.json` can supply machine preferences.
  An existing `local.lua` takes precedence. Project Lua discovery requires an
  explicit `exrc` opt-in. [Templates and precedence](docs/configuration/customization.md)

### Fixed

- This review corrected five additional cases. A broken personal settings
  symlink reports its path. Session suppression reads the invoking window's
  directory. A renamed history target leaves the picker open. `:ImageOpen` preserves
  a literal backslash after a leading tilde in a Unix filename. Offline seed
  installation requires an explicit override when it cannot verify the
  configuration's plugin lockfile.

## 2026-11-09 — Adopt the Bufferline maintenance-fork integration

### Changed

- Pin `abhi-k9/bufferline.nvim` in the spec and lockfile.
- Use public `is_pinned(bufnr)` inside the existing checked close boundary.
  Safe deletion, visibility filtering and keymaps remain in the config.
- Replace the local diagnostic getter adapter with the fork's exact-count cache
  option, preserving the existing cache setting and indicator format.
- Reapply saved pins after scope restoration/reconciliation so hidden buffers
  created after SessionLoadPost receive their saved membership.

### Docs

- Record the exact pin, adapter removal, legacy-session caveat, validation and
  publication/adoption/rollback sequence in the Bufferline migration document.

## 2026-11-08 — Guard Bufferline compatibility boundaries

### Fixed

- Isolate private pin inspection behind a checked boundary. Close-unpinned now
  refuses unknown pin state or tabpage-mode IDs and ignores stale rendered
  buffers hidden by tab scoping. Shared safe deletion still protects edits.
- Treat an unavailable diagnostic-cache getter as an optional optimization
  failure: warn once and let Bufferline configure its native behavior.
- Add focused compatibility regressions without introducing a runtime dependency
  or changing the configured tabline plugin, keys or session ownership.

## 2026-11-08 — Use the DAP UI fork and retire the local controls adapter

### Changed

- Source DAP UI from `abhi-k9/nvim-dap-ui` on `master`, locking the reviewed
  revision `a53a500ed3bb0c7974966c6478edb1a82af0fb19`. It fixes control-handler
  accumulation, repeated-setup listener ownership and floating-window callbacks.
- Remove the temporary controls module, its setup hook, opt-out setting and
  adapter-specific tests. Keep the independent layout-width guard and the manual
  native lifecycle regression, now checking the plugin's own control group.
- Document migration with `:Lazy restore nvim-dap-ui`, explicit fork updates and
  eventual return to upstream. No fork source changes are included in this repo.

## 2026-11-07 — Bound DAP toolbar callbacks with a removable local adapter

*(Reverted in 2026-11-08: superseded by the DAP UI fork's native lifecycle fix;
the native regression check is retained.)*

### Fixed

- Replace only the DAP UI control lifecycle in memory, preserving upstream
  button rendering/actions and the independent fixed-column layout guard.
  Keep one handler set across reopens and rebind after buffer replacement;
  discard deferred work after teardown and preserve later user overrides.
- Skip missing/incompatible plugin APIs or already active native controls.
  Add `debug.controls_lifecycle_fix = false` as a startup opt-out, document
  the upstream defect and removal procedure, and leave plugin sources untouched.
- Cover lifecycle ownership and opt-out with focused regressions. Strengthen
  the existing manual native check to require stable control-handler counts,
  visible buttons and successful buffer recreation, without expanding push CI.

## 2026-11-07 — Add opt-in native smoke and short lifecycle checks

### Changed

- Add a disposable-config runner with a real embedded UI, locked plugin
  preparation, optional 25-cycle stress checks and external process deadlines.
  Exercise picker/explorer workflows, scope session restoration, Bufferline
  diagnostic counts and debugger sidebar widths without installing language tools.
- Check window/buffer and config-owned callback stability; report total callback
  and heap deltas separately. Record observed upstream DAP control callback growth
  as follow-up evidence rather than claiming an absence of dependency leaks.
- Add manual Windows/macOS jobs with separate concurrency, dedicated plugin caches,
  a 45-second check limit and a six-minute job limit. Manual dispatch skips the
  ordinary regression suites; push/PR runs skip these new jobs. Document local
  execution and the test-only MessagePack transport.

## 2026-11-07 — Keep breakpoint lists usable without Trouble

### Fixed

- Let `<leader>dx` fall back to native quickfix when Trouble is missing or its
  command fails. Reuse nvim-dap's exported list, retain failure details and
  report empty breakpoint lists without opening a new pane.
- Cover missing, failing and available Trouble plus empty lists using real DAP
  breakpoints and native quickfix windows. Document navigation and close keys.

## 2026-11-07 — Cancel formatter requests invalidated during dispatch

### Fixed

- Cancel a request whose ID arrives after a synchronous `LspRequest` hook has
  renamed the buffer or started a replacement format. Previously its reply was
  discarded, but the server missed the cancellation and could waste work.
- Preserve the replacement request and existing synchronous-response handling.
  Reproduce both cases through Neovim's native client request method and
  document the LSP-only formatter's cancellation and stale-edit behavior.

## 2026-11-07 — Keep diagnostic snapshots usable around optional-plugin failures

### Fixed

- Inspect only loaded DAP and Lazy modules. A diagnostic dump no longer
  activates an unused debugger while reporting that it has no active session.
- Capture debugger/plugin-inventory inspection failures within their sections
  and continue writing the rest of the report, including the bounded log tails.
  Add activation/failure regressions and document this inspection behavior.

## 2026-11-07 — Keep queued buffer-menu actions in their original context

### Fixed

- Capture the source window/tab after closing an earlier menu. Revalidate the
  target buffer and source before deferred actions and after window-entry hooks.
  Stale selections now report cancellation instead of raising E86 or opening a
  split in another tab; action failures retain an actionable warning.
- Preserve the existing file-pane selection for sidebar invocations. Cover
  deleted targets and tab switches, and explain how to retry from the intended tab.

## 2026-11-07 — Discard obsolete explorer startup callbacks

### Fixed

- Bind a deferred directory open to its source buffer, window and tab. Preserve
  the captured directory across cwd changes, but cancel after a tab switch,
  replaced/renamed buffer, moved/closed window or disabled automatic opening.
- Report optional explorer failures without an uncaught scheduled callback.
  Add tab-switch and buffer-replacement regressions and document explicit reopening.

## 2026-11-07 — Restore tab buffer groups through a local literal-path bridge

### Fixed

- Replace the config's calls to scope.nvim's filename-concatenating session
  loader with a local bridge using `bufadd()`. Restore hidden names literally,
  validate the entire saved group structure before changing visibility and
  reject results if buffer-creation hooks change the session or tabs.
- Retain the existing JSON shape, restore groups by visual tab order, coalesce
  duplicate names and reset process-local tab handles. Missing scope.nvim skips
  group restoration and clears stale group metadata on the next save.

### Changed

- Capture current listed buffers without unlist/relist events; index existing
  names once during restore. Stop the autosave eligibility scan at the required
  file count and skip it when that criterion is disabled.

### Docs

- Document compatibility, recovery and the local ownership boundary, with pinned
  upstream and Neovim API references. Add literal filename, invalid metadata,
  nested-tab and missing-plugin regressions plus a plugin-free fixture reused by
  the existing native Windows CI job. No dependency or plugin-source changes.

## 2026-11-07 — Keep debugger session cleanup safe under nested close hooks

### Fixed

- Recheck window and buffer validity while removing transient debugger panels
  from a saved layout. A `WinClosed` hook can synchronously close a later panel
  in the snapshot; cleanup now continues instead of raising an invalid-window
  error. Reproduce that sequence with real windows and document the behavior.

## 2026-11-07 — Leave virtual save paths to their providers

### Fixed

- Skip automatic parent-directory creation for URI schemes containing `+`, `-`
  or `.`, such as `git+ssh://` and `provider-name://`. Previously those writes
  attempted to create local directories named after the virtual path.
- Preserve local write destinations and Windows drive paths. Add regressions
  and explain filesystem versus virtual writes in the editing guide.

## 2026-11-07 — Recover safely from non-object Scoper state

### Fixed

- Treat JSON arrays as corrupt state roots instead of mixing numeric keys into
  the project object and failing later saves. Reuse the existing backup and
  save-blocking recovery path. Empty objects remain valid and receive defaults.
- Verify empty/nonempty array backups, subsequent mutation/save/reload and empty
  object handling. Document the object-root contract and failed-backup behavior.

## 2026-11-07 — Report Scoper automatic database-discovery overflow

### Fixed

- Return an explicit-path recommendation when automatic discovery exceeds its
  256-candidate budget, matching the existing 4,096-entry scan limit instead of
  throwing a configuration assertion. Keep explicit candidate-list validation.
- Verify the exact 256-candidate boundary and explicit-path selection in a
  workspace with excess build directories. Document both limits and the bypass.

## 2026-11-07 — Check Ruff's platform-specific extraction prerequisites

### Fixed

- Require ZIP extraction through PowerShell for Ruff on Windows instead of tar;
  retain tar for Linux/macOS and ShellCheck's different Windows asset. Verify
  both platform branches and document the Mason registry source contracts.

## 2026-11-07 — Validate Python aliases and bound health version probes

### Fixed

- Accept working Store-installed Python for Mason instead of rejecting every
  interpreter in the Windows alias directory. Keep bounded venv/ensurepip probes
  and cached results; uninstalled shortcuts fail without opening the Store.
- Resolve debugger PATH interpreters, skip unusable Windows aliases with a
  cached bounded version probe, and try the other canonical name. Preserve
  explicit/activated/project interpreters and explain how to fix a missing one.
- Bound each health version command to 1.5 seconds, accept stderr version output,
  and continue reporting after timeouts or spawn failures. Follow Windows case
  rules when explaining an unusable Store alias.

### Docs

- Document interpreter precedence, probe bounds/cache behavior and the
  distinction between working aliases and uninstalled shortcuts. Corroborate
  that behavior with Microsoft's Python FAQ and add targeted regressions.

## 2026-11-06 — Harden window context, literal paths and preview preparation

### Fixed

- Open configured launch files without Ex expansion of `%`, `#` or other literal
  filename characters. Accept valid relative POSIX image names containing a colon,
  while rejecting ambiguous Windows drive-relative names with a useful message.
- Resolve source-window cwd explicitly: Neovim's `nvim_win_call` can change window
  context while plain `getcwd()` still reads the process directory. Correct the
  shared root resolver, inactive/cross-tab workspace reports and DAP selection
  guards. Return to the source window before checking relative adapter commands
  and launching; recheck context after window-entry autocommands.
- Start the image preparation deadline before terminal detection and snapshot
  I/O. Handle stalled stages, rejected copy submissions and exceptions in deferred
  callbacks. Give each request its own job/timer/snapshot lifecycle so cancelled
  operations clean up without interfering with a newer preview.

### Docs

- Explain the source-window directory contract, literal launch paths and shared
  image deadline. Correct the image guide's lockfile restore claim: Lazy follows
  the file on disk rather than recovering Git's version. Clarify fork versus
  protected-branch publishing and add image commands to the plugin cheatsheet.
- Add targeted regressions and a plugin-free cross-tab window-context fixture,
  also exercised by the existing native Windows CI job. Keep physical-terminal
  image verification limits documented in the image guide.

## 2026-11-06 — Document publishing deliberate plugin updates

### Docs

- Add commands to review, test and commit only `lazy-lock.json`, then publish
  the new shared pins. Include the branch/CI route for limited machines and
  separate recovery recipes for local edits blocking a pull and an existing
  merge/rebase conflict. Link the workflow from the README's version policy.

## 2026-11-06 — Add optional local-image previews

### Changed

- Add `:ImageOpen [path]` with an opt-in, on-demand Snacks image renderer and a
  system-viewer fallback; `:ImageOpen!` explicitly requests the system viewer.
  Keep document/file interception, remote downloads, maths/diagrams and the other
  Snacks UI features disabled. Pin only the new dependency; explicit updates
  retain the existing Lazy workflow.
- Preserve source buffers and literal filenames. Decode private temporary
  snapshots to avoid stale path-based image caches, clean them on close/failure,
  cancel superseded requests, bound conversion time and discard stale callbacks.
  Add scoped `q` / Esc / `e` hints and useful missing-tool/API/opener messages.
- Use native platform openers with literal argv, including shell-free Windows
  file opening, and distinguish ImageMagick from Windows' disk `convert.exe`.
  Expose opt-in state and dependencies in `:checkhealth config` without loading
  the renderer or issuing startup warnings for the default disabled feature.
- Cover fallback, cancellation, filenames, cache freshness, decoding failure and
  actual graphics-protocol output with fixtures. Reuse native Windows CI for the
  plugin-free image command/path check; no extra workflow runs or jobs.

### Docs

- Add [image preview setup and platform limits](docs/configuration/image-previews.md), available
  through `:ConfigHelp images`, and link it from the daily-use/customization/help
  guides and README. Document dependency installation and remaining physical
  terminal/file-association verification.

## 2026-11-05 — Make workspace, guide and debug workflows easier to discover

### Changed

- Add `<leader>h` / `:ConfigHelp [topic]` to read maintained guides inside Neovim,
  with completion, topic selection, search and scoped close keys. References
  skip FileType provisioning and remain usable without optional plugins.
- Add `<leader>wi` / `:WorkspaceInfo` to compare cwd scopes, visible tree roots,
  Scoper/build state, attached LSP roots and debugging context. Refresh retains
  the original source window; missing status APIs and resolver errors are isolated.
- Show program/cwd and adapter command presence in the local launch chooser.
  Add `:DapLaunch`, `:DapLaunchInfo` and `:DapEditLaunch`, with `<leader>da` and
  `<leader>dI` shortcuts. Preserve native configuration values, dynamic launch
  evaluation, existing-session Continue, Run Last and Restart. Cancel stale
  discovery/selection, handle unavailable integrations and never auto-launch on
  selector failure. No plugin source, dependency or lockfile changes.
- Use close-buffer labels consistently and name discard-changes actions. Add
  recovery commands to common buffer, formatter and launch failures. Buffer
  menus and native debugger value previews show scoped `q` / Esc close hints;
  Esc also closes Atone help without restoring an undo node.

### Docs

- Update the quick start, context-help/directory/debugger/migration guides,
  README and cheatsheets with new workflows, close/delete/quit terminology,
  inspection limits and missing-plugin recovery.

## 2026-11-05 — Extend native help to undo, diff and scope workflows

### Changed

- Add F1 to Atone's native tree/diff help while preserving `?` / `g?`.
- Reuse Diffview's existing help callbacks for F1 in every native help context,
  including merge layouts, file/history/options panels and worktree overview.
  Each context retains its own mappings; no default table is mutated.
- Add close hints and named mappings to Scoper's read-only report. Give native
  multi-selection actions readable labels, mark/confirm hints and Telescope
  help aliases, including standalone Scoper searches without host configuration.

### Docs

- Add a [context-help guide](docs/getting-started/context-help.md) covering the other feature
  families: LSP/Git, completion, debugger panes/REPL, terminals/lazygit,
  alignment, jump labels, folds, quickfix, selectors and tool inspection.
- Link it from the README, quick start, debugger guide and cheatsheets. Distinguish
  native help from local mapping lists and external-program input; document that
  Neo-tree's help can execute actions, with Esc as its cancel key.

## 2026-11-05 — Expose live context help and safe buffer actions

### Changed

- Add native F1 help to Telescope, Neo-tree and Trouble, plus Normal-mode `g?`
  aliases. Retain native help keys and fzf-lua's existing F1. Normal-mode F1
  elsewhere shares the which-key local-mapping reference, falling back to
  Neovim help for empty contexts or missing which-key.
- Advertise picker help and buffer mark/close keys in result titles. Give custom
  actions readable live descriptions without a separate help renderer/manual.
  Literal prompt input and terminal input retain their existing bindings.
- Share safe Ctrl-d/Alt-d closing and mark actions across both buffer-picker
  modes and the all-tabs Scope picker, preserving its native cross-tab opening.
  Keep skipped, unlisted buffers from other tabs visible after a close attempt.

### Docs

- Document help entry points, mode/terminal limits, multi-buffer closing and
  native reference behavior in the quick start, migration guide and cheatsheets.

## 2026-11-05 — Toggle Neo-tree buffers and filesystem views

### Changed

- Make repeated `<leader>be` switch the visible tree between buffers and files.
  Derive state from Neo-tree instead of keeping a second toggle flag; preserve
  native roots/position and avoid automatic reveal changing the remembered root.
- Catch unavailable modules and source-switch errors without adding cwd, Scoper
  or project-root coupling. Verify actual source/root behavior and focused
  regressions for windows, tabs, closed trees and dependency failure.

## 2026-11-05 — Cache Bufferline diagnostic counts locally

### Changed

- Cache native diagnostic counts per buffer/namespace in a local adapter;
  refresh changed buffers instead of scanning the workspace on every redraw.
  Poll enabled state per group so toggles remain live without diagnostic events.
- Preserve native insert/replace update policy and severity indicators; delegate
  other providers and restore only the owned getter during disposal. Keep the
  original Bufferline source and lockfile unchanged. Disable the adapter with
  `ui.bufferline_diagnostic_cache = false` in `local.lua`.
- In a 20-buffer Linux fixture, 10,000-diagnostic aggregation fell from about
  12.86 ms to 0.006 ms per warmed redraw; 100 unchanged renders made zero native
  diagnostic reads instead of 100. Record methods and limits in the
  [responsiveness review](https://github.com/abhi-k9/nvim-config/blob/f29b83e101b6a13e0d050bdf7e7a8fb4c3c9eb84/docs/performance-review-2026-11-04.md#follow-up-local-bufferline-cache--2026-11-05).

## 2026-11-04 — Stage CI Neovim installs on the destination filesystem

### Fixed

- Set Linux setup's temporary directory to the resolved home directory for the
  pinned Neovim action. A runner with `/tmp` on another filesystem failed its
  extraction-to-installation rename with `EXDEV`, before executing tests.
- Keep the override scoped to Neovim setup and retain the immutable action pin.
  Document the source-confirmed cause and the separate Windows fixture correction
  in [CI troubleshooting](https://github.com/abhi-k9/nvim-config/blob/f29b83e101b6a13e0d050bdf7e7a8fb4c3c9eb84/docs/ci-troubleshooting.md#installer-filesystem-mismatch--2026-11-04).

## 2026-11-04 — Normalize the database-resolution test fixture on Windows

### Fixed

- Normalize the new test fixture's temporary root before constructing expected
  paths and clangd arguments. Native Windows CI exposed comparisons between raw
  backslash/uppercase-drive temp paths and Scoper's normalized paths; production
  path handling remains unchanged.

## 2026-11-04 — Record the responsiveness review

### Docs

- Record measured settings, Scoper and fold-restoration improvements, callback
  checks, upstream sources and platform limits in the
  [responsiveness review](https://github.com/abhi-k9/nvim-config/blob/f29b83e101b6a13e0d050bdf7e7a8fb4c3c9eb84/docs/performance-review-2026-11-04.md).
- Explain why forcing asynchronous Neo-tree scans was deferred after a stale
  navigation race, and retain bufferline diagnostic aggregation and restart
  polling as measured follow-up opportunities.

## 2026-11-04 — Reject obsolete synchronous filter output

### Fixed

- Compare a cold synchronous filter's captured project/scope/build context with
  the context after filtering. Retry once when it changed; if it keeps changing,
  return no obsolete filtered directory. Previously an external resolver change
  could pair old output with the new selection in status. Reuse the post-work
  resolution so stable preparation keeps the same discovery count.
- Verify successful build switches and bounded repeated changes with real
  filtered output, alongside the existing failed-preparation fallback case.

## 2026-11-04 — Share Scoper discovery within an operation

### Changed

- Resolve a database once per status read or warm command preparation, passing
  the selection explicitly instead of keeping mutable selection scratch state.
  Independent operations still discover external changes and invoke resolvers;
  cold filtering retains its later resolution and asynchronous obsolete-result
  checks remain intact.
- On a Linux fixture with 4,000 immediate entries, status discovery fell from two
  scans to one (about 4.1–4.8 ms to 1.9 ms); selected command preparation fell from
  three to one (about 6.2 ms to 2.0 ms). Add regressions for new/removed databases,
  resolver changes, warm reuse and cold fallback selection changes.

## 2026-11-04 — Skip source checks when no saved fold view exists

### Changed

- Return after a missing saved view instead of also checking the source file on
  buffer entry and the first idle reassertion. Existing saved views retain their
  subsecond freshness checks and cursor-preserving restoration.
- A 100-entry event probe eliminated 200 source-file stat calls while keeping
  all 200 saved-view checks, avoiding extra I/O on first visits and network paths.

## 2026-11-04 — Avoid path work for machine-only settings

### Changed

- Skip working-directory resolution on settings reads when no trusted project
  overlays are registered. Later registration and directory changes still take
  effect immediately; no settings or directory cache is introduced.
- A Neovim 0.12.6 Linux microbenchmark of 100,000 scalar reads fell from about
  439 ms to 38 ms, eliminating 200,000 cwd lookups. This isolates getter overhead,
  not total startup or interactive latency; ordinary startup has far fewer reads.

## 2026-11-04 — Explain directory switching and diagnostics panel controls

### Docs

- Document `:cd`, `:tcd`, `:lcd` and Neo-tree's tab-local root navigation, with
  the effects on Scoper, searches, language servers, debugging, terminals and
  sessions. Add quick-start instructions and migration-guide cross-references.
- Explain Trouble toggle/close/jump controls, focused-window `:q` behavior and
  the diagnostics statusline label in the guides and cheatsheets.
- Clarify full selected database behavior with scope filtering off, independently
  of disabling clangd integration or waiting for a usable project index.

## 2026-11-04 — Improve Telescope typing and prompt rendering

### Fixed

- Replace the growing-history `smart` path formatter with width-based truncation.
  Result redraws no longer compare each label with previously displayed paths;
  complete matching/opening paths and native fuzzy sorting are preserved.
- Disable smear-cursor overlays in Telescope prompt buffers, keeping the native
  input caret and ordinary editor animation. Prompt text is not trimmed or altered.

### Docs

- Explain picker rendering costs, the native caret, complete-path access and the
  existing fzf/Scoper alternatives for very large file lists.

## 2026-10-28 — Add workflow and Visual Studio migration guides

### Docs

- Add a short workflow guide covering a first session, navigation, editing,
  replacement, builds/tests, debugging, Git, layouts/sessions and optional Scoper.
- Add a detailed Visual Studio migration and feature reference with its own
  quick start, C++/MSBuild/CMake setup, debugger recipes, project/context model,
  feature boundaries and troubleshooting.
- Link both guides from the README and existing workflow/Visual Studio
  cheatsheets. Keep platform installation and advanced settings in their
  existing maintained guides.

## 2026-10-28 — Audit documentation, examples and source comments

### Fixed

- Refresh externally saved Scoper state before capturing the first search or
  replacement query. Newly saved roots/restrictions now apply immediately;
  two failing-before/passing-after regressions cover the boundary.
- Correct the annotated clangd example's `FullyQualifiedNamespaces` value to an
  empty list instead of a scalar that could be treated as a namespace name.

### Docs

- Reconcile all tracked documentation and comment surfaces with current code and
  locked dependencies. Correct setup/tooling, trust, debugging, C/C++, search,
  session, clipboard, fold, state-cleanup and CI claims; expand recipes and
  explain backend boundaries, recovery costs and privacy limits.
- Explain that plugin rollback requires restoring the desired lockfile before
  `:Lazy restore`; updating plugins rewrites the on-disk lockfile.

## 2026-10-28 — Document on-demand CodeLLDB symbols for slow launches

### Docs

- Include both symbol-loading commands in the CodeLLDB project launch example
  as optional tuning for large native programs and repeated slow launches.
  Explain module-level loading, breakpoint/expression tradeoffs, compatibility
  checks and rollback in the debugger guide and cheatsheet.
- Correct earlier per-compile-unit/always-safe claims and remove broad antivirus
  exclusion advice from the active performance guidance. The generated launch
  fallback retains its existing preload-only default; project configurations
  continue to own their `initCommands`.

## 2026-10-27 — Generalize debugger width protection to fixed columns

### Changed

- Replace the Neo-tree-specific width guard with one based on `winfixwidth` and
  the native split layout. Preserve independent left/right and stacked fixed
  columns across DAP UI operations, including unwanted shrinkage. Each call uses
  current widths, with Neovim clamping requests when space is limited.
- Exclude DAP UI's own window IDs and horizontal panels sharing a flexible editor
  column, so panel resizing and ordinary editing layouts retain their behavior.
  No Neo-tree filetype/position checks or parallel compatibility path remain.

### Docs

- The [debugger guide](docs/configuration/debug-terminal-configuration.md#fixed-window-widths-during-debugging)
  explains native option opt-in/opt-out, layout behavior and narrow-screen limits.

## 2026-10-27 — Keep Neo-tree width stable across debugger sessions

### Fixed

- DAP UI could give its closing left panel's 41 columns to Neo-tree on every
  session exit, even with `winfixwidth` enabled. Preserve each existing sidebar's
  current width around DAP UI operations, including partial closes and temporary
  session-save closures. Manual widths and independent tab sidebars survive;
  constrained windows can still shrink when needed.

### Docs

- The [debugger guide](docs/configuration/debug-terminal-configuration.md#fixed-window-widths-during-debugging)
  explains the cause and how to undo previously accumulated width once.

## 2026-10-26 — Broader configuration and independent Scoper build selection

### Fixed

- Explicit leaders, `exrc=false`, debugger adapters/configurations and pause
  choices survive startup and repeated setup. Custom launch-file roots now
  affect the real DAP provider, not only a validation command.
- Tool identities, version pins and intentional opt-outs agree across automatic
  installation, health and offline completeness. Unsupported requested tools
  remain incomplete for offline seeds. Explicit compiler paths are passed through
  supported build interfaces, including literal CMake argv for paths with spaces.
- Search exclusions match directory components instead of hiding similarly named
  paths. Scoper file/glob includes use the same exact matcher in pickers and CDB
  filtering. Scope revisions invalidate stale selectors even when names repeat.
- Scoper notices selected-source regeneration independently of scope changes,
  preserves base clangd argv/environment, exposes copied status and retains local
  changes after failed saves, including a project switch within the same editor.

### Changed

- Optional, Git-ignored `local.lua` loads before core behavior and plugin setup.
  It supports machine policy, explicitly registered trusted runtime project
  overlays and ordinary Lazy overrides. No project Lua is discovered by the loader.
- Scoper separates project root, named scope, persisted build selection and
  `disabled`/`native`/`selected`/`filtered` integration modes. Legacy `lsp.clangd`
  behavior remains compatible; the bundled automatic-filtering default remains.
  New explicit modes refuse ambiguous default build discovery. Arbitrary nested
  or external database locations need no hard-coded build-folder changes.
- Scoper state uses schema version 1, read-only snapshots and structured
  persistence outcomes. Unsupported schemas cannot be overwritten. `setup()`
  starts from defaults; `patch()` explicitly layers configuration. Use
  `:ScoperReload` for saved state, and `:ScoperReload!` only to discard local edits.
- Optional asynchronous prepare-before-first-clangd attachment has a bounded
  timeout; the default immediate startup/fallback policy remains available.
- Tool lists, Python provider coordination, root/visibility/selector policies,
  manual sessions/global buffers, trimming/prose, retention, stock themes,
  ASCII indicators and reduced motion can be selected without editing defaults.
- **Migration:** Windows terminals inherit `vim.o.shell`; set
  `terminal.shell="legacy"` for the previous automatic PowerShell preference.
  Compiler execution trust is explicit through `scoper.lsp.query_drivers`;
  inferred path-prefix and hard-coded MSYS whitelists are removed. Existing
  explicit clangd arguments are retained. Review trusted compiler paths if
  system-header discovery requires `--query-driver`.

### Docs

- [Customization](docs/configuration/customization.md) explains load order, replacement rules,
  trust, context, migration and feature-specific guides. Those guides describe
  defaults, supported backend boundaries, inspection and targeted regressions.
- Scoper's README now reflects file/glob matching, configuration lifecycle,
  recovery commands and independent database/clangd policies.

## 2026-10-20 — Scoper and config robustness (remaining NV/S2 findings)

### Fixed

- scoper: a `compile_commands.json` that isn't a compilation database
  (not a list, an entry without `file`/`directory`, without `command` or
  `arguments`) is now reported, and the previous filtered output stays in
  place. Before, it could be filtered to an empty database (S2-010).
- scoper: the filtered compile_commands cache is used only while the
  output still has the size the filter wrote. A truncated or edited cache
  is filtered again (S2-004).
- scoper: a filter result that lands after `:cd` switched to another
  project is dropped, and the reload is replayed for the new project
  (S2-009).
- scoper: the background job file's `writefile()` result is checked, not
  only whether it threw (NV-006). Two writes of one Neovim no longer share
  a temp file name (NV-005).
- scoper: a hand-edited state file can no longer bring in a scope named
  `..` or non-string include/exclude items; they are dropped on load
  (S2-007). A second corrupt state file in the same second gets its own
  backup (S2-012). A failed save says the change applies to this session
  only (S2-006).
- Big-file mode: re-reading the file (`:e!`) after it shrinks below the
  limit turns its swap file back on (S2-005).
- `:SwapClean` and the swap section of `:DiagnosticDump` skip a swap dir
  that is missing or unreadable instead of failing (S2-016).
- `:DiagnosticDump` twice in one second writes two files (S2-014).

## 2026-10-20 — Third-pass audit: swap deletion, scoper fallbacks, tar shim

Addresses S3-001 to S3-009 of the 2026-10-20 third-pass audit. S3-010
(`vim.g.no_plugin_maps` is global) stays as it is: it is intentional and
documented in `lua/plugins/treesitter.lua`.

### Fixed

- `:SwapDelete <path>` could delete any existing file after the
  confirmation, not only a swap (S3-001). An explicit path must now be a
  regular file (not a link or folder) named `*.sw?`, and Neovim must be able
  to read its swap header. An unreadable swap needs `:SwapDelete!`. Each
  file is checked again just before it is deleted, and is skipped if it has
  been replaced in the meantime. `:SwapClean` now points to `:SwapDelete!`
  for unreadable swaps.
- scoper: the plain `:find` fallback of `:ScoperFind` ignored the scope's
  excludes (S3-002). It now opens the first match the excludes don't hide,
  and says so when all matches are excluded. It also no longer changes
  `'path'` while its prompt is open (S3-006): the search path goes straight
  to `findfile()`.
- scoper: the plain `:vimgrep` fallback of `:ScoperGrep` broke patterns
  with an escaped slash such as `abc\/def` (S3-003). Only unescaped `/` are
  escaped now. The command runs through `nvim_cmd` with `bar = false`, so a
  `|` or `"` in the pattern stays part of it.
- scoper: `:ScoperReplace` turned whitespace in an exclude glob into `?`,
  which can exclude other files than intended (S3-005). It now refuses to
  open and says which exclude to rewrite.
- The Windows tar shim reused its copy of System32's `tar.exe` whenever the
  sizes matched (S3-007). Now the size and modification time must both
  match, and a link is never reused. The copy goes to a temp name first and
  is then renamed, so a failed copy can't leave a broken `tar.exe` first on
  PATH.
- Treesitter's on-demand parser install gave up on a language for the
  rest of the session after one attempt (S3-008). It now starts once the
  tree-sitter CLI appears on PATH, and retries a failed build after 5
  minutes at the earliest.

### Changed

- scoper: `:ScoperFind` on telescope now follows directory links like the
  fzf-lua backend (S3-004). `vim.g.scoper_follow_links = false` keeps both
  backends to the scope's own dirs.
- `:DiagnosticDump` redacts the DAP adapter and launch config: every
  `env` value, and the values of keys that look secret (token, password,
  auth, api key, cookie, …). The keys stay visible. `:DiagnosticDump!`
  writes them unredacted (S3-009).

### Added

- Specs:
  - `tests/behavior_spec.lua`: `:SwapDelete` with a non-swap file, a link,
    a folder, an unreadable swap, and cancel; the tar shim when the system
    tar keeps its size; DAP redaction.
  - `scoper.nvim/tests/pickers_spec.lua`: the `:find` fallback with
    excludes and an open prompt; `:vimgrep` patterns with `/`, `\/`, `|`
    and `"`; the `follow_links` switch on both backends; the
    `:ScoperReplace` refusal.

## 2026-10-20 — Offline seed: safe install, fail-closed check, tests

Addresses the installer findings of the 2026-10-18 and 2026-10-20 audits
(NV-001, NV-012, S2-001, S2-002, S2-003, S2-013, S2-015).

### Fixed

- `offline-seed.py install` could write outside the data folder. A zip seed
  was unpacked with plain `extractall`, so with `--force` an existing
  `lazy/` that was a symlink or junction got the seed written through it,
  into wherever it pointed. A dangling link also slipped past the "already
  installed" check. Now every entry, zip or tar, is checked before anything
  is written (see Changed). The seed unpacks into a new staging folder
  inside the data folder. `lazy/`, `mason/` and `site/` are then moved into
  place, and any existing ones, links included, are first moved to an
  `offline-seed-backup-*` folder. If a move fails, every move is undone.
- The completeness check (`check`, and `build` before packing) reported
  "complete" when Neovim crashed, hit an error or wrote nothing. Now it
  passes only if Neovim exits 0 and writes a `{"version":1,"missing":[…]}`
  report. `scripts/offline-seed-check.lua` reports its own errors and exits
  1. A check that can't run makes `check` exit 2 and `build` stop, unless
  you pass `--no-check`.
- `scripts/check-docs.sh` failed on files that running things leaves
  behind (`__pycache__/`, `*.pyc`, swap files, `.DS_Store`). It now skips
  them.

### Changed

- `install` checks every entry before writing anything. Each one must sit
  under `lazy/`, `mason/` or `site/`, or be the manifest. These are refused:
  absolute, `..`, drive-letter or backslash paths; duplicates (ignoring case
  on Windows and macOS); devices and zip symlinks; tar links pointing out of
  the seed (the Python links inside Mason venvs are the exception); and
  entries written through an archive link.
- It also refuses seeds over the size limits (`--max-total-mb`,
  `--max-file-mb`, `--max-entries`) or larger than the free disk space.
- `build` writes `<seed>.sha256` and prints the hash. It also re-reads the
  finished archive with the installer's rules, so it can't produce a seed
  `install` would refuse.
- `install` compares the seed with `--sha256 <hex>`, or else with the
  `.sha256` file, and stops if neither matches; `--no-verify` skips this.
- A seed built from a different `lazy-lock.json` now stops the install
  instead of warning. `--allow-lock-mismatch` overrides that.
- `--force` now only means "replace existing data", and the old data is
  moved to the backup folder, not merged. Installing a seed from another
  platform needs the new `--allow-platform-mismatch`.

### Added

- `tests/offline_seed_test.py` (30 tests, Python `unittest`, temporary
  folders only): hostile seeds, `--force` with a linked `lazy/`, rollback
  on a failed swap, the checksum, lockfile and platform gates, the size
  limits, and the check against a fake `nvim` that crashes, hangs, errors
  or writes no report. Run it with `make test-seed`; it is part of
  `make ci`. A new CI job, `test-seed`, runs it on Ubuntu, Windows and
  macOS.

### Docs

- `docs/workflows/offline-install.md`: covers the `.sha256` file and when
  to pass `--sha256` instead, what the installer checks and in which order,
  the backup folder, all install options, and `check`'s exit codes.
  `install-update-uninstall.md` explains how to roll back from the backup
  folder.

## 2026-10-14 — Install / update / uninstall docs for every platform

### Fixed

- README "Clearing caches": on Windows `stdpath('cache')` is `%TEMP%\nvim`,
  not `%LOCALAPPDATA%\Temp\nvim-data`. The level 1–3 commands deleted a
  folder that doesn't exist and left the real cache in place. The paths
  table now has Windows and Linux/macOS columns, and the single-plugin and
  ShaDa tips give paths for both.
- The zip holds a top-level `nvim/` folder, but the README said to unzip it
  "directly into your nvim config directory", which gives `nvim/nvim/`. It
  now says to extract into the parent folder (`~/.config`,
  `%LOCALAPPDATA%`), with a table.
- `.githooks/pre-commit`, `scripts/check-docs.sh` and
  `scripts/offline-seed.py` are now executable in git (mode 100755), so the
  hook runs after `make hooks` on Linux/macOS and unzip keeps the bit.

### Docs

- New `docs/workflows/install-update-uninstall.md`: where everything lives
  per OS; install (moving an existing config aside, extract commands for
  PowerShell and for bash/zsh/fish, with `unzip`, `bsdtar` or Python);
  trying it side by side with `NVIM_APPNAME`; updating to a new zip (keep
  `nvim.bak`, diff your edits, `:Lazy restore` + `:Lazy clean` or
  `:Lazy sync`); rollback; uninstall and what's left outside the four
  folders.
- README: points to it from the intro and setup step 2, and the layout tree
  lists it. workflows.html: Initial setup step 1 has the extract commands,
  an offline note, and a new "Update / uninstall" card. offline-install.md
  links to the extract step.

## 2026-10-14 — Offline seed: install on a machine without internet

### Added

- `scripts/offline-seed.py` (Python 3.8+, standard library; Windows, Linux,
  macOS, any shell): `check` lists what this install would still download;
  `build` packs `lazy/` (lockfile entries only, each verified at its
  lockfile commit), `mason/` (without `staging/`) and `site/` plus a JSON
  manifest into `nvim-offline-seed_<os>-<arch>_lock-<hash>.zip` (Windows) or
  `.tar.gz` (Linux/macOS, keeps exec bits and Mason's relative symlinks);
  `install` unpacks a seed into `stdpath('data')`. It refuses an existing
  data folder or another platform's seed without `--force`, refuses tar
  entries written through a symlink, and re-points Mason's Python venvs
  (debugpy, clang-format) at the local Python when the build machine's is
  missing and major.minor match.
- `scripts/offline-seed-check.lua`: the Neovim side of `check`; reads the
  Mason and parser lists from the resolved lazy.nvim specs.

### Changed

- `lua/plugins/treesitter.lua`: the parser list is passed as
  `opts = { parsers = … }` so the check can read it; behaviour unchanged.

### Docs

- New `docs/workflows/offline-install.md`. README: layout tree (`scripts/`,
  the new workflow), a pointer in the first-time setup checklist, and a
  "Stuck during setup?" entry for tree-sitter's `Lock file … appears stale`
  (left when Neovim quits while a parser compiles; gitcommit takes minutes).

## 2026-10-14 — diffview.nvim → diffview-plus.nvim

### Changed

- `lua/plugins/git.lua`: `sindrets/diffview.nvim` (no commits since 2024)
  replaced by its maintained fork `dlyongemallo/diffview-plus.nvim`. Same
  module and commands, same `opts`; the lazy-load `cmd` list adds the new
  commands. `lazy-lock.json` updated. The catppuccin `diffview`
  integration still applies.
- Keys: `<leader>gd` now toggles (`:DiffviewToggle`; `<leader>gD` still
  closes); `<leader>gh` in visual mode shows the selected lines' history;
  new `<leader>gl` (file history vs the working copy, `--pin-local`) and
  `<leader>gw` (`:DiffviewWorktreeOverview`).
- New plugin defaults now in effect: the view follows index changes,
  reviewed-file marks in the file panel (`w` / `H` / `C`), whole-side
  merge picks (`<leader>cso/cst/csb`), and open views restored with the
  session through a `<session>.diffview.json` next to the session file.

### Docs

- keymaps.html Git card, plugins.html diffview card (new commands, file
  panel keys, whole-side merge keys), workflows.html review and merge
  steps, vs-to-nvim.html, README (layout tree, leader groups, built-ins
  table), `docs/workflows/state-files.md` (the session sidecar).

## 2026-10-14 — :DiagnosticDump: settings, swap files, scoper

### Changed

- `:DiagnosticDump` gained three sections: **Settings** (`NVIM_APPNAME`,
  swap/undo options, `updatetime`, the swap guard, big-file and tar-shim
  flags, `v:this_session`), **Swap files** (every swap, classified by the
  same scan as `:SwapClean`, now `require("config.autocmds.swap").inventory()`)
  and **Scoper** (root, active scope, clangd integration, reload state, the
  clangd cmd last applied, the last filter result and how the last
  background run ended). scoper.nvim records the last two in
  `lsp._last_filter` / `lsp._last_worker`. Nothing runs until the command
  does. New spec in `tests/behavior_spec.lua`.

## 2026-10-14 — Swap and state-file workflows, :SwapClean

### Added

- `:SwapClean` (`lua/config/autocmds/swap.lua`): reviews every swap in the
  swap folder, deletes the leftovers that hold no work (no running owner and
  no unsaved changes, or empty and over a minute old) after one confirm
  (default Cancel), and lists the kept ones with the reason. Two specs in
  `tests/behavior_spec.lua`.

### Docs

- New `docs/workflows/`: `swap-files.md` (where swaps live per OS, what each
  prompt means, recovering and comparing, `:SwapClean`, shell commands for
  Windows / Linux / macOS, avoiding leftovers) and `state-files.md` (undo
  history, ShaDa and E138, sessions, breakpoints, logs: locations, trimming,
  a periodic tidy-up).
- README: layout tree, a swap warning before the level-3 reset, pointers in
  Clearing caches. Cheatsheets: `:SwapClean` row (plugins.html), troubleshoot
  row and footer (workflows.html).

## 2026-10-14 — scoper: compile_commands filter off the main loop

### Changed

- scoper.nvim: reloads (scope edits, `:ScoperLspReload`) and the refresh after
  startup filter `compile_commands.json` in a background
  `nvim --clean --headless` process (new `scoper/cdb.lua` +
  `cdb_worker.lua`). On a 10k-entry database the editor was blocked for
  ~300 ms per filter; now ~30 ms, independent of database size. Startup never
  filters: without a previous filter result clangd starts on the unfiltered
  database and is switched once the filter is done. If the process can't run,
  the filter runs in Neovim as before (one warning). `clangd_cmd()` still
  filters synchronously, since it must return a ready cmd.

## 2026-10-13 — tree-sitter CLI install guide (README)

### Docs

- README: new **Installing the tree-sitter CLI** section (package manager when
  the version is ≥ 0.26.1, then `cargo install --locked tree-sitter-cli`, then
  GitHub release binaries; npm called out as unsupported). macOS Homebrew recipe
  installs `tree-sitter`; Linux defers to that section. Cheatsheet and
  `:checkhealth config` text point at the same order.

## 2026-10-13 — Audit fixes: 0.12 floor, built-ins over plugins, safer buffers and sessions

### Changed

- **Neovim 0.12.0 is the minimum** (was 0.11.2); nvim-treesitter's `main`
  branch requires it. The tree-sitter CLI must be 0.26.1 or newer, from a
  package manager, `cargo` or a release binary, not npm. `:checkhealth
  config` checks both. CI's 0.11.2 job is gone; the spec jobs run on stable.
- **C comments use `//`**, as in C++, instead of ts-context-commentstring's `/* */`.
- **clangd gets `--query-driver`** for the gcc / g++ on `PATH` and MSYS2's
  toolchains, so MinGW / MSYS2 compile databases find their system headers.
  MSVC projects need nothing.
- **stylua is no longer pinned:** CI installs the latest release, like Mason.
  When a release reformats code, run `:MasonToolsUpdate` and `make format`.
- **The gitcommit and git_rebase parsers install with the others** instead of
  on first use, which a short `$GIT_EDITOR` session could cut off.
- **Removed plugins, and their keys:**
  - Comment.nvim: Neovim's built-in `gc` / `gcc` comment instead. The
    block-comment keys `gb` / `gbc` are gone.
  - nvim-term: `<leader>tT` and `:NvimTerm*` are gone; use toggleterm.
  - mason-nvim-dap: `:DapInstall` / `:DapUninstall` are gone.
    mason-tool-installer (`lua/plugins/formatting.lua`) now installs
    debugpy, codelldb, cpptools and bash-debug-adapter.
- **Changed keys:**
  - `K` peeks a closed fold, else shows LSP hover, else runs Vim's own `K`
    (`'keywordprg'`, count kept), so it works in help, Vim script and man
    buffers again.
  - `]d` / `[d` are Neovim's built-ins (`]D` / `[D` jump to the last /
    first); the diagnostic float still opens after each jump.
  - `ZR` runs `:restart!`, so only auto-session saves and restores the
    session. `9ZR` restarts even with unsaved changes, discarding them.
  - `<Esc>` closes only LSP hover, signature-help and diagnostic floats and
    gitsigns previews; UI floats (treesitter-context, incline, fidget) stay.
  - Insert-mode `<C-k>` enters digraphs again; blink no longer takes it.
  - Punctuation undo breaks apply only in markdown, text and gitcommit
    buffers. In code, `.` repeats the whole insert.
  - The `<leader>w` session keys run `:AutoSession search|save|restore|delete`
    (the `:Session*` commands are deprecated).
  - Visual `<leader>sr` prefills grug-far's search with the selection.
  - Plugin defaults are back where the config had replaced them: grug-far's
    `<localleader>` keys (now with `\e`, `\x`, `\j` / `\k`, `\n` / `\p`,
    `\v`), neo-tree's `P` float preview, `<C-s>`, `<Tab>` and `<C-;>`, and
    fzf-lua's whole stock key set (only `<F1>`–`<F4>` worked before).
    grug-far's `]f` / `[f` stay.
  - The bufferline keys (`<S-h>` / `<S-l>`, which still replace `H` / `L`,
    `<leader>bm`, …) moved into bufferline's spec in `lua/plugins/ui.lua`.
- **Changed defaults:**
  - `'winborder'` is `rounded`, so core hover, signature-help and diagnostic
    floats have borders.
  - Formatting: a filetype with no formatter uses LSP formatting when a
    server offers it, else trims whitespace, and one whose formatter isn't
    installed falls back to LSP. shfmt follows the project's `.editorconfig`.
  - Trim-on-save leaves a file alone when EditorConfig sets
    `trim_trailing_whitespace`.
  - The swap prompt's default button follows the swap: Delete for a clean
    one, Open read-only (with a warning) when the file is newer than the
    swap, otherwise Recover.
  - Big-file mode also turns off regex syntax, ufo and LSP, and treesitter
    even where Neovim's own ftplugins start it (Lua, help, query, markdown).
  - autopairs is active in Vim script. lazydev completion runs only in Lua
    buffers.
  - Telescope loads on first use; bufferline loads at startup.
  - Windows: toggleterm terminals run `pwsh -NoLogo` when PowerShell 7 is
    installed (`'shell'` is unchanged). In the lazygit float, `<Esc>` reaches
    lazygit at once.
- **scoper.nvim:**
  - Telescope backend: "show full path" moved from `<C-p>` (telescope's
    previous-entry key) to `<M-p>`, in insert and normal mode; the path
    appears in the prompt title.
  - With `:ScoperToggle` off, or a scope without includes, Find / Grep /
    Replace search the whole cwd, without excludes.
  - `:ScoperExclude` without an argument prompts for a glob, and invalid
    globs are refused. `:ScoperAdd` warns about a directory that doesn't
    exist.
  - A scope change restarts only this project's clangd. The clangd `cmd` is
    per project, and extra `clangd_cmd()` arguments survive reloads.
  - The default scope gets `default_excludes`. scoper follows `:cd`, but not
    `:lcd` / `:tcd`.

### Fixed

- `<leader>bP` no longer force-deletes unpinned buffers with unsaved
  changes: they stay open, and splits keep their layout.
- Nerd Font icons are back (diagnostic signs, gitsigns deletes, dap-ui,
  neo-tree git symbols, lualine separators). They're `\u{…}` escapes in
  `lua/config/icons.lua` now, so a tool round-trip can't strip them again.
- Sessions: pinned buffers come back pinned, DAP and other tool windows are
  closed before saving, and per-tab buffers return to their tabs.
- Log points stay on disk; the next breakpoint change in another file used
  to erase them.
- `:SwapDelete` finds the swap of a file under your home folder.
- An unreadable swap file (empty or damaged) no longer stops a session
  restore with `E325`. The swap guard deletes an empty one and opens the
  file read-only over any other, with a notice; `:SwapDelete` then removes
  it. With `:SwapGuardToggle` off, the stock prompt is back.
- Windows: terminal-mode `<C-h/j/k/l>` work (they never applied), and
  cppdbg and codelldb run attached (`detached = false`).
- telescope's ui-select registers even when fzf-native failed to build.
- neogen: `<Tab>` jumps through the placeholders after `<leader>cd`.
- No parser downloads at startup without the tree-sitter CLI. A saved fold
  view isn't replayed over a file that changed on disk. LSP log rotation
  keeps `lsp.log.old` when the rename fails.
- Last-position restore skips commit and rebase messages again. Resizing
  equalises splits without firing scope.nvim's tab events.
- `:checkhealth config`: Mason tools aren't reported missing before Mason
  loads, `fdfind` counts as fd, the WindowsApps `python3` stub is flagged,
  and MSVC is found through vswhere.
- `:DiagnosticDump` starts with a "review before sharing" line.
- UI: catppuccin themes bufferline; lualine's git diff comes from gitsigns
  (no extra git jobs), and lualine uses its neo-tree, dap-ui, fzf-lua and
  other extensions.
- scoper.nvim:
  - Exclude globs match only below the project root, so a cwd under e.g.
    `build/` no longer empties the filtered `compile_commands.json`.
  - The fzf-lua, telescope and grug-far pickers honour absolute excludes,
    and apply excludes below includes outside the cwd, as `is_in_scope()`
    and the clangd filter do. grug-far's flags field splits at spaces, so
    a space in an exclude glob shows as `?` (any one character) there.
  - Windows: root-relative `\src`, drive-relative `C:foo` and `\\?\UNC\…`
    paths resolve correctly, and ripgrep and telescope excludes ignore case,
    like the clangd filter.
  - The clangd restart no longer stops a clangd started meanwhile, recovers
    from a failed poll and stays quiet with no clangd running.
  - The filtered compile database is cached by fingerprint; startup reuses
    the last result and refreshes it afterwards.
  - A corrupt state file is kept as a `.corrupt-<time>` copy. fzf-lua grep
    keeps its trailing `-e`. Command completion filters by what you typed.
  - `make lint` covers `plugin/` too, and so does the root `make check`.

### Docs

- README: the 0.12 floor and tree-sitter CLI advice, real install lists
  (formatters, shellcheck, debug adapters), a 0.12 built-ins table, and
  corrected recipes, layout tree, tweaks and testing sections.
- Cheatsheets: instructions that did the opposite of what they said are
  fixed (VS "move line", live-grep ` -- ` globs, diagnostics via
  `<leader>ld` / `]d` instead of `K`), and every key and default above is
  updated.
- Templates: `launch.json.example` is valid JSON for nvim-dap; the two
  clang-format templates produce identical `--dump-config` output; `.clangd`
  applies to C++ files only.
- Tooling: a new `.gitattributes` keeps LF in every checkout.
  `scripts/check-docs.sh` gained guards (scoper commands both ways, plugin
  rows, the version floor, template pairs, health titles, retired terms).
  The pre-commit hook checks the staged content. CI installs a current
  tree-sitter CLI.

Earlier undated release notes are available in the Git history of this file.
