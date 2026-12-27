#!/usr/bin/env python3
"""Run opt-in smoke, stress or paired benchmarks with isolated state and hard deadlines."""

import argparse
import json
import os
from pathlib import Path
import queue
import shutil
import signal
import subprocess
import tempfile
import threading
import time


REPO = Path(__file__).resolve().parents[1]
PREFERENCES = """return {
  globals = { treesitter_auto_install = false, tooling_reminder_days = 0 },
  tools = { servers = {}, packages = {}, parsers = {} },
  sessions = { auto_save = false, auto_restore = false },
  -- Install motion-dependent plugins before verifying the entire lock.
  -- The measured UI and benchmarks still use reduced motion.
  ui = { reduced_motion = not vim.g.portable_smoke_prepare },
  plugins = {
    -- mason-lspconfig refreshes even with an empty ensure_installed.
    -- Only seed_roundtrip.py's explicit online setup installs StyLua.
    { "mason-org/mason.nvim", build = false,
      opts = { registry_cache = { refresh = vim.env.SEED_PHASE == "prepare" } } },
    { "mason-org/mason-lspconfig.nvim", opts = { automatic_enable = false } },
    { "abhi-k9/mason-tool-installer.nvim", opts = { run_on_start = false } },
    { "nvim-treesitter/nvim-treesitter", build = false },
    { "nvim-telescope/telescope-fzf-native.nvim", build = false },
  },
}
"""


def stop_tree(process):
    if process.poll() is not None:
        return
    if os.name == "nt":
        try:
            subprocess.run(["taskkill", "/PID", str(process.pid), "/T", "/F"],
                           check=False, timeout=10, stdout=subprocess.DEVNULL)
        finally:
            if process.poll() is None:
                process.kill()
    else:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    process.wait(timeout=5)


def process_options():
    return {"creationflags": subprocess.CREATE_NEW_PROCESS_GROUP} if os.name == "nt" else {"start_new_session": True}


def run_phase(command, directory, env, seconds):
    start = time.perf_counter()
    with subprocess.Popen(command, cwd=directory, env=env, **process_options()) as process:
        try:
            code = process.wait(timeout=seconds)
        except (subprocess.TimeoutExpired, KeyboardInterrupt):
            # Stop only this fixture's process tree, including any git children.
            stop_tree(process)
            raise
    print(f"{command[-1]} phase: {time.perf_counter() - start:.2f}s (limit {seconds}s)", flush=True)
    if code:
        raise RuntimeError(f"Neovim exited with status {code}")


def wait_for_shutdown(process, reader, label):
    """Distinguish a slow exit after the UI replied from a workload timeout."""
    try:
        status = process.wait(timeout=5)
    except subprocess.TimeoutExpired:
        state = "running" if reader.is_alive() else "stopped"
        raise RuntimeError(f"{label} replied but shutdown exceeded 5s after qa! "
                           f"(PID {process.pid}, RPC reader {state})") from None
    if status:
        raise RuntimeError(f"{label} shutdown failed with status {status} (0x{status & 0xffffffff:08x})")


