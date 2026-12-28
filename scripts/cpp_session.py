"""Optional C++ workloads for portable-smoke. Preparation never enters timings."""

import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import time

import cpp_fixture
import performance


ROOT = performance.ROOT
MANUAL = ROOT / "tests/manual"
# translation units, visits, simultaneous extra buffers, waves
PROFILES = {"smoke": (48, 10, 8, 1), "large": (7223, 100, 120, 1),
            "stress": (7223, 1280, 120, 5), "bare": (48, 10, 8, 1),
            "alias": (48, 10, 8, 1), "direct": (48, 3, 0, 0)}


def options(parser):
    group = parser.add_argument_group("opt-in C++ measurements")
    group.add_argument("--cpp", choices=PROFILES)
    group.add_argument("--clangd", help="executable (default: clangd on PATH)")
    group.add_argument("--cpp-parser", type=Path, help="trusted compiled cpp.so to copy into the profile")
    group.add_argument("--units", type=int, help="translation units (2 to 10000)")
    group.add_argument("--visits", type=int, help="visits (1 to 2000)")
    group.add_argument("--waves", type=int, help="hold/close waves (1 to 10)")
    group.add_argument("--idle-ms", type=int, help="settling time (0 to 30000 ms)")
    group.add_argument("--offline", action="store_true", help="use only prepared --data-home plugins")


def validate(parser, args):
    if args.data_home and args.cpp not in ("bare", "direct"):
        # Smoke, bench and C++ preparation can all restore plugin checkouts.
        personal = [Path.home() / ".local/share", Path.home()]
        personal.extend(Path(os.environ[key]) for key in ("XDG_DATA_HOME", "LOCALAPPDATA") if os.getenv(key))
        if any(args.data_home.resolve() == path.resolve() for path in personal):
            parser.error("--data-home requires a separate test cache")
    if not args.cpp:
        if args.offline or any(x is not None for x in
                               (args.clangd, args.cpp_parser, args.units, args.visits, args.waves, args.idle_ms)):
            parser.error("C++ options require --cpp")
        return
    if args.stress or args.bench is not None:
        parser.error("--cpp runs separately from --stress and --bench")
    if args.cpp == "direct" and args.visits and args.visits > 50:
        parser.error("direct runs at most 50 checks")
    if args.cpp == "alias" and os.name != "nt":
        parser.error("--cpp alias requires Windows")
    if args.cpp == "direct" and (args.waves is not None or args.idle_ms is not None):
        parser.error("direct checks have no waves or idle periods")
    if args.cpp == "direct" and (args.cpp_parser or args.config_root or args.nvim != "nvim"):
        parser.error("direct clangd runs without an editor")
    if args.offline and not args.data_home and args.cpp not in ("bare", "direct"):
        parser.error("--offline needs a prepared --data-home")
    if args.cpp_parser and not args.cpp_parser.is_file():
        parser.error("missing --cpp-parser file")
    for name, value, lo, hi in (("units", args.units, 2, 10000), ("visits", args.visits, 1, 2000),
                                ("waves", args.waves, 1, 10), ("idle-ms", args.idle_ms, 0, 30000)):
        if value is not None and not lo <= value <= hi:
            parser.error(f"--{name} accepts {lo} to {hi}")
    path = shutil.which(args.clangd if args.clangd is not None else "clangd")
    if not path:
        parser.error("clangd was not found; install it or pass --clangd")
    args.clangd = str(Path(path).resolve())
    try:
        version = subprocess.run([args.clangd, "--version"], capture_output=True, timeout=10, check=True)
        args.version = version.stdout.decode(errors="replace").splitlines()[0]
        if "clangd version" not in args.version:
            parser.error("--clangd did not identify itself as clangd")
    except (OSError, IndexError, subprocess.SubprocessError):
        parser.error("cannot run --clangd --version")

    if args.cpp == "direct":
        return
    try:
        import psutil
    except ImportError:
        parser.error("install the optional C++ probe dependency: python -m pip install psutil==7.2.2")


def parameters(args):
    units, visits, held, waves = PROFILES[args.cpp]
    units = args.units or units
    if args.cpp == "direct":
        return dict(profile=args.cpp, units=units, visits=args.visits or visits)
    idle = 2000 if args.cpp in ("large", "stress") else 500
    return dict(profile=args.cpp, units=units, visits=args.visits or visits,
                held=min(held, units - 1), waves=args.waves or waves, hover_interval=10 if args.cpp == "stress" else 1,
                idle_ms=idle if args.idle_ms is None else args.idle_ms)


