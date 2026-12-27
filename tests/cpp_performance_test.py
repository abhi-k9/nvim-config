"""Small offline portable C++ regressions. Never start an editor or download tools."""

from argparse import Namespace
from copy import deepcopy
import importlib.util
import json
import os
import queue
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
import cpp_fixture
import cpp_session
import performance

runner = runpy.run_path(str(ROOT / "scripts/portable-smoke.py"))
has_psutil = importlib.util.find_spec("psutil") is not None


class ClangdChurn(unittest.TestCase):
    def setUp(self):
        self.probe = runpy.run_path(str(ROOT / "tests/manual/clangd_churn.py"))
        self.uri = "file:///C:/fixture/follow.cpp"

    @patch("builtins.print")
    def test_follow_up_matches_out_of_order_replies_and_late_cancellation(self, output):
        replies = queue.Queue()

        def location(line):
            return dict(uri=self.uri.replace("C:", "C%3A"),
                        range=dict(start=dict(line=line, character=4)))

        results = {
            "hover": dict(contents="int variable"),
            "completion": dict(items=[dict(filterText="variable")]),
            "definition": [location(0)],
            "references": [location(i) for i in range(3)],
            "documentSymbol": [dict(name=n) for n in ("main", "copy", "variable")],
            "inlayHint": [dict(position=dict(line=2), label=": int")],
            "semanticTokens/full": dict(data=[0, 4, 8, 0, 0]),
        }
        sent = []

        def send(method, params, request_id=None):
            sent.append((method, params, request_id))
            if request_id == 9:
                for name, _, number in reversed(sent[2:]):
                    replies.put(dict(id=number, result=results[name.split("/", 1)[1]]))
                replies.put(dict(id=2, error=dict(code=-32800)))
                error = dict(message="unknown missing_name", range=dict(start=dict(line=3)))
                replies.put(dict(params=dict(diagnostics=[error])))

        self.assertTrue(self.probe["follow_up"](send, replies, self.uri, True))
        self.assertEqual(sent[0], ("$/cancelRequest", dict(id=2), None))
        self.assertEqual(sent[1][0], "textDocument/didOpen")
        output.assert_any_call("original hover after cancellation:", -32800)

    def test_unrelated_content_is_not_success(self):
        matches = self.probe["matches"]
        self.assertFalse(matches("hover", dict(contents="something else"), self.uri))
        self.assertFalse(matches("semanticTokens/full", dict(data=[0, 4, 8]), self.uri))
        self.assertFalse(matches("diagnostics", [], self.uri))