def run_ui(nvim, fixture, phase, directory, env, *, sample=None, session=None):
    import msgpack

    timeout = max(45, 30 + int(env["NVIM_STRESS_CYCLES"]) * 0.6) if phase == "stress" else 45
    start, replies = time.perf_counter(), queue.Queue()
    command = [nvim, "--embed", "--headless", "--noplugin", "-u", "NONE", "-i", "NONE"]
    if phase == "bench" or session:
        # A real startup waits for UI attach. A scheduled VimEnter callback
        # acknowledges the first redraw before we send any timed workloads.
        startup = """lua local start = vim.uv.hrtime()
vim.api.nvim_create_autocmd('VimEnter', {once=true, callback=function()
  local init = (vim.uv.hrtime() - start) / 1e6
  if package.loaded.lazy then require("lazy.core.config").options.checker.enabled = false end
  vim.schedule(function()
    vim.cmd('redraw!')
    vim.rpcnotify(1, 'bench_ready', init)
  end)
end})"""
        command = [nvim, "--embed", "-i", "NONE", "--cmd", startup]
        if session and session.bare:
            command.extend(["-u", "NONE", "--noplugin"])
    with tempfile.TemporaryFile() as log, subprocess.Popen(
        command,
        cwd=directory, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
        stderr=log, bufsize=0, **process_options(),
    ) as process:
        def receive():
            answered = False
            try:
                for packet in msgpack.Unpacker(process.stdout, raw=False, unicode_errors="replace", read_size=4096):
                    if packet[0] == 2 and packet[1] == "bench_ready":
                        replies.put((packet[2][0], (time.perf_counter() - start) * 1000))
                    if packet[0] == 2 and packet[1] == "portable_smoke_stage":
                        print(f"Native smoke - {packet[2][0]}", flush=True)
                        continue
                    # Drain redraw notifications; only responses finish the check.
                    if packet[0] == 1 and (packet[1] != 1 or packet[2] is not None):
                        replies.put(packet)
                        # Drain the UI through a normal exit, too.
                        answered = True
                if answered and not session:
                    return
                # A closed stdout can precede the process exit notification.
                # Keep the wait bounded if a live process closed only its pipe.
                try:
                    status = process.wait(timeout=1)
                    reason = f"exited with status {status} (0x{status & 0xffffffff:08x})"
                except subprocess.TimeoutExpired:
                    reason = "closed the RPC channel"
                replies.put(RuntimeError(f"embedded Neovim {reason} before replying"))
            except Exception as error:
                replies.put(error)

        # Requests are sequential. Keep draining redraws and stderr (redirected
        # straight to a file) while Lua waits for LSP, and through process exit.
        def request(method, params, seconds=timeout):
            process.stdin.write(msgpack.packb([0, 2, method, params]))
            try:
                reply = replies.get(timeout=seconds)
            except queue.Empty as error:
                raise TimeoutError(f"embedded {phase} exceeded {seconds:g} seconds") from error
            if isinstance(reply, Exception):
                raise RuntimeError(str(reply))
            if reply[2] is not None:
                raise RuntimeError(str(reply[2]))
            return reply[3]

        reader = threading.Thread(target=receive, daemon=True)
        reader.start()
        try:
            if session:
                session.track(process)
            process.stdin.write(msgpack.packb([0, 1, "nvim_ui_attach", [180, 60, {"ext_linegrid": True}]]))
            if phase == "bench" or session:
                ready = replies.get(timeout=30)
                if not isinstance(ready, tuple):
                    raise RuntimeError(str(ready))
            if session:
                session.exercise(request, ready)
            else:
                report = request("nvim_exec_lua", [
                    "local path, phase = ...; arg = { phase }; return dofile(path)",
                    [str(fixture), phase],
                ])
            ending = time.perf_counter()
            # Let Neovim reap outstanding jobs after measurement. In
            # particular, taskkill can race a short-lived Windows child.
            process.stdin.write(msgpack.packb([2, "nvim_command", ["qa!"]]))
            wait_for_shutdown(process, reader, f"{phase} {sample}" if sample else phase)
            if session:
                return session.finished(ending)
            if phase == "bench":
                return dict(report, init_to_enter=ready[0], process_to_redraw=ready[1])
            # terminal-parity.py shares the transport and consumes stdout.
            if phase not in ("stress", "smoke"):
                print(json.dumps(report), flush=True)
        except queue.Empty as error:
            raise TimeoutError("timed out waiting for VimEnter") from error
        finally:
            try:
                if session:
                    session.capture_failure()
            finally:
                try:
                    stop_tree(process)
                finally:
                    reader.join(timeout=2)
                    if session:
                        session.cleanup()
            log.seek(0)
            details = log.read(4096).decode("utf-8", errors="replace")
            if details:
                print(details, flush=True)
    print(f"{phase} phase: {time.perf_counter() - start:.2f}s (limit {timeout:g}s)", flush=True)
    return report


