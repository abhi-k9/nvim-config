"""Run the real bootstrap as Git's editor. Every repository is disposable."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class GitEditor(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = self.root = Path(tmp.name) / "profile [α] $literal"
        self.project = root / "project"
        self.project.mkdir(parents=True)
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        self.env.pop("literal", None)
        self.env.pop("EXPECT_SETUP", None)
        self.env.update(HOME=str(root), GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull,
                        GIT_ALLOW_PROTOCOL="file", GIT_AUTHOR_NAME="Test", GIT_COMMITTER_NAME="Test",
                        GIT_AUTHOR_EMAIL="test@example.org", GIT_COMMITTER_EMAIL="test@example.org",
                        NVIM_APPNAME="nvim", XDG_DATA_HOME=str(root / "data"),
                        XDG_CONFIG_HOME=str(root / "config"), XDG_STATE_HOME=str(root / "state"),
                        XDG_CACHE_HOME=str(root / "cache"))
        source = root / "source"
        (source / "lua/lazy").mkdir(parents=True)
        (source / "lua/lazy/init.lua").write_text("return {setup=function() vim.g.fixture_setup = true end}")
        (source / "doc").mkdir()
        (source / "doc/lazy-fork.txt").write_text("fixture")
        self.git("init", "-b", "main", cwd=source)
        self.git("add", ".", cwd=source)
        self.git("commit", "-m", "manager", cwd=source)
        self.pin = self.git("rev-parse", "HEAD", cwd=source)
        self.git("tag", "stable", cwd=source)
        config = root / "config/nvim"
        (config / "lua/config").mkdir(parents=True)
        for mod in ("lazy", "install_git", "lazy_install", "lazy_migration", "runtime_path"):
            shutil.copyfile(f"lua/config/{mod}.lua", config / f"lua/config/{mod}.lua")
        (config / "lazy-lock.json").write_text(json.dumps({"lazy.nvim": {"commit": self.pin}}))
        (root / "editor.lua").write_text("""
local before = vim.fn.environ()
package.preload['config.settings'] = function() return {plugin_specs=function() return {} end} end
-- Load the module from the checkout in the bracketed path. Preloading a
-- dummy module here used to hide runtimepath failures after a good clone.
dofile(vim.fn.stdpath('config') .. '/lua/config/lazy.lua')
if vim.env.EXPECT_SETUP then assert(vim.g.fixture_setup, 'manager did not run') end
for name, value in pairs(before) do
  if name:match('^GIT_') then assert(vim.fn.environ()[name] == value, name) end