def prepare(args, root, config, env, run_phase):
    app = "nvim-data" if os.name == "nt" else "nvim"
    if args.cpp not in ("direct", "bare"):
        if args.offline:
            env.update(NVIM_OFFLINE="1", GIT_NO_LAZY_FETCH="1", GIT_ALLOW_PROTOCOL="file")
        run_phase([args.nvim, "--headless", "--noplugin", "-u", "NONE", "-i", "NONE", "-l",
                   str(MANUAL / "portable_smoke.lua"), "verify" if args.offline else "prepare"], config, env, 180)
        # Isolate state (notably on Windows where stdpath("state") shares
        # the data tree). No writes through links into a reusable cache.
        lazy = Path(env["XDG_DATA_HOME"]) / app / "lazy"
        target = root / "measured" / app / "lazy"
        shutil.copytree(lazy, target)
        env["XDG_DATA_HOME"] = str(root / "measured")
        if args.cpp_parser:
            # Parser builds are disabled here. Reproduce the pinned plugin's
            # query installation instead of silently timing native indentation.
            # C++ inherits C queries, including the rules for indents.
            for language in ("c", "cpp"):
                source = target / "nvim-treesitter/runtime/queries" / language
                shutil.copytree(source, config / "queries" / language)
    if args.cpp_parser:
        (config / "parser").mkdir()
        shutil.copyfile(args.cpp_parser, config / "parser/cpp.so")
    env.update(NVIM_OFFLINE="1", GIT_ALLOW_PROTOCOL="file", GIT_NO_LAZY_FETCH="1",
               PORTABLE_CLANGD=args.clangd, XDG_CACHE_HOME=str(root / "empty-cache"),
               XDG_STATE_HOME=str(root / "empty-state"))
    # Preserve the configuration's default flags and Scoper command builder.
    # An executable with a custom basename needs an explicit argv instead.
    env["PATH"] = str(Path(args.clangd).parent) + os.pathsep + env["PATH"]
    if Path(args.clangd).stem.lower() != "clangd":
        prefs = config / "local.lua"
        prefs.write_text(prefs.read_text(encoding="utf-8").replace(
            "return {", "return { scoper = { lsp = { cmd = { vim.env.PORTABLE_CLANGD } } },", 1),
            encoding="utf-8")


def elapsed(start):
    return (time.perf_counter() - start) * 1000


def record(report, row, prefix=""):
    for key, value in row.items():
        report["samples"].setdefault(prefix + key, []).append(round(value, 3))


