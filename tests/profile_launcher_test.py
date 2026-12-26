"""Exercise the profile launcher against real Neovim, without any downloads."""

from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


# A successful process can still have run the wrong init.lua or plugin.
# Record both what executed and what a later native runtime lookup sees.
PROBE = """
local paths = {}
for _, kind in ipairs({ "config", "data", "state", "cache" }) do
  paths[kind] = vim.fn.stdpath(kind)
  if not vim.env.SKIP_PROBE_WRITES then
    vim.fn.mkdir(paths[kind], "p")
    assert(vim.fn.writefile({kind}, paths[kind] .. "/" .. kind .. ".txt") == 0)
  end
end
vim.cmd("runtime! launcher/which.lua")
local result = {
  paths = paths,
  init = vim.g.which_init,
  scripts = vim.g.which_scripts,
  files = vim.api.nvim_get_runtime_file("launcher/which.lua", true),
  token = vim.env.PROFILE_TEST,
  log = vim.env.NVIM_LOG_FILE,
  file = vim.fn.argv(0),
}
io.stdout:write(vim.json.encode(result) .. "\\n")
"""


class ProfileLauncher(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.store = self.root / "aliases"
        self.env = os.environ.copy()
        for key in ("NVIM", "VIMINIT", "EXINIT", "NVIM_LISTEN_ADDRESS", "NVIM_RPLUGIN_MANIFEST"):
            self.env.pop(key, None)
        self.env.update(NVIM_APPNAME="test-editor", NVIM_PROFILE_DIR=str(self.store),
                        NVIM_LOG_FILE=str(self.root / "editor.log"), PROFILE_TEST="sibling",
                        XDG_DATA_DIRS=str(self.root / "system"), XDG_CONFIG_DIRS=str(self.root / "etc"))
        self.env.pop("SKIP_PROBE_WRITES", None)
        self.probe = self.root / "probe.lua"
        self.probe.write_text(PROBE)
        self.env["PROBE"] = str(self.probe)

    def prepare(self, name="work [ab], α #% $PROFILE_TEST", checkout="test-editor"):
        self.profile = self.root / name
        self.config = self.profile / "config" / checkout
        for kind in ("config", "data", "state", "cache"):
            self.env["XDG_" + kind.upper() + "_HOME"] = str(self.profile / kind)
        # Place executable decoys in every sibling that either expansion
        # could select. Quoting argv alone still runs one of these on 0.13.
        for directory in {name, name.replace("[ab]", "a")}:
            for variant in {directory, directory.replace("$PROFILE_TEST", "sibling")}:
                config = self.root / variant / "config" / checkout
                label = "right" if config == self.config else "wrong"
                (config / "launcher").mkdir(parents=True)
                (config / "init.lua").write_text(f"vim.g.which_init = '{label}'")
                (config / "launcher/which.lua").write_text(
                    f"vim.g.which_scripts = (vim.g.which_scripts or '') .. '{label}'")
        (self.config / "scripts").mkdir()
        self.launcher = self.config / "scripts/nvim-profile.py"
        shutil.copyfile("scripts/nvim-profile.py", self.launcher)

    def run_editor(self, command="qa!", *, no_links=False, filename="file with spaces.txt"):
        options = ["--no-links"] if no_links else []
        return subprocess.run(
            [sys.executable, str(self.launcher), *options, "--headless", "-i", "NONE", "-n",
             "-c", "lua dofile(vim.env.PROBE)", "-c", command, "--", filename],
            cwd=self.root, env=self.env, timeout=20, capture_output=True, encoding="utf-8")

    def check_editor(self, *, no_links=False):
        result = self.run_editor(no_links=no_links)
        self.assertEqual(result.returncode, 0, result.stderr)
        report = json.loads(result.stdout)
        self.assertEqual(report["init"], "right")
        self.assertEqual(report["scripts"], "right")
        self.assertEqual(report["token"], "sibling")
        self.assertEqual(report["file"], "file with spaces.txt")
        self.assertEqual(len(report["files"]), 1)
        self.assertTrue((self.config / "launcher/which.lua").samefile(report["files"][0]))
        for kind, path in report["paths"].items():
            # Windows appends -data for data and state only. A path can
            # reach the right files but still contain unsafe expansions.
            app = self.env["NVIM_APPNAME"]
            if os.name == "nt" and kind in ("data", "state"):
                app += "-data"
            expected = self.config if kind == "config" else self.profile / kind / app
            self.assertTrue(expected.exists(), f"{kind} expected {expected}, got {path}")
            self.assertTrue(expected.samefile(path), path)
            self.assertNotIn("$PROFILE_TEST", path)
            self.assertNotIn("[ab]", path)
            self.assertEqual((expected / (kind + ".txt")).read_text().strip(), kind)
        return report["paths"]

    def test_literal_profile_survives_restart(self):
        self.prepare()
        paths = self.check_editor()
        self.assertEqual(paths, self.check_editor())

    def test_cleared_cache_is_recreated_at_the_same_location(self):
        self.prepare()
        paths = self.check_editor()
        shutil.rmtree(self.profile / "cache")
        self.assertEqual(paths, self.check_editor())

    @unittest.skipIf(os.name == "nt", "POSIX file permissions")
    def test_rejects_a_shared_store_or_redirected_link(self):
        self.prepare()
        self.store.mkdir()
        self.store.chmod(0o755)
        self.assertIn("0700", self.run_editor().stderr)
        self.store.chmod(0o700)
        link = Path(self.check_editor()["config"]).parent
        link.unlink()
        other = self.root / "work a, α #% sibling" / "config"
        link.symlink_to(other, target_is_directory=True)
        result = self.run_editor()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Unexpected entry", result.stderr)
        self.assertTrue(link.samefile(other))

    def test_plain_profile_needs_no_links_and_preserves_exit_status(self):
        self.prepare("ordinary α")
        self.check_editor()
        self.assertFalse(self.store.exists())
        self.assertEqual(self.run_editor("cquit 17").returncode, 17)

    def test_literal_punctuation_needs_no_store_even_on_restart(self):
        name = "work, α #50%" + (" | tools" if os.name != "nt" else "")
        self.prepare(name)
        paths = self.check_editor()
        self.assertFalse(self.store.exists())
        self.assertEqual(paths, self.check_editor(no_links=True))
        self.assertFalse(self.store.exists())

    def test_no_links_after_double_dash_is_a_filename(self):
        self.prepare("ordinary")
        result = self.run_editor(no_links=True, filename="--no-links")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["file"], "--no-links")

    def test_default_log_stays_in_a_state_home_with_a_comma(self):
        self.prepare("work, α #50%")
        # The test suite normally provides its own log file. Exercise the
        # real default on first launch and restart, before init.lua runs.
        self.env.pop("NVIM_LOG_FILE")
        for no_links in (False, True):
            result = self.run_editor(no_links=no_links)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse((self.root / "nvim.log").exists(), result.stderr)
            report = json.loads(result.stdout)
            expected = Path(report["paths"]["state"]) / "logs" / "nvim.log"
            self.assertTrue(expected.is_file(), result.stderr)
            self.assertTrue(expected.samefile(report["log"]))
            self.assertFalse(self.store.exists())

    def test_explicit_log_wins_over_a_state_home_with_a_comma(self):
        self.prepare("work, α")
        result = self.run_editor(no_links=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(Path(self.env["NVIM_LOG_FILE"]).samefile(json.loads(result.stdout)["log"]))

    def test_no_links_rejects_expansion_before_starting_the_editor(self):
        self.prepare()
        result = self.run_editor(no_links=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("XDG_CONFIG_HOME", result.stderr)
        self.assertFalse(self.store.exists())
        self.assertFalse((self.config / "config.txt").exists())
        self.assertFalse((self.profile / "data").exists())

    def test_no_links_names_the_affected_home(self):
        self.prepare("ordinary")
        self.env["XDG_DATA_HOME"] = str(self.root / "data [ab]")
        result = self.run_editor(no_links=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("XDG_DATA_HOME", result.stderr)
        self.assertFalse(self.store.exists())
        self.assertFalse((self.root / "data [ab]").exists())

    def test_no_links_explains_a_standalone_checkout(self):
        self.prepare("ordinary", "standalone")
        result = self.run_editor(no_links=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("NVIM_APPNAME", result.stderr)
        self.assertFalse(self.store.exists())

    def test_standalone_checkout(self):
        self.prepare("work [ab]", "standalone")
        self.check_editor()

    @unittest.skipUnless(os.name == "nt", "Windows TEMP fallback")
    def test_windows_implicit_cache(self):
        self.prepare()
        self.env["TEMP"] = self.env.pop("XDG_CACHE_HOME")
        self.check_editor()

    def test_concurrent_launches(self):
        self.prepare("profile $PROFILE_TEST")
        self.env["SKIP_PROBE_WRITES"] = "1"
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(lambda _: self.run_editor(), range(2)))
        for result in results:
            self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(results[0].stdout)["paths"], json.loads(results[1].stdout)["paths"])

    def test_refuses_to_replace_a_conflicting_entry(self):
        self.prepare()
        link = Path(self.check_editor()["config"]).parent
        if os.name == "nt":
            link.rmdir()  # Remove the junction itself, never its contents.
        else:
            link.unlink()
        link.write_text("keep")
        result = self.run_editor()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Unexpected entry", result.stderr)
        self.assertEqual(link.read_text(), "keep")

    def test_refuses_ambiguous_alias_location_or_app_name(self):
        self.prepare()
        self.env["NVIM_PROFILE_DIR"] = str(self.root / "aliases [ab]")
        self.assertIn("NVIM_PROFILE_DIR", self.run_editor().stderr)
        self.env["NVIM_APPNAME"] = "../unsafe"
        self.assertIn("NVIM_APPNAME", self.run_editor().stderr)
        self.assertFalse(self.store.exists())


if __name__ == "__main__":
    unittest.main()
