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
| Inspect the active profile, including unopened files | `:PBList` |
| Clear the active profile and live breakpoints | `<leader>dX` |

Press Esc or Ctrl-C at any prompt to discard all answers. Leaving both
condition fields empty or submitting an empty log message also cancels.
In `:PBEdit`, delete a field to clear it. Clear all three fields to keep an
ordinary breakpoint.

The mappings and prompt commands check the original cursor, window, buffer,
filename, text, project, profile and breakpoint after each answer. A change cancels
the edit. Check the location before trying again. During Run to Cursor, wait
for the debugger to restore the original markers before changing breakpoints.

## Breakpoint profiles

Press `<leader>ds` or run `:PBProfiles` in the source window. Existing
breakpoints are in **Default**. To try another set, choose **Save active as**
to copy the collection, or **Create empty** to start fresh. Then select
the name and **Activate**. Creating a profile leaves the original active.

- `:PBProfileCurrent` shows the selection remembered for this working directory.
  `:PBProfilePrevious` switches back and `:PBProfileDefault` returns to Default.
- Finish debugging before switching. If you changed projects while choosing,
  reopen the picker in the intended directory.
- `:PBProfileInspect Startup` lists a profile named Startup in quickfix without
  activating it. `:PBList`, `:PBExport` and `<leader>dX` use the active profile.
- If the index or a selected snapshot is damaged, keep the files together.
  Export pending edits privately and follow the plugin's
  [profile recovery and downgrade steps](https://github.com/abhi-k9/persistent-breakpoints.nvim/blob/main/doc/reliability.md#profile-recovery-and-downgrade).

## Inspect and repair breakpoints

- `<leader>dx` lists live DAP breakpoints. Use `:PBList` for the active
  profile, including files marked `[unloaded]` and lines marked `[unresolved]`.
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

The [debugger spec](../../lua/plugins/dap.lua) loads the plugin on the first
file read, breakpoint command or mapped edit. Setup restores open files.
Subsequent reads and session restores pick up newly loaded files. AutoSession
also refreshes breakpoints after Scope restores hidden buffers. If file-read
events were skipped and a mapping warns about pending records, review any
live signs and run `:lua require("persistent-breakpoints.api").load_breakpoints()`.
A live sign takes precedence over saved fields at the same line.

Mappings save immediately. Writes, unloads and exit capture moved signs in
tracked files. The adapter determines which conditions, hit counts and log
messages it supports. Use a mapped edit to start tracking a new file.
Direct DAP edits in tracked files can persist on write, unload or exit.

**Which project owns my breakpoints?** Run `:pwd` in the source window.
The effective working directory, including any `:lcd` or `:tcd` override,
selects one store for the editor independently of Scoper and the launch
root. An active debug session defers switches. Edits still belong to the
original project until the session ends and the switch succeeds.

### Renames and copies

A confirmed file move transfers breakpoints to an unused path. Saving a copy
with `:saveas new.py` keeps the original list and copies the breakpoints after
the write. If `:file b.py` would take over another file's records, both lists
stay intact. F9 and the prompt mappings pause for the renamed buffer.
Check `:PBList`. Restore the name with `:file a.py` or use `:saveas` with a
fresh name. To edit the destination, preserve unsaved text, then use
`:bwipeout` and reopen it. Old signs can survive `:edit!` or `:bunload`.

## Recover a failed workspace switch

Suppose you switch from A to B with `:cd`, a window or tab change, or a
session restore. If saving A or reading B fails, the warning names A as the
retained owner. F9, `<leader>db`, the prompted mappings and `<leader>dX` are
blocked. The same rule applies to commands and Lua calls. Clear reports
success only after the owned store accepts the empty list.

1. [ ] Run `:pwd` in the source window. `:PBList` shows A's retained snapshot and
   `:PBDiff` compares it with A's saved data. Use `:PBExport {new-file}` to
   keep a recovery copy before closing the editor. Confirm the export
   exists and contains A’s expected paths and breakpoint conditions.
2. [ ] Return to A to keep working there. Review direct DAP edits before leaving.
   To include untracked files with live signs, run
   `:lua require("persistent-breakpoints.api").store_breakpoints()` in A.
   Check `:PBDiff` for any changes still waiting to be saved.
3. [ ] To enter B, resolve the reported problem first. Back up damaged JSON
   before repairing it. For a concurrent edit in A, follow the conflict
   instructions below. In B, retry with
   `:lua require("persistent-breakpoints.api").load_breakpoints()`.
   A directory or session refresh also retries the switch. Run `:PBList`
   again. Expect B’s snapshot, possibly empty. If the warning still names
   A, keep the recovery copy and leave both stores intact.

## Storage and migration

Back up `stdpath("data")/nvim_checkpoints/` before migration or rollback.
Use `<leader>dX` to clear the active profile. Deleting its versioned file
can expose older legacy entries. See [state files](state-files.md#breakpoints)
for platform paths and the [plugin's storage guide](https://github.com/abhi-k9/persistent-breakpoints.nvim/blob/main/doc/reliability.md#storage-and-migration)
for the format, migration and rollback steps.

## Failure recovery and multiple editors

**Keep the editor open if a save fails.** Pending changes remain in memory.
After fixing a temporary error, repeat a failed clear or retry a pending save
with `:lua require("persistent-breakpoints.api").store_breakpoints()`.

- **Another editor saved first.** Run `:PBDiff` in the rejected editor. Export
  with `:PBExport {new-file}` and wait for confirmation before closing.
  Use an unused filename in an existing private backup directory outside
  version control. The export includes absolute paths, conditions and log
  messages. Compare it with the winning store's `breakpoints` map.
- **Startup reported a damaged store.** Export pending edits before quitting.
  Back up and repair the damaged file, then reopen the project. A dirty editor
  that failed its initial load cannot save over a repaired store.
- **A lock remains after an interruption.** Close all relevant editors, back
  up the directory and remove only confirmed stale lock or temporary files.
  Check the [recovery guide](https://github.com/abhi-k9/persistent-breakpoints.nvim/blob/main/doc/reliability.md#failure-recovery-and-multiple-editors)
  for details.