end
if arg[1] then vim.fn.writefile({'editor'}, arg[1]) end
""")
        self.env.update(GIT_CONFIG_COUNT="1", GIT_CONFIG_KEY_0="url." + source.as_posix() + ".insteadOf",
                        GIT_CONFIG_VALUE_0="https://github.com/abhi-k9/lazy.nvim.git",
                        # Git Bash rewrites HOME into a POSIX path that a native
                        # Windows Neovim launched by a hook cannot open.
                        EDITOR_SCRIPT=(root / "editor.lua").as_posix(),
                        GIT_EDITOR='nvim --headless -u NONE -i NONE -l "$EDITOR_SCRIPT"')
        self.editor = ["nvim", "--headless", "-u", "NONE", "-l", self.root / "editor.lua"]
        self.manager = root / "data" / ("nvim-data" if os.name == "nt" else "nvim") / "lazy/lazy.nvim"
        self.git("init", "-b", "main")
        for name in ["a", "b"]:
            (self.project / name).write_text("base")
        self.git("add", ".")
        self.git("commit", "-m", "project")

    def git(self, *args, cwd=None):
        return subprocess.check_output(["git", *args], cwd=cwd or self.project,
                                       env=self.env, text=True, timeout=20).rstrip()

    def check_manager(self):
        self.assertEqual(self.git("rev-parse", "HEAD", cwd=self.manager), self.pin)
        self.assertEqual(self.git("ls-files", cwd=self.manager), "doc/lazy-fork.txt\nlua/lazy/init.lua")
        self.assertEqual(self.git("status", "--porcelain", cwd=self.manager), "")

    def check_commit(self, *flags):
        (self.project / "a").write_text("staged")
        self.git("add", "a")
        (self.project / "a").write_text("work")
        (self.project / "b").write_text("other")
        (self.project / "extra").write_text("untracked")
        self.git("commit", *flags)
        self.assertEqual(self.git("ls-files"), "a\nb")
        self.assertEqual(self.git("ls-tree", "--name-only", "HEAD"), "a\nb")
        partial = "b" in flags
        self.assertEqual(self.git("show", "HEAD:a"), "base" if partial else "work" if flags else "staged")
        self.assertEqual(self.git("show", ":a"), "work" if "-a" in flags else "staged")
        self.assertEqual(self.git("show", "HEAD:b"), "other" if flags else "base")
        self.assertEqual(self.git("status", "--porcelain"),
                         ("MM a\n" if partial else "" if flags else " M a\n M b\n") + "?? extra")
        self.check_manager()

    def test_commit_all(self):
        self.check_commit("-a")

    def test_expanding_directory_stops_before_clone(self):
        # The same literal dollar path works in the other tests. Setting
        # the variable makes Neovim expand the directory a second time.
        result = self.launch(literal="sibling")
        self.assertIn(b"Neovim can expand $literal", result.stdout + result.stderr)
        self.assertFalse(self.manager.exists())

    def test_staged(self):
        self.check_commit()

    def test_only(self):
        self.check_commit("--only", "b")

    def test_worktree(self):
        self.git("worktree", "add", "-b", "linked", "../linked")
        self.project = self.root / "linked"
        self.check_commit("b")

    def test_rebase_editor(self):
        (self.project / "a").write_text("topic")
        self.git("commit", "-am", "before")
        # Git passes its own editor state while rewording a commit.
        self.env["GIT_SEQUENCE_EDITOR"] = 'sed -i.bak "1s/^pick/reword/"'
        self.git("rebase", "-i", "HEAD~")
        self.assertEqual(self.git("log", "-1", "--format=%s"), "editor")
        self.assertEqual(self.git("show", "HEAD:a"), "topic")
        self.assertEqual(self.git("ls-files"), "a\nb")
        self.assertEqual(self.git("status", "--porcelain"), "")
        self.check_manager()

    def test_hook(self):
        hook = self.project / ".git/hooks/pre-commit"
        hook.parent.mkdir(exist_ok=True)
        hook.write_bytes(('#!/bin/sh\n' + self.env["GIT_EDITOR"] + '\n').encode())
        hook.chmod(0o755)
        self.env["GIT_EDITOR"] = "false"
        (self.project / "a").write_text("hook")
        self.git("commit", "-am", "hook")
        self.assertEqual(self.git("status", "--porcelain"), "")
        self.assertEqual(self.git("show", "HEAD:a"), "hook")
        self.check_manager()

    def test_failed_checkout_and_retry(self):
        lock = self.root / "config/nvim/lazy-lock.json"
        original = lock.read_bytes()
        lock.write_text(json.dumps({"lazy.nvim": {"commit": "a" * 40}}))
        (self.project / "a").write_text("first")
        self.git("commit", "-a")
        self.assertFalse(self.manager.exists())
        self.assertEqual(self.git("show", ":a"), "first")
        lock.write_bytes(original)
        self.check_commit("-a")

    def legacy(self):
        source = self.root / "source"
        old = self.root / "legacy"
        self.git("clone", "-q", str(source), str(old))
        self.git("rm", "-q", "doc/lazy-fork.txt", cwd=old)
        self.git("commit", "-qm", "legacy", cwd=old)
        self.git("clone", "-q", str(old), str(self.manager))
        self.git("checkout", "-q", "--detach", cwd=self.manager)
        self.upstream = "https://github.com/folke/lazy.nvim.git"
        self.git("remote", "set-url", "origin", self.upstream, cwd=self.manager)
        rev = self.git("rev-parse", "HEAD", cwd=old)
        # Trust only our synthetic revision in this disposable copy.
        migration = self.root / "config/nvim/lua/config/lazy_migration.lua"
        migration.write_text(migration.read_text().replace("306a05526ada86a7b30af95c5cc81ffba93fef97", rev))
        return self.manager.parent.parent / ("lazy-upstream-" + rev[:8])

    def launch(self, **env):
        return subprocess.run(self.editor, env=dict(self.env, **env), cwd=self.project,
                              check=True, timeout=20, capture_output=True)

    def test_migration_uses_the_manager_config_even_with_a_caller_override(self):
        backup = self.legacy()
        caller = self.project / ".git/config"
        before = caller.read_bytes()
        self.launch(GIT_CONFIG=str(caller), EXPECT_SETUP="1")
        self.check_manager()
        self.assertEqual(caller.read_bytes(), before)
        self.assertEqual(self.git("config", "remote.origin.url", cwd=backup), self.upstream)

    def test_git_tracing_does_not_change_migration_decisions(self):
        backup = self.legacy()
        self.launch(GIT_TRACE="1", EXPECT_SETUP="1")
        self.check_manager()
        self.assertEqual(self.git("config", "remote.origin.url", cwd=backup), self.upstream)

    def test_embedded_nul_is_not_json_whitespace(self):
        lock = self.root / "config/nvim/lazy-lock.json"
        original = lock.read_bytes()
        lock.write_bytes(original.replace(b"{", b"{\0", 1))
        result = self.launch()
        self.assertFalse(self.manager.exists())
        self.assertIn(b"lockfile", result.stdout + result.stderr)
        lock.write_bytes(b"\xef\xbb\xbf" + original)
        self.launch(EXPECT_SETUP="1")
        self.check_manager()

    def test_broken_lock_link_is_not_an_unpinned_install(self):
        lock = self.root / "config/nvim/lazy-lock.json"
        target = lock.with_name("shared-lock.json")
        content = lock.read_bytes()
        lock.unlink()
        try:
            lock.symlink_to(target.name)
        except (OSError, NotImplementedError) as exc:
            self.skipTest(f"File symlinks unavailable: {exc}")
        result = self.launch()
        self.assertFalse(self.manager.exists(), "bootstrap installed an unpinned manager")
        self.assertIn(b"lockfile", result.stdout + result.stderr)
        self.assertTrue(lock.is_symlink())
        target.write_bytes(content)
        self.launch(EXPECT_SETUP="1")
        self.check_manager()
        self.assertTrue(lock.is_symlink())
        self.assertEqual(target.read_bytes(), content)

    def test_concurrent_upgrade_and_restart(self):
        backup = self.legacy()
        tags = self.manager / "doc/tags"
        tags.parent.mkdir(exist_ok=True)
        tags.write_text("generated")
        (self.manager / ".git/info").mkdir(exist_ok=True)
        (self.manager / ".git/info/exclude").write_text("/doc/tags\n")
        with subprocess.Popen(self.editor, env=self.env, cwd=self.project, stderr=subprocess.PIPE) as other:
            self.launch()
            self.assertEqual(other.wait(20), 0)
        self.check_manager()
        self.assertEqual((backup / "doc/tags").read_text(), "generated")
        self.assertEqual(self.git("config", "remote.origin.url", cwd=backup), self.upstream)
        self.assertEqual(self.git("config", "remote.origin.url", cwd=self.manager),
                         self.env["GIT_CONFIG_VALUE_0"])
        self.launch(GIT_ALLOW_PROTOCOL="none", EXPECT_SETUP="1")
        self.check_manager()

    def test_failed_migration_reports_the_underlying_error_once(self):
        backup = self.legacy()
        # Only this child loses its local clone transport. The old checkout
        # must still work, with no stale guard blocking a later retry.
        result = self.launch(GIT_ALLOW_PROTOCOL="none")
        output = result.stdout + result.stderr
        self.assertEqual(output.count(b"lazy.nvim bootstrap failed"), 1, output)
        self.assertIn(b"git clone", output)
        self.assertFalse(backup.exists())
        self.assertFalse((backup.parent / "lazy-migration.lock").exists())
        self.assertEqual(self.git("config", "remote.origin.url", cwd=self.manager), self.upstream)
        self.launch(EXPECT_SETUP="1")
        self.check_manager()

    def test_preserve_legacy(self):
        backup = self.legacy()
        personal = self.manager / "personal"
        personal.write_text("keep")
        self.launch()
        self.assertEqual(personal.read_text(), "keep")
        personal.unlink()
        tracked = self.manager / "lua/lazy/init.lua"
        original = tracked.read_bytes()
        tracked.write_text("modified")
        self.launch()
        self.assertEqual(tracked.read_text(), "modified")
        tracked.write_bytes(original)
        self.launch(GIT_ALLOW_PROTOCOL="none")
        self.assertFalse(backup.exists())
        guard = backup.parent / "lazy-migration.lock"
        guard.mkdir()
        self.launch()
        self.assertTrue(guard.exists())
        guard.rmdir()
        self.git("remote", "set-url", "origin", "other", cwd=self.manager)
        self.launch()
        self.assertFalse(backup.exists())
        self.assertEqual(self.git("config", "remote.origin.url", cwd=self.manager), "other")

    def test_alternate_indexes(self):
        for relative in (True, False):
            alternate = self.project / "custom"
            shutil.copyfile(self.project / ".git/index", alternate)
            before = alternate.read_bytes()
            env = dict(self.env, GIT_INDEX_FILE="custom" if relative else str(alternate),
                       GIT_DIR=".git", GIT_WORK_TREE=".", GIT_COMMON_DIR=str(self.project / ".git"),
                       GIT_OBJECT_DIRECTORY=str(self.project / ".git/objects"))
            env["XDG_DATA_HOME"] += str(relative)
            with subprocess.Popen(self.editor, env=env, cwd=self.project) as other:
                subprocess.run(self.editor, env=env, cwd=self.project, check=True, timeout=15)
                self.assertEqual(other.wait(15), 0)
            self.assertEqual(alternate.read_bytes(), before)
            self.manager = Path(env["XDG_DATA_HOME"]) / self.manager.relative_to(self.root / "data")
            self.check_manager()
            self.manager = self.root / "data" / self.manager.relative_to(env["XDG_DATA_HOME"])


if __name__ == "__main__":
    unittest.main()
