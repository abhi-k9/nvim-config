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
        self.env.update(HOME=str(root), GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull,
                        GIT_ALLOW_PROTOCOL="file", GIT_AUTHOR_NAME="Test", GIT_COMMITTER_NAME="Test",
                        GIT_AUTHOR_EMAIL="test@example.org", GIT_COMMITTER_EMAIL="test@example.org",
                        NVIM_APPNAME="nvim", XDG_DATA_HOME=str(root / "data"),
                        XDG_CONFIG_HOME=str(root / "config"), XDG_STATE_HOME=str(root / "state"),
                        XDG_CACHE_HOME=str(root / "cache"))
        source = root / "source"
        (source / "lua/lazy").mkdir(parents=True)
        (source / "lua/lazy/init.lua").write_text("return {setup=function() end}")
        self.git("init", "-b", "main", cwd=source)
        self.git("add", ".", cwd=source)
        self.git("commit", "-m", "manager", cwd=source)
        self.pin = self.git("rev-parse", "HEAD", cwd=source)
        self.git("tag", "stable", cwd=source)
        config = root / "config/nvim"
        (config / "lua/config").mkdir(parents=True)
        shutil.copyfile("lua/config/lazy.lua", config / "lua/config/lazy.lua")
        shutil.copyfile("lua/config/install_git.lua", config / "lua/config/install_git.lua")
        (config / "lazy-lock.json").write_text(json.dumps({"lazy.nvim": {"commit": self.pin}}))
        (root / "editor.lua").write_text("""
local before = vim.fn.environ()
package.preload['config.settings'] = function() return {plugin_specs=function() return {} end} end
package.preload.lazy = function() return {setup=function() end} end
dofile(vim.fn.stdpath('config') .. '/lua/config/lazy.lua')
for name, value in pairs(before) do
  if name:match('^GIT_') then assert(vim.fn.environ()[name] == value, name) end
end
if arg[1] then vim.fn.writefile({'editor'}, arg[1]) end
""")
        self.env.update(GIT_CONFIG_COUNT="1", GIT_CONFIG_KEY_0="url." + source.as_posix() + ".insteadOf",
                        GIT_CONFIG_VALUE_0="https://github.com/folke/lazy.nvim.git",
                        GIT_EDITOR='nvim --headless -u NONE -i NONE -l "$HOME/editor.lua"')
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
        self.assertEqual(self.git("ls-files", cwd=self.manager), "lua/lazy/init.lua")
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

    def test_staged(self):
        self.check_commit()

    def test_only(self):
        self.check_commit("--only", "b")

    def test_worktree(self):
        self.git("worktree", "add", "-b", "linked", "../linked")
        self.project = self.root / "linked"
        self.check_commit("b")

    def test_hook(self):
        hook = self.project / ".git/hooks/pre-commit"
        hook.write_text('#!/bin/sh\n' + self.env["GIT_EDITOR"] + '\n')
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

    def test_alternate_indexes(self):
        for relative in (True, False):
            alternate = self.project / "custom"
            shutil.copyfile(self.project / ".git/index", alternate)
            before = alternate.read_bytes()
            env = dict(self.env, GIT_INDEX_FILE="custom" if relative else str(alternate),
                       GIT_DIR=".git", GIT_WORK_TREE=".", GIT_COMMON_DIR=str(self.project / ".git"),
                       GIT_OBJECT_DIRECTORY=str(self.project / ".git/objects"))
            env["XDG_DATA_HOME"] += str(relative)
            cmd = ["nvim", "--headless", "-u", "NONE", "-l", self.root / "editor.lua"]
            with subprocess.Popen(cmd, env=env, cwd=self.project) as other:
                subprocess.run(cmd, env=env, cwd=self.project, check=True, timeout=15)
                self.assertEqual(other.wait(15), 0)
            self.assertEqual(alternate.read_bytes(), before)
            self.manager = Path(env["XDG_DATA_HOME"]) / self.manager.relative_to(self.root / "data")
            self.check_manager()
            self.manager = self.root / "data" / self.manager.relative_to(env["XDG_DATA_HOME"])


if __name__ == "__main__":
    unittest.main()
