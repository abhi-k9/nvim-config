"""Time individual keys through the first matching UI flush in an isolated C++ editor."""

import argparse
import importlib
import json
import math
import os
from pathlib import Path
import queue
import shutil
import statistics
import subprocess
import sys
import tempfile
import threading
import time

import cpp_sources

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
import cpp_process
import cpp_session
import performance

portable = importlib.import_module("portable-smoke")
READY = """lua vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = function()
  vim.schedule(function() vim.rpcnotify(1, "ready") end)
end })"""
OPEN = """
local server, unicode, count, split, prefixes, no_hints = ...
local api = vim.api
require("lazy.core.config").options.checker.enabled = false
require("lazy").load({ plugins = { "nvim-lspconfig" } })
local indexed = false
api.nvim_create_autocmd("LspProgress", { callback = function(ev)
  local p = ev.data.params
  if p.token == "backgroundIndexProgress" and p.value.kind == "end" then indexed = true end
end })
vim.lsp.enable("clangd", server)
if no_hints then vim.g.user_inlay_hints_enabled = false end
vim.cmd.edit(unicode and "unicode.cpp" or "src8346.cpp")
local buf, active = api.nvim_get_current_buf(), api.nvim_get_current_win()
local highlighter = assert(vim.treesitter.highlighter.active[buf])
assert(highlighter.tree:lang() == "cpp" and vim.treesitter.query.get("cpp", "highlights"))
assert(vim.treesitter.query.get("cpp", "indents") and vim.bo.indentexpr:find("cpp_indent"))
local others = { "src5000.cpp", "src1000.cpp", "src100.cpp", "src10000.cpp",
                 "src20000.cpp", "diag.cpp", "templates.hpp" }
local views = {}
for i = 1, count - 1 do
  local command = count == 2 and "vsplit" or "split"
  vim.cmd(command .. (split == "different" and " " .. others[i] or ""))
  views[i] = api.nvim_get_current_win()
end
if count > 1 then
  vim.cmd("wincmd =")
  api.nvim_set_current_win(active)
end
if server then
  assert(vim.wait(120000, function() return indexed end, 20), "no end of background indexing")
  assert(vim.lsp.inlay_hint.is_enabled({ bufnr = buf }) == (not no_hints), "unexpected hint state")
end
assert(#vim.lsp.get_clients({ bufnr = buf }) == (server and 1 or 0))
return {vim.tbl_map(vim.fn.strdisplaywidth, prefixes), views}
"""
POSITION = """
local row, col, split, views = ...
local api = vim.api
local buf = api.nvim_get_current_buf()
for i, win in ipairs(views) do
  assert((api.nvim_win_get_buf(win) == buf) == (split ~= "different"))
  if split ~= "different" then
    api.nvim_win_call(win, function()
      local offset = row == 2500 and 500 * (i <= 4 and i or i + 1) or 1000 + 600 * i
      api.nvim_win_set_cursor(win, {split == "aligned" and row or offset, 0})
      vim.cmd("normal! zz")
    end)
  end
end
api.nvim_win_set_cursor(0, {row, col})
vim.cmd("normal! zz")
vim.cmd("redraw!")
for _, win in ipairs(views) do
  if split ~= "different" then
    local visible = vim.fn.line("w0", win) <= row and row <= vim.fn.line("w$", win)
    assert(visible == (split == "aligned"), "unexpected split viewport")
  end
end
local pos = vim.fn.screenpos(0, row, col + 1)
assert(pos.row > 0 and pos.col > 0)
return {pos.row - 1, pos.col - 1, api.nvim_get_current_line()}
"""
VERIFY = """
local word, seq, row, col, original = ...
local undo = vim.fn.undotree()
assert(undo.seq_last == seq and undo.seq_cur == (word == "" and 0 or seq))
assert(vim.bo.modified == (word ~= ""))
assert(vim.api.nvim_get_current_line() == original:sub(1, col) .. word .. original:sub(col + 1))
local last = word == "" and 0 or vim.fn.byteidx(word, vim.fn.strchars(word, 1) - 1)
assert(vim.deep_equal(vim.api.nvim_win_get_cursor(0), {row, col + last}))
"""


