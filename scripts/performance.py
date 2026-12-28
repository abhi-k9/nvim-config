"""Describe one portable report or compare two reports from the same harness."""

import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import statistics
import subprocess
import tempfile
import time


ROOT = Path(__file__).resolve().parents[1]
SCHEMA = 1


def lock_digest(root):
    pins = json.loads((root / "lazy-lock.json").read_text(encoding="utf-8"))
    return hashlib.sha256(json.dumps(pins, sort_keys=True).encode()).hexdigest()


def same_lock(left, right):
    return lock_digest(left) == lock_digest(right)


def git_environment(env=None):
    """Bind Git to the selected checkout, even inside a Git hook or editor."""
    child = (os.environ if env is None else env).copy()
    # Preserve transport, helpers and command-line config. GIT_CONFIG alone
    # redirects plain git config writes to a different repository's file.
    for name in ("GIT_CONFIG", "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR",
                 "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES",
                 "GIT_IMPLICIT_WORK_TREE", "GIT_PREFIX", "GIT_GRAFT_FILE", "GIT_SHALLOW_FILE",
                 "GIT_REPLACE_REF_BASE", "GIT_QUARANTINE_PATH", "GIT_NAMESPACE"):
        child.pop(name, None)
    return child


def metadata(source, nvim, msgpack, dedicated):
    env = git_environment()
    env["GIT_NO_LAZY_FETCH"] = "1"

    def version(*args, child_env=env):
        result = subprocess.run(args, cwd=source, env=child_env, capture_output=True, text=True, timeout=10)
        return result.stdout.splitlines()[0] if result.returncode == 0 and result.stdout else "unknown"

    # This probe runs before creating the editor profile. Even --version
    # opens a log, which could otherwise belong to the calling editor.
    nvim_version = None
    if nvim:
        with tempfile.TemporaryDirectory() as temp:
            child = dict(env, NVIM_LOG_FILE=str(Path(temp) / "nvim.log"), XDG_STATE_HOME=temp)
            nvim_version = version(nvim, "--version", child_env=child)

    # Hash only the workload and measurement code. A new config revision
    # must be distinguishable from a change to the experiment itself.
    harness = hashlib.sha256()
    for name in ("tests/manual/portable_resources.lua", "scripts/portable-smoke.py", "scripts/performance.py",
                 "tests/manual/benchmark.lua",
                 "tests/manual/portable_smoke.lua", "tests/mason_installer_spec.lua",
                 "tests/fixtures/mason_specs.lua", "tests/plugin_revisions.lua",
                 "tests/fixtures/editor_environment.lua", "tests/fixtures/drain.lua"):
        harness.update((ROOT / name).read_bytes().replace(b"\r\n", b"\n"))
    status = subprocess.run(["git", "--no-optional-locks", "status", "--porcelain", "--",
                             "init.lua", "lua", "doc", "docs", "README.md", "CHANGES.md", "lazy-lock.json"],
                            cwd=source, env=env, capture_output=True, timeout=10)
    return {
        "schema": SCHEMA,
        "utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "revision": version("git", "rev-parse", "HEAD"),
        "dirty": bool(status.returncode or status.stdout),
        "lock": lock_digest(source),
        "harness": harness.hexdigest(),
        "environment": {
            "os": platform.system(), "release": platform.release(), "arch": platform.machine(),
            "cpus": os.cpu_count(), "nvim": nvim_version, "git": version("git", "--version"),
            "python": platform.python_version(), "msgpack": msgpack.__version__ if msgpack else None, "ui": [180, 60] if nvim else None,
            "plugin_cache": "dedicated" if dedicated else "fresh",
        },
    }


def unit(name):
    if name.endswith("_kib"):
        return "KiB"
    if name.endswith(("_has_parser", "_highlighted")) or name in {"large_active_at_redraw", "native_sorter"}:
        return "flag"
    if name.startswith(("startup_", "end_")) or name in {"mason_probes", "keymap_entries"}:
        return "count"
    return "ms"


def distribution(values):
    ordered = sorted(values)
    count = len(ordered)
    return dict(median=statistics.median(ordered), p90=ordered[math.ceil(0.9 * count) - 1],
                maximum=ordered[-1], count=count)


