import importlib.util
import os
import sys
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


MODULE = Path(__file__).resolve().parents[1] / "scripts" / "update-ci-actions.py"
SPEC = importlib.util.spec_from_file_location("ci_actions", MODULE)
actions = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(actions)


class ActionPins(unittest.TestCase):
    def test_mutable_refs_are_rejected_by_local_check(self):
        with self.assertRaisesRegex(ValueError, "Mutable"):
            actions.check_pins({actions.WORKFLOW: "  - uses: actions/checkout@v7\n"})

    def test_subactions_share_a_single_repository_resolution(self):
        calls = []
        def resolve(repo, ref):
            calls.append((repo, ref))
            return "a" * 40
        source = "  - uses: tree-sitter/setup-action/cli@v2\n  - uses: tree-sitter/setup-action@v2\n"
        output, _ = actions.updated({actions.WORKFLOW: source}, resolver=resolve)
        self.assertEqual(calls, [("tree-sitter/setup-action", "v2")])
        self.assertEqual(output[actions.WORKFLOW].count("@" + "a" * 40 + " # v2"), 2)
        actions.check_pins(output)

    def test_explicit_track_change_preserves_the_subaction(self):
        source = f"uses: owner/action/cli@{'a' * 40} # v2\n"
        output, _ = actions.updated({actions.WORKFLOW: source}, {"owner/action": "v3"}, lambda repo, ref: "b" * 40)
        self.assertEqual(output[actions.WORKFLOW], f"uses: owner/action/cli@{'b' * 40} # v3\n")

    def test_track_only_change_is_reported_in_dry_run(self):
        sha = "a" * 40
        source = f"uses: owner/action@{sha} # v2\n"
        output, changes = actions.updated({actions.WORKFLOW: source}, {"owner/action": "v3"}, lambda repo, ref: sha)
        self.assertTrue(output[actions.WORKFLOW].endswith("# v3\n"))
        self.assertEqual(changes, ["owner/action: track v2 -> v3 (commit unchanged)"])

    def test_refresh_preserves_quoting_spacing_and_maintenance_notes(self):
        sha = "a" * 40
        source = f"  - uses: 'owner/action@{sha}'  # v1  pinned for compatibility\n"
        same, changes = actions.updated({actions.WORKFLOW: source}, resolver=lambda *_: sha)
        self.assertEqual(changes, [])
        self.assertEqual(same[actions.WORKFLOW], source)
        output, _ = actions.updated(same, {"owner/action": "v2"}, lambda *_: "b" * 40)
        self.assertEqual(output[actions.WORKFLOW], source.replace(sha, "b" * 40).replace("v1", "v2"))

    def test_pinning_a_tag_keeps_its_note_without_repeating_the_tag(self):
        for comment in ("v1 for compatibility", "for compatibility"):
            source = f'uses: "owner/action@v1" # {comment}\n'
            output, _ = actions.updated({actions.WORKFLOW: source}, resolver=lambda *_: "b" * 40)
            self.assertEqual(output[actions.WORKFLOW], f'uses: "owner/action@{"b" * 40}" # v1 for compatibility\n')

    def test_missing_track_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "Missing update"):
            actions.check_pins({actions.WORKFLOW: f"uses: owner/action@{'a' * 40}\n"})

    def test_inconsistent_pins_are_rejected(self):
        with self.assertRaisesRegex(ValueError, "Inconsistent"):
            actions.check_pins({actions.WORKFLOW: f"uses: owner/action@{'a' * 40} # v1\nuses: owner/action@{'b' * 40} # v1\n"})

    def test_local_actions_are_left_unchanged(self):
        source = "uses: ./local/action\nuses: owner/action@v1\n"
        output, _ = actions.updated({actions.WORKFLOW: source}, resolver=lambda repo, ref: "c" * 40)
        self.assertTrue(output[actions.WORKFLOW].startswith("uses: ./local/action\n"))

    def test_failed_resolution_never_writes_workflow(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "ci.yml"
            original = "uses: owner/action@v1\n"
            path.write_text(original)
            with patch.object(actions, "WORKFLOW", path), patch.object(actions.subprocess, "run", side_effect=subprocess.TimeoutExpired("gh", 30)):
                self.assertEqual(actions.main([]), 1)
            self.assertEqual(path.read_text(), original)

    def test_all_workflows_share_pins_and_resolve_each_track_once(self):
        with tempfile.TemporaryDirectory() as directory:
            primary = Path(directory) / "ci.yml"
            report = Path(directory) / "dependencies.yaml"
            release = Path(directory) / "release.yml"
            release.write_text("steps:\n  - run: git archive HEAD\n")
            primary.write_text(f"uses: owner/action@{'a' * 40} # v1\n")
            report.write_text("uses: owner/action@v1\n")
            with patch.object(actions, "WORKFLOW", primary), patch.object(actions.subprocess, "run") as call:
                self.assertEqual(1, actions.main(["--check"]))
                report.write_text(f"uses: owner/action@{'b' * 40} # v1\n")
                self.assertEqual(1, actions.main(["--check"]))
                call.assert_not_called()
                call.return_value = subprocess.CompletedProcess(["gh"], 0, '{"sha":"' + "c" * 40 + '"}')
                self.assertEqual(0, actions.main([]))
                call.assert_called_once()
                self.assertEqual(0, actions.main(["--check"]))
            self.assertEqual(primary.read_text(), report.read_text())
            self.assertIn("c" * 40, report.read_text())
            self.assertEqual("steps:\n  - run: git archive HEAD\n", release.read_text())

    def test_failed_secondary_lookup_leaves_every_workflow_untouched(self):
        with tempfile.TemporaryDirectory() as directory:
            primary = Path(directory) / "ci.yml"
            secondary = Path(directory) / "other.yml"
            primary.write_text("uses: owner/action@v1\n")
            secondary.write_text("uses: owner/other@v1\n")

            def resolve(command, **kwargs):
                if "owner/other" in command[-1]:
                    raise subprocess.TimeoutExpired("gh", 30)
                return subprocess.CompletedProcess(command, 0, '{"sha":"' + "a" * 40 + '"}')

            with patch.object(actions, "WORKFLOW", primary), patch.object(actions.subprocess, "run", resolve):
                self.assertEqual(1, actions.main([]))
            self.assertEqual("uses: owner/action@v1\n", primary.read_text())
            self.assertEqual("uses: owner/other@v1\n", secondary.read_text())

    def test_invalid_remote_commit_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "Invalid resolved"):
            actions.updated({actions.WORKFLOW: "uses: owner/action@v1\n"}, resolver=lambda repo, ref: "not-a-sha")
        for payload in ("[]", '{"sha": 42}'):
            with self.subTest(payload=payload), patch.object(
                actions.subprocess, "run", return_value=subprocess.CompletedProcess(["gh"], 0, payload)
            ), self.assertRaisesRegex(ValueError, "invalid commit"):
                actions.resolve("owner/action", "v1")

    def test_unknown_override_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "Unknown action"):
            actions.updated({actions.WORKFLOW: "uses: owner/action@v1\n"}, {"other/action": "v2"})

    def test_atomic_replacement_preserves_mode_and_cleans_temporary_file(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "ci.yml"
            path.write_text("old\n")
            path.chmod(0o640)
            actions.write_atomic(path, "new\n")
            self.assertEqual(path.read_text(), "new\n")
            self.assertEqual(path.stat().st_mode & 0o777, 0o640)
            self.assertEqual(list(path.parent.iterdir()), [path])

    def test_check_is_offline(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "ci.yml"
            path.write_text(f"uses: owner/action@{'d' * 40} # v1\n")
            with patch.object(actions, "WORKFLOW", path), patch.object(actions.subprocess, "run", side_effect=AssertionError("network")):
                self.assertEqual(actions.main(["--check"]), 0)

    def test_quoted_keys_values_and_spaces_are_checked(self):
        actions.check_pins({actions.WORKFLOW: f"  - 'uses' : \"owner/action@{'d' * 40}\" # v1\n"})
        with self.assertRaisesRegex(ValueError, "Mutable"):
            actions.check_pins({actions.WORKFLOW: "  - \"uses\" : 'owner/action@v1'\n"})

    def test_unsupported_syntax_fails_closed(self):
        for source in ("uses: 'owner/action@v1\n", "uses: >\n  owner/action@v1\n",
                       "- { uses: owner/action@v1 }\n"):
            with self.subTest(source=source), self.assertRaises(ValueError):
                actions.check_pins({actions.WORKFLOW: source})

    def test_concurrent_workflow_edits_are_retained(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "ci.yml"
            path.write_text("another writer\n")
            with self.assertRaisesRegex(ValueError, "Workflow changed"):
                actions.write_atomic(path, "updated pins\n", expected="old workflow\n")
            self.assertEqual(path.read_text(), "another writer\n")
            self.assertEqual(list(path.parent.iterdir()), [path])


class PendingSummary(unittest.TestCase):
    def test_child_output_cannot_create_workflow_commands(self):
        child = 'print("::notice::child output", end="")'
        run = subprocess.run(
            [sys.executable, str(MODULE.with_name("ci-run.py")), sys.executable, "-c", child],
            env={**os.environ, "GITHUB_ACTIONS": "true"},
            capture_output=True, text=True, timeout=10,
        )
        self.assertEqual(0, run.returncode)
        lines = run.stdout.splitlines()
        self.assertRegex(lines[0], r"^::stop-commands::[a-f0-9]{32}$")
        self.assertEqual("::notice::child output", lines[1])
        self.assertEqual("::" + lines[0].split("::")[-1] + "::", lines[-1])

    def test_pending_results_are_visible_and_preserve_exit_status(self):
        with tempfile.TemporaryDirectory() as directory:
            report = Path(directory) / "summary"
            child = 'print("\\x1b[33mPending\\x1b[0m  ||  <case> needs rg"); exit(7)'
            run = subprocess.run(
                [sys.executable, str(MODULE.with_name("ci-run.py")), sys.executable, "-c", child],
                env={**os.environ, "GITHUB_STEP_SUMMARY": str(report)},
                capture_output=True, text=True, timeout=10,
            )
            self.assertEqual(7, run.returncode)
            text = report.read_text(encoding="utf-8")
            self.assertIn("Pending Plenary cases (1)", text)
            self.assertIn("&lt;case&gt; needs rg", text)


if __name__ == "__main__":
    unittest.main()