def measure(editor, packets, args, msgpack):
    def send(method, *params):
        editor.stdin.write(msgpack.packb([0, 1, method, params]))

    # Keep the grid between keys. A line update can contain just one changed
    # cell, and an unrelated flush (e.g. from completion) can arrive first.
    grid = [[" "] * 160 for _ in range(48)]
    mode = cursor = None

    def wait_for(matches=None, timeout=10, ready=False):
        nonlocal mode, cursor
        deadline = time.perf_counter() + timeout
        while time.perf_counter() < deadline:
            try:
                stamp, packet = packets.get(timeout=max(0, deadline - time.perf_counter()))
            except queue.Empty:
                break
            if packet is None:
                raise RuntimeError("editor closed the UI")
            if packet[0] == 1:
                if packet[2] is not None:
                    raise RuntimeError(packet[2])
                if matches is None and not ready:
                    return packet[3]
            if ready and packet[1] == "ready":
                return
            if packet[1] != "redraw":
                continue
            for event, *items in packet[2]:
                if event == "grid_cursor_goto":
                    cursor = items[-1][1:]
                elif event == "mode_change":
                    mode = items[-1][0]
                elif event == "grid_clear":
                    grid[:] = [[" "] * 160 for _ in range(48)]
                elif event == "grid_scroll":
                    for _, top, bottom, left, right, rows, cols in items:
                        if cols:
                            raise RuntimeError("unexpected horizontal scroll")
                        old = [line[left:right] for line in grid[top:bottom]]
                        for i in range(len(old)):
                            if 0 <= i + rows < len(old):
                                grid[top + i][left:right] = old[i + rows]
                elif event == "grid_line":
                    for _, row, col, cells, *_ in items:
                        for cell in cells:
                            size = cell[2] if len(cell) > 2 else 1
                            grid[row][col:col + size] = [cell[0]] * size
                            col += size
                elif event == "flush" and matches and matches(stamp):
                    return stamp
        raise TimeoutError(f"UI wait expired in {mode} at {cursor}")

    send("nvim_ui_attach", 160, 48, {"ext_linegrid": True})
    wait_for(ready=True)
    # The line prefixes are ASCII. Within the inserted text a code point
    # may occupy two grid cells, or combine with the preceding cell.
    line, byte = (2500, 4) if args.unicode else (4172, 11)
    word = "xvariable"
    if args.unicode:
        word = "abcdef" if args.unicode == "ascii" else "πé漢e\u0301x"
    if args.first_only:
        word = word[:1]
    prefixes = [word[:i] for i in range(len(word) + 1)]
    send("nvim_exec_lua", OPEN,
         [not args.no_clangd, bool(args.unicode), args.windows, args.split, prefixes, args.no_inlay_hints])
    widths, views = wait_for(timeout=130)
    time.sleep(1)  # Let startup UI callbacks settle before positioning the splits.
    send("nvim_exec_lua", POSITION, [line, byte, args.split, views])
    row, col, original = wait_for()
    expected = "int café2498 = 2498; // π 🐘" if args.unicode else "    return y + 10;"
    if original != expected:
        raise RuntimeError("unexpected typing fixture line")
    suffix = original[byte:]
    samples = {name: [] for name in ("enter", "first", "following", "escape", "undo")}

    for seq in range(1, args.cycles + 3):
        # Cycle the requested entry intervals after the two unrecorded edits.
        entry_ms = args.entry_ms[(seq - 3) % len(args.entry_ms)]

        def key(name, keys, expected_mode, offset, text, cells):
            def matches(stamp):
                return (stamp >= start and mode == expected_mode and cursor == [row, col + offset]
                        and "".join(grid[row][col:col + cells]) == text)

            start = time.perf_counter()
            editor.stdin.write(msgpack.packb([2, "nvim_input", [keys]]))
            end = wait_for(matches)
            if seq > 2:  # Prime deferred plugin loads and completion.
                samples[name].append(round((end - start) * 1000, 3))
            interval = entry_ms if name == "enter" else args.interval_ms
            left = start + interval / 1000 - time.perf_counter()
            if left > 0:
                time.sleep(left)

        key("enter", "i", "insert", 0, suffix[0], 1)
        for i, char in enumerate(word, 1):
            key("first" if i == 1 else "following", char, "insert", widths[i], prefixes[i], widths[i])
        key("escape", "<Esc>", "normal", widths[-2], word, widths[-1])
        send("nvim_exec_lua", VERIFY, [word, seq, line, byte, original])
        wait_for()
        key("undo", "u", "normal", 0, suffix[:3], 3)
        send("nvim_exec_lua", VERIFY, ["", seq, line, byte, original])
        wait_for()
    return samples


