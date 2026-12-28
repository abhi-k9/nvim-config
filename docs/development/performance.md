# Measuring editor performance

Use a paired run to compare revisions. Use a focused probe to investigate
one operation. For persistent resource growth, see the [native stress tests](ci-troubleshooting.md#manual-native-smoke-and-stress-checks).

[C++ sessions](#long-running-c-sessions) · [Paired runs](#paired-editor-measurements) · [Reading the results](#interpret-the-measurements) ·
[Typing](#measure-individual-keystrokes) · [C++ indentation](#measure-indentation-in-long-files) ·
[Gitsigns](#gitsigns-namespace-growth) ·
[Bufferline](#measure-bufferline-redraws-under-diagnostic-load) ·
[Scoper filtering](#measure-scoper-explorer-filtering) ·
[Worktrees](#check-scoper-with-two-worktrees-and-live-clangd-clients) ·
[Mason](#measure-mason-provisioning)

## Paired editor measurements

Use Git, Neovim 0.13+ and Python 3 with `msgpack==1.2.1` installed.
From the checkout root, compare the working tree with a trusted parent
revision that has **the same lockfile**. Both revisions execute Lua code.
Choose an unused sibling folder in place of `../nvim-bench`. These paths
work in Bash, Zsh, Fish, PowerShell and cmd. Substitute `python` for
`python3` if needed.

### Check the comparison

- [ ] Before measuring, run `git diff HEAD~1 HEAD -- lazy-lock.json`.
  Expect no changes. Also check `git diff HEAD -- lazy-lock.json` for
  local edits. Choose another baseline if the pins differ.
- [ ] After the two runs, confirm `before.json` and `after.json` both
  contain samples for the revisions you intended. Keep them outside
  both checkouts.
- [ ] Run the comparison. Expect timing tables for matching workloads.
  If it reports incompatible inputs, correct the difference and rerun
  the affected measurement before drawing conclusions.

```sh
git worktree add --detach ../nvim-bench/base HEAD~1
python3 scripts/portable-smoke.py --bench 10 --data-home ../nvim-bench/data --config-root ../nvim-bench/base --json-out ../nvim-bench/before.json
python3 scripts/portable-smoke.py --bench 10 --data-home ../nvim-bench/data --json-out ../nvim-bench/after.json
python3 scripts/performance.py ../nvim-bench/before.json ../nvim-bench/after.json
git worktree remove ../nvim-bench/base
```

Use `python3 scripts/portable-smoke.py --bench 10` for a single run or pass
one saved report to `scripts/performance.py` to print its tables. Keep
`--data-home` separate from your personal Neovim data. Preparation can
download or restore checkouts there. The default uses temporary directories.
Save the JSON files you want and remove the disposable directory afterwards.

### Compare like workloads

Use the **same runner** for both revisions. It copies the selected config,
ignores private preferences and verifies the source lock before timing.
`--config-root` requires identical plugin pins. Each sample runs a separate
editor with a 180 × 60 attached UI, fresh home, state and project data.
The verified plugin paths stay fixed. One unmeasured process primes the
warm XDG cache. Each cold sample starts with an empty XDG cache. The order
alternates between pairs. OS filesystem caches and compiled artifacts may
stay warm. After preparation, measured editors run with reduced motion
and `NVIM_OFFLINE=1`. Blink can use its Lua fallback, so keep the same
matcher available on both sides. Language servers, Mason registry refresh,
automatic provisioning, parser downloads and native sorter builds stay
off. Available bundled parsers vary by platform.

The versioned JSON includes UTC, config revision and modification flag,
workload and lock fingerprints, environment, cache policy, units, raw rows
and summaries. Each metric reports count, median, nearest-rank P90 and
maximum. The last stdout JSON omits the individual rows. Keep the full
`--json-out` files for comparisons. The reader checks cold/warm pairs and
recomputes the summaries from the raw rows. If they disagree, recover the
original report or repeat the measurement. The comparison rejects differing
harnesses, profiles, sample counts, toolchains, locks, parser availability
and sorter availability. Even matching metadata cannot establish identical
hardware, CPU load or power settings.

Timing rows appear in descending order of median increase. A positive
delta means slower. Inspect the absolute difference and raw spread before
investigating a large percentage on a sub-millisecond operation. With five
samples P90 equals the maximum. Confirm a suspected slowdown locally with
more pairs, reverse the order of the two revisions and check the first
affected operation. Keep CI timing informational. Fail on broken behavior
or deterministic counts such as duplicate handlers and unexpected probes.

### Interpret the measurements

- `init_to_enter` spans the pre-init command through VimEnter.
  `process_to_redraw` includes process creation, UI attachment and receipt
  of a scheduled redraw acknowledgement. Both measure an empty editor.
  `git_process` separately measures a local Git invocation.
- `first_file` opens a small text file. Lua, Python, C++ and a 1.21 MB Lua
  comment file follow in that order. Edit and redraw precede parser checks.
  Parser availability, highlighting and large-file flags are 0/1 values.
  `fold_ready` waits for a Lua fold after switching back.
- Buffer switching, hidden buffer closes, split and tab operations,
  statusline evaluation, redraws and a 200-diagnostic tabline workload use
  the batch sizes in the metric names. The two keymap measurements build
  the live reference with a cold and warm static guide index.
- `telescope_buffers` includes construction, the completed initial result
  list, filtering to the selected `source.cpp` buffer and closing the picker.
  The construction and result-wait metrics are parts of this total.
  Neo-tree measurements separate the open and refresh calls from waiting
  for actual filenames. Session restore verifies the contents of two saved
  splits after replacing the layout. A delayed sidebar draw cannot satisfy
  that check. The terminal command waits for a file written by the shell.
  Waits measure the remaining delay after a call returns.
- `git_review` opens Diffview+, waits for both the index and working copy
  of `source.lua` to show their distinct contents, then closes the review.
  An initialized layout can still have empty panes.
- The debugger UI, Git review and Scoper measurements use real plugins.
  Scoper switches two small projects with empty databases. For large
  databases with clangd use `tests/manual/scoper_worktrees.lua`.
- A separate editor builds 22 local Mason receipts outside the timed
  intervals. The setup, installed check and update must finish without
  a Python prerequisite probe.
- Startup and end snapshots report plugin, module, buffer, window and
  autocommand counts, Lua heap and RSS when available. These endpoints
  include first-use initialization. Use the [warmed stress checks](ci-troubleshooting.md#manual-native-smoke-and-stress-checks)
  to investigate retained resources.

### Investigate debugger UI timing

Read the individual JSON samples when `dap_ui` varies. This interval starts
after terminal shutdown and ends when the panels close. It includes three
smaller intervals. Compare them within the same sample.

- `dap_ui_load` requires `dapui` for the first time. Breakpoint persistence
  can already have loaded the core debugger on the first file read.
- `dap_ui_open` creates the panels. Filetype scripts and buffer-local mapping
  discovery run here. The fixture checks that splits actually appeared.
- `dap_ui_close` closes the panels. The fixture verifies the original split
  count and editor focus.

`dap_ui_lua_delta_kib` is the net change in the Lua heap over the whole
interval. A negative value means collection reclaimed more than the new
allocations, possibly from earlier operations. The fixture leaves collection
on its normal schedule. Use the same runner for both revisions so plugin
paths stay fixed across warm samples and the measurement fields match.

## Measure individual keystrokes

Use the [C++ session setup](#long-running-c-sessions) to prepare a dedicated
plugin cache and build the pinned grammar. Keep clangd on PATH even for the
control. From the checkout, run the [typing probe](../../tests/manual/cpp_typing.py)
with those paths. Both commands work offline.

```sh
python3 tests/manual/cpp_typing.py --data-home ../cpp-test-data --cpp-parser ../cpp.so --no-clangd
python3 tests/manual/cpp_typing.py --data-home ../cpp-test-data --cpp-parser ../cpp.so --index
```

The second command creates 7,223 translation units and waits for clangd's
`backgroundIndexProgress` end event. Omit `--index` for the smaller project.
For a paired comparison, repeat the command with `--config-root ../cpp-base`
pointing at a trusted checkout with identical pins. Alternate which revision
runs first. Use the same runner, matcher and tools for both.

- A 160 × 48 UI opens `src8346.cpp` and checks the C++ highlighter, queries
  and indentation policy. The probe types `xvariable` just before `y` in
  `return y + 10;` on line 4,172. It sends one key at a time via `nvim_input`,
  spacing keys 50 ms apart when the UI keeps up. Queuing the whole edit
  can skip intermediate `TextChangedI` events.
- Each interval ends on receipt of the first `ext_linegrid` flush showing
  the expected text, mode and cursor. The probe checks the actual line,
  cursor and undo sequence after Escape and undo. Input transport and
  queued callbacks contribute to this time. Terminal painting and later
  completion or diagnostic updates fall outside it.
- After two warm-ups the default ten cycles report each phase separately,
  followed by raw millisecond samples. Use `--cycles 50` for more observations.
  P99 equals the maximum for small samples. Keep timings out of CI gates.

### First characters, split windows and Unicode

Append these options to the same typing command on both checkouts.
Choose either `--no-clangd` or `--no-inlay-hints` when using a control.
The latter requires an attached server.

| Workload | Options |
| --- | --- |
| First characters immediately after Insert entry and after pauses | `--first-only --cycles 250 --entry-ms 0 50 0 50 0 50 0 50 0 300 --interval-ms 10` |
| Same first characters with clangd attached and inlay hints off | Add `--no-inlay-hints` to the first row |
| Two vertical splits showing different rows of one buffer | `--windows 2 --entry-ms 36 --interval-ms 36 --cycles 6` |
| Two splits centered on the same line | `--windows 2 --split aligned` |
| Four or eight horizontal splits, each with its own buffer | `--windows 4 --split different` or `--windows 8 --split different` |
| Greek, accented Latin, a wide CJK character and a combining accent | `--unicode` |
| Six ASCII characters at the same location in the same file | `--unicode ascii` |

`--entry-ms` sets the minimum time between sending `i` and the first
character. Zero sends the character as soon as the Insert flush arrives.
With several values, the first recorded cycle uses the first value, then
the list repeats. `--interval-ms` controls the remaining keys. Use the raw
arrays to compare pauses separately. Fast single-character sessions can
cancel pending completion requests before results arrive. Also measure
continuous typing at a normal cadence.

Use the inlay hint control only to isolate work in the disposable
profile. The probe checks the hint state after clangd attaches.
To attribute a pause, time JSON decoding separately and match reply
IDs to request methods. Even a cancelled request can deliver a full
reply. By the time the native handler checks the document version,
Neovim has already decoded it.

The probe sets split positions after the layout settles. By default each
split shows a different part of the file. With `--unicode`, it inserts
before `café2498` in `unicode.cpp`. It checks the grid using Neovim's
display widths and verifies the editor cursor using UTF-8 byte offsets.
A combining accent changes the rendered text without moving the cursor.

### Static guide redraws

The pinned blink.indent invalidates the static guides on every buffer
change. Clearing and replacing the overlays makes Tree-sitter highlight
unchanged rows. The host offers Blink its previous static cache only when
the viewport, whitespace, indentation, display options, guide style and
mark positions still match. The [adapter](../../lua/config/indent_guides.lua)
falls back to Blink's own setup when the cache is unavailable. Blink handles
scrolling, closed fold headers and active scope highlighting.

The pinned renderer shares one viewport per buffer. Two windows showing
different rows would each clear the other's marks. For shared buffers,
the host scopes each pair of static and scope namespaces to its window
with Neovim's experimental `nvim__ns_set`. It passes Blink the matching
parser and renderer state for the duration of each synchronous draw.
Closing a split, changing buffers or unloading the file frees that state
and returns the cleared namespaces for reuse. Without the API, Blink
retains its original shared namespaces.

When updating the pin, check `blink.indent.draw`, `blink.indent.static.draw`,
the parser and renderer caches and the two namespace fields. Then run

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/indent_guides_spec.lua
```

The spec counts writes because a namespace clear can reuse the same
extmark IDs. A correct run makes zero static mark writes for three inline
edits and repairs moved and missing guides. Change the static guide character
and force a redraw too. The new character should appear without an edit.
The split tests check that alternating between unchanged views causes
no writes, an edit still invalidates both views and a forced style change
appears in both windows.

In three alternating pairs against `8cbdf07`, after background indexing,
two vertical splits showed different parts of `src8346.cpp`. With Neovim
0.13.0, clangd 23.1.0, the Lua matcher and a 36 ms target interval on
Linux, the median for 144 following keys per revision fell from 12.605 to
8.055 ms and P95 from 48.03 to 26.27 ms. Two separate instrumented pairs
without clangd reduced Tree-sitter highlight range callbacks from 12,024
to 2,272.
These timings apply to the offset views. Aligned views and separate
buffers showed mixed results.

A separate single-window comparison used the first-character sequence
above in four alternating pairs. Of 1,000 first characters per revision,
12 took over 50 ms before the split change and 15 after it. P95 was 27.61
and 29.06 ms respectively. The split change targets redundant redraws
and leaves the completion and LSP settings unchanged.

In two more pairs on the base revision, first-key P95 was 24.68 ms with
hints enabled and 15.87 ms with `--no-inlay-hints` (300 keys each).
In a separate trace of 200 first keys with hints enabled, all five keys
over 50 ms overlapped decoding an inlay hint response by 18–46 ms.
Each response was about 600 KB and none of those five requests had been
cancelled. Neovim 0.13 requests hints for the whole file. Restricting
the range to visible lines would leave its buffer-wide results incomplete.
The size of this cost depends on how many hints the file produces.

With `--unicode` in one window, three pairs at a 35 ms interval gave
225 following keys per revision. The median changed from 8.02 to 7.85 ms,
P95 from 33.15 to 32.28 ms and P99 from 40.33 to 50.96 ms. Run medians
varied in both directions. Use ASCII input in the same file as a control
before attributing a delay to character width or encoding.

### Per-key reference run

On Linux with Neovim 0.13.0, clangd 23.1.0 and the offline Lua matcher,
four alternating pairs used the same populated 7,223-unit project.
Each editor observed the end of background indexing before measurement.
The table pools ten bursts per editor and gives milliseconds to the first
matching flush. The counts are per revision.

| Phase | Keys | Before median / P95 | With guide reuse median / P95 |
| --- | ---: | ---: | ---: |
| Insert entry | 40 | 0.88 / 4.51 | 0.93 / 4.00 |
| First character | 40 | 9.25 / 21.76 | 8.92 / 63.92 |
| Following characters | 320 | 7.16 / 21.37 | 5.70 / 11.63 |
| Escape | 40 | 2.01 / 3.84 | 2.47 / 6.02 |
| Undo | 40 | 5.98 / 16.99 | 4.87 / 9.46 |

The median for following characters fell in all four pairs. First characters
still stalled, with three taking 64–80 ms after the change. In two separate
instrumented pairs with five bursts per editor, Tree-sitter highlight range
callbacks dropped from 4,211 to 1,044 while incremental parsing still ran
100 times per revision. Keep instrumentation out of the timing runs.

## Measure indentation in long files

Use [the C++ source generator](../../tests/manual/cpp_sources.py) with a
new directory outside the checkout. It makes a local Git repository, a
compilation database and an uncommitted file with diagnostic errors.
Omit `--index` for a small project, or include it to generate 7,223 translation
units for background indexing.

```sh
python3 tests/manual/cpp_sources.py ../cpp-test --index
cd ../cpp-test
nvim src8346.cpp
```

Use a disposable profile with the locked plugins, the C and C++ parsers
and clangd. Check `:InspectTree`, `:checkhealth vim.lsp` and
`:ConfigInfo editing.cpp_cindent_from`. Keep the window size, cursor
position and source text identical. Compare the default against
`editing = { cpp_cindent_from = false }` in the profile's `local.lua`.
Alternate the order across fresh editors. Separate first opens and
background indexing from runs after clangd has populated its index,
folds, hints and semantic highlights.

1. Use `4171G0zz` in `src8346.cpp`. Open a line with `o`, press Esc, redraw,
   undo and redraw. Repeat with `O`, with `A` followed by Enter, and with
   `ix` as a control. For automation, send the keys through `nvim_input`
   to an attached UI. Check the line count, cursor and text after each
   change and undo. Input is asynchronous.
2. Repeat on the 100, 1,000, 5,000, 10,000 and 20,000-line sources, then
   compare `giant.cpp`, `switch.cpp`, `templates.hpp` and `diag.cpp`. Line
   count is an inexpensive proxy. A three-line initializer in `long.cpp`
   can still take time to parse. The `gen*.cpp` filenames give exact byte
   sizes. Only files **over** 1 MiB trigger the default large-file policy.
3. For a timing-independent check, run `nvim --headless --noplugin -u NONE -i NONE -l tests/run.lua tests/cpp_indent_spec.lua`
   from the config checkout. The portable fixture counts indentation query
   traversals across the boundary using Neovim's bundled C grammar.

### Reference run

On Linux with Neovim 0.13.0, clangd 23.1.0 and a 160 × 48 UI, the pinned
indenter collected 13,353 captures on the 148,032-byte source. Native
indentation skipped this traversal. The table gives the median of five
batch medians and of five batch P95s, plus the worst individual cycle.
Each batch contained 20 edit, redraw, verification and undo cycles with
a warm index. Values are milliseconds per cycle.

| Edit | Tree-sitter median / P95 / max | Default median / P95 / max |
| --- | --- | --- |
| Open below | 106.9 / 177.0 / 232.1 | 56.8 / 103.4 / 398.3 |
| Append and press Enter | 90.9 / 184.8 / 302.4 | 38.2 / 66.5 / 104.2 |
| Open above | 106.9 / 197.1 / 267.5 | 32.1 / 62.7 / 201.3 |
| Insert one letter | 25.5 / 61.2 / 166.8 | 28.3 / 70.4 / 95.9 |

Each line-opening operation had a lower median in all five pairs.
Individual stalls remained, including a slower worst case for `o`.
Ordinary letter insertion bypasses indentation and showed no consistent
gain. See [the alignment tradeoff and opt-out](../configuration/editing-ui-configuration.md#indenting-long-files).

## Long-running C++ sessions

Start with a small project. Use Git, Python 3.10+, Neovim 0.13+ and
clangd on PATH. Hosted runs use clangd 23.1.0. Run these commands from
the checkout in a disposable Python environment. On Windows use
`python` if needed. For a specific executable add
`--clangd "C:/Program Files/LLVM/bin/clangd.exe"` or `--nvim PATH`.

```sh
python3 -m pip install msgpack==1.2.1 psutil==7.2.2
python3 scripts/portable-smoke.py --cpp smoke --data-home ../cpp-test-data --json-out ../smoke.json
python3 scripts/performance.py ../smoke.json
```

Use a **dedicated test cache**. Preparation can download or restore all
locked plugins. Omit `--data-home` to discard them afterwards. Use
`--offline` with a prepared cache to check the pins before loading any
plugins. The measured editors use a private copy, offline mode, isolated
home and XDG directories, and no automatic parser or tool downloads.
The disposable Git project includes shared templates, 32 header groups,
a large editable source and a 2.4 MB file for the large-file guard.

| `--cpp` | Units | Visits | Extra attached files × waves | Purpose |
| --- | ---: | ---: | ---: | --- |
| `smoke` | 48 | 10 | 8 × 1 | Check navigation, diagnostics, keyboard edits, sessions and Scoper reload. |
| `large` | 7,223 | 100 | 120 × 1 | Measure latency during indexing and resources across bulk closure. |
| `stress` | 7,223 | 1,280 | 120 × 5 | Close buffers with pending work. Probe navigation every tenth visit. |
| `bare` | 48 | 10 | 8 × 1 | Native Neovim and clangd without plugins, configured protections, sessions or Scoper. |
| `direct` | 48 | 3 | 0 | Run a fresh `clangd --check` per source after a primer. No Neovim required. |
| `alias` | 48 | 10 | 8 × 1 | Windows smoke through an 8.3 path. Skips when no distinct alias exists. |

Ordinary editor visits wait for a correct hover before editing. Rapid
stress samples hover less often and can expose server stalls. On every
fifth visit the UI sends a normal-mode open-line command, types a comment,
leaves Insert mode and verifies the resulting text and undo. Both layouts
check the compilation flags through a macro-gated definition, its exact
target and completion. The runner also checks the launched process arguments,
including the database directory. These tests work with quiet server logs.
They establish that the required definition is visible. For the complete
command for a particular file, [compare a separate trace with the saved record](../configuration/tooling-configuration.md#inspect-build-flags)
outside the timing run. Direct checks verify compiler flags in the output
of `clangd --check`. They measure cold compilation and process exit only.

Override `--units` (2–10,000) or `--visits` (1–2,000, up to 50 for direct).
Editor runs also accept `--waves` (1–10) and `--idle-ms` (0–30,000).
Use `--cpp large --visits 10 --waves 5` for repeated bulk closure without
rapid churn. Visits wrap through available sources. One
file stays open so the extra count is capped at units minus one. Settling
defaults to 2 seconds for large and stress, 500 ms for smaller UI runs.
The optional `--cpp-parser PATH` copies a trusted compiled C++ parser
into the temporary runtime and requires active highlighting. Configured
runs also copy the C++ and inherited C queries from the locked Tree-sitter
plugin and verify that indentation is active before edits and after session
restore. A parser alone can highlight a file while leaving its indentation
expression empty. Bare runs keep their plugin-free runtime. Hosted runs
[build a pinned grammar](../../tests/manual/cpp-tools.sh) before measurement.
For example, in a fresh POSIX directory with Git and a C compiler, run

```sh
git init cpp-grammar
git -C cpp-grammar fetch --depth 1 https://github.com/tree-sitter/tree-sitter-cpp.git 70095df84e82f9d022ed884aaf6d002dca0cc11d
git -C cpp-grammar checkout --detach FETCH_HEAD
cc -shared -fPIC -O2 -Icpp-grammar/src cpp-grammar/src/parser.c cpp-grammar/src/scanner.c -o cpp.so
```

### Compare C++ revisions

Use the same runner and local tools for both trusted checkouts. Start
with the prepared cache above. Run from the checkout root with the
compiled parser in its parent directory, or omit both parser arguments.

```sh
git worktree add --detach ../cpp-base HEAD~1
python3 scripts/portable-smoke.py --cpp large --data-home ../cpp-test-data --offline --cpp-parser ../cpp.so --config-root ../cpp-base --json-out ../before.json
python3 scripts/portable-smoke.py --cpp large --data-home ../cpp-test-data --offline --cpp-parser ../cpp.so --json-out ../after.json
python3 scripts/performance.py ../before.json ../after.json
git worktree remove ../cpp-base
```

Check both revision IDs and the modified flags. The comparison rejects
incomplete runs and changes to the fixture, parameters, harness, lock,
parser, environment or cache policy. A positive delta means the later
median took longer. Use separate reports to inspect bare and configured
runs side by side. Their workloads differ. Repeat on the same idle host
before attributing a change to a revision.

### Read C++ checkpoints

- Expect a zero exit, `outcome.status` of `passed`, zero survivors and a
  shutdown checkpoint for UI runs. The same schema 1 report retains
  individual millisecond samples, median, nearest-rank P90, maximum and
  population standard deviation. A single observation shows no spread.
- The cold editor primes an empty XDG cache. The warm editor starts in the
  same profile with a fresh project index. Startup ends at an attached UI
  redraw. Open includes file verification and redraw. Attach and parser
  times measure remaining waits. `first_database_confirmed` runs from first
  open through the verified header definition. Shard counts and LSP progress track
  background indexing. OS page caches are left alone.
- `event_loop_lag` measures delay beyond a 20 ms repeating timer during
  visits. Cancellations include ordinary superseded requests. Inspect
  pending requests again after idle. Session restore requires the saved
  pair of files after replacing the layout. Restart requires a new client,
  working navigation and actual exit of the previous server. Scoper must
  confirm the replacement while a hidden, oversized C++ buffer stays
  deliberately unattached.
- Compare `_held`, `_closed`, `_idle`, explicit `_safe` (SafeState) and
  `_gc` (collected heap). Look for repeated increases at the same settled
  layout. `growth` lists owners and ungrouped callback sites that increased
  at every boundary across at least three batches or waves. Check namespace
  counts separately. Transient registrations and valid per-buffer hooks
  can grow while documents are open.
- Windows `working_set_bytes` and `private_bytes` describe different kinds
  of memory. Linux and macOS use `rss_bytes`. A high resident plateau can
  reflect allocator reuse, native caches or indexing. Compare Lua heap,
  threads, descriptors or handles, attachments and later waves before
  investigating retention. Shared runners have no timing or RSS gate.

For failures and hosted collection see [manual C++ checks](ci-troubleshooting.md#manual-c-checks).

## Gitsigns namespace growth

Use the [standalone probe](testing.md#check-gitsigns-preview-lifetimes)
to isolate retained names from live previews. Compare fresh processes
with identical files, UI dimensions and split counts. Warm up first,
allow the editor to reach `SafeState` and collect garbage before comparing
the same one-window layout. Sample memory before `nvim_get_namespaces()`,
which builds a Lua table containing every registered name.

On Linux with Neovim 0.13.0, three paired attached-UI runs alternated
horizontal and vertical splits on a clean file. After 16 warm-up splits
and 10,000 measured cycles, Gitsigns `af9d944` added 10,000 names. The
[candidate](https://github.com/lewis6991/gitsigns.nvim/pull/1643)
added none. The median difference in RSS growth between paired standalone
runs was about 0.75 MiB. Both versions released preview marks on detach.
The full config grew by 7–8 MiB even with the candidate,
so total process growth is a poor estimate of the cost of names alone.

In three separate 3,000-cycle runs with the full config, listing all names
took about 120 µs per call, up from about 1 µs. Edit, redraw and hunk
navigation times showed no consistent increase. Keep registry scans out
of redraw callbacks. Treat the timings as observations on one machine.

## Measure Bufferline redraws under diagnostic load

Measure Trouble separately. With 100 buffers and 10,000 diagnostics,
time opening `<leader>xf` through the filtered results, then closing
the panel. Compare the same severity filter via `:Trouble diagnostics filter.severity=1`.
For build changes time selection through the next scheduled label update
separately from 25 statusline reads. The reads should perform no filesystem
probes. Use independent populated caches when comparing releases with
different pins and report that difference.

In a disposable terminal UI, start `nvim -u NONE -i NONE --noplugin` from
this checkout. Supply the absolute plugin path and run the probe once. Use `cached` for
this config's default. Repeat in a new editor with `native` for the live
scan used when `ui.bufferline_diagnostic_cache` is false.

```vim
:lua arg = { "cached", "/path/to/bufferline.nvim", "500" }
:lua vim.print(dofile("tests/manual/bufferline_compare.lua"))
:qa!
```

Use a new process at the same screen size for each count (default 100,
range 2–1,000). Each buffer owns 100 diagnostics. The probe measures 25
tabline generations after three warm-ups. It then checks the per-buffer
summaries and reports calls to `get`, `count` and `is_enabled` for one
separate redraw. A dense live scan can use `count` alone, so zero `get`
calls do not establish a cache hit. Timings exclude drawing and file reads.

## Measure Scoper explorer filtering

Use a trusted earlier adapter from this repository. The comparison runs both
versions with the same pinned Scoper matcher and a disposable project.

```sh
baseline=$(mktemp)
git show v2026.12.12:lua/config/scoper_explorer.lua > "$baseline"
nvim --headless --noplugin -u NONE -i NONE -l tests/manual/scoper_explorer.lua "$baseline"
rm "$baseline"
```

The fixture compares all 4,501 retained rows from 5,001 directory entries.
Append `files` after the baseline path to exercise repeated file decisions
over the same tree.
After six warm-ups, 40 paired runs alternate the order and report median,
p95, range and normalization calls. Timings exclude plugin installation,
directory scans and screen drawing.

To check cache turnover, use `git show 20ca4c3:lua/config/scoper_explorer.lua`
as the baseline above and pass `switch` after its path. This fills 8,192 file
decisions, changes the tree without changing scope and redraws 1,000 other
files, retaining 900. It also reports the total time to filter 32 batches of
1,000 new paths. Keep that last number separate from warm redraw latency.

The host retains up to 8,192 decisions in insertion order. Each scan admits
at most its first 8,192 file rows, including nested children. Later rows still
use the matcher on a miss. This keeps an oversized scan from evicting its own
first rows. On a scope change the host discards the entire cache.

## Check Scoper with two worktrees and live clangd clients

Run from the repository root with Git, Neovim and clangd on PATH. The probe
uses the pinned Scoper test checkout and creates a temporary Git repository,
two worktrees with spaces in their names and four compilation databases.

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/manual/scoper_worktrees.lua 10000
```

The argument is rows per database (3 by default, up to 500000). Allow room
for all four source files. Each retains two commands for the same file.
The probe promotes a tab-local directory directly to global cwd, even when
Neovim omits `DirChanged`. With file watching disabled, it switches builds
in each project and checks the filtered flags, both client roots and the
other client's ID. This fixture tests isolation with sparse matches.

## Measure Mason provisioning

`tests/mason_installer_spec.lua` uses isolated child editors with a local
Lua registry and disposable receipts. It tests a release published between
checks, all 22 default packages, the 13 server protections, Node and Python launch
counts and cleanup of an unrelated tool. Its offline preflight cases use
real receipts and local aliases without the LSP bridge and reject unreadable
metadata. For a local provisioning sample,
set `P` to the disposable Lazy plugin root and run

```sh
nvim --headless --noplugin -u NONE -i NONE -l tests/mason_installer_spec.lua offline-registry bench "$P/mason.nvim" "$P/mason-tool-installer.nvim"
```

The last JSON line gives setup, first startup-policy check and explicit update
in milliseconds plus Python launches. Receipt creation precedes timing. The
check models the work deferred from VimEnter. It excludes the UI and network.
Never run an uninstall test against a personal Mason directory.
