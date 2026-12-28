# Upgrade notes

These notes cover changes since [v2026.12.12.1](https://github.com/abhi-k9/nvim-config/releases/tag/v2026.12.12.1).
Use the [release list](https://github.com/abhi-k9/nvim-config/releases)
and [commit history](https://github.com/abhi-k9/nvim-config/commits/main/)
for older changes.

## Before opening a project

1. Save your work, close other editors using the profile and check for
   local changes. Follow the [Git update](docs/workflows/install-update-uninstall.md#update-an-installed-git-checkout)
   or [archive update](docs/workflows/release-archives.md#update-to-a-new-zip) instructions.
2. Online, [restore the tested plugins](docs/workflows/install-update-uninstall.md#restore-the-tested-plugins)
   once with Neovim 0.13.0 or newer. Check for an upstream Neo-tree checkout
   **before** starting the restore. Offline, use a [matching kit or seed](docs/workflows/offline-install.md).
3. If automatic builds are disabled, run `:TSUpdate` online. The Vimscript,
   comment, SCSS and GraphQL queries need matching parsers. Check
   `:checkhealth nvim-treesitter` after the update. If Vimscript motions are
   unavailable, [rebuild the Vim parser](docs/configuration/tooling-configuration.md#refresh-tree-sitter-parsers)
   and restart.
4. Run `:checkhealth config`. Check selected tools, Mason receipts and
   [Node requirements](docs/configuration/tooling-configuration.md#nodejs-requirements).
   An executable on PATH can work locally without being present in a seed.

## Installation and tool selection

- Lazy preserves escaped runtime paths and stops a lockfile write if another
  process replaces its temporary file. The Mason installer handles only the
  first registry response for each check.
- Startup rejects malformed plugin manager pins. If the lockfile changes
  during an [offline seed build](docs/workflows/offline-seed.md#build-a-manual-seed-online),
  finish updating the plugins and rebuild. After moving a seed, resolve
  any Python launcher repair errors before using the affected tools.
- Mason package conditions must return a boolean. Choose an exact version
  or a range for each package. Conflicting enabled ranges stop setup.
  See [conditions and version pins](docs/configuration/tooling-configuration.md#conditions-version-pins-and-offline-installs).
- The [optional pre-commit hook](docs/development/testing.md#check-staged-files-before-committing)
  now verifies the staged shortcut index when Python is available. Regenerate
  it with `python3 scripts/keymap-index.py` and stage it with the HTML sheet.

## Scoper and project paths

- Scoper now recognizes the same checkout when Neovim expands a Windows
  short path. Managed clangd receives the selected or filtered database,
  and `:ScoperLspReload` reaches the matching client.
- Short and expanded project names share saved scopes. If the old short
  spelling is the only one with saved edits, [check the state files](docs/workflows/state-files.md#scoper)
  before opening the project through a different path.
- Scoper distinguishes the literal directory in `/project/lib[ab]/*.cpp`
  from the character class in the relative pattern `lib[ab]/*.cpp`. You can
  add or remove each rule independently. Saved state with malformed Unicode
  escapes is rejected.

## Editing long C++ files

Typing within a line now keeps unchanged indent guides in place. This
reduces [redraw work](docs/development/performance.md#measure-individual-keystrokes)
in highlighted files, including C++. Splits showing different parts of
one file now keep independent guides and scope colors. Fold headers and
indentation settings still apply. Forcing a redraw after changing the
guide style now refreshes the visible marks too.

At 5,000 lines, C++ buffers switch to Neovim's `cindent()` to avoid scanning
the syntax tree for every new line. Alignment can change when reindenting.
Set [`editing.cpp_cindent_from`](docs/configuration/editing-ui-configuration.md#indenting-long-files)
to `false` to keep Tree-sitter indentation, or choose another line count.
The 1 MiB large-file threshold and recovery settings are unchanged.

## Overview scrollbar and Git previews

- Entering and leaving Insert or Replace mode without typing no longer
  queues extra scrollbar refreshes for the next edit. The [latest-change star](docs/configuration/editing-ui-configuration.md#overview-scrollbar)
  keeps its existing position, priority and toggle. No settings change is needed.
- Restoring a session in a running editor keeps the scrollbar and its
  signs available for the restored files.
- Gitsigns still [retains a namespace name](docs/development/testing.md#check-gitsigns-preview-lifetimes)
  for each new window that displays an attached file. Preview marks clear
  on close. The [performance guide](docs/development/performance.md#gitsigns-namespace-growth)
  separates the cost of retained names from live previews. The plugin
  revision and Git shortcuts are unchanged.

## Optional C++ reliability checks

With a C++ parser, configured runs now install the pinned C and C++ queries
in the disposable profile and check indentation before and after restore.
The reload check keeps a protected file open alongside the active source.

Use `python3 scripts/portable-smoke.py --cpp smoke` or select **cpp** in
the manual CI workflow to measure real clangd operations, repeated file
visits and resources after closing buffers. See the [C++ measurement guide](docs/development/performance.md#long-running-c-sessions)
for dependencies, larger profiles, controls and comparable JSON reports.

## Workspace reports and tool checks

- `:WorkspaceInfo` and `:ScoperShow` show the [clangd restart state](docs/scoper/scoper-integration-notes.md#slow-clangd-shutdown-and-restart-recovery)
  and affected client IDs. Opening another C++ buffer during shutdown no
  longer starts a second managed server for that root. A delayed exit can
  resume attachment once, including during a database refresh. Scoper keeps
  the running client if an explicit absolute clangd path is unavailable.
  Protected large files no longer cause a false missing-client warning
  during reload. Existing timeout settings still apply.
- `:ConfigInfo search.alternate` now shows inherited search settings,
  including shared flags and empty exclusion lists.
- Health checks follow the filesystem through symlinks in swap and undo
  paths. Health and offline seed checks both flag missing launcher records
  and non-executable Mason launchers.
- Interrupted tools can no longer pass a probe or supply partial Git or
  build results just because the reported exit code is zero.
- Refreshing `:WorkspaceInfo` from another tab now shows the original tab's
  Neo-tree roots and leaves focus where it was.
- Mason rechecks a Python command when its resolved path or `PATH` changes
  between probes, including a return to an earlier environment.
- AutoSession respects legacy numeric flags. If a pre-restore hook raises
  an error, the restore stops before closing buffers or stopping language
  servers. Check `:messages`, fix the hook and retry. Existing settings
  and session files need no migration.

## Jump labels and documentation

- Flash now shows a [different label in each split](docs/configuration/config-reference.md#jump-labels-and-editing-keys)
  for the same match, including inline Tree-sitter ranges with `R`.
  `S` shows labels in the active split only. Set `search.window_labels = false`
  in your local Flash options to share labels again.
  Native character motions and all mappings are unchanged.
- `<leader>cd` can generate CUDA Doxygen with the `cuda` parser. TypeScript
  and TSX declarations list direct properties and generics. C# records and
  structs include primary constructor parameters. See `:ConfigHelp neogen-usage`.

## Neo-tree upgrade

The explorer now uses [abhi-k9/neo-tree.nvim](https://github.com/abhi-k9/neo-tree.nvim).
If you have the upstream checkout, [move it aside before restoring](docs/workflows/update-recovery.md#neo-tree).
Lazy preserves checkouts whose origin differs from the plugin spec.
Use a matching new seed for offline installs. If you use universal clipboard
sync, restart all editors after updating so they detect atomic replacements
of the clipboard file.

- Neo-tree preserves grouped branches and unsaved drafts. Full-path searches
  handle punctuation, and delayed searches leave closed trees closed.
  Git status and document symbols discard stale results.
- When adding files or directories, Neo-tree keeps the suggested parent
  name literal and limits brace expansion to 10,000 names.

- Replacing a search cancels only that tree's previous request. Use `#`
  for literal fuzzy terms such as `C++`, `[test]` or `界`. Press Shift-Enter
  to keep a filter. Reopen it with `/` to edit or clear it.
- `P` previews the first 200 lines or 64 KiB of unopened files, whichever
  comes first. Escape dismisses the preview and `q` closes the tree.
- The Git status panel skips individual ignored build outputs. Untracked
  files remain individually stageable and a lone merge conflict is visible.

## HTTP requests from plugins

[Plenary](https://github.com/abhi-k9/plenary.nvim/blob/5e77cebf021f29a3ce0ba25c5be8f6537fbcb7db/README.md#plenarycurl)
now accepts `literal_headers` for names such as `X_TEST`. Existing
`headers` entries still expand `content_type` to `Content-Type`. A request
that supplies the same final name twice now fails before starting curl.
Move distinct underscore and hyphen names into `literal_headers`.

Plenary follows redirects by default. Set `redirect = false` to inspect
the first response before forwarding custom headers. A resolved
`plenary.path` passed as `in_file` keeps pointing to the same upload
when the working directory changes.

## Terminal scrollback

Press Esc twice in a shell and move up to read output while the job runs.
New output leaves that view in place, even when you edit in another split.
Press `G` to follow again or `i` to type.
[Bracketed paste](docs/configuration/debug-terminal-configuration.md#reading-output-and-sending-code)
is available per Lua call for a running numbered terminal.

The same update protects Linux sessions against a hang when closing a
terminal immediately after starting it. Toggleterm uses readable procfs
to check when the child has released Neovim's hangup handler.

## Counted shortcuts

- From result 1, `3]q` now reaches result 4 with or without a Trouble
  panel in this tab. Inside the panel, `3]]` advances three results and
  `2[[` moves back two. Existing shortcuts stay the same.
- Which-key keeps leader hints available when a background float changes.
- Visual mappings keep the count and named register you type after
  selecting text, even when you pause for which-key. A counted operator
  motion stays with its original operator.

## Debugger panel sizes

The debugger sidebar and console keep their preferred sizes when you
toggle Neo-tree, even when the grid grows immediately after a manual
resize. Fixed columns also work beside nested splits and stacked
sidebars. A pane with `winfixheight` below a file keeps its height as its
width follows the file. See [debugger layout settings](docs/configuration/debug-terminal-configuration.md#fixed-window-widths-during-debugging).

After a manual session save, even one that fails, DAP UI restores focus
and the previously visible panels. Hidden panels stay hidden. Changing
the layout while the save finishes takes precedence. The config no longer
wraps DAP UI’s `open`, `close` or `toggle` functions.

## Fold headers, snippets and startup

- Closed folds keep text after highlighted tabs and display a compact
  line count in narrow splits. Closing a tab releases its fold state.
- If Neovim rejects a nested snippet, the retry leaves linked fields and
  the final cursor stop intact. Unsupported snippets report the original
  error instead of silently changing where Tab takes you.
- Git tracing no longer blocks a clean plugin manager migration. If
  `lazy-lock.json` is a broken symlink, repair its target before installing.
- Function, class and argument motions now leave the cursor and text
  alone when a buffer has no parser. They work once a parser is available.
- TODO comments use Neovim’s current capture API. Trouble skips
  highlighting when a parser is unavailable. Diffview+ improves Kitty
  ribbons in tmux, render-markdown adjusts table widths and nvim-treesitter
  refreshes parser revisions including C++ and GraphQL.

## Buffer order follows the tab

Use `[B` and `]B` to move a buffer within the current tab. Shared files can
occupy different positions in each tab. Numeric jumps and `<leader>bs`
follow that order. Pins remain shared. AutoSession restores the order of
named files in each tab and continues to read older sessions. With
`sessions.global_buffers = true`, tabs still share one order.

## Plugin reloads and profile paths

`:Lazy reload nvim-web-devicons` now releases the previous background
listener. If you reloaded icons before updating, restart once to drop
callbacks left by the old config.

The [profile launcher](docs/workflows/install-update-uninstall.md#runtime-path-expansion)
now uses paths containing commas, `#` or `%` directly. Pass `--no-links` first
to require direct paths. By default the launcher still prepares links
for names Neovim expands, such as `work [ab]` or a literal `$NAME`.

Startup no longer creates the parser directory. Tree-sitter creates its
own storage, and the first install becomes visible in the same session.
An already loaded grammar still needs a restart after replacement.

## Maintained plugin manager

If you enable `checker.check_pinned`, `:Lazy check` now lists incoming
commits for pinned plugins under **Outdated**. These entries are for
review. Only eligible updates count toward the status line. The option
remains off by default. Checking leaves the checkout and lockfile in place.

**Restore and restart before cleaning plugins.** Earlier Lazy versions can
delete a nested or renamed development checkout. After updating, `:Lazy clean`
and `:Lazy sync` preserve declared local directories and their containers.
[Review unused managed checkouts](docs/workflows/maintenance.md#before-cleaning-plugins)
first, even when they contain local edits.

Plugin loads now preserve runtime wildcards and directories that will be
created later. Failed manager migrations show the original error once.
For help with special characters in a profile path, run `:ConfigHelp launcher`.

[The Lazy fork](https://github.com/abhi-k9/lazy.nvim/blob/4beeec69b14e4a3b10b55ba30ceba93f3fe09cfb/FORK.md)
reports failed jobs, closes process handles and protects pulled pins during
startup. The two supported clean, detached upstream checkouts migrate
with a backup. Use
`:ConfigHelp manager` for [manual recovery and rollback](docs/workflows/install-update-uninstall.md#migrate-the-plugin-manager).
Changed plugin remotes now require review. Update offline kits as a unit.

## First launch from Git

The first plugin download now leaves the calling repository's index and
object store alone, including during partial commits and hooks. Existing
installations need no repair unless a previous launch damaged an index.
See [installation checks](docs/workflows/install-update-uninstall.md#first-launch-from-git).

## Breakpoint profiles

Use `<leader>ds` to manage [breakpoint profiles](docs/workflows/breakpoint-persistence.md#breakpoint-profiles).
Existing breakpoints remain in Default. `:WorkspaceInfo` shows the active
profile once persistence loads. Session restore now retries missed file reads
even before the first breakpoint command. After debugging, press `<leader>dS`
for the previous profile or `<leader>dD` for Default. Use `<leader>dx` for
live signs and `<leader>dq` for the active profile, including unopened files.

If another editor takes over the project lock during a save, export
pending edits with `:PBExport {new-file}` before closing. See
[breakpoint recovery](docs/workflows/breakpoint-persistence.md).

The updated [breakpoint plugin](https://github.com/abhi-k9/persistent-breakpoints.nvim/pull/10)
verifies live signs during switches and clears. `<leader>dX` names the cleared
profile on success. Before downgrading, select Default, close other editors
and back up the [whole checkpoint directory](docs/workflows/state-files.md#breakpoints).

## Editing shortcuts

- Use `gS` to split or join arguments. Ctrl-f and Ctrl-b animate to the
  native page destinations. In Normal mode, `<leader>la` now includes
  diagnostics that start on an earlier line and cover the cursor. Fixes
  from a live server remain available if a second server disconnects
  or cannot accept the request.
- In [a guide](docs/getting-started/context-help.md#read-a-guide-or-inspect-the-workspace),
  `gf`, Ctrl-o and Ctrl-i now keep separate histories in each split. Search
  follows a heading if its line number changes. If the heading disappears,
  the current view stays open. Run `:ConfigHelp search` again to refresh it.
- In a split showing a report, `q` closes the copy you are reading. When a
  temporary buffer changes to a regular filetype, its close shortcut gives
  way to macro recording or a replacement mapping.
- Renaming the source buffer or replacing the image while it loads
  cancels a pending `:ImageOpen` preview and its system-viewer fallback.
- Use `<leader>ci` or `:ClangCompileInfo` for this file and `<leader>cI`
  for another path. Right-click the statusline build label to inspect this
  file, or left-click to choose a build. In native and disabled modes,
  `DB:saved` marks a choice for inspection only. On POSIX, the label now
  treats a backslash as part of a directory name. See `:ConfigHelp compile`.
- The default clangd command now logs errors only. Compiler diagnostics
  still appear in the editor. Neovim negotiates positions through standard
  LSP capabilities, avoiding a clangd deprecation warning. See
  [logging and encoding](docs/configuration/tooling-configuration.md#clangd-logging-and-position-encoding)
  for overrides and temporary tracing.
- With clangd attached, use `<leader>ch` for the matching header or source
  and `<leader>lS` for symbol details. These shortcuts, Normal-mode code
  actions and manual LSP formatting discard late replies after a rename
  or server detach. Saving or running `<leader>cf` cancels a pending
  `<leader>lf` request. Wide statuslines show Scoper's
  [database selection](docs/scoper/scoper-integration-notes.md#choose-the-source-database).
- `<leader>xf` filters Trouble and `<leader>xh` opens quickfix history.
  [Git permalinks](docs/workflows/git-review.md#link-to-committed-lines)
  use `<leader>gy` to copy and `<leader>gY` to open. Canceling either
  selector now discards any delayed choice.
- Buffer picker saves and reloads skip files changed during confirmation.
  Edits made by read hooks stay marked as modified. A failed session save
  leaves newer work visible in a split that had shown Neo-tree.
- A delayed whole-file Git choice protects newer LOCAL edits even when
  started in OURS, THEIRS or BASE. Editing the source cancels a pending
  file comparison.
- Current-file replacement refuses a literal `$NAME` in the path or working
  directory because grug-far can resolve the wrong file. Check `:pwd` and
  the **Paths** field before replacing.
- Continuing, restarting, terminating or reusing a debug launch through
  the mappings cancels pending choices. Run `:DapLaunch` to choose again.

## Settings to review

- **C and C++** can use [external Clang files](docs/configuration/tooling-configuration.md#external-clang-files-per-project)
  per project. `:ClangFormatFile` selects a style for Conform and
  `:ClangTidyFile` selects rules for `:ClangTidy`. Discovery stays automatic
  until you choose a file. A new file can inherit the project's style
  when its parent exists. An unresolved symlink cannot inherit that style.
  If the window's location list changes during a check, rerun it. New results preserve forward history.
- **TOML** uses Tombi. Replace Taplo in custom server lists and
  [port project rules](docs/configuration/tooling-configuration.md#upgrading-from-taplo).
- **Picker visibility** now applies directory exclusions only to the mapped
  file and text searches. Open buffers, diagnostics and Scoper results can
  include paths hidden from `<leader>ff`. Raw Telescope commands use their
  own options. [Search profiles](docs/configuration/search-session-configuration.md#roots-and-visibility)
- **Splits** keep independent fold choices after a restore. Naming a draft
  updates its filename in each split. Large-file mode now manages spelling
  and folding in every file window and restores prior settings on shrink.
- **Search and navigation** use Telescope. Check the
  [shortcut and settings changes](docs/configuration/search-session-configuration.md#moving-from-fzf-lua).
  If TODO results use the old plugin, [check the loaded checkout](docs/workflows/update-recovery.md#upgrading-todo-search).
- **Scrolling** now uses the maintained Neoscroll fork. Snacks still renders
  images on demand. If you disabled scrolling in your Snacks options, switch
  to the [Neoscroll opt-out](docs/configuration/editing-ui-configuration.md#scrolling).
  Rapid Ctrl-d and Ctrl-u reversals now follow the same path as separate
  keypresses. Existing `ui.reduced_motion` settings continue to work.
- **Restart** with `ZR` now requires a successful AutoSession save. It keeps
  the active named layout and verifies the saved files before restoring.
  Use `:restart` for Neovim’s built-in session. `9ZR` still discards edits.
- **Saved layouts** can contain a Git review and multiple tabs.
  Reopen the all-tabs buffer picker after restoring a layout. Scope now
  ignores Ctrl-W from a picker opened for the previous session.
  [Check drafts and companion files](docs/workflows/state-files.md#sessions)
  before replacing a layout. Save edits separately.
- **Large files** skip swap by default. Use `:BigFileSwap` or choose a
  [recovery policy](docs/workflows/swap-files.md#editing-large-files).
  The command checks the swap header against this file and editor. If the
  checkpoint fails, keep Neovim open and save the draft to a separate file.
- **Closing files.** `<leader>bD` keeps edits made while windows switch,
  including changes to line endings. Check `:ls!` for a hidden draft.
- **Swap cleanup.** Changed swaps stay in place even when a replacement
  reports no unsaved edits. Review the new file before retrying.

## Troubleshooting

Use `:ConfigValidate` for local settings, `:WorkspaceInfo` for directory
and scope selection and `:FormatInfo` for save behavior. Start with
[`:DiagnosticShare`](docs/workflows/troubleshooting.md#share-diagnostics)
when asking for help. Review the summary before sending it. Keep detailed
dumps local. `:DiagnosticDump` masks standalone bearer credentials and
URLs with sensitive parameters in debugger data. Messages, paths and
logs can still contain secrets.
