# Where to change the configuration

Start with the [first change walkthrough](contributing.md) if you're new to
the repository. For a plugin upgrade, check the [integration tests](integration-checks.md)
before changing which side handles an action.

[Module owners](#integration-ownership) · [Settings](#adding-a-setting) ·
[Shortcuts](#adding-a-discoverable-shortcut) · [Keymap help](#updating-keymap-help) ·
[Plugin loading](#plugin-manager-boundaries) · [Swap files](#swap-file-ownership)

## Finding the code behind a feature

[init.lua](../../init.lua) checks the Neovim version and adds the config to
the runtime path. It loads personal settings and resolves offline mode
before applying options. Leader keys must be final before the first mapping
is registered. Core mappings, autocommands and commands load before Lazy,
so `:ConfigHelp manager` still works if the manager cannot install.

Each spec in `lua/plugins/` names the dependency, its load triggers, mappings and setup
options. Follow its `require("config.…")` calls into `lua/config/` for the
behavior the host supplies. The [repository layout](../configuration/config-reference.md#layout)
lists the host entry points. [Scoper's Lazy spec](../../lua/plugins/scoper.lua)
configures the external [scoper-lua plugin](https://github.com/abhi-k9/scoper-lua).

## Integration ownership

Start with the plugin spec for load triggers and public options. Keep a
temporary action with the feature that knows when it ends. Use a shared
helper only for decisions that must stay identical across consumers.

| Entry point | Owner | Lifetime |
|---|---|---|
| Right-click or `<leader>bm` | [Buffer menu](../../lua/config/buffer_menu.lua) | Loaded on first use. Both inputs share one current request. Rebuilding Bufferline options leaves it alone. |
| Buffer placement and closing | [Bufferline adapter](../../lua/config/bufferline.lua) | Resolves the current editor window and close policy when the action runs. Safe deletion stays in `config.util`. |
| Centered undo preview | [Atone spec](../../lua/plugins/atone.lua) | After plugin setup, a displayed float can borrow an unmapped `q`. `config.mapping_owner` releases it on hide and preserves later remaps. |
| `[q` and `]q` | [Trouble spec](../../lua/plugins/trouble.lua) | Register during `init` so quickfix navigation can run before Trouble loads. An open list takes precedence in its own tab. |
| Search roots and Scoper status | [Workspace report](../../lua/config/workspace.lua) | One public `status_snapshot()` supplies the scope root and clangd details. Ordinary actions read `snapshot()` when invoked. Neither needs to load Scoper. |
| Tool provisioning | [Mason specs](../../lua/plugins/mason.lua) | The tool installer runs its deferred check even in an empty editor. Only the LSP bridge needs both Mason and the client settings before it can enable servers. |
| Tool requirements | [Tool intent](../../lua/config/tool_intent.lua) | Health and seed checks read the same declarations. Seed checks require readable local metadata. Neither formatter execution nor client configuration starts the installers. |
| Explorer display | [Scoper adapter](../../lua/config/scoper_explorer.lua) | Markers use a name component. Only the opt-in filter borrows the renderer and releases it when switched off. |
| Save recovery | [Session panels](../../lua/config/session_panels.lua) | Sidebars belong to a tab. Restore an in-place tree or close its temporary editor only while the same split still shows the unchanged file. |
| Debugger setup | [Defaults](../../lua/config/dap_defaults.lua) and [registration](../../lua/config/dap.lua) | Build adapters and optional fallback launches at setup. Replace generated entries by identity so user entries survive. Resolve the project when a launch runs. |
| DAP UI visibility | [Session panels](../../lua/config/session_panels.lua) and the pinned DAP UI fork | Keep the one-use function from `dapui.suspend()` until save completion. The fork owns tabs, panes, focus and debugger identity. The host owns restart and shutdown policy. |
| Normal-mode code actions | [Action collector](../../lua/config/lsp_actions.lua) | Track requests actually sent and recheck after detach. A failed send or a departing client must leave other clients' fixes available. Visual selections use Neovim's range action. |
| Clangd extensions | [Clangd actions](../../lua/config/clang_actions.lua) | Header and symbol actions share one pending request. Cancel a superseded request on its original client and check the document URI, window, cursor, revision and attachment before using a reply. |
| Permalinks | [Git links](../../lua/config/permalink.lua) | Local Git resolves the commit and literal path. Only sanitized repository URLs reach selection and Snacks formatting. |
| Diagnostic filters | [Trouble selector](../../lua/config/diagnostic_filter.lua) | Replace this tab's diagnostics view because Trouble reuses the original filter on open. Other publishers and lists stay independent. |
| Statusline | [UI spec](../../lua/plugins/ui.lua) | Read Git counts from the buffer, Trouble mode from the window and the [cached scope and build label](../../lua/config/build_label.lua) from Scoper lifecycle events. Combine `build_status()` with scope and freshness off the redraw path. Only an explicit command or right-click opens the inspector. |
| Format inspection | [Save and trim policy](../../lua/config/format_policy.lua) and [report](../../lua/config/format_info.lua) | Share write exclusions and the direct LSP candidate lookup. Keep formatter selection in Conform. |
| LSP attach and format-on-save | [Buffer predicates](../../lua/config/util.lua) | Both accept ordinary drafts and skip large or virtual buffers. Formatting adds write checks. Named-file consumers keep their own size and draft rules. |

For deferred work, capture the target separately from the source window.
Check both again after changing focus because window hooks can change the
layout. For an example, run `tests/buffer_menu_split_spec.lua` with the
[single-spec command](testing.md#testing). It pauses a selection, opens another menu and
then resumes the stale callback.

When extending `:WorkspaceInfo`, keep tab-sensitive reads inside the source
window's `nvim_win_call`. Neo-tree uses the current tab even with a window ID.
Use `settings.project_root_setting()` to inspect the configured value without
running a resolver. Only a missing `project.root` inherits Scoper's callback,
which takes a directory string instead of a buffer context.

## Adding a setting

- [ ] Set a personal value and a different project override. After restarting
  inside the project, `:ConfigInfo` should show the expected value or safe
  summary and the winning source.
- [ ] Open a project outside that override. Check that the personal value
  wins again and `:ConfigValidate` accepts both valid settings.
- [ ] Run the inspection tests below. Expect no failures or errors for
  defaults, template keys or precedence.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/settings_inspection_spec.lua
```

The consumer owns runtime defaults and invalid-value behavior. Keep the
on-demand [inventory](../../lua/config/settings_schema.lua) in sync when
adding a setting. Record the accepted shape, a safe default description,
read timing and any inherited key. Prefer a pure consumer helper for
derived defaults, as with search visibility. The spec checks literal
settings readers, simple defaults and both shipped templates. Add explicit
examples for dynamic keys and precedence.

[Settings](../../lua/config/settings.lua) owns matching and merging.
[Validation](../../lua/config/settings_validate.lua) checks the loaded layers
and static conflicts. The [report](../../lua/config/settings_report.lua)
only formats safe summaries. Never run user code to improve a preview or
print raw errors, environment values or plugin data. Exercise new extension
points with a callback that records calls and a synthetic private value.

## Adding a discoverable shortcut

Put the full action name in the mapping's `desc` where the key is registered.
For a plugin-owned panel, pass it through the plugin's mapping API so the
panel's own help can read it. Add contextual shortcuts to the keymap cheat
sheet when users should be able to find them with the panel closed.

`lua/config/keymap_picker.lua` combines live mappings with those guide rows
for both keymap search and `:ConfigHelp keymaps`. Keep short popup labels in
`lua/plugins/which-key.lua`.

- [ ] Open the target buffer and search with `<leader>fk`. Check the full
  description, active mode and binding owner. Try the same lookup in an
  unrelated buffer. A local override should only win in its own context.
- [ ] For a leader mapping, pause after its prefix. Confirm the hint fits
  the popup and the full action remains searchable.
- [ ] [Update keymap help](#updating-keymap-help). Check that the generated
  index and cheatsheet describe the same shortcut.

`tests/keymap_picker_spec.lua` selects real Telescope entries and checks
overrides by mode, lazy loading and changes to the source window or binding.
Read live mappings afresh on each invocation. Only the static guide index
can be cached across calls.

### Buffer picker actions

The [buffer version](../../lua/config/buffer_version.lua) records a buffer
number, file name, text revision and options that affect the bytes written.
Changing line endings or the byte-order mark (BOM) can leave `changedtick`
unchanged. Picker actions, explicit discard and explorer recovery all recheck
this snapshot after prompts or window hooks. Saving can format the text, so
Alt-x takes a fresh snapshot before closing. A save or reload must also
check the file on disk. See [buffer actions](../configuration/search-session-configuration.md#context-help-and-buffer-actions).

`tests/picker_help_spec.lua` drives both live buffer pickers and scripts the
answers to `confirm()`. Check disk bytes, in-memory edits, the modified flag
and tab membership separately. In particular, a failed read can empty the
buffer and a write hook can edit it again before the write command returns.
A throwing post-write hook can prevent later observers from running. Check
that a second close still protects the newer text after such a failure.
For Alt-r, compare raw bytes before the read and after writing the recovered
draft. Reading lines alone hides a lost BOM, CRLF, missing final newline or
DOS Ctrl-Z. Test both `BufReadPre` and `BufReadPost` errors and a successful
read with a post-read edit. Check that the newer text survives, stays
modified and keeps its own write options. Change the BOM or line endings on
a later mark and remove a save target during confirmation. Both rows
should be skipped. Include a hidden buffer in another tab and
check the highlighted row after the results have redrawn.

For a manual check, mark two disposable edits with Tab, press Alt-r, answer
Yes then Cancel, and verify both edits remain. Repeat with All remaining to
verify the reload. F1 lists the mappings. For Alt-x, let the second write
rename the first buffer. Both files should be saved under their approved
names and the renamed buffer should stay open. `tests/buffer_lifecycle_spec.lua`
also checks renames during window replacement.

### Navigating help

Keep a guide link's label and target on the same source line. `gf` reads
the line under the cursor. A label wrapped across two lines can still work
in a browser but fail in Neovim. Use relative links to Markdown files inside
`docs/` for routes that should work in both readers. After moving a heading,
check direct topics in [guides.lua](../../lua/config/guides.lua), search for
the heading with `:ConfigHelp search` and follow a link with `gf`.

Use the full heading line, including its leading `#` characters, for a
section in the topic list. The reader skips fenced examples. Outline
results store the heading and its occurrence in that file so inserting a
paragraph above a result cannot redirect it to unrelated text.

A guide buffer can be visible in two splits. Each link starts a new view
with the invoking split’s history. The reader resolves the destination
before closing the current view. If either step fails, the current view
and its history stay intact. Run the [guide checks](integration-checks.md#verify-guides-and-shortcuts)
after changing this behavior.

The [dismiss action](../../lua/config/readonly.lua) closes the window
where the user pressed `q`. A split can share a report's buffer. The
[FileType handler](../../lua/config/autocmds/editing.lua) leaves an existing
local mapping alone and releases its own when a buffer changes to an
unrelated filetype. Keep Neovim's health handler so `q` can cancel a check.

### Scrollbar updates

`tests/scrollbar_spec.lua` attaches a UI and reads the rightmost cells in a
temporary repository and a standalone file. ScrollView owns the viewport,
search and diagnostics. [The scrollbar integration](../../lua/plugins/scrollbar.lua)
supplies the `latestchange` sign through a one-use Lua loader. The pinned
ScrollView initializes even disabled groups on a timer. Changing the startup
list alone would let a later toggle reactivate the leaking listener. The
replacement reads the buffer's `.` mark for eligible windows and refreshes
on the first Insert change and on exit. Remove the loader and sign together
when the bundled group handles cancelled inserts.

During an in-process restore, [AutoSession](../../lua/plugins/session.lua)
keeps the two unlisted `nofile` buffers ScrollView reuses for the bar and
signs. The plugin cannot redraw after those buffers are wiped. Test a
second restore and a new edit to rule out stale cells.

The config keeps a decoded snapshot for eligible files and drops it when Gitsigns
reports the buffer, the file changes names or the buffer unloads.

Test both `:edit missing.txt` and `:enew` followed by `:file missing.txt`.
Only the first fires `BufNewFile`. For the second, pair `BufFilePre` with
`BufFilePost` by buffer because `:saveas` can rename two buffers. Check
the rendered `+` after naming an edited draft without moving the cursor.
Both paths require `ENOENT` from `fs_lstat` for an empty comparison. A
dangling link still has a directory entry. Repeating a name with `:file %`
should preserve later hunks. Test a copy write from a clean renamed buffer
too. Its `modified` flag alone cannot identify the write destination.

For a late UI, run the file commands before `nvim_ui_attach`. The startup
listener records only the source of the comparison. The UI can snapshot
an unmodified read or save, or check a new path once. ScrollView sets its
default limits on a timer. Keep the startup limits in sync with the pinned
`autoload/scrollview.vim`. Shrinking an oversized startup file should never
reveal a deletion mark from an out-of-bounds snapshot.

Keep path checks out of redraws and run `vim.text.diff` only after an edit
settles. Test undo across a write, writing a copy and switching splits with
unsaved changes in both buffers.
Keep the equal-count move case when changing this integration. A hunk can
move without a new status summary. Check the idle refresh as well as the
Git event, and avoid building patches during ordinary scrolling.

### Which-key and temporary mappings

`tests/which_key_layout_spec.lua` renders the real popup at 100 columns.
The docs guard compares complete quoted leader chords to keycaps, including
punctuation in `<leader>f/` and `<leader>f:`. Keep each chord in one keycap.

Use `lua/config/mapping_owner.lua` for temporary buffer mappings. Keep one
owner per attachment lifetime and release it on detach. LSP clients share
one owner per buffer. `lua/config/lsp_bindings.lua` refreshes only affected
methods after Neovim processes a capability change. During `LspDetach`,
Neovim still lists the departing client. The same handler excludes that ID
when deciding which mappings and document highlights to keep. Test against
`tests/lsp_lifecycle_spec.lua`, including two clients and late registration.

A mapping can outlive its server's last usable request. During shutdown,
Neovim can still list a client as attached until its transport exits. Check
`client:is_stopped()` before using a delayed action or format response.
A rename can also preserve the buffer number and changedtick, so compare
the original document URI. Record detach immediately. A client may already
have reattached by the time the next scheduled callback runs. Before
Conform can wait for a formatter, cancel direct LSP formatting for that
buffer. The wait can deliver an old reply before another `BufWritePre`
listener runs. See the [clangd shutdown check](integration-checks.md#check-scoper-with-a-live-clangd).

Document plugin help with `:ConfigHelp <tag>` and add the exact tag and lazy
plugin name in `lua/config/guides.lua`. Verify the provider opens from a
fresh editor in `tests/workflow_guides_spec.lua`. The [test runner](testing.md#verify-test-dependencies-after-a-fork-update)
prepares missing help indexes in its verified cache. For an installed
editor, follow the [plugin help troubleshooting steps](../getting-started/context-help.md#read-a-guide-or-inspect-the-workspace).

## Updating keymap help

1. Edit [the printable guide](../cheatsheets/keymaps.html). Put each leader
   chord in a single `<kbd>` at the start of its key cell, followed by a
   description cell. A mention in an example cannot replace the action row.
   Use `<tr class="prefix">` for groups that only open a submenu.
2. Run `python3 scripts/keymap-index.py`. Inspect the diff in
   `docs/cheatsheets/keymaps.json` and stage it with the HTML. The picker
   and `:ConfigHelp keymaps` read this index without parsing HTML at runtime.
3. Run `make check-docs` on the working tree. With Python available, the
   [optional hook](testing.md#check-staged-files-before-committing) also
   checks the staged pair. If it reports a stale index, compare
   `git diff --cached -- docs/cheatsheets/keymaps.*` with the working files.

Keep printable styles in [layout.css](../cheatsheets/layout.css). Use local
fonts and avoid remote resources. Check narrow and wide windows, keyboard
focus on links and print preview. The local asset guard runs with `make check-docs`.

## Plugin manager boundaries

Start at [prepare_manager](../../lua/config/lazy.lua). The config must
decide which manager is safe to load before it can call any Lazy API.

| Situation | Code to follow | What to verify |
| --- | --- | --- |
| Existing maintained checkout | [lazy.lua](../../lua/config/lazy.lua) checks the entry point and fork help file. | The installer stays unloaded. Offline startup requires a prepared checkout. |
| First online launch | [lazy_install.lua](../../lua/config/lazy_install.lua) validates the pin, clones into a private sibling and moves the verified checkout into place. | A failed attempt cleans only its own files. A concurrent editor can safely finish first. |
| Recognized upstream checkout | [lazy_migration.lua](../../lua/config/lazy_migration.lua) checks ownership under a guard and supplies the installer's final move. | Check the old clone again after the download, keep its backup and release the guard before reporting a failure. |
| Git starts the editor | [install_git.lua](../../lua/config/install_git.lua) filters repository variables in the child process. | The original Git command must retain its own index, including staged changes. |

### Runtime paths and plugin reloads

Keep filesystem paths literal. [The bootstrap encoder](../../lua/config/runtime_path.lua)
quotes one directory before Lua can import the manager. Lazy includes
the selected profile by default. A checkout passed with `-u` outside
that profile needs an extra entry so a second scan can find its specs.

The fork preserves patterns and future directories when inserting plugins.
Neovim can still expand variables before it reads `init.lua` and interpret
the resulting directories as patterns during a native search. The
[profile launcher](../workflows/install-update-uninstall.md#runtime-path-expansion)
uses safe paths directly. In `--no-links` mode it stops before opening an
ambiguous profile. Never rely on a zero exit code to identify the checkout.

### First parser installation

Tree-sitter owns `stdpath("data")/site`. Lazy includes it in `runtimepath`
even while it is absent. Neovim caches only existing directories, so a
new parser can be present on disk and still invisible to a buffer.
[watch_first_install](../../lua/plugins/treesitter.lua) listens only when
the site is missing from the search results. The pinned installer fires
`User TSUpdate` before creating storage. On the next event loop turn, if
the directory exists, the handler removes itself and assigns the unchanged
option to refresh Neovim's cache. This preserves user entries and escaping.
Completion fires the same event, so it must leave the handler armed when
the directory is absent. Recheck that order on a Tree-sitter upgrade with
the [cold install test](../../tests/fixtures/cold_install.lua).

[The icon adapter](../../lua/config/icons.lua) records the background
listener created by the pinned devicons module. Reload removes only
that registration. Removing every callback with the same function could
also remove a user's listener.

### Inspect plugin state

`config.plugin_spec` reads `lazy.plugins()` and uses `lazy.plugin_state` for
installation, load and task state. `lazy.plugin_opts` resolves inherited
options. Its `peek` mode reads a copy without running option functions.
Use `install.write_lockfile = false` to protect the checkout on startup.
Run `tests/plugin_spec_spec.lua` and
`tests/lock_upgrade_spec.lua`. The latter and native smoke use local Git
remotes. Verify that automatic installation preserves pulled pins, an
immediate restore reads those pins and an explicit update can write the lock.

Check inherited options and functions before setup. Seed preflight must
fail if it cannot inspect plugins. Each `config.tool_intent.resolved()`
inventory reads a fresh plugin list. Each Mason installer uses its own
resolved options and checks the other installer for conflicts. A broken
parser override must leave both installers usable. Resolve enabled versions
and ranges once per package before checking Node. A duplicate entry without
a version still uses the merged range. See [tool selection rules](../configuration/tooling-configuration.md#conditions-version-pins-and-offline-installs).

During server setup, pass the aliases from `validate_installation` to
`configure_servers`. Pin checks and activation then agree even if the registry
refreshes later. Discard that mapping after setup. For Python, [tooling](../../lua/config/tooling.lua)
keeps the latest checked path and `PATH` per command. A working Windows
Store alias still needs a separate check for `venv` and `ensurepip` before
Mason can use it.

## Swap file ownership

For swaps, `lua/config/autocmds/swap.lua` handles collisions at open time.
`lua/config/swap.lua` reads headers and classifies entries for both cleanup and
diagnostics. Cleanup records metadata before reading each header. After
confirmation, `lua/config/swap_commands.lua` compares the file and header
with that snapshot and checks for a live owner again. Large-file checkpoints
also verify the source path in the header. Another swap from this same
process could belong to a different file. The final removal belongs to
`lua/config/swap_ownership.lua`. Run the process regression on a disposable
profile from the checkout root.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/fixtures/swap_ownership.lua
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/swap_ownership_spec.lua
```

The fixture replaces an approved swap with a real writer, checkpoints later
edits, stops that writer and recovers the new text with `nvim -r`. It runs in
Linux and Windows CI and the manual Windows and macOS smoke jobs. The Linux
spec also kills child cleaners after each filesystem transition on both
the deletion and restoration paths.

A final stat cannot bind a pathname unlink to the approved file. On Linux
`renameat2(RENAME_EXCHANGE)` and on macOS `renamex_np(RENAME_SWAP)` exchange
the current entry and an empty directory in one operation. Exclusive
`mkdir` reserves a private workspace. An open descriptor pins the inode.
After checking the acquired entry, cleanup either exchanges it back or
releases the public name with `rmdir` and unlinks only the private file.
A plain rename would let a third editor claim the name and lose its swap
when the displaced writer exits. On Windows `CreateFileW` denies concurrent
write and delete sharing during validation. `SetFileInformationByHandle`
marks that handle's file for deletion.

This requires LuaJIT FFI, native filesystem support and a trusted swap
directory. It protects against concurrent editors and cleaners, assumes
other programs leave the private directory and guard alone, and does
not ensure power-loss durability or serialize writes through existing
descriptors. Keep the [interrupted cleanup procedure](../workflows/swap-files.md#if-cleanup-was-interrupted)
in sync with changes to staging.