class PortableCpp(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.env = runner["isolated_environment"](self.root)
        self.env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull)

    def test_sources_database_and_fingerprint_are_relocatable(self):
        left, right = self.root / "C++ café", self.root / "other"
        self.assertEqual(cpp_fixture.generate(left, 34, self.env), cpp_fixture.generate(right, 34, self.env))
        rows = json.loads((left / "compile_commands.json").read_text())
        self.assertEqual(len(rows), 34)
        self.assertEqual(len({Path(row["file"]).parent for row in rows}), 32)
        for row in rows:
            self.assertEqual(Path(row["directory"]), left)
            self.assertEqual(row["arguments"][-1], row["file"])
            self.assertIn("PORTABLE_DATABASE", " ".join(row["arguments"]))
            self.assertIn(b"combine", (left / row["file"]).read_bytes())
        self.assertEqual((left / "generated.cpp").stat().st_size, 2400000)
        with self.assertRaises(FileExistsError):
            cpp_fixture.generate(left, 2, self.env)

    def test_partial_fixture_disappears_on_failure(self):
        with self.assertRaisesRegex(OSError, "fixture failure"):
            with tempfile.TemporaryDirectory(dir=self.root) as temp:
                path = Path(temp) / "new"
                with patch("subprocess.run", side_effect=OSError("fixture failure")):
                    cpp_fixture.generate(path, 2, self.env)
        self.assertFalse(path.exists())

    def test_offline_uses_prepared_plugins_in_an_isolated_copy(self):
        app = "nvim-data" if os.name == "nt" else "nvim"
        cached = self.root / "data" / app / "lazy"
        cached.mkdir(parents=True)
        (cached / "marker").write_text("original")
        args = Namespace(cpp="smoke", offline=True, nvim="nvim", clangd="clangd.exe", cpp_parser=None)

        def verify(command, config, env, limit):
            self.assertEqual(command[-1], "verify")
            self.assertEqual(env["GIT_ALLOW_PROTOCOL"], "file")
            self.assertEqual(env["NVIM_OFFLINE"], "1")
            self.assertLessEqual(limit, 180)

        cpp_session.prepare(args, self.root, self.root / "config", self.env, verify)
        copy = Path(self.env["XDG_DATA_HOME"]) / app / "lazy" / "marker"
        self.assertEqual(copy.read_text(), "original")
        copy.write_text("changed")
        self.assertEqual((cached / "marker").read_text(), "original")

    def test_cpp_parser_uses_the_locked_queries_and_their_c_parent(self):
        app = "nvim-data" if os.name == "nt" else "nvim"
        queries = self.root / "data" / app / "lazy/nvim-treesitter/runtime/queries"
        config = self.root / "config"
        parser = self.root / "cpp.so"
        parser.write_bytes(b"fixture")
        for lang in ("c", "cpp"):
            (queries / lang).mkdir(parents=True)
            (queries / lang / "indents.scm").write_text(lang)
        args = Namespace(cpp="smoke", offline=True, nvim="nvim", clangd="clangd.exe", cpp_parser=parser)
        cpp_session.prepare(args, self.root, config, self.env, Mock())
        for lang in ("c", "cpp"):
            self.assertEqual((config / "queries" / lang / "indents.scm").read_text(), lang)

    def test_windows_short_name_is_optional_and_must_refer_to_same_directory(self):
        project = self.root / "expanded name"
        project.mkdir()
        with patch("ctypes.windll", create=True) as win:
            get = win.kernel32.GetShortPathNameW
            get.return_value = 0
            self.assertIsNone(cpp_fixture.short_path(project))

            def alias(path, target, size):
                target.value = str(self.root / "EXPAND~1")
                return len(target.value)

            get.side_effect = alias
            with patch.object(Path, "samefile", return_value=True):
                self.assertEqual(cpp_fixture.short_path(project).name, "EXPAND~1")
            with patch.object(Path, "samefile", return_value=False):
                self.assertIsNone(cpp_fixture.short_path(project))

    def test_growth_requires_repeated_increases_after_settling(self):
        snapshots = [dict(groups={"stable": 1, "warm": min(i, 1), "transient": i % 2},
                          ungrouped={"TextChangedI file.lua:12": i}, rss_kib=100 * i) for i in range(4)]
        self.assertEqual(performance.registration_growth(snapshots[:2]), {})
        self.assertEqual(performance.registration_growth(snapshots), {"ungrouped/TextChangedI file.lua:12": [0, 1, 2, 3]})

    def test_json_comparison_and_incompatible_cases(self):
        report = dict(phase="cpp", schema=1, revision="before", dirty=False, lock="pins", harness="runner",
                      environment=dict(os="Linux", arch="test", nvim="0.13", clangd="23"),
                      parameters=dict(profile="smoke"), cache={"index": "fresh"}, fixture="sources",
                      outcome=dict(status="passed", stage="shutdown", timeouts=0, cancellations=0, survivors=0),
                      samples=dict(hover=[1, 3]), checkpoints=[], growth={})
        performance.cpp_summary(report)
        self.assertEqual(report["summary"]["hover"], dict(count=2, median=2, maximum=3, p90=3, stdev=1))
        path = self.root / "report.json"
        path.write_text(json.dumps(report))
        after = performance.load(path)
        after["revision"] = "after"
        self.assertIn("+0.00", performance.render(after, report))
        for key in ("parameters", "fixture", "environment", "cache", "harness", "lock"):
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, key):
                performance.check_pair(report, dict(after, **{key: None}))
        failed = deepcopy(after)
        failed["outcome"]["status"] = "failed"
        with self.assertRaisesRegex(ValueError, "completed"):
            performance.render(failed, report)

    def test_limits_and_tool_selection_before_preparation(self):
        for flags, message in [(("--units", "10001"), "units"), (("--idle-ms", "-1"), "idle-ms"),
                               (("--waves", "11"), "waves"),
                               (("--data-home", str(Path.home())), "separate test cache"),
                               (("--visits", "0"), "visits"), (("--offline",), "data-home"),
                               (("--cpp-parser", str(self.root)), "parser"),
                               (("--clangd", "absent-clangd-fixture"), "clangd"),
                               (("--clangd", sys.executable), "clangd")]:
            with self.subTest(flags=flags):
                proc = subprocess.run([sys.executable, str(ROOT / "scripts/portable-smoke.py"),
                                       "--cpp", "smoke", *flags], capture_output=True, text=True, timeout=15)
                self.assertEqual(proc.returncode, 2)
                self.assertIn(message, proc.stderr)

    def test_deadline_prevents_another_rpc(self):
        session = cpp_session.Session(dict(parameters={"profile": "bare"}, outcome={}), self.root, None, False)
        session.deadline = 0
        with self.assertRaises(TimeoutError):
            session.call("start")

    def test_failed_session_records_children_before_stopping_the_editor(self):
        state = {"survivors": None}
        session = cpp_session.Session(dict(parameters={"profile": "smoke"}, outcome=state), self.root, None, False)
        session.children = Mock()
        session.children.scan.side_effect = [[object()], []]
        session.capture_failure()
        self.assertEqual(state["children_at_failure"], 1)
        session.children.cleanup.assert_not_called()
        session.cleanup()
        session.children.cleanup.assert_called_once()
        self.assertEqual(state["after_cleanup"], 0)
        self.assertIsNone(state["survivors"])

    def test_missing_process_and_timeout_are_bounded(self):
        with self.assertRaises(OSError):
            runner["run_phase"]([str(self.root / "absent")], self.root, self.env, 1)
        with self.assertRaises(subprocess.TimeoutExpired):
            runner["run_phase"]([sys.executable, "-c", "import time;time.sleep(30)"], self.root, self.env, .1)

    @unittest.skipUnless(has_psutil, "optional process counters")
    def test_cleanup_is_limited_to_observed_children_even_after_parent_exit(self):
        from cpp_process import Children, wait_exit
        child = "import time;time.sleep(30)"
        spawn = f"import subprocess,sys; p=subprocess.Popen([sys.executable,'-c',{child!r}]); print(p.pid,flush=True);input()"
        with subprocess.Popen([sys.executable, "-c", spawn], stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, **runner["process_options"]()) as parent:
            tree = Children(parent)
            try:
                pid = int(parent.stdout.readline())
                owned = tree.scan()
                self.assertIn(pid, [p.pid for p in owned])
                self.assertTrue(wait_exit(owned, .01))
                parent.stdin.write(b"\n")
                parent.stdin.flush()
                parent.wait(timeout=5)
            finally:
                tree.cleanup()
            self.assertFalse(wait_exit(owned, 1))

    @unittest.skipUnless(has_psutil, "optional process counters")
    def test_windows_counters_keep_working_set_and_private_bytes_separate(self):
        import cpp_process
        from unittest.mock import MagicMock
        child = MagicMock()
        child.memory_info.return_value = Namespace(rss=100, private=80)
        child.num_threads.return_value = 7
        child.num_handles.return_value = 19
        with patch.object(cpp_process.os, "name", "nt"):
            self.assertEqual(cpp_process.counters(child),
                             dict(working_set_bytes=100, private_bytes=80, threads=7, handles=19))

    @unittest.skipUnless(has_psutil, "optional process counters")
    def test_reused_pid_is_dead_and_database_must_match_actual_command(self):
        from cpp_process import wait_exit, verify_command
        old = Mock()
        old.is_running.return_value = False
        self.assertFalse(wait_exit([old], 0))
        old.status.assert_not_called()
        (self.root / "compile_commands.json").touch()
        old.exe.return_value = sys.executable
        old.cmdline.return_value = [sys.executable, "--compile-commands-dir=" + str(self.root)]
        evidence = {}
        verify_command(old, sys.executable, self.root, evidence)
        self.assertTrue(evidence["database_matches"])
        self.assertNotIn(str(self.root), json.dumps(evidence))
        old.cmdline.return_value = [sys.executable]
        with self.assertRaisesRegex(RuntimeError, "database"):
            verify_command(old, sys.executable, self.root, evidence)
        self.assertEqual(evidence["database_flags"], 0)
        self.assertFalse(evidence["database_matches"])