def benchmark(nvim, config, env, root, pairs):
    """Alternate empty and primed XDG caches with identical pinned plugins."""

    from performance import benchmark_report

    fixture = REPO / "tests/manual/benchmark.lua"
    samples = {"cold": [], "warm": []}

    # Use this runner's fixture against the selected config's own Mason
    # spec and tool policy, even when benchmarking a previous checkout.
    fixture_dir = config / "tests/fixtures"
    fixture_dir.mkdir(parents=True)
    shutil.copy2(REPO / "tests/fixtures/mason_specs.lua", fixture_dir)
    app = "nvim-data" if os.name == "nt" else "nvim"
    lazy = Path(env["XDG_DATA_HOME"]) / app / "lazy"
    # Reuse only verified plugins. Keep their paths stable for the warm
    # bytecode cache. Never clean or relocate entries in --data-home.
    home = root / "sample-data"
    data = home / app
    data.mkdir(parents=True)
    if os.name == "nt":
        # Creating symlinks on Windows can require administrator privileges.
        shutil.copytree(lazy, data / "lazy")
    else:
        (data / "lazy").symlink_to(lazy, target_is_directory=True)
    env = dict(env, XDG_DATA_HOME=str(home))

    def run(label, index):
        case = root / f"{label}-{index}"
        cache = case / "cache" if label == "cold" else root / "primed"
        case.mkdir()
        child = dict(env, HOME=str(case), USERPROFILE=str(case), TMP=str(case), TMPDIR=str(case),
                     TEMP=str(case), XDG_CACHE_HOME=str(cache), XDG_STATE_HOME=str(case / "state"),
                     NVIM_BENCH_ROOT=str(config))
        row = run_ui(nvim, fixture, "bench", config, child, sample=case.name)
        # Park generated sessions, history and project state outside the
        # data path before the next editor. The case dies with the run.
        for entry in list(data.iterdir()):
            if entry.name != "lazy":
                entry.rename(case / entry.name)
        # The isolated registry requires its own process. Only the three
        # Lua intervals count, excluding synthetic package construction.
        command = [nvim, "--headless", "--noplugin", "-u", "NONE", "-i", "NONE",
                   "-l", str(REPO / "tests/mason_installer_spec.lua"), "offline-registry", "bench",
                   str(lazy / "mason.nvim"), str(lazy / "mason-tool-installer.nvim")]
        output = subprocess.run(command, cwd=config, env=child, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True, timeout=45)
        if output.returncode:
            raise RuntimeError(output.stdout[-1500:])
        try:
            sample = json.loads(output.stdout.splitlines()[-1])
        except (IndexError, ValueError) as error:
            raise RuntimeError("missing provisioning result") from error
        if sample["probes"] != 0:
            raise RuntimeError("installed Mason packages triggered a Python prerequisite probe")
        row.update({"mason_" + key: value for key, value in sample.items()})
        return row

    run("warm", 0)
    for index in range(1, pairs + 1):
        for label in (["cold", "warm"] if index % 2 else ["warm", "cold"]):
            samples[label].append(run(label, index))
    return benchmark_report(samples)



def isolated_environment(root, data_home=None):
    """Keep editor state and PTY shell startup files inside the disposable profile."""
    env = os.environ.copy()
    for name in ("NVIM", "SEED_PHASE", "VIMINIT", "EXINIT", "NVIM_LISTEN_ADDRESS", "VIM", "VIMRUNTIME",
                 "NVIM_RPLUGIN_MANIFEST", "SCOPER_STATE_DIR", "SCOPER_EXECUTABLE",
                 "BASH_ENV", "ENV", "ZDOTDIR", "HISTFILE", "INPUTRC",
                 "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR",
                 "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES",
                 "GIT_IMPLICIT_WORK_TREE", "GIT_PREFIX", "GIT_GRAFT_FILE", "GIT_SHALLOW_FILE",
                 "GIT_REPLACE_REF_BASE", "GIT_QUARANTINE_PATH", "GIT_NAMESPACE"):
        env.pop(name, None)
    env.update(HOME=str(root), USERPROFILE=str(root))
    env["XDG_CONFIG_DIRS"] = str(root / "system-config")
    env["XDG_DATA_DIRS"] = str(root / "system-data")
    env["NVIM_APPNAME"] = "nvim"
    (root / "log").mkdir()
    env["NVIM_LOG_FILE"] = str(root / "log" / "nvim.log")
    for kind in ("CONFIG", "STATE", "CACHE", "DATA"):
        path = data_home.resolve() if kind == "DATA" and data_home else root / kind.lower()
        path.mkdir(parents=True, exist_ok=True)
        env[f"XDG_{kind}_HOME"] = str(path)
    return env


def ui_requirements(parser, executable):
    nvim = shutil.which(executable)
    if not nvim:
        parser.error("Neovim was not found; install it or pass --nvim")
    nvim = os.path.abspath(nvim)  # Child processes run in a different working directory.
    try:
        import msgpack  # check the optional transport before downloads
    except ImportError:
        parser.error("install the optional test transport first: python -m pip install msgpack==1.2.1")
    return nvim, msgpack


