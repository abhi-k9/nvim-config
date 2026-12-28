# Save and restore sessions

Save the text in your files first. Ctrl-s writes the current file and `:wa`
writes all changed files that have a writable destination. Give unnamed
drafts a filename. **A session saves the layout. It cannot recover unsaved
text, running terminals or debug sessions.** Restore only trusted sessions
because Neovim executes the saved script.

[Named layouts](#work-with-a-named-layout) · [Restart](#restart-in-the-same-layout) ·
[Delete](#delete-or-archive-a-layout) · [Automatic sessions](#control-automatic-sessions) ·
[Tabs and panels](#tabs-and-panels) · [Repair a session](state-files.md#sessions)

## Return to a project

By default [AutoSession](https://github.com/abhi-k9/auto-session) saves
eligible layouts on exit. Try this where [automatic sessions](#control-automatic-sessions)
are enabled. If you already have a layout you want to keep, use a
[separate name](#work-with-a-named-layout) for the trial.

- [ ] **Choose a directory.** Start `nvim .` there. In `:WorkspaceInfo`
  check **Global cwd**. You should see the project directory. Press `q`.
- [ ] **Prepare a layout.** Open two ordinary files in separate splits.
  Save changes and check `:ls!` for any drafts or modified buffers (`+`).
- [ ] **Save and check.** Press `<leader>wS` for the active layout. For a
  separate trial use `:AutoSession save trial` with an unused name instead.
  Press `<leader>wf`. Check that the picker lists the directory or name,
  then press Esc. If it’s missing, check `:messages` before quitting.
- [ ] **Reopen.** Leave the files open and quit with `:qa`. Start `nvim .`
  or `nvim` in the same directory. For a named layout choose it with
  `<leader>wf`. Both files and the splits should return. If they don’t,
  [check the saved layout](state-files.md#sessions) before saving over it.

The directory layout uses the **global** working directory. See
[which directory each feature uses](../configuration/search-session-configuration.md#changing-directories-after-startup).
Changing a search root or a Scoper rule leaves the session name unchanged.

| Shortcut | Target |
| --- | --- |
| `<leader>wS` | Save the active named layout, otherwise the global directory layout. |
| `<leader>wr` | Restore the global directory layout. |
| `<leader>wD` | Delete the global directory layout, even while a named layout is active. |
| `ZR` | Save once and [restart into the exact layout](#restart-in-the-same-layout). Requires eligible autosave and no unsaved edits. |
| `<leader>wf` | Choose a saved layout. Check the highlighted row before pressing `<C-d>` to delete it. |

**Closing the last file.** Quitting with only blank, unnamed, unmodified
listed buffers can delete the saved layout and its unchanged companions.
This applies only when automatic saving is allowed and the active script
still matches the version this editor saved or restored. Suppression,
a different directory target or a newer save from another editor protects
the layout. Run `:AutoSession disable` before quitting to keep it for later.

## Work with a named layout

Run `:AutoSession save weekly notes` to save a second layout in the same
project. Further unnamed saves follow that name. Use
`:AutoSession restore weekly notes` to reopen it. Bare `:AutoSession restore`
still targets the directory layout.

Use the saved spelling, including spaces. `one two` and `one%20two` refer
to different layouts. Avoid pairs such as `Layout` and `Layoutx` because
Neovim treats the second script as extra commands for the first.
See [missing or conflicting names](state-files.md#missing-or-conflicting-names).

Restoring a different session in the same editor keeps modified buffers,
including hidden ones. During restore with unsaved edits AutoSession temporarily
disables `'confirm'` so a silent session script cannot accept a write prompt.
If the script tries to re-edit a modified file, Neovim may report E37 and
auto-session may disable autosave after restoring only part of the layout.
Check `:ls!` and resolve the draft before retrying. Save edited contents
before quitting or keep the swap file for recovery.

## Restart in the same layout

Save your edits, including hidden buffers, before pressing `ZR`. It runs
`:AutoSession restart` and saves once before quitting. If the current layout
is named, the new editor restores that exact name and its review even when
a different session exists for the same directory. Disabled autosave, an
empty layout, a session filter, a veto or a write failure leaves you in
the current editor. Check `:messages`. A late failure can leave a new
script on disk with older companions.

The new editor waits up to five seconds for the previous process to exit
and verifies the session and companion files. A timeout, a new draft or a
changed file stops restoration and disables autosave. Save any drafts,
check the files and use `:AutoSession restore NAME` for a named session
or `:AutoSession restore` for the directory. Then run `:AutoSession enable`.

For a native restart without AutoSession, use `:restart`. This is also
available in excluded directories. Direct `:restart!` uses the usual
automatic policies without verifying the previous save. **`9ZR` forces
the outgoing editor to quit and can discard unsaved text.** It uses
that unverified path.

## Delete or archive a layout

- **Directory layout.** `<leader>wD` and `:AutoSession delete` target the global
  working directory even while a named layout is active.
- **Named layout.** Include the name, for example `:AutoSession delete weekly notes`.
  Deleting the active layout disables autosave until you enable it again
  or restart Neovim. Deleting another layout keeps the current autosave policy.
- **Choose from a list.** Open `<leader>wf`, then press `<CR>` to load the
  highlighted session or `<C-d>` to delete it. The picker and command remove the
  review, extra commands and optional session ShaDa only after deleting the
  script. If deletion fails, Telescope keeps the session selected. Fix the
  cause and press `<C-d>` again in the same picker.
- **Projects that no longer exist.** Prefer the session picker. If you
  must archive files by hand, quit all editors and copy the **entire**
  sessions directory first. Keep each layout with its extra commands,
  ShaDa and Diffview companions. Similar filenames can belong to different
  sessions.

A stale session can often be repaired by deleting just that session and saving
a clean layout. Deleting it does not fix a missing plugin or restore a deleted
source file. Keep useful sidecars and inspect the original error first.

Picker copies include only the layout. Choose a new name if the destination
has extra commands, ShaDa or a Diffview review beside it. If a different
editor has replaced the layout, check the new version before retrying.

## Control automatic sessions

Put the settings you need in [your local configuration](../configuration/customization.md)
and restart Neovim. For manual sessions, use this Lua example.

```lua
return {
  sessions = { auto_save = false, auto_restore = false },
}
```

`sessions.auto_save` and `sessions.auto_restore` default to `true`. Use
JSON booleans without quotes. A string such as
`"false"` or a JSON `null` warns and disables the affected automatic action.
Invalid `sessions.global_buffers` values keep tab-local buffers.
`:AutoSession save`, `restore`, `search` and `delete` still work.

### Opening files from the command line

Launching with filenames skips automatic restore. Automatic saving needs at least
two listed ordinary named file buffers (including new files) **or** two tabs.
Set `sessions.min_files` and `sessions.min_tabs` to finite numbers of at least
one, or use `false` to disable either condition. An invalid threshold warns and
disables that condition. Both `false` prevent file-argument autosaves.
Normal directory launches retain auto-session's own automatic save rules.

### Exclude directories or named layouts

By default the exact home, Downloads, configured temporary directory paths and
filesystem root are suppressed. Their subdirectories are not automatically
suppressed. Set `sessions.suppressed_dirs` to a list of non-empty path strings
to replace these defaults. Use `{}` in Lua or `[]` in JSON to clear them.
An invalid list warns and retains the defaults.
The config anchors relative entries to the global working directory. It
expands a leading `~` or environment variable first and resolves existing
aliases such as short temporary paths. On POSIX, a path like
`alias/../project/**` follows the symlink before stepping up to its parent.
AutoSession normalizes separators
and matches the entire path. A single `*` stays within one component.
Use `$PROJECT_ROOT/**` for descendants and list `$PROJECT_ROOT` separately
to suppress the root too. The matcher does not walk the directory tree.
Use `sessions.suppress` for literal comparisons when a name contains
environment or glob syntax.

Define `sessions.suppress` in `local.lua` to skip automatic saves,
empty-session cleanup and automatic restore. Return exactly `true` to
suppress an operation. Keep the function free of side effects. For example,
to manage a named layout manually, add this to your settings table.

```lua
sessions = {
  suppress = function(ctx)
    return ctx.session_name == "weekly notes"
  end,
},
```

Explicit save, delete and restore commands remain available.

- `ctx.cwd` is the current window or tab's working directory.
- For an automatic save or empty cleanup, `ctx.session_name` is `nil` for
  a directory session or the logical name for a named session.
- Automatic restore supplies the session's display name.

## Tabs and panels

By default each tab has its own buffer list. Use `<leader>fb` to see this
tab, `<leader>fB` to see all tabs and `<leader>bo` to
[move or share a buffer](../configuration/editing-ui-configuration.md#tab-and-buffer-overview).
AutoSession remembers the [order of named buffers](../configuration/editing-ui-configuration.md#buffer-navigation)
in each tab, even after `:tabmove`. Shared files can appear at different
positions. A pin applies in every tab containing that file. Older sessions
start from their single saved order. Unnamed drafts have no filename to
match on a fresh start.

If you move a file outside Neovim, rename the open buffer before saving
the layout. Restoring the argument list can reopen files you closed.

`sessions.global_buffers=true` disables scope.nvim at startup and skips the
scope-specific save/restore adapter. Shared buffers remain visible across tabs;
the all-tabs buffer picker falls back to the ordinary buffer picker. Existing
tab-scoped session metadata is ignored rather than applied as a global buffer
map. Change this setting before startup and restart Neovim. The DAP panel/layout
save protections and dirty-buffer protections remain in effect in either mode.

If you previously used upstream Scope, [restore the tested plugin versions](install-update-uninstall.md#update-an-installed-git-checkout)
and restart Neovim.

Older `ScopeState` data remains readable. If a tab change interrupts a restore
or the saved groups are invalid, inspect `:ScopeList` and your drafts before
saving the layout again. When Scope is unavailable, ordinary sessions still
work and the next save clears stale tab metadata.

### Neo-tree and debugger panels

By default Neo-tree opens alongside the saved layout. Closing the last editing window
with `:q`, `:close`, `Ctrl-w c` or `<leader>wc` leaves the sidebar open.
The next save keeps that file in its original tab while it still belongs
there. This also works after `:only` from the sidebar. The directory stays
in `:args` without adding a file to `H`, `L` or `<leader>fb`.

If a previous save kept only the directory and no file names, open a
file and quit normally to establish the layout for the next visit.

A manual save temporarily closes debugger panels without stopping the
debuggee. On success, failure or a late autosave veto, the visible layouts
return to their original tabs and focus returns to the editor or panel you
were using. This includes panels left open after debugging. Hidden layouts
stay hidden. Opening, closing or toggling panels while a save is finishing
cancels the earlier restore. Recovery also stops during shutdown, when
another debug session takes over or when DAP UI rebuilds its layouts. After a layout change,
use `<leader>du` to toggle the current panels.

A veto or failure during a mid-session save restores the Neo-tree sources
and debugger layouts the save closed. Each `:Neotree current` view returns
to its own split, even if a save hook moved focus. Closing the tree exposes
an editor buffer. A tab with just a sidebar can also gain a temporary
editor while the layout is saved. If a hook edits, renames or replaces
either buffer, recovery leaves it visible. Changing the line endings or
byte-order mark counts as an edit. Review the file before reopening
`:Neotree current`. A closed split stays closed.

On success the active tab's explorer stays closed and explorers in other
tabs reopen. Panels stay closed on exit.

For a missing [Git review](state-files.md#git-reviews), a
[failed restore](state-files.md#interrupted-saves-and-restores) or a
[busy session](state-files.md#competing-editors), check the files on disk
before saving over them. Maintainers can check the
[session integration](../development/integration-checks.md#checking-an-auto-session-upgrade).
