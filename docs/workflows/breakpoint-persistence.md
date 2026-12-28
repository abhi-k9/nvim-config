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
| Manage profiles | `<leader>ds` or `:PBProfiles` |
| Switch to the previous profile | `<leader>dS` or `:PBProfilePrevious` |
| Return to Default | `<leader>dD` or `:PBProfileDefault` |
| List live debugger breakpoints | `<leader>dx` |
| Inspect the active profile, including unopened files | `<leader>dq` or `:PBList` |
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

Open this section with `:ConfigHelp profiles`. Each project starts with its
existing breakpoints in **Default**. Finish debugging before switching.
In the source window, check `:pwd` and run `:PBProfileCurrent`.

Once persistence loads, `:WorkspaceInfo` shows the active profile under
**Debugger**. The name comes from the breakpoint plugin. Changing the
launch root or Scoper build does not select a profile. During a deferred
project switch the previous project still owns the breakpoints.

1. In Default, press `<leader>ds` and choose **Save active as**. Name the copy
   `Startup`. Press `<leader>ds` again and choose **Create empty** for a
   second profile named `Rendering`.
   Neither action changes the active profile.
2. Reopen the picker, choose **Startup (inactive)** and then **Activate**.
   Toggle a breakpoint with F9. Switch to Rendering with `:PBProfileUse Rendering`.
   Run `:PBProfileInspect Startup` to check the copy without switching.
3. Restart Neovim in the same directory. Rendering is still active.
   Press `<leader>dS` to return to Startup and again to go back to Rendering.
   Press `<leader>dD` to restore the original Default collection.

Switching saves pending edits first. If the plugin reports untracked live
breakpoints, review them with `<leader>dx` and use `:PBProfileSave` to
include them before switching. If the project changes while the picker is
open, reopen it in the intended directory.

**Clear affects only the active profile.** Check `<leader>dq` first.
`<leader>dX` immediately clears live and saved entries, including unopened
files. It names the profile only after verifying the clear and saving it.
`:PBExport` also covers only the active profile. For a damaged index or
snapshot, back up the entire directory and follow the plugin's
[profile recovery and downgrade steps](https://github.com/abhi-k9/persistent-breakpoints.nvim/blob/b7dea7b16afeb1fe917541b7d8ea090be83cffbb/doc/reliability.md#profile-recovery-and-downgrade).

## Inspect and repair breakpoints

- `<leader>dx` fills the quickfix list with live DAP breakpoints and opens
  it in Trouble or the native quickfix window. An empty list gives a message
  without opening a window. Use `<leader>dq` to check the active profile,
  including files marked `[unloaded]` and lines marked `[unresolved]`.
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
also refreshes breakpoints after Scope restores hidden buffers, even if you
have not yet used a breakpoint command. A saved entry stays pending until
the file loads and DAP can place its sign. If a sign is still missing,
review `<leader>dq`, correct the problem and run
`:lua require("persistent-breakpoints.api").load_breakpoints()`. A live sign
takes precedence over saved fields at the same line. If a replacement failed,
check the original fields before retrying the edit.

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
blocked. The same rule applies to commands and Lua calls.

1. [ ] Run `:pwd` in the source window. `<leader>dq` shows A's retained snapshot and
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
for platform paths and the [plugin's storage guide](https://github.com/abhi-k9/persistent-breakpoints.nvim/blob/b7dea7b16afeb1fe917541b7d8ea090be83cffbb/doc/reliability.md#storage-and-migration)
for the format, migration and rollback steps.

## Failure recovery and multiple editors

**Keep the editor open if a save fails.** Pending changes remain in memory.
After fixing a temporary error, repeat a failed clear or retry a pending save
with `:lua require("persistent-breakpoints.api").store_breakpoints()`.

- **A switch or clear failed.** The plugin tries to restore the previous
  signs. If restoration also fails, edits freeze. Export the retained
  snapshot privately with `:PBExport {new-file}` and restart Neovim.
- **Another editor switched profiles.** Each editor keeps its loaded selection.
  If you have no pending edits, adopt the latest selection with
  `:lua require("persistent-breakpoints.api").reload_breakpoints()`.
- **Another editor saved first.** Run `:PBDiff` in the rejected editor. Export
  with `:PBExport {new-file}` and wait for confirmation before closing.
  Use an unused filename in an existing private backup directory outside
  version control. The export includes absolute paths, conditions and log
  messages. Compare it with the winning store's `breakpoints` map.
- **Startup reported a damaged store.** Export pending edits before quitting.
  Back up and repair the damaged file, then reopen the project. A dirty editor
  that failed its initial load cannot save over a repaired store.
- **The project lock changed during a save.** Export pending edits with
  `:PBExport {new-file}` before closing. A different writer may own the
  replacement lock. Never remove a live lock.
- **A lock or an unreferenced snapshot remains.** Close all relevant editors
  and back up the directory. Check the profile index before removing a
  snapshot. Remove only confirmed stale locks or temporary files.
  Check the [recovery guide](https://github.com/abhi-k9/persistent-breakpoints.nvim/blob/b7dea7b16afeb1fe917541b7d8ea090be83cffbb/doc/reliability.md#failure-recovery-and-multiple-editors)
  for details.
