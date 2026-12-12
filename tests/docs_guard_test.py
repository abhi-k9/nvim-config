"""Prove that documentation drift guards fail on deliberately broken inputs.

Use a disposable copy of the guard inputs; never modify the working checkout.
The tests invoke the real POSIX shell guard, not a reimplementation.
"""

import json
import os
import sys
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class DocumentationGuardTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="nvim-doc-drift-")
        self.addCleanup(self.temp.cleanup)
        self.repo = Path(self.temp.name)
        for name in ("lua", "tests", "doc", "docs", "scripts", ".githooks", ".github"):
            shutil.copytree(ROOT / name, self.repo / name)
        for source in ROOT.iterdir():
            if source.is_file() and source.name not in {".git", "local.lua", "local.json"}:
                shutil.copy2(source, self.repo / source.name)

    def check(self):
        env = os.environ.copy()
        # Limit this test to documentation guards, not installed clang-format.
        env["CLANG_FORMAT"] = "__nvim_docs_test_missing_clang_format__"
        return subprocess.run(
            ["sh", "scripts/check-docs.sh"],
            cwd=self.repo, env=env,
            capture_output=True, text=True, check=False,
            timeout=30,
        )

    def test_pristine_tree_passes(self):
        result = self.check()
        self.assertEqual(0, result.returncode, result.stderr)

    def test_missing_scoper_command_on_plugin_sheet_fails(self):
        path = self.repo / "docs/cheatsheets/plugins.html"
        original = path.read_text(encoding="utf-8")
        path.write_text(original.replace(":ScoperDatabase", ":Removed"), encoding="utf-8")
        result = self.check()
        self.assertNotEqual(0, result.returncode)
        self.assertIn("docs name :ScoperDatabase, but it is missing", result.stderr)

    def test_punctuation_binding_is_required(self):
        path = self.repo / "docs/cheatsheets/keymaps.html"
        original = path.read_text(encoding="utf-8")
        path.write_text(original.replace("&lt;leader&gt;?", "&lt;leader&gt;!"), encoding="utf-8")
        result = self.check()
        self.assertNotEqual(0, result.returncode)
        self.assertIn("leader map in source but not in keymaps.html: <leader>?", result.stderr)

    def test_keymap_index_tracks_guide_content(self):
        def run():
            return subprocess.run(
                [sys.executable, "scripts/keymap-index.py", "--check"],
                cwd=self.repo, capture_output=True, text=True, timeout=10,
            )

        result = run()
        self.assertEqual(0, result.returncode, result.stderr)
        sheet = self.repo / "docs/cheatsheets/keymaps.html"
        data = sheet.read_text(encoding="utf-8")
        sheet.write_text(data.replace("buffer-local keymaps", "changed action"), encoding="utf-8")
        self.assertIn("Stale keymap index", run().stderr)

    def test_scoper_guide_links_match_the_lockfile(self):
        pin = json.loads((self.repo / "lazy-lock.json").read_text())["scoper-lua"]["commit"]
        base = "https://github.com/abhi-k9/scoper-lua/blob/"
        for path in (self.repo / "docs").rglob("*"):
            if path.suffix in {".md", ".html"}:
                for ref in re.findall(re.escape(base) + r"([^/]+)/", path.read_text(encoding="utf-8")):
                    self.assertEqual(pin, ref, str(path))

    def test_missing_middle_numeric_leader_mapping_fails(self):
        path = self.repo / "lua/plugins/ui.lua"
        content, count = re.subn(
            r'(?m)^.*\{ "<leader>5".*\n', "", path.read_text(encoding="utf-8"),
        )
        self.assertEqual(1, count)
        path.write_text(content, encoding="utf-8")
        result = self.check()
        self.assertNotEqual(0, result.returncode)
        self.assertIn("leader map in keymaps.html but not in source: <leader>5", result.stderr)

    def test_missing_documented_numeric_mapping_fails(self):
        path = self.repo / "docs/cheatsheets/keymaps.html"
        original = path.read_text(encoding="utf-8")
        self.assertEqual(1, original.count("&lt;leader&gt;0"))
        path.write_text(original.replace("&lt;leader&gt;0", "&lt;leader&gt;9"), encoding="utf-8")
        result = self.check()
        self.assertNotEqual(0, result.returncode)
        self.assertIn("leader map in source but not in keymaps.html: <leader>0", result.stderr)


if __name__ == "__main__":
    unittest.main()
