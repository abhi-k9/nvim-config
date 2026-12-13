# Running and troubleshooting CI

Open the failing job in Actions and check its annotations for the command and
error. To reproduce a full-config failure locally, run `make test` from the
checkout. For lint, formatting, documentation and all suites, run `make ci`.

If **Install StyLua** fails at `curl` with HTTP 618, use **Re-run failed jobs**
to request the pinned release asset again. A checksum mismatch is a separate
failure: compare the archive with the published release before changing the pin.

## Push batches and notifications

The workflow starts for a push to `main`/`master` and for pull-request events.
A single push containing several commits normally creates one push-triggered
workflow run at the new branch tip, not one run per commit. Separate pushes
create separate runs; a branch with a pull request can also have a distinct
pull-request run. GitHub notification preferences and job reruns affect how many
emails you receive, so email counts do not directly count commits or pushes.

Concurrency cancels a superseded run on the same ref. It does not combine
separate pushes into a single event, and a cancellation can itself be reported.
Batching related commits into one push therefore reduces redundant runs.

## Manual native smoke and stress checks

Use **Actions → CI → Run workflow** when changing startup, UI integration or
plugin pins. This dispatch runs the Windows and macOS smoke jobs and the Windows
debugger fixture described below. There is no schedule and these jobs do
not run on pushes or pull requests. Manual and automatic runs have separate
concurrency groups. Leave **stress** enabled for 25 short lifecycle cycles, or
disable it for the basic smoke check. With GitHub CLI:

```sh
gh workflow run ci.yml --ref main -f stress=true
```

A separate Windows job on the same dispatch builds a small C++ executable with
MSVC and a full PDB. It switches a live clangd between Debug and Release
and back, verifies duplicate retained commands and checks that warm automatic
refreshes preserve the client. It then tests two
CodeLLDB launches against a source breakpoint, including normal process exit.
It uses the lockfile revision of nvim-dap and a checksum-pinned CodeLLDB archive.
This eight-minute job runs even with stress disabled. Its small fixture checks
correctness; launch times for large production PDBs still require local testing.

The UI smoke runner copies shipped config files into a disposable directory, ignores
private `local.lua`, isolates config/state/cache and reads the copied lockfile.
CI reuses a dedicated plugin data cache. Language servers, Mason package/parser
installation and native-sorter builds are disabled for this check. Optional
tool installation has separate existing regression coverage.
The fixture enables reduced motion, so Neovim handles scrolling and
the statusline uses a static dot for LSP progress when a server is active.

A small MessagePack client [attaches a Neovim UI over RPC](https://github.com/neovim/neovim/blob/v0.13.0/runtime/doc/api.txt#L3788), consuming redraw
events without a physical terminal. Checks exercise startup, a literal filename,
Telescope filtering of two named buffers and focus after cancellation,
Neo-tree source switching, the real scope.nvim session bridge, cached
Bufferline diagnostic counts across restore and wipeout, and DAP panel open/close with sidebar width
preservation. On Windows the horizontal terminal mapping also starts `cmd.exe`
in a directory containing spaces, brackets and an ampersand. The check sends
a command, verifies the reported directory and waits for shell exit to return
focus to the source window. The stress phase repeats buffer/diagnostic/session/DAP lifecycles
and checks for accumulating buffers, windows or config-owned `user_*`
autocommands after warmup. Total callback growth, Lua heap size and elapsed time
are reported, without fragile machine-speed or heap
threshold assertions. This short check does not establish absence of long-term
leaks, physical terminal rendering, debugger adapter correctness or network-share
behavior.

Bounds: **180 seconds** for cold plugin preparation, **45 seconds** for the UI
check, a **15-second** cycle-loop budget, **4 minutes** for the Actions check step
and **12 minutes** for each complete job. A separate six-minute step builds a
native seed from the full plugin lock, Mason StyLua, and Lua and JavaScript
parsers. It restores the archive over recognizable destination files, checks the
backup, starts the restored editor and exercises the tools with outbound access
blocked. Windows also uninstalls and reinstalls the ZIP-restored JavaScript parser. The jobs run in parallel. Timeouts fail
and terminate the owned Neovim process tree; there is no automatic retry.
Warm caches already at the lockfile revisions skip `Lazy restore` and its fetches.

Locally, use Python 3, Git and a supported Neovim. The extra Python dependency is
test-only and is never needed by the editor:

```sh
python -m pip install msgpack==1.2.1
python scripts/portable-smoke.py --stress
```

Use `python3` where that is the Python executable. Add `--data-home PATH` to reuse
a **dedicated test** data directory; never point it at your ordinary Neovim data,
because preparation can restore plugin checkouts to the repository's pins. Omit
`--stress` for one measured cycle, or pass `--nvim PATH` for another editor build.
Fresh runs without a data cache download plugins again. The default test suite
does not discover this manual fixture as a spec.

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

The workflow now sets explicit limits:

| Job | Maximum job time | Test/check step limit |
| --- | --- | --- |
| Lint and documentation | 10 minutes | 3 minutes for lint and format, 4 minutes for docs, action pins and dependency checks |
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
the spec. To isolate an initialization failure, start in the checkout root and
rerun the affected file on its own, for example:

```sh
nvim --headless --noplugin -u NONE -l tests/run.lua tests/config_spec.lua
```

`scripts/ci-run.py` streams the complete command output, preserves its exit code,
and adds bounded, escaped failure details to GitHub annotations. This makes a
failed assertion visible in the run summary as well as the full log.