def main():
    # seed_roundtrip.py reads PREFERENCES via runpy without adding scripts to sys.path.
    import performance

    import cpp_session

    parser = argparse.ArgumentParser(description=__doc__)
    cpp_session.options(parser)
    parser.add_argument("--stress", action="store_true", help="also run 25 bounded lifecycle cycles")
    parser.add_argument("--data-home", type=Path, help="reuse a dedicated test data cache; never use your normal Neovim data")
    parser.add_argument("--nvim", default="nvim", help="Neovim executable (default: nvim on PATH)")
    parser.add_argument("--bench", type=int, metavar="PAIRS", help="measure 1 to 50 cold/warm pairs")
    parser.add_argument("--cycles", type=int, help="override --stress cycle count (1 to 200, default 25)")
    parser.add_argument("--json-out", type=Path, help="save the versioned report, including individual samples")
    parser.add_argument("--config-root", type=Path, help="benchmark a trusted checkout with the same lockfile")
    args = parser.parse_args()
    if args.cycles is not None and (not args.stress or not 1 <= args.cycles <= 200):
        parser.error("--cycles needs --stress and accepts 1 to 200")
    cpp_session.validate(parser, args)
    source = REPO
    if args.config_root:
        source = args.config_root.resolve()
        if not (args.bench or args.cpp) or not (source / "init.lua").is_file():
            parser.error("--config-root requires --bench or --cpp and a configuration checkout")
        try:
            matched = performance.same_lock(REPO, source)
        except (OSError, ValueError) as error:
            parser.error(str(error))
        if not matched:
            parser.error("both checkouts must have the same lazy-lock.json")

    if args.bench is not None and (args.stress or not 1 <= args.bench <= 50):
        parser.error("--bench accepts 1 to 50 pairs and runs separately from --stress")
    if args.cpp == "direct":
        nvim, msgpack = None, None
    else:
        nvim, msgpack = ui_requirements(parser, args.nvim)
        args.nvim = nvim
    try:
        metadata = performance.metadata(source, nvim, msgpack, args.data_home is not None)
    except (OSError, subprocess.TimeoutExpired) as error:
        parser.error(str(error))
    # Copy only shipped config surfaces. Ignore private local.lua; Lazy can
    # rewrite only the copied lockfile, leaving the working checkout untouched.
    with tempfile.TemporaryDirectory(prefix="nvim-portable-") as temporary:
        root = Path(temporary).resolve()
        config = root / "config" / "nvim"
        config.mkdir(parents=True)
        for name in ("init.lua", "lazy-lock.json", "README.md", "CHANGES.md"):
            shutil.copy2(source / name, config / name)
        for name in ("lua", "docs", "doc"):
            if (args.bench or args.cpp) and name == "doc" and not (source / name).exists():
                continue  # Older benchmark baselines predate native help.
            shutil.copytree(source / name, config / name)
        (config / "local.lua").write_text(PREFERENCES, encoding="utf-8")
        if args.cpp:
            return cpp_session.run(args, root, config, metadata, isolated_environment, run_phase, run_ui, process_options)
        env = isolated_environment(root, args.data_home)
        env["NVIM_STRESS_CYCLES"] = str(args.cycles or 25)
        fixture = REPO / "tests" / "manual" / "portable_smoke.lua"
        command = [nvim, "--headless", "--noplugin", "-u", "NONE", "-i", "NONE", "-l"]
        try:
            if not args.bench:
                context = REPO / "tests" / "fixtures" / "window_context.lua"
                run_phase([*command, str(context)], config, env, 15)
            run_phase([*command, str(fixture), "prepare"], config, env, 180)
            if args.bench:
                # Preparation already verified the entire lock. Timed Git
                # work uses local synthetic repositories only.
                env.update(GIT_ALLOW_PROTOCOL="file", GIT_TERMINAL_PROMPT="0",
                           SHELL="cmd.exe" if os.name == "nt" else "/bin/sh")
                report = benchmark(nvim, config, env, root, args.bench)
            else:
                # Test the first parser install and a mixed-version upgrade
                # in separate editors without touching the verified cache.
                for startup in ("cold_install.lua", "lock_upgrade.lua"):
                    run_phase([*command, str(REPO / "tests/fixtures" / startup)], REPO, env, 30)
                # Exercise the actual checkhealth FileType event, Windows launcher
                # shims and a disposable local registry before the UI loads LSP.
                for health in ("health_profile.lua", "health_registry.lua"):
                    case = REPO / "tests" / "fixtures" / health
                    run_phase([*command, str(case), "portable"], REPO, env, 45)
                report = run_ui(nvim, fixture, "stress" if args.stress else "smoke", config, env)
            report.update(metadata)
            if args.json_out:
                args.json_out.write_text(json.dumps(report, sort_keys=True, indent=2) + "\n", encoding="utf-8")
            # Keep existing stdout fields, without flooding CI with every
            # owner at every checkpoint. The artifact has the full samples.
            print(json.dumps(performance.console_report(report), sort_keys=True), flush=True)
        except (OSError, RuntimeError, ValueError, subprocess.TimeoutExpired) as error:
            print(f"Portable check failed: {error}", flush=True)
            return 1
        except KeyboardInterrupt:
            return 130
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
