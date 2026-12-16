# Reliable breakpoint persistence

The [breakpoint plugin](https://github.com/abhi-k9/persistent-breakpoints.nvim)
saves breakpoints by project. Toggle one in a file, quit Neovim and reopen
that file from the same working directory to see its marker again. Open this
guide in Neovim with `:ConfigHelp breakpoints`. Use
`:ConfigHelp persistent-breakpoints` for the plugin's commands and Lua API.

| Task | Shortcut or command |
| --- | --- |
| Toggle a breakpoint at the cursor | F9 or `<leader>db` |
| Set a condition, a hit count or both | `<leader>dB` |
| Log a message when execution reaches this line | `<leader>dP` |
| List active debugger breakpoints | `<leader>dx` |
| Inspect the saved project, including unopened files | `:PBList` |
| Clear all active breakpoints and save the empty project list | `<leader>dX` |

Press Esc or Ctrl-C at any prompt to discard all answers. Leaving both
condition fields empty or submitting an empty log message also cancels.
In `:PBEdit`, delete a field to clear it. Clear all three fields to keep an
ordinary breakpoint.

The mappings and prompt commands check the original cursor, window, buffer,
filename, text, project and breakpoint after each answer. A change cancels
the edit. Check the location before trying again. During Run to Cursor, wait
for the debugger to restore the original markers before changing breakpoints.

## Inspect and repair breakpoints

- `<leader>dx` lists live DAP breakpoints. Use `:PBList` for the project
  snapshot, including files marked `[unloaded]` and lines marked `[unresolved]`.
- To move an unresolved breakpoint, open its file, put the cursor at the new
  location and run `:PBEdit 42` if 42 was the saved line. Accept or edit the
  existing fields. Use `:PBRemoveUnresolved 42` to drop that entry instead.
- `:PBEdit` edits the breakpoint at the cursor. If a line join combines
  conflicting signs, export the last good snapshot before choosing the fields
  to keep.
- In the DAP UI Breakpoints pane, `e` edits fields and `g/` filters rows.
  The project store saves active signs. Disabling one with `t` removes its
  active sign, so re-enable it before writing, unloading or quitting if you
  want it saved. The separate DAP UI breakpoint store is off by default.

## Lifecycle and debugger contract

The [debugger spec](../../lua/plugins/dap.lua) loads the persistence plugin
on the first file read, breakpoint command or mapped edit. Setup reads the
project store once and restores breakpoints in files already open. Later,
`BufReadPost`, `BufWinEnter` and `SessionLoadPost` check for newly loaded
files. AutoSession also refreshes after scope.nvim restores hidden buffers.
Repeated events reuse the same project data. The plugin treats JSON as data
and never opens a file just because its path appears there.

Mapped changes save immediately. When you write or unload a tracked buffer
or exit Neovim, the plugin records moved lines and buffer renames. It skips
unchanged data and cannot detect external renames of unopened files. Each
record keeps `line`, `condition`, `hitCondition` and `logMessage`. Adapter
IDs, verification results and buffer numbers last only for the session.

A confirmed file move transfers breakpoints to an unused path. Saving a copy
with `:saveas new.py` keeps the original list and copies the breakpoints after
the write. If `:file b.py` would take over another file's records, both saved
lists stay intact. F9 and the prompt mappings pause for the renamed buffer.
Use `:PBList` to inspect the saved entries. Restore the original name with
`:file a.py` or use `:saveas` with a fresh name. To open the destination
itself, preserve any unsaved text first, then use `:bwipeout` and reopen it.
A reload with `:edit!` can retain signs from the previous file.

Conditional breakpoints, hit counts and logpoints require support from the
selected debug adapter.

**Which project owns my breakpoints?** Run `:pwd` in the source window.
The effective working directory, including any `:lcd` or `:tcd` override,
selects the store independently of Scoper and the debugger's launch root.
The plugin resolves existing roots with `realpath` and preserves case.
Aliases that still resolve to different paths can produce separate stores.
The plugin handles paths directly, including Windows drives and network
shares. It rejects relative filenames and embedded NUL bytes.

While the debugger is active, changing directory triggers a warning.
Breakpoint edits still belong to the original project. After termination
or disconnect, a scheduled refresh or the next buffer or directory event
checks which project to load. Closing or keeping debugger panels open does
not determine ownership.

Direct calls to nvim-dap in untracked files stay outside automatic
persistence. In tracked files, changes made through the DAP UI or direct
calls can be saved on write, unload or exit. Avoid relying on them for
temporary breakpoints. If a saved line now falls past the end of a file,
the plugin warns and keeps that file's stored data.

## Recover a failed workspace switch

Suppose you switch from A to B with `:cd`, a window or tab change, or a
session restore. If saving A or reading B fails, the warning names A as the
retained owner. F9, `<leader>db`, the prompted mappings and `<leader>dX` are
blocked. The same rule applies to commands and Lua calls. Clear reports
success only after the owned store accepts the empty list.

1. Run `:pwd` in the source window. `:PBList` shows A's retained snapshot and
   `:PBDiff` compares it with A's saved data. Use `:PBExport {new-file}` to
   keep a recovery copy before closing the editor.
2. Return to A to keep working there. Review direct DAP edits before leaving.
   To include untracked files with live signs, run
   `:lua require("persistent-breakpoints.api").store_breakpoints()` in A.
3. To enter B, resolve the reported problem first. Back up damaged JSON
   before repairing it. For a concurrent edit in A, follow the conflict
   instructions below. In B, retry with
   `:lua require("persistent-breakpoints.api").load_breakpoints()`.
   A directory or session refresh also retries the switch.

## Storage and migration

Storage is `stdpath("data")/nvim_checkpoints/v1-<sha256-root>.json`:

```json
{
  "version": 1,
  "root": "/absolute/canonical/project",
  "breakpoints": {
    "/absolute/source.cpp": [
      {"line": 42, "condition": "x > 0", "hitCondition": ">= 5", "logMessage": "x={x}"}
    ]
  }
}
```

Empty maps/lists may encode as `[]`; both empty representations are accepted.
Absent, empty and explicit clear differ: absent state can import legacy data;
an existing versioned empty store always takes precedence. Unknown schema,
wrong root, malformed fields/lines, relative names, symlink/nonregular files
and files over 4 MiB are rejected.

When no versioned store exists, the cwd-derived legacy JSON is read/validated.
The first successful mutation writes and verifies the new copy. **Legacy bytes
are never rewritten or removed.** A changed legacy source during migration
rejects saving. Old filename collisions cannot be disambiguated: inspect imported
markers when projects had colliding names. Other cwd aliases and custom legacy
`save_dir` overrides require manual review; no speculative scan imports other
projects. The plugin retains `setup({save_dir = ...})` for custom storage. Update old
Lazy overrides to the fork owner; do not install both repositories. Do not mix old/new editors during migration.

For rollback, close editors, back up the checkpoint directory, restore the
previous config/lockfile and run `:Lazy restore`. Legacy originals remain usable.
New edits exist only in versioned files: review and copy the `breakpoints` map
to the appropriate backed-up legacy JSON to retain them. Never blindly overwrite
an ambiguous legacy filename; retain new files until rollback is verified.

## Failure recovery and multiple editors

New directories use POSIX 0700 and files 0600. Existing permissions and Windows
ACLs are not rewritten. Store-file symlinks are rejected; a symlink at the writable
directory blocks saving. Parent directories are trusted user storage, not a
sandbox against a process running as the same OS user.

Saving exclusively creates `<store>.lock` and compares current bytes with this
instance's baseline. The plugin writes, flushes, closes and verifies a unique
sibling file before renaming it over the destination. There is no
delete-old-file fallback on Windows.
Partial writes complete or fail without replacing the previous store.

**Keep the editor open if a save fails.** Your pending edits stay in memory.
Later changes, writes and exit retry transient failures. Once you fix a
temporary problem, retry with
`:lua require("persistent-breakpoints.api").store_breakpoints()`.
If another editor changed the store, follow the comparison steps below.

If a clear fails, live breakpoints stay active. Retry the clear after resolving the
storage error. Project names containing literal environment references such as
`$PROJECT` now get their own store. If an older version expanded the name,
inspect the old project's snapshot before moving any breakpoints. Its store may
also contain breakpoints from the directory with the expanded name.

If another editor saved first, keep the editor with the rejected save open.
Use `:PBDiff` there to compare the on-disk and in-memory entries in quickfix.
Run `:PBExport <file>` there and choose an unused filename in an existing
backup directory. Use Tab to complete paths with spaces. Wait for the success
message before quitting. If the export fails, choose another path and retry.
The command leaves both the shared store and your pending edits intact.

The exported JSON contains the file-to-breakpoints map. After closing both
editors, back up the winning store and compare its `breakpoints` field with
the export to reconcile the changes.

Corrupt files are not automatically deleted or replaced by empty maps: back up,
repair JSON or restore a reviewed backup. If startup warned “Store left untouched”
and a mapped edit then reports “repair it before saving”, export those pending
edits with `:PBExport <file>` before quitting. Repair or restore the versioned
file and reopen the project. A save retry in the same dirty editor still uses
the failed load and cannot adopt the repaired file. Deleting versioned files can expose
older legacy state again; use `<leader>dX` to clear the owned project's state.

Interrupted writers may leave `.lock` / `.tmp-*` siblings. They are never stolen
or imported automatically. Stop all relevant editors, back up and inspect the
directory, then remove only stale lock/temp files. File fsync is performed, but
parent-directory fsync is not: power-loss durability is not guaranteed.
Network shares and Windows antivirus/rename interference require native testing.
