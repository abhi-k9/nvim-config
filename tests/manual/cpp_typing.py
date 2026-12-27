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
WORD = "xvariable"
READY = """lua vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = function()
  vim.schedule(function() vim.rpcnotify(1, "ready") end)
end })"""
POSITION = """
vim.api.nvim_win_set_cursor(0, {4172, 11})
vim.cmd("redraw!")
local pos = vim.fn.screenpos(0, 4172, 12)
return {pos.row - 1, pos.col - 1}
"""
OPEN = """
local server = ...
local api = vim.api
require("lazy.core.config").options.checker.enabled = false
require("lazy").load({ plugins = { "nvim-lspconfig" } })
local indexed = false
api.nvim_create_autocmd("LspProgress", { callback = function(ev)
  local p = ev.data.params
  if p.token == "backgroundIndexProgress" and p.value.kind == "end" then indexed = true end
end })
vim.lsp.enable("clangd", server)
vim.cmd.edit("src8346.cpp")
local buf = api.nvim_get_current_buf()
local highlighter = assert(vim.treesitter.highlighter.active[buf])
assert(highlighter.tree:lang() == "cpp" and vim.treesitter.query.get("cpp", "highlights"))
assert(vim.treesitter.query.get("cpp", "indents") and vim.bo.indentexpr:find("cpp_indent"))
api.nvim_win_set_cursor(0, {4172, 11})
vim.cmd("normal! zz")
if server then
  assert(vim.wait(120000, function() return indexed end, 20), "no end of background indexing")
end
assert(#vim.lsp.get_clients({ bufnr = buf }) == (server and 1 or 0))
assert(api.nvim_get_current_line() == "    return y + 10;")
vim.cmd("redraw!")
"""
VERIFY = """
local word, seq = ...
local undo = vim.fn.undotree()
assert(undo.seq_last == seq and undo.seq_cur == (word == "" and 0 or seq))
assert(vim.bo.modified == (word ~= ""))
assert(vim.api.nvim_get_current_line() == "    return " .. word .. "y + 10;")
assert(vim.deep_equal(vim.api.nvim_win_get_cursor(0), {4172, 11 + math.max(0, #word - 1)}))
"""


def measure(editor, packets, server, msgpack, cycles):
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
    send("nvim_exec_lua", OPEN, [server])
    wait_for(timeout=130)
    time.sleep(1)  # Allow startup UI callbacks to settle before the two warm-up cycles.
    samples = {name: [] for name in ("enter", "first", "following", "escape", "undo")}

    for seq in range(1, cycles + 3):
        send("nvim_exec_lua", POSITION, [])
        row, col = wait_for()

        def key(name, keys, expected_mode, offset, text):
            def matches(stamp):
                return (stamp >= start and mode == expected_mode and cursor == [row, col + offset]
                        and "".join(grid[row][col:col + len(text)]) == text)

            start = time.perf_counter()
            editor.stdin.write(msgpack.packb([2, "nvim_input", [keys]]))
            end = wait_for(matches)
            if seq > 2:  # Prime deferred plugin loads and completion.
                samples[name].append(round((end - start) * 1000, 3))
            time.sleep(max(0, start + .05 - time.perf_counter()))

        key("enter", "i", "insert", 0, "y")
        for i, char in enumerate(WORD, 1):
            key("first" if i == 1 else "following", char, "insert", i, WORD[:i])
        key("escape", "<Esc>", "normal", len(WORD) - 1, WORD)
        send("nvim_exec_lua", VERIFY, [WORD, seq])
        wait_for()
        key("undo", "u", "normal", 0, "y + 10;")
        send("nvim_exec_lua", VERIFY, ["", seq])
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
            samples = measure(editor, packets, not args.no_clangd, msgpack, args.cycles)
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
    parser.add_argument("--no-clangd", action="store_true")
    parser.add_argument("--index", action="store_true", help="generate 7,223 translation units")
    parser.add_argument("--cycles", type=int, default=10)
    args = parser.parse_args()
    if not 1 <= args.cycles <= 200 or not performance.same_lock(ROOT, args.config_root):
        parser.error("use 1 to 200 cycles and a checkout with the same lock")
    args.nvim, msgpack = portable.ui_requirements(parser, "nvim")
    args.offline, args.cpp = True, "smoke"
    args.clangd = shutil.which("clangd")
    if not args.clangd:
        parser.error("the C++ profile needs clangd on PATH")
    with tempfile.TemporaryDirectory(prefix="nvim-typing-") as tmp:
        root = Path(tmp).resolve()
        env = portable.isolated_environment(root, args.data_home)
        env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_COUNT="0")
        env.update(TMP=str(root), TEMP=str(root), TMPDIR=str(root), GIT_TERMINAL_PROMPT="0")
        for name in ("CLANGD_FLAGS", "GIT_TEMPLATE_DIR", "GIT_CONFIG_PARAMETERS", "GIT_CONFIG"):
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
            ordered = sorted(values)
            print(name, len(values), round(statistics.median(values), 4),
                  *(ordered[math.ceil(p * len(values)) - 1] for p in (.9, .95, .99, 1)))
        print(json.dumps(samples))


if __name__ == "__main__":
    main()
