"""Offline tests of the portable report format. No editor or UI transport needed."""

from copy import deepcopy
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
import performance


RUNNER = ROOT / "scripts/portable-smoke.py"


def benchmark():
    rows = [{"first_file": i, "mason_probes": 0, "startup_lua_kib": 10, "source.lua_has_parser": 1}
            for i in range(10, 0, -1)]
    report = performance.benchmark_report({"cold": rows, "warm": list(reversed(rows))})
    report.update(schema=1, revision="123456789abcdef", dirty=False, harness="fixture", lock="pins",
                  environment={"os": "Linux", "arch": "x86_64", "nvim": "0.13"})
    return report


class PortableReports(unittest.TestCase):
    def test_shutdown_diagnostic_identifies_sample_without_echoing_command(self):
        shutdown = runpy.run_path(str(RUNNER))["wait_for_shutdown"]
        process, reader = Mock(pid=42), Mock()
        process.wait.side_effect = subprocess.TimeoutExpired(["nvim", "--cmd", "private"], 5)
        reader.is_alive.return_value = True
        with self.assertRaisesRegex(RuntimeError, r"bench cold-2 replied.*5s.*PID 42, RPC reader running") as error:
            shutdown(process, reader, "bench cold-2")
        process.wait.assert_called_once_with(timeout=5)
        self.assertNotIn("private", str(error.exception))
        process.wait.side_effect = None
        process.wait.return_value = -1
        with self.assertRaisesRegex(RuntimeError, r"smoke shutdown failed.*-1.*0xffffffff"):
            shutdown(process, reader, "smoke")

    def test_disposable_ui_profile_isolates_shell_and_editor_overrides(self):
        isolated = runpy.run_path(str(RUNNER))["isolated_environment"]
        overrides = dict.fromkeys(("BASH_ENV", "ENV", "ZDOTDIR", "SCOPER_STATE_DIR", "NVIM_LISTEN_ADDRESS",
                                   "NVIM_RPLUGIN_MANIFEST", "VIMINIT", "GIT_DIR"), "outside")
        with tempfile.TemporaryDirectory() as tmp, patch.dict(os.environ, overrides):
            root = Path(tmp)
            for name, data in (("terminal", None), ("smoke", root / "plugins")):
                profile = root / name
                (profile / "config").mkdir(parents=True)
                env = isolated(profile, data)
                self.assertEqual(env["HOME"], str(profile))
                self.assertEqual(env["USERPROFILE"], str(profile))
                for key in ("TMPDIR", "TEMP", "TMP"):
                    self.assertEqual(Path(env[key]), profile / "tmp")
                    self.assertTrue(Path(env[key]).is_dir())
                self.assertTrue(overrides.keys().isdisjoint(env))
                self.assertEqual(Path(env["XDG_DATA_HOME"]), (data or profile / "data").resolve())
                self.assertEqual(os.environ["VIMINIT"], "outside")

    def test_metadata_isolates_the_editor_version_probe(self):
        with patch.dict(os.environ, NVIM_LOG_FILE="personal.log"), \
                patch.object(subprocess, "run", return_value=Mock(returncode=0, stdout="version\n")) as run:
            result = performance.metadata(ROOT, "nvim", None, False)
            probe, = (call for call in run.call_args_list if call.args[0][0] == "nvim")
            env = probe.kwargs["env"]
            self.assertEqual(Path(env["NVIM_LOG_FILE"]).parent, Path(env["XDG_STATE_HOME"]))
            self.assertFalse(Path(env["XDG_STATE_HOME"]).exists())
            self.assertEqual(os.environ["NVIM_LOG_FILE"], "personal.log")
            self.assertEqual(result["environment"]["nvim"], "version")

    def test_metadata_tracks_the_measured_checkout_even_inside_a_hook(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            env = performance.git_environment()
            env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull)

            def git(*args):
                return subprocess.check_output(["git", *args], cwd=root, env=env, text=True).strip()

            git("init", "-q")
            (root / "lazy-lock.json").write_text("{}")
            git("add", ".")
            git("-c", "user.name=Test", "-c", "user.email=test@example.org", "commit", "--no-gpg-sign", "-qm", "source")
            revision = git("rev-parse", "HEAD")
            with patch.dict(os.environ, GIT_DIR=str(root / "elsewhere"), GIT_WORK_TREE=str(root / "other"),
                            GIT_INDEX_FILE=str(root / "other-index")):
                result = performance.metadata(root, None, None, False)
                self.assertEqual(revision, result["revision"])
                self.assertFalse(result["dirty"])
                (root / "doc").mkdir()
                (root / "doc/fixture.txt").touch()
                self.assertTrue(performance.metadata(root, None, None, False)["dirty"])
                self.assertFalse((root / "other-index").exists())

    def test_smoke_and_bench_refuse_personal_data_before_launch(self):
        with tempfile.TemporaryDirectory() as tmp, patch.dict(os.environ, XDG_DATA_HOME=tmp):
            for args in ([], ["--bench", "1"], ["--stress"]):
                self.assert_cli_error("separate test cache", *args, "--data-home", str(Path(tmp) / "alias/.."))

    def test_pairs_use_nearest_rank_and_preserve_individual_rows(self):
        report = benchmark()
        for label in ("cold", "warm"):
            self.assertEqual(report["summary"][label]["first_file"],
                             dict(median=5.5, p90=9, maximum=10, count=10))
        self.assertEqual(report["samples"]["cold"][0]["first_file"], 10)
        self.assertEqual(report["units"], {"first_file": "ms", "mason_probes": "count",
                                          "startup_lua_kib": "KiB", "source.lua_has_parser": "flag"})
        self.assertNotIn("samples", performance.console_report(report))

    def test_incomplete_pairs_and_changing_measurements_are_rejected(self):
        for warm in ([], [{"missing": 1}]):
            with self.assertRaises(ValueError):
                performance.benchmark_report({"cold": [{"a": 1}], "warm": warm})

    def test_rejects_empty_or_invalid_measurements_and_truncated_reports(self):
        for row in ({}, {"time": float("nan")}, {"time": float("inf")}, {"time": False}):
            with self.subTest(row=row), self.assertRaises(ValueError):
                performance.benchmark_report({"cold": [row], "warm": [row]})
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "bench.json"
            report = benchmark()
            path.write_text(json.dumps(report))
            self.assertEqual(report, performance.load(path))
            report["samples"]["warm"].pop()
            path.write_text(json.dumps(report))
            with self.assertRaises(ValueError):
                performance.load(path)

    def test_comparison_separates_counts_and_times_and_handles_a_zero_median(self):
        after = benchmark()
        before = deepcopy(after)
        before["summary"]["cold"]["first_file"]["median"] = 0
        before["summary"]["warm"]["first_file"]["median"] = 11
        text = performance.render(after, before)
        self.assertIn("| first_file | ms | 0.00 | +5.50 |", text)
        self.assertIn("| first_file | ms | 11.00 | -5.50 (-50.0%) |", text)
        self.assertIn("| mason_probes | count | 0.00 | +0.00 |", text)

    def test_incompatible_profiles_are_never_reported_as_regressions(self):
        before = benchmark()
        for key in ("harness", "lock", "environment", "pairs", "cache", "units"):
            after = deepcopy(before)
            del after[key]
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, key):
                performance.check_pair(before, after)
        after = deepcopy(before)
        after["samples"]["cold"][2]["source.lua_has_parser"] = 0
        with self.assertRaisesRegex(ValueError, "availability"):
            performance.check_pair(before, after)

    def test_retained_report_and_compact_idle_and_ownership_output(self):
        native = "nvim.diagnostic.buf_wipeout"
        first = {"groups": {"matchparen": 60, native: 1}, "diagnostic_buffers": {"2": "text"}}
        last = {"groups": {"matchparen": 210, native: 2},
                "diagnostic_buffers": {"2": "text", "19": "dap-repl"}}
        idle = {"groups": {"matchparen": 10, native: 2}, "diagnostic_buffers": last["diagnostic_buffers"]}
        report = dict(benchmark(), phase="stress", cycles=25, before=first, after=last,
                      samples=dict(before=first, after=last, after_close=last, after_safe_state=idle),
                      observed_autocmd_growth=[])
        compact = performance.console_report(report)
        self.assertNotIn("groups", compact["after"])
        self.assertEqual(compact["diagnostic_handlers"]["after"]["added"], {"19": "dap-repl"})
        self.assertIn("| matchparen | 60 | 210 | 210 | 10 |", performance.render(report))
        self.assertIn("groups", report["samples"]["after"])

    def test_unsupported_schema_and_different_lockfile_are_rejected_before_launch(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            lock = root / "lazy-lock.json"
            lock.write_text(json.dumps({"schema": 999}), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "schema"):
                performance.load(lock)
            (root / "init.lua").touch()
            self.assert_cli_error("same lazy-lock.json", "--bench", "1", "--config-root", tmp)

    def assert_cli_error(self, message, *args):
        proc = subprocess.run([sys.executable, str(RUNNER), *args, "--nvim", "absent-test-editor"],
                              capture_output=True, text=True, timeout=10)
        self.assertEqual(proc.returncode, 2)
        self.assertIn(message, proc.stderr)

    def test_only_bounded_stress_cycles_are_allowed(self):
        self.assert_cli_error("--cycles", "--cycles", "1")
        for count in ("0", "201"):
            self.assert_cli_error("--cycles", "--stress", "--cycles", count)

    def test_native_seed_can_read_preferences_outside_the_scripts_directory(self):
        self.assertIn("registry_cache", runpy.run_path(str(RUNNER))["PREFERENCES"])
        # A sibling suite may have added scripts/ to the test process.
        # Check standalone loading in a fresh interpreter with no such paths.
        subprocess.run([sys.executable, "-I", "-c",
                        "import runpy,sys; assert 'registry_cache' in runpy.run_path(sys.argv[1])['PREFERENCES']",
                        str(RUNNER)], check=True, timeout=10)
