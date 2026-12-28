# Running and troubleshooting CI

Open the failed job in GitHub Actions. Find the first failed step, expand its
log and look for the command and assertion in the annotations. Run the
matching check from the repository root.

| Failure | First local check |
| --- | --- |
| Lua style or lint | `make check` |
| Documentation or generated keymap index | `make check-docs` |
| Plugin source, branch or commit | `make check-dependencies` |
| Action pins | Run `make check-actions` offline. Check the commit and the update tag in the workflow before [refreshing pins](testing.md#update-github-actions). |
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

## Manual C++ checks

In **Actions → CI → Run workflow**, select **cpp** or use the CLI.

```sh
gh workflow run ci.yml --ref main -f cpp=large
gh run list --workflow ci.yml --event workflow_dispatch
gh run download RUN_ID --dir ../cpp-results
```

Replace `RUN_ID` with the matching run number shown by `gh run list`
(the numeric ID). Choose `smoke`, `large`, `stress`, `bare` or `direct`.
These run on Windows, Ubuntu and macOS Intel with a 30-minute job limit.
Use `-f cpp=alias` for the separate Windows short-path regression check.
The regular **stress** and **performance** checkboxes only apply with
**cpp** set to **none**. **include_tests** still enables the regular
suites. Collection is manual to avoid scheduled large builds.

Expect some setup steps to be skipped. `bare` uses Neovim and the C++
parser without the plugin cache. `direct` runs `clangd --check` without
Neovim, plugins or a parser build. These skips apply only to the C++ job.

Open the step summary or download each platform's 30-day
`performance-*` artifact. Each contains one `cpp.json`. Keep different runs in separate directories.
See [the comparison guide](performance.md#compare-c-revisions) for local
commands. The job uploads only report JSON, including partial measurements
when the workload fails. A setup failure can precede report creation.

- **Tool or cache error**. Check the requested executable and digest.
  Use a fresh dedicated cache online if offline verification rejects
  missing, edited or stale plugins. Keep private Neovim data separate.
- **Attachment or navigation failure**. Check `outcome.stage`, operation
  and visit number. Compare the same unit count with `--cpp bare`, then
  `--cpp direct` for compilation. A hover timeout can occur after rapid
  edits even while indexing advances. Keep the failed report. Successful
  request timings exclude unfinished requests.
- **Windows path differences**. Normal runs expand temporary paths. Check
  whether the server executable and explicit database passed verification.
  Inspect `launches` for the matching executable, known flags and database
  identity. If the alias run finds zero directory flags, clangd may still
  navigate by discovering the database on its own. This fails the launch
  assertion because Scoper did not explicitly select the database.
  Compare a canonical smoke run on the same revision.
- **Shutdown stall**. Inspect the last live checkpoint and survival counts.
  The runner waits for the server process, independently checks client
  removal, waits for editor exit and checks tracked descendants. Forced
  cleanup after a timeout still fails the run. Never terminate other
  editors or servers by name.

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

**Test a branch in one run.** Enable `include_tests` to run the regular
lint, host, Scoper and offline-seed suites alongside the native checks.
Leave it off when a push or pull request already covers those suites.
For a branch already pushed to GitHub, run this from its checkout.

```sh
gh workflow run ci.yml --ref "$(git branch --show-current)" -f include_tests=true -f stress=true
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

### Check a manual run

- [ ] In Actions, open the **workflow_dispatch** run for your branch.
  Compare its commit with the revision you pushed. If several runs are
  active, record the run ID before opening the logs.
- [ ] Check the Windows and macOS jobs and the Windows debugger fixture.
  Verify that the requested tests actually ran. A queued, skipped or
  cancelled job provides no test result.
- [ ] For a performance run, open the job summaries and download the
  matching artifacts. Expect one `benchmark.json` and `lifecycle.json`
  per completed benchmark job. Check the platform before comparing.

Each job writes tables to its summary. The `performance-*` artifacts retain
`lifecycle.json` and, when requested, `benchmark.json` for 30 days. Only
completed reports are uploaded. Keep platforms and runner architectures
separate when comparing results. See [paired editor measurements](performance.md#paired-editor-measurements)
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
CI reuses a dedicated plugin data cache. Preparation can download plugins.
The measured UI then runs with `NVIM_OFFLINE=1` and local Git transport only.
Language servers, Mason installs, parser downloads and native sorter builds
stay off during this check. Separate fixtures exercise tool installation.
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
benchmark editor has separate startup and workload deadlines. After a
reply, the editor has five seconds to exit following `qa!`. A shutdown
timeout identifies the phase, process ID and RPC reader state. For a
benchmark, `warm-0` primes the cache and `cold-2` is the cold run of the
second pair. Timeouts stop the test process tree. Warm plugin caches
matching the lockfile skip `Lazy restore` and its downloads.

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

Check that [DAP UI controls](../configuration/debug-terminal-configuration.md#dap-ui-fork-and-toolbar-lifecycle)
remain available after wiping and recreating the control buffer. The
`DAPUIControls` handler count should stay stable across cycles.

Neovim's [matchparen](https://github.com/neovim/neovim/blob/v0.13.0/runtime/lua/nvim/matchparen.lua#L54)
registers one-shot `SafeState` handlers. The blocking test loop delays
idle processing. The fixture fails if a queued one-shot matchparen handler
survives explicit `SafeState` delivery. Compare `matchparen_before_safe_state`
with `matchparen_after_safe_state` in the JSON report. New registrations
can change the count. Check other groups and ungrouped handlers separately.

## Automatic checks: execution bounds and failure visibility

These limits apply to the automatic jobs in `ci.yml`.

| Job | Maximum job time | Test/check step limit |
| --- | --- | --- |
| Lint and documentation | 10 minutes | 3 minutes for lint and format, 4 minutes for docs, action pins, reports and dependency checks |
| Action pins | Run `make check-actions` offline. Check the commit and the update tag in the workflow before [refreshing pins](testing.md#update-github-actions). |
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
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/config_spec.lua
```

`scripts/ci-run.py` streams child output with runner commands suspended.
It restores command processing before emitting bounded, escaped failure
annotations and preserves the exit code. Check the full log for context.