def run(args, project, env, msgpack):
    # --embed waits for a UI before startup. Defer the open until VimEnter.
    command = [args.nvim, "--embed", "-i", "NONE", "--cmd", READY]
    with subprocess.Popen(command, cwd=project, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          bufsize=0, **portable.process_options()) as editor:
        children = cpp_process.Children(editor)
        packets = queue.Queue()

        def receive():
            try:
                for packet in msgpack.Unpacker(editor.stdout, raw=False, read_size=4096, unicode_errors="replace"):
                    packets.put((time.perf_counter(), packet))
            finally:
                packets.put((time.perf_counter(), None))

        reader = threading.Thread(target=receive, daemon=True)
        reader.start()
        try:
            samples = measure(editor, packets, args, msgpack)
            editor.stdin.write(msgpack.packb([2, "nvim_command", ["qa!"]]))
            portable.wait_for_shutdown(editor, reader, "typing")
            return samples
        finally:
            portable.stop_tree(editor)
            reader.join(timeout=2)
            children.cleanup()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data-home", required=True, type=Path, help="prepared portable plugin cache")
    parser.add_argument("--cpp-parser", required=True, type=Path)
    parser.add_argument("--config-root", type=Path, default=ROOT)
    controls = parser.add_mutually_exclusive_group()
    controls.add_argument("--no-clangd", action="store_true")
    controls.add_argument("--no-inlay-hints", action="store_true",
                          help="keep clangd attached but turn off hints in this test profile")
    parser.add_argument("--index", action="store_true", help="generate 7,223 translation units")
    parser.add_argument("--cycles", type=int, default=10)
    parser.add_argument("--windows", type=int, choices=(1, 2, 4, 8), default=1)
    parser.add_argument("--split", choices=("offset", "aligned", "different"), default="offset")
    parser.add_argument("--unicode", nargs="?", choices=("mixed", "ascii"), const="mixed",
                        help="insert mixed-width text or an ASCII control in unicode.cpp")
    parser.add_argument("--first-only", action="store_true", help="type one character per Insert session")
    parser.add_argument("--entry-ms", type=int, nargs="+", default=[50],
                        help="minimum intervals from Insert entry to the first key, cycled in order")
    parser.add_argument("--interval-ms", type=int, default=50, help="minimum interval between remaining keys")
    args = parser.parse_args()
    if min(*args.entry_ms, args.interval_ms) < 0:
        parser.error("key intervals must be nonnegative")
    if not 1 <= args.cycles <= 1000 or not performance.same_lock(ROOT, args.config_root):
        parser.error("use 1 to 1000 cycles and a checkout with the same lock")
    args.nvim, msgpack = portable.ui_requirements(parser, "nvim")
    args.offline, args.cpp = True, "smoke"
    args.clangd = shutil.which("clangd")
    if not args.clangd:
        parser.error("the C++ profile needs clangd on PATH")
    with tempfile.TemporaryDirectory(prefix="nvim-typing-") as tmp:
        root = Path(tmp).resolve()
        env = portable.isolated_environment(root, args.data_home)
        env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_COUNT="0",
                   GIT_TERMINAL_PROMPT="0")
        for name in ("CLANGD_FLAGS", "GIT_TEMPLATE_DIR", "GIT_CONFIG_PARAMETERS"):
            env.pop(name, None)
        if os.name == "nt":
            env.update(APPDATA=str(root / "roaming"), LOCALAPPDATA=str(root / "local"))
        config = root / "config/nvim"
        for folder in ("lua", "docs", "doc"):
            shutil.copytree(args.config_root / folder, config / folder)
        for file in ("init.lua", "lazy-lock.json", "README.md", "CHANGES.md"):
            shutil.copy2(args.config_root / file, config / file)
        (config / "local.lua").write_text(portable.PREFERENCES, encoding="utf-8")
        cpp_session.prepare(args, root, config, env, portable.run_phase)
        project = root / "project"
        cpp_sources.generate(project, args.index, env=env)
        samples = run(args, project, env, msgpack)
        print("phase count median p90 p95 p99 maximum (ms)")
        for name, values in samples.items():
            if not values:
                continue
            ordered = sorted(values)
            print(name, len(values), round(statistics.median(values), 4),
                  *(ordered[math.ceil(p * len(values)) - 1] for p in (.9, .95, .99, 1)))
        print(json.dumps(samples))


if __name__ == "__main__":
    main()
