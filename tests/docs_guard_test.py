"""Prove that documentation drift guards fail on deliberately broken inputs.

Use a disposable copy of the guard inputs; never modify the working checkout.
The tests invoke the real POSIX shell guard, not a reimplementation.
"""

import html
import json
from urllib.parse import unquote, urlsplit
import os
import sys
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]


class DocumentationGuardTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="nvim-doc-drift-")
        self.addCleanup(self.temp.cleanup)
        self.repo = Path(self.temp.name)
        for name in ("lua", "tests", "doc", "docs", "scripts", ".githooks", ".github"):
            shutil.copytree(ROOT / name, self.repo / name)
        # Only stage the published root files. Private settings, backups and
        # potentially large offline seeds must stay out of every test copy.
        for source in ROOT.iterdir():
            if source.is_file() and source.name in {
                ".editorconfig", ".gitattributes", ".gitignore", ".luacheckrc", "CHANGES.md",
                "Makefile", "README.md", "init.lua", "lazy-lock.json", "stylua.toml",
            }:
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

    def test_guard_cleans_scratch_files_with_quoted_temp_path(self):
        scratch = self.repo / "reader's temp"
        scratch.mkdir()
        with patch.dict(os.environ, TMPDIR=str(scratch)):
            result = self.check()
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertEqual([], list(scratch.iterdir()))

    def test_retired_command_in_nested_guide_fails(self):
        guide = "docs/workflows/sessions.md"
        with (self.repo / guide).open("a", encoding="utf-8") as out:
            out.write("\nUse :SessionRestore to load your project.\n")
        result = self.check()
        self.assertNotEqual(0, result.returncode)
        self.assertIn(f"retired API/command in the docs at {guide}:", result.stderr)

    def test_renaming_the_prefix_section_keeps_groups_out_of_search(self):
        sheets = self.repo / "docs/cheatsheets"
        sheet = sheets / "keymaps.html"
        source = sheet.read_text(encoding="utf-8")
        renamed, count = re.subn(r'<h2>[^<]+', '<h2>Renamed prefixes', source, count=1)
        self.assertEqual(1, count)
        sheet.write_text(renamed, encoding="utf-8")
        subprocess.run([sys.executable, "scripts/keymap-index.py"], cwd=self.repo,
                       check=True, timeout=10)
        entries = json.loads((sheets / "keymaps.json").read_text(encoding="utf-8"))
        keys = {row["keys"] for row in entries}
        self.assertIn("<leader>?", keys)
        self.assertNotIn("<leader>f", keys)

    def test_missing_scoper_command_on_plugin_sheet_fails(self):
        path = self.repo / "docs/cheatsheets/plugins.html"
        original = path.read_text(encoding="utf-8")
        path.write_text(original.replace(":ScoperDatabase", ":Removed"), encoding="utf-8")
        result = self.check()
        self.assertNotEqual(0, result.returncode)
        self.assertIn("docs name :ScoperDatabase, but it is missing", result.stderr)

    def test_a_key_in_an_example_cannot_replace_the_action_row(self):
        sheet = self.repo / "docs/cheatsheets/keymaps.html"
        source = sheet.read_text(encoding="utf-8")
        without_action, count = re.subn(
            r"(?m)^.*&lt;leader&gt;ff</kbd></td>.*$",
            "<tr><td><kbd>/</kbd></td>\n"
            "<td><kbd>&lt;leader&gt;ff</kbd> finds files instead of text</td></tr>",
            source,
        )
        self.assertEqual(1, count)
        sheet.write_text(without_action, encoding="utf-8")
        result = self.check()
        self.assertNotEqual(0, result.returncode)
        self.assertIn("leader map in source but not in keymaps.html: <leader>ff", result.stderr)

    def test_punctuation_binding_is_required(self):
        path = self.repo / "docs/cheatsheets/keymaps.html"
        original = path.read_text(encoding="utf-8")
        path.write_text(original.replace("&lt;leader&gt;?", "&lt;leader&gt;!"), encoding="utf-8")
        result = self.check()
        self.assertNotEqual(0, result.returncode)
        self.assertIn("leader map in source but not in keymaps.html: <leader>?", result.stderr)

    def test_punctuation_after_prefix_is_part_of_the_mapping(self):
        path = self.repo / "lua/plugins/finder.lua"
        original = path.read_text(encoding="utf-8")
        for key in ("f/", "f:"):
            with self.subTest(key=key):
                chord = f"<leader>{key}"
                path.write_text(original.replace(f'"{chord}"', '"<leader>f"')
                                + f'\nlocal hint = "Try {chord} here"\n', encoding="utf-8")
                result = self.check()
                self.assertNotEqual(0, result.returncode)
                self.assertIn(f"leader map in keymaps.html but not in source: {chord}", result.stderr)

    def test_printable_guides_use_only_local_assets(self):
        sheets = self.repo / "docs/cheatsheets"
        css = (sheets / "layout.css").read_text(encoding="utf-8")
        self.assertNotRegex(css, r"(?i)@import|url\s*\(")
        for page in sheets.glob("*.html"):
            with self.subTest(sheet=page.name):
                source = page.read_text(encoding="utf-8")
                self.assertIn('<link rel="stylesheet" href="layout.css">', source)
                # External links are for readers. Opening a local guide
                # should never fetch fonts, scripts or other resources.
                self.assertNotRegex(source, r'(?i)<style\b|<script\b|@import|url\s*\(')
                self.assertNotRegex(source, r'''(?i)(?:<link[^>]*href|\bsrc)\s*=\s*['"]?(?:https?:)?//''')

    @unittest.skipIf(os.name == "nt", "symlink privileges vary on Windows")
    def test_keymap_generation_never_truncates_a_link_target(self):
        path = self.repo / "docs/cheatsheets/keymaps.json"
        target = self.repo / "original"
        path.rename(target)
        original = target.read_bytes()
        path.symlink_to(target)
        command = [sys.executable, "scripts/keymap-index.py"]
        result = subprocess.run(command, cwd=self.repo, capture_output=True, text=True, timeout=10)
        self.assertNotEqual(0, result.returncode)
        self.assertIn("symlink", result.stderr)
        self.assertEqual(original, target.read_bytes())
        path.unlink()
        # A same-filesystem replacement must leave other hard links alone.
        target.write_text("keep")
        os.link(target, path)
        path.chmod(0o640)
        subprocess.run(command, cwd=self.repo, check=True, timeout=10)
        self.assertEqual("keep", target.read_text())
        self.assertEqual(original, path.read_bytes())
        self.assertEqual(0o640, path.stat().st_mode & 0o777)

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

    def test_local_guide_links(self):
        # Match the inline links, ATX headings and HTML anchors used by our
        # guides. Code fences contain sample text, not navigable links.
        guides = [self.repo / "README.md", self.repo / "CHANGES.md"]
        guides.extend(p for p in (self.repo / "docs").rglob("*") if p.suffix in {".md", ".html"})
        anchors, links = {}, []
        for page in guides:
            source = page.read_text(encoding="utf-8")
            source = re.sub(r"(?ms)^ *(```|~~~).*?^ *\1[^\n]*",
                            lambda m: "\n" * m[0].count("\n"), source)
            ids = set(re.findall(r'(?:id|name)="([^"]+)"', source))
            anchors[page.resolve()] = ids
            for line_no, line in enumerate(source.splitlines(), 1):
                if re.match(r"^#+ ", line):
                    title = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", line.strip("# ").lower())
                    ids.add(re.sub(r"[^a-z0-9_ -]", "", title).replace(" ", "-"))
                for link in re.findall(r'(?:\]\(|href="|src=")([^)" ]+)', line):
                    links.append((page, line_no, urlsplit(html.unescape(link))))
        for page, line_no, link in links:
            location = f"{page.relative_to(self.repo)}:{line_no} {link.geturl()}"
            if link.scheme or link.netloc or link.path.startswith("/"):
                continue
            target = (page.parent / unquote(link.path) if link.path else page).resolve()
            self.assertTrue(target.exists(), location)
            if link.fragment and target in anchors:
                self.assertIn(unquote(link.fragment), anchors[target], location)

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