def benchmark_report(samples):
    if not isinstance(samples, dict) or samples.keys() != {"cold", "warm"} or not all(
            isinstance(rows, list) and rows for rows in samples.values()):
        raise ValueError("expected complete cold/warm pairs")
    pairs = len(samples["cold"])
    if len(samples["warm"]) != pairs:
        raise ValueError("expected complete cold/warm pairs")
    for rows in samples.values():
        for row in rows:
            if not isinstance(row, dict) or not row or any(
                    type(value) not in (int, float) or not math.isfinite(value) for value in row.values()):
                raise ValueError("expected nonempty, finite numeric benchmark measurements")
    names = samples["cold"][0].keys()
    summary = {}
    for label, rows in samples.items():
        if any(row.keys() != names for row in rows):
            raise ValueError("inconsistent metrics across benchmark samples")
        summary[label] = {}
        for key in names:
            summary[label][key] = distribution(row[key] for row in rows)
    return {"phase": "bench", "pairs": pairs, "samples": samples, "summary": summary,
            "units": {key: unit(key) for key in names},
            "cache": {"cold": "empty XDG cache", "warm": "one primer then shared XDG cache",
                      "state": "fresh per editor", "data": "plugins only", "os": "not flushed", "order": "alternating"}}


def console_report(report):
    if report["phase"] == "cpp":
        return {k: report[k] for k in ("revision", "parameters", "summary", "growth", "outcome")}
    compact = {key: value for key, value in report.items() if key != "samples"}
    if report["phase"] != "bench":
        # Retain an auditable trace of the Windows first-access case in
        # the job log too, without printing the full autocmd inventory.
        original = report["before"]["diagnostic_buffers"]
        compact["diagnostic_handlers"] = {}
        for label, snapshot in report["samples"].items():
            buffers = snapshot["diagnostic_buffers"]
            compact["diagnostic_handlers"][label] = {
                "count": len(buffers),
                "added": {buf: ft for buf, ft in buffers.items() if buf not in original},
            }
        for boundary in ("before", "after"):
            compact[boundary] = {key: v for key, v in report[boundary].items() if not isinstance(v, dict)}
    return compact


def check_pair(before, after):
    """Refuse to assign a change of workload or toolchain to the tested revision."""
    if after["phase"] == "cpp":
        for report in (before, after):
            if report.get("outcome", {}).get("status") != "passed":
                raise ValueError("comparison needs two completed C++ workloads")
    for key in ("parameters", "fixture", "phase", "lock", "harness", "environment", "pairs", "cycles", "units", "cache"):
        if before.get(key) != after.get(key):
            raise ValueError(f"different {key} in reports, rerun both with the same harness and profile")
    if after["phase"] == "bench":
        for side in ("cold", "warm"):
            for name in after["units"]:
                if name.endswith("_has_parser") or name == "native_sorter":
                    flags = {row[name] for report in (before, after) for row in report["samples"][side]}
                    if len(flags) > 1:
                        raise ValueError(f"different {name} availability")


def identity(report):
    return report["revision"][:12] + (" (modified)" if report["dirty"] else "")


def registration_growth(snapshots):
    """Compare only like, settled layouts. Never infer leaks from memory alone."""
    if len(snapshots) < 3:
        return {}
    growth = {}
    for category in ("groups", "ungrouped"):
        for name in snapshots[-1][category]:
            counts = [s[category].get(name, 0) for s in snapshots]
            if all(a < b for a, b in zip(counts, counts[1:])):
                growth[category + "/" + name] = counts
    return growth


def cpp_summary(report):
    report["summary"] = {name: dict(distribution(values), stdev=statistics.pstdev(values))
                         for name, values in report["samples"].items() if values}
    report["units"] = dict.fromkeys(report["summary"], "ms")


def render_cpp(report, before):
    state = report["outcome"]
    location = state["stage"]
    if state.get("operation"):
        location += " / " + state["operation"]
    if state["status"] == "failed" and "visit" in state:
        location += f' after {len(report["samples"].get("open", []))} completed visits'
    survivors = state["survivors"] if state["survivors"] is not None else "unmeasured"
    lines = [f'{report["parameters"]["profile"]} · {report["environment"]["clangd"]} · '
             f'{state["status"]} at {location} · {state["timeouts"]} timeouts · '
             f'{state["cancellations"]} cancellations · {survivors} surviving children', "",
             "| Metric (ms) | N | Median | P90 | Max | Std dev |" + (" Δ median |" if before else ""),
             "|---|---:|---:|---:|---:|---:|" + ("---:|" if before else "")]
    for name, row in sorted(report["summary"].items()):
        delta = row["median"] - before["summary"][name]["median"] if before else 0
        lines.append(f'| {name} | {row["count"]} | {row["median"]:.2f} | {row["p90"]:.2f} | '
                     f'{row["maximum"]:.2f} | {row["stdev"]:.2f} |' + (f' {delta:+.2f} |' if before else ""))
    if not report["checkpoints"]:
        return lines
    lines += ["", "Memory in MiB. Windows shows private bytes here and working set separately in JSON. "
              "Other platforms show RSS.", "",
              "| Checkpoint | Attached | Lua KiB | Namespaces | Hooks | Editor | clangd | Server threads | Index shards |",
              "|---|---:|---:|---:|---:|---:|---:|---:|---:|"]
    for snap in report["checkpoints"]:
        def memory(key):
            proc = snap.get(key, {})
            value = proc.get("private_bytes", proc.get("rss_bytes"))
            return f"{value / 1048576:.1f}" if value is not None else "–"
        values = [snap.get(key, "–") for key in ("label", "attachments", "lua_kib", "namespaces", "autocmds")]
        values += [memory("editor"), memory("server"), snap.get("server", {}).get("threads", "–"), snap.get("shards", "–")]
        lines.append("| " + " | ".join(map(str, values)) + " |")
    if report["growth"] or (before and before["growth"]):
        lines += ["", "Registrations increasing at every settled checkpoint", ""]
        for item in ([before, report] if before else [report]):
            for batch, owners in item["growth"].items():
                for owner, counts in sorted(owners.items()):
                    lines.append(f"- {identity(item)} · {batch} · `{owner}` · " + " → ".join(map(str, counts)))
    return lines