class Session:
    def __init__(self, report, project, executable, cold):
        self.report, self.project, self.executable = report, project, executable
        self.params, self.state = report["parameters"], report["outcome"]
        self.bare = self.params["profile"] == "bare"
        self.cold = cold
        self.children = self.server = None
        self.deadline = time.monotonic() + 1200

    def track(self, process):
        from cpp_process import Children
        self.children = Children(process)

    def capture_failure(self):
        # Remember detached children before the editor disappears. Killing
        # them first can trigger a replacement while the editor is still live.
        if self.children and self.state["survivors"] is None:
            self.state["children_at_failure"] = len(self.children.scan())

    def cleanup(self):
        if self.children:
            self.children.cleanup()
            self.state["after_cleanup"] = len(self.children.scan())
            if self.state["after_cleanup"]:
                raise RuntimeError("fixture child still running at cleanup")

    def stage(self, name):
        self.state.pop("operation", None)
        self.state["stage"] = name
        print(f"C++ {name}", flush=True)

    def call(self, operation, *args):
        remaining = self.deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError("C++ workload exceeded 20 minutes")
        self.state["operation"] = operation
        return self.request("nvim_exec_lua", ["local name = ...; return _G.portable_cpp[name](select(2, ...))",
                                              [operation, *args]], min(remaining, 45))

    def snapshot(self, label, boundary=None, attached=None):
        from cpp_process import counters
        snap = self.call("snapshot", boundary)
        snap.update(label=label, editor=counters(self.children.parent),
                    shards=sum(1 for _ in (self.project / ".cache/clangd/index").glob("*.idx")))
        if self.server:
            snap["server"] = counters(self.server)
        self.report["checkpoints"].append(snap)
        self.state["cancellations"] = snap["cancellations"]
        if attached is not None:
            if (snap["orphans"] or snap["terminal_jobs"] or snap["attachments"] != attached
                    or snap["lsp_clients"] != int(attached > 0)):
                raise RuntimeError(f"{label}: unexpected resources, clients or attachments")
        return snap

    def settle(self, label):
        time.sleep(self.params["idle_ms"] / 1000)
        self.snapshot(label + "_idle")
        self.snapshot(label + "_safe", "safe")
        return self.snapshot(label + "_gc", "gc", 1)

    def keys(self):
        self.call("keys", False)
        start = time.perf_counter()
        self.request("nvim_input", ["o// typed<Esc>"])
        while not self.call("keys", True):
            if elapsed(start) > 5000:
                raise TimeoutError("keyboard edit was not applied")
            time.sleep(.005)
        record(self.report, {"insert_redraw_undo": elapsed(start)})

    def churn(self):
        visits, units = self.params["visits"], self.params["units"]
        batch = min(160, max(10, (visits + 3) // 4))
        settled = []
        for start in range(0, visits, batch):
            label = f"churn_{start // batch + 1}"
            self.stage(label)
            self.call("clock", True)
            for i in range(start, min(start + batch, visits)):
                self.state["visit"] = i + 1
                # Representative visits wait for a usable AST before editing.
                # Stress also closes files with pending work between probes.
                record(self.report, self.call("visit", 1 + i % (units - 1),
                                              i % self.params["hover_interval"] == 0, i % 10 == 0))
                if i % 5 == 0:
                    self.keys()
            for value in self.call("clock", False):
                record(self.report, {"event_loop_lag": value})
            self.snapshot(label)
            settled.append(self.settle(label))
        self.check_growth("churn", settled)

    def check_growth(self, label, settled):
        growth = performance.registration_growth(settled)
        if growth:
            self.report["growth"][label] = growth
            if any(key.startswith("groups/user_") or key == "groups/DAPUIControls" for key in growth):
                raise RuntimeError("configuration handlers grew at every settled checkpoint")

    def waves(self):
        held = self.params["held"]
        settled = []
        for wave in range(self.params["waves"]):
            label = f"wave_{wave + 1}"
            self.stage(label)
            for i in range(held):
                self.call("hold", 1 + (wave * held + i) % (self.params["units"] - 1))
            time.sleep(self.params["idle_ms"] / 1000)
            self.snapshot(label + "_held", "gc", held + 1)
            for i in range(min(32, held)):
                record(self.report, self.call("switch", held - i))
            record(self.report, self.call("release"))
            self.snapshot(label + "_closed")
            settled.append(self.settle(label))
        self.check_growth("waves", settled)

    def verify_launch(self):
        self.state["operation"] = "server_command"
        evidence = {}
        self.report.setdefault("launches", []).append(evidence)
        self.server = self.children.server(self.executable, self.project, evidence)
        self.state.pop("operation", None)

    def wait_server(self, name, start):
        from cpp_process import wait_exit
        if wait_exit([self.server], 12):
            self.state["survivors"] = 1
            raise TimeoutError(f"old clangd process still running after {name}")
        record(self.report, {name: elapsed(start)})
        self.server = None

    def exercise(self, request, ready):
        self.request = request
        prefix = "cold_" if self.cold else "warm_"
        record(self.report, {"init_to_enter": ready[0], "process_to_redraw": ready[1]}, prefix)
        if self.cold:
            return
        self.stage("warmup")
        request("nvim_exec_lua", [
            "local path = ...; _G.portable_cpp = assert(loadfile(path))(select(2, ...))",
            [str(MANUAL / "cpp_session.lua"), self.bare, bool(self.report["environment"]["parser"]),
             str(MANUAL / "portable_resources.lua")]])
        self.snapshot("before_warmup", "gc", 0)
        record(self.report, self.call("start"), "first_")
        # A definition inside the guarded block proves the DB was used even
        # with quiet logging. Also verify the actual child's argv, not config.
        self.verify_launch()
        self.snapshot("first_file", "gc", 1)
        self.call("visit", 1, True, True)
        record(self.report, self.call("diagnostics"))
        if not self.bare:
            record(self.report, self.call("large"))
        self.settle("warmup")
        self.churn()
        self.waves()
        if not self.bare:
            self.stage("session")
            record(self.report, self.call("session"))
            self.snapshot("restored", "gc", 2)
            protected = self.call("reset")
            self.snapshot("before_restart", "gc", 1)
            self.stage("restart")
            start = time.perf_counter()
            self.call("restart", protected)
            self.wait_server("restart", start)
            self.verify_launch()
            self.settle("restarted")
        self.stage("server_exit")
        start = time.perf_counter()
        self.call("stop")
        self.wait_server("server_exit", start)
        self.call("detached")
        self.snapshot("server_stopped", "gc", 0)
        self.stage("editor_exit")

    def finished(self, start):
        from cpp_process import wait_exit
        record(self.report, {"cold_exit" if self.cold else "editor_exit": elapsed(start)})
        pending = wait_exit(self.children.scan(), 3)
        self.state["survivors"] = len(pending)
        if pending:
            raise RuntimeError(f"{len(pending)} children survived Neovim")
        if not self.cold:
            self.report["checkpoints"].append(dict(label="shutdown", survivors=0))


def direct(args, report, project, env, process_options):
    """Compiler control: check a real translation unit, including process exit."""
    params, state = report["parameters"], report["outcome"]
    report["cache"] = {"os": "not flushed", "server": "fresh per check"}
    state["stage"] = "clangd_check"
    for i in range(params["visits"] + 1):
        path = project / cpp_fixture.unit(1 + i % (params["units"] - 1))
        start = time.perf_counter()
        result = subprocess.run([args.clangd, "--compile-commands-dir=" + str(project), "--check=" + str(path)],
                                env=env, cwd=project, capture_output=True, timeout=30, **process_options())
        if result.returncode or b"PORTABLE_DATABASE" not in result.stderr:
            raise RuntimeError(f"clangd check failed to compile unit {i} with database flags")
        if i:  # Exclude the primer.
            record(report, {"clangd_check": elapsed(start)})
    report["database_verified"] = True
    state["survivors"] = 0


def run(args, root, config, metadata, isolated_environment, run_phase, run_ui, process_options):
    errors = (OSError, RuntimeError, ValueError, subprocess.SubprocessError)
    if args.cpp != "direct":
        import psutil
        errors += (psutil.Error,)
        metadata["environment"]["psutil"] = psutil.__version__
    if args.cpp in ("bare", "direct"):
        metadata["environment"]["plugin_cache"] = "unused"
    harness = hashlib.sha256(metadata["harness"].encode())
    for file in [*sorted((ROOT / "scripts").glob("cpp_*.py")), MANUAL / "cpp_session.lua"]:
        harness.update(file.read_bytes())
    metadata["environment"].update(clangd=args.version,
                                   parser=hashlib.sha256(args.cpp_parser.read_bytes()).hexdigest()
                                   if args.cpp_parser else None)
    metadata["harness"] = harness.hexdigest()
    state = dict(status="failed", stage="preparation", timeouts=0, cancellations=0, survivors=None)
    report = dict(metadata, phase="cpp", parameters=parameters(args), outcome=state,
                  samples={}, checkpoints=[], growth={},
                  cache=dict(index="fresh", os="not flushed", startup="empty then primed"))
    try:
        env = isolated_environment(root, args.data_home if args.cpp not in ("bare", "direct") else None)
        for key in ("CLANGD_FLAGS", "CPATH", "CPLUS_INCLUDE_PATH", "INCLUDE", "CLANG_CONFIG_FILE_SYSTEM_DIR"):
            env.pop(key, None)
        if os.name == "nt":
            env.update(APPDATA=str(root / "roaming"), LOCALAPPDATA=str(root / "local"))
        env.update(TMP=str(root), TEMP=str(root), TMPDIR=str(root), GIT_TERMINAL_PROMPT="0",
                   SHELL="cmd.exe" if os.name == "nt" else "/bin/sh")
        # Online preparation may need the caller's transport and helpers.
        # Only the synthetic workload needs predictable Git defaults.
        prepare(args, root, config, env, run_phase)
        for key in ("GIT_TEMPLATE_DIR", "GIT_CONFIG_PARAMETERS"):
            env.pop(key, None)
        env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_COUNT="0")
        project = root / "C++ café"
        report["fixture"] = cpp_fixture.generate(project, report["parameters"]["units"], env)
        if args.cpp == "alias":
            project = cpp_fixture.short_path(project)
            if not project:
                state.update(status="skipped", stage="no Windows short path")
                return 0
        if args.cpp == "direct":
            direct(args, report, project, env, process_options)
        else:
            for cold in (True, False):
                state.update(stage="cold_startup" if cold else "warm_startup", survivors=None)
                session = Session(report, project, args.clangd, cold)
                run_ui(args.nvim, None, "cpp", project, env, session=session)
        state.update(status="passed", stage="shutdown")
        return 0
    except errors as error:
        if isinstance(error, (TimeoutError, subprocess.TimeoutExpired)) or "timeout" in str(error).lower():
            state["timeouts"] += 1
        for method in ("hover", "definition", "completion", "attachment", "diagnostic", "client removal"):
            if method in str(error):
                state["operation"] = method
                break
        print(f"C++ check failed at {state['stage']}: {error}", flush=True)
        return 1
    finally:
        performance.cpp_summary(report)
        if args.json_out:
            args.json_out.write_text(json.dumps(report, sort_keys=True, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(performance.console_report(report), sort_keys=True), flush=True)
