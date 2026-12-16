# Running and troubleshooting CI

Open the failed job in GitHub Actions. Find the first failed step, expand its
log and look for the command and assertion in the annotations. Run the
matching check from the repository root.

| Failure | First local check |
| --- | --- |
| Lua style or lint | `make check` |
| Documentation or generated keymap index | `make check-docs` |
| Plugin source, branch or commit | `make check-dependencies` |
| Full configuration | Rerun [the failing spec](#automatic-checks-execution-bounds-and-failure-visibility), then use `make test` if needed. |
| Benchmark report format or comparison | `make check-performance` |
| Standalone Scoper | `make test-scoper` |
| Offline installer | `make test-seed` |

See [testing and development](testing.md#testing) for prerequisites and
commands without Make. `make ci` combines the local checks. Windows and macOS
also have [manual native checks](#manual-native-smoke-and-stress-checks).

If **Install StyLua** fails at `curl` with HTTP 618, use **Re-run failed jobs**
to request the pinned release asset again. For a checksum mismatch, compare
the archive with the published release before changing the pin.

## Push batches and notifications

[CI](../../.github/workflows/ci.yml) runs for pushes to `main` or `master`
and for pull requests. Pushing several commits together starts one push run
at the new branch tip. Separate pushes start separate runs. A pull request
can also trigger its own run.

A newer run can cancel an older one on the same ref. Cancellations, reruns
and GitHub notification settings affect the number of emails you receive.
Check the Actions run history for the event and commit that started each run.

## Manual native smoke and stress checks

For startup, UI or plugin changes, open **Actions → CI → Run workflow**.
This runs the native checks on Windows and macOS plus the Windows debugger
fixture. Manual runs have their own concurrency group. They leave automatic
checks alone. Leave **stress** enabled to repeat 25 short cycles, or turn
it off for the basic smoke check.

You can also start a manual run with GitHub CLI.

```sh
gh workflow run ci.yml --ref main -f stress=true
```

**Collect performance reports.** Select **performance** to include Linux
and measure five cold/warm pairs on each platform. With **stress** enabled
this also runs 100 lifecycle cycles per editor. Disable stress to pair
benchmarks with one smoke cycle.

```sh
gh workflow run ci.yml --ref main -f stress=true -f performance=true
gh run list --workflow ci.yml --event workflow_dispatch
gh run download RUN_ID --pattern 'performance-*' --dir PATH_TO_RESULTS
```

Each job writes tables to its summary. The `performance-*` artifacts retain
`lifecycle.json` and, when requested, `benchmark.json` for 30 days. Only
completed reports are uploaded. Keep platforms and runner architectures
separate when comparing results. See [paired editor measurements](testing.md#paired-editor-measurements)
for units, comparison commands and profile limitations. Save runs at milestones
or before and after a suspected change. Scheduled collection is left off
because hosted hardware and images vary and repeated native installs cost
runner time. No timing cutoffs are used to infer regressions.

**Windows debugger check.** The eight-minute job runs with either stress
setting. It builds a C++ executable with MSVC and a full program database
(PDB) for debug symbols. It switches a live clangd client from Debug to
Release and back, checks duplicate compile commands and verifies that a
refresh keeps the existing client. It then launches CodeLLDB twice, checks
a source breakpoint and waits for normal exit. CI uses the pinned nvim-dap
revision and checks the CodeLLDB archive checksum. Measure launch speed on
your own program if it has a large PDB.

**Windows and macOS UI checks.** The UI smoke runner copies shipped config files into a disposable directory, ignores
private `local.lua`, isolates config/state/cache and reads the copied lockfile.
CI reuses a dedicated plugin data cache. Language servers, Mason package/parser
installation and native-sorter builds are disabled for this check. Optional
tool installation has separate existing regression coverage.
The fixture enables reduced motion, so Neovim handles scrolling and
the statusline uses a static dot for LSP progress when a server is active.

A MessagePack client [attaches a Neovim UI over RPC](https://github.com/neovim/neovim/blob/v0.13.0/runtime/doc/api.txt#L3788).
It reads redraw events without a physical terminal.

- The smoke check covers startup, literal filenames, Telescope filtering and
  cancellation, Neo-tree source switching, Scope session restore, Bufferline
  diagnostic counts and debugger panel widths.
- On Windows it also starts `cmd.exe` in a directory with spaces, brackets
  and an ampersand. It checks the working directory and verifies that
  exiting the shell returns focus to the source window.
- Stress mode repeats buffer, diagnostic, session and debugger operations.
  It checks for extra buffers, windows and config-owned `user_*` autocommands
  after warmup. The report includes callback counts, Lua memory and elapsed
  time for comparison. Long-running leaks, physical terminal rendering and
  network shares need separate checks.

**If memory rises with the explorer open**, compare the same layout
after warmup and after closing the panels. A stable Lua heap can coexist
with growing native undo history. In a rendered Neo-tree buffer,
`:setlocal undolevels?` should show `-1`. Zero still keeps one change,
which can collect highlight positions across many redraws. Check for
custom `event_handlers` that replace the shipped `after_render` handler.
Run `tests/explorer_render_history_spec.lua` with the
[host runner](testing.md#testing) to verify the tree and the adjacent
file's undo history. Never clear the file's undo history to test this.

**Time limits.** The portable job allows 20 minutes, including five for
the lifecycle step and seven for optional measurements. Plugin preparation
allows 180 seconds. The default UI check allows 45 seconds including 15 for
the loop. At 100 cycles those budgets increase to 90 and 60 seconds. Each
benchmark editor has a separate startup and workload deadline. Timeouts
stop the test process tree. Warm plugin caches matching the lockfile skip
`Lazy restore` and its downloads.

On Windows and macOS the separate six-minute installer step builds an offline archive with the
locked plugins, Mason StyLua and Lua and JavaScript parsers. It restores
over known files, verifies the backup and checks the restored tools with
outbound access blocked. Windows also removes and reinstalls the restored
JavaScript parser.

**Run the UI check locally.** Use Git, Neovim 0.13.0 or newer and Python 3.
The test client needs MessagePack.

```sh
python -m pip install msgpack==1.2.1
python scripts/portable-smoke.py --stress
python scripts/portable-smoke.py --stress --cycles 100 --json-out lifecycle.json
python scripts/performance.py lifecycle.json
```

Use `python3` where that is the Python executable. Add `--data-home PATH` to reuse
a **dedicated test** data directory; never point it at your ordinary Neovim data,
because preparation can restore plugin checkouts to the repository's pins. Omit
`--stress` for one measured cycle, or pass `--nvim PATH` for another editor build.
Fresh runs without a data cache download plugins again. The default test suite
does not discover this manual fixture as a spec.

**Read the resource checkpoints.** Use `--cycles 1` through `--cycles 200`
with `--stress`. Compare `before` and `after` with the same warmed panels.
The report also samples cycles 1, 5 and every 25, then panel close and
explicit idle delivery. In-loop samples can include pending callbacks.
Inspect `groups`, `ungrouped` by event and callback site, timer counts,
Lua-visible libuv process handles, live terminal jobs and LSP clients.
Process handles cover luv, while terminal counts use Neovim job channels.
Heap is sampled after Lua collection. RSS includes native allocations and
retained allocator pages. Check for a sustained increase over successive
checkpoints and reproduce with more cycles before diagnosing a leak.

Neovim 0.13 [registers a diagnostic cleanup callback](https://github.com/neovim/neovim/blob/v0.13.0/runtime/lua/vim/diagnostic/_store.lua#L12)
when diagnostics first touch a buffer. A recreated `dap-repl` can acquire
one registration after warmup. Inspect `diagnostic_handlers` in the log
or `diagnostic_buffers` in the samples to identify the buffer and filetype.
Each sampled registration must have a valid buffer and a unique owner.
The fixture also checks stable DAP controls and config groups, buffer and
window counts, terminal teardown and zero LSP clients.

The first short run exposed repeated `BufWinLeave`/`WinClosed` registration in
the pinned DAP UI control panel (`DAPUIControls`, 4 to 30 entries over 25 cycles). The
[registration site](https://github.com/rcarriga/nvim-dap-ui/blob/cc9dd33aade7f20bae414d0cba163bc60d4d4b43/lua/dapui/controls.lua#L46)
creates new handlers when the panel re-enters its buffer. The config now uses
[the DAP UI fork](../configuration/debug-terminal-configuration.md#dap-ui-fork-and-toolbar-lifecycle)
with a native fix; the temporary local adapter has been removed. The check
requires stable `DAPUIControls` handler counts and exercises toolbar presence
after a control buffer is wiped and recreated. Keep this check when updating
the fork or switching back to a fixed upstream revision.

On Neovim 0.12.6 the blocking RPC accumulated 6, 30 and 150 ungrouped
`SafeState` handlers after 1, 5 and 25 cycles. The bundled
[`matchparen.vim` BufWinEnter handler](https://github.com/neovim/neovim/blob/v0.12.6/runtime/plugin/matchparen.vim#L29)
registers a one-shot callback each time. Closing the panels retained all 150.
Delivering `SafeState` explicitly at the end consumed them. The runner reports
event and callback counts at both boundaries so other growth remains visible.

On 0.13.0 the same 25-cycle fixture recorded 150 additional entries in the
`matchparen` group and no ungrouped growth. DAP UI control handlers stayed at
four. The bundled Lua implementation registers its one-shot `SafeState`
callback in that group. Compare the loop count with
`matchparen_after_safe_state` in the JSON report. In the 25-cycle Linux run,
60 registrations grew to 210 and fell to 10 after the simulated idle event.
[Neovim matchparen](https://github.com/neovim/neovim/blob/v0.13.0/runtime/lua/nvim/matchparen.lua#L54)

## Automatic checks: execution bounds and failure visibility

These limits apply to the automatic jobs in `ci.yml`.

| Job | Maximum job time | Test/check step limit |
| --- | --- | --- |
| Lint and documentation | 10 minutes | 3 minutes for lint and format, 4 minutes for docs, action pins, reports and dependency checks |
| Full configuration | 20 minutes | 10 minutes tests |
| Scoper, each OS | 10 minutes | 5 minutes for specs, 2 minutes each for plugin fetch, Git paths and Windows fixtures |
| Python seed tests, each OS | 5 minutes | 3 minutes tests |

If **Fingerprint locked plugin checkouts** fails, run
`python3 scripts/audit-dependencies.py offline --json`. Resolve any alias,
branch or commit mismatch before retrying. No plugin cache is restored on
an invalid inventory. For a valid lock with a cached checkout mismatch,
see [test dependency verification](testing.md#verify-test-dependencies-after-a-fork-update).

The Lua harness allows 60 seconds per spec process. If initialization throws in
`tests/minimal_init.lua`, the child prints the traceback and exits before running
the spec. To isolate an initialization failure, run the command below from
the checkout root. Replace `tests/config_spec.lua` with the failing spec.

```sh
nvim --headless --noplugin -u NONE -l tests/run.lua tests/config_spec.lua
```

`scripts/ci-run.py` streams the complete command output, preserves its exit code,
and adds bounded, escaped failure details to GitHub annotations. This makes a
failed assertion visible in the run summary as well as the full log.