def render(report, before=None):
    if before:
        if report["phase"] not in ("bench", "cpp"):
            raise ValueError("supply one lifecycle report or two benchmark reports")
        check_pair(before, report)
    env = report["environment"]
    revisions = (identity(before) + " to " if before else "") + identity(report)
    title = "C++" if report["phase"] == "cpp" else report["phase"].title()
    lines = [f"## {title} on {env['os']} {env['arch']} · {env['nvim'] or 'direct'}",
             "", revisions, ""]
    if report["phase"] == "cpp":
        return "\n".join(lines + render_cpp(report, before))
    if report["phase"] != "bench":
        lines += [f"{report['cycles']} cycles. After is the same layout after draining the event queue.",
                  "", "| Resource | Before | After | Closed | Idle |", "|---|---:|---:|---:|---:|"]
        snapshots = [report["samples"][k] for k in ("before", "after", "after_close", "after_safe_state")]
        for name in ("lua_kib", "rss_kib", "loaded_buffers", "buffers", "windows", "tabs", "plugins",
                     "timers", "active_timers", "processes", "terminal_jobs", "lsp_clients", "autocmds",
                     "control_handlers", "matchparen", "nvim.diagnostic.buf_wipeout", "ungrouped"):
            def count(s):
                return s["groups"].get(name, 0) if name == "ungrouped" else s.get(name, s["groups"].get(name, "–"))
            lines.append("| " + name + " | " + " | ".join(str(count(s)) for s in snapshots) + " |")
        lines += ["", "Owner increases before closing panels", ""]
        lines += ["- " + change for change in report["observed_autocmd_growth"]] or ["None observed."]
        return "\n".join(lines)

    lines += [f"Cold/warm pairs measured: {report['pairs']}. Times are per operation or batch. "
              "Small samples and shared hosts are noisy.", ""]
    if before:
        lines += ["Positive timing deltas indicate slower operations, listed first by milliseconds.", ""]
    for side in ("cold", "warm"):
        lines += [f"### {side.title()} cache", ""]
        results = report["summary"][side]
        prior = before["summary"][side] if before else {}
        lines += ["| Metric | Unit | " + ("Prior median | Change | " if before else "") +
                  "Median | P90 | Max |", "|---|---|" + ("---:|---:|" if before else "") + "---:|---:|---:|"]

        def rank(name):
            timed = report["units"][name] == "ms"
            delta = results[name]["median"] - prior[name]["median"] if before and timed else 0
            return not timed, -delta, name

        for name in sorted(results, key=rank):
            values = results[name]
            change = ""
            if before:
                old = prior[name]["median"]
                diff = values["median"] - old
                percent = f" ({100 * diff / old:+.1f}%)" if old and unit(name) == "ms" else ""
                change = f"{old:.2f} | {diff:+.2f}{percent} | "
            lines.append(f"| {name} | {report['units'][name]} | {change}{values['median']:.2f} | "
                         f"{values['p90']:.2f} | {values['maximum']:.2f} |")
        lines.append("")
    return "\n".join(lines)


def load(path):
    report = json.loads(path.read_text(encoding="utf-8"))
    if report.get("schema") != SCHEMA:
        raise ValueError("unsupported report schema")
    if report.get("phase") == "bench":
        # Never present cached aggregates from a truncated or edited run.
        measured = benchmark_report(report.get("samples"))
        for field in ("pairs", "units", "summary"):
            if report.get(field) != measured[field]:
                raise ValueError(f"benchmark {field} does not match raw samples")
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before", nargs="?", type=Path, help="optional earlier benchmark")
    parser.add_argument("report", type=Path)
    args = parser.parse_args()
    try:
        report = load(args.report)
        print(render(report, load(args.before) if args.before else None))
    except (OSError, ValueError, KeyError, TypeError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
