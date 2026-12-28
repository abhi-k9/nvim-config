"""Build and restore a native seed using the portable smoke job's locked checkouts."""
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
from contextlib import contextmanager

REPO = Path(__file__).resolve().parents[2]
WINDOWS = os.name == "nt"
sys.path.insert(0, str(REPO / "scripts"))
import performance


@contextmanager
def offline():
    if sys.platform == "darwin":
        yield ["sandbox-exec", "-p", "(version 1)(allow default)(deny network-outbound)"]
        return
    if not WINDOWS:
        raise RuntimeError("this fixture exercises native Windows and macOS")
    # Scope firewall rules to the programs involved in this check. Leave the
    # Actions runner's own connection available. Always remove our rules.
    group = f"Neovim seed check {os.getpid()}"
    programs = {sys.executable, sys._base_executable}
    git_helpers = Path(subprocess.check_output(["git", "--exec-path"], text=True).strip())
    programs.update(str(path) for path in git_helpers.glob("git-remote-http*.exe"))
    for name in ("nvim", "git", "curl", "wget", "tree-sitter", "pwsh", "powershell"):
        path = shutil.which(name)
        if path:
            programs.add(path)
    programs = sorted({str(Path(path).resolve()) for path in programs})

    def powershell(script, **env):
        subprocess.run(["powershell", "-NoProfile", "-Command", "$ErrorActionPreference='Stop';" + script],
                       env=dict(os.environ, RULE_GROUP=group, **env), check=True)
    try:
        powershell("$env:RULE_PROGRAMS.Split(';') | ForEach-Object { "
                   "Write-Host ('Blocking ' + $_); New-NetFirewallRule -DisplayName $env:RULE_GROUP -Group $env:RULE_GROUP "
                   "-Direction Outbound -Action Block -Profile Any -Program $_ | Out-Null }",
                   RULE_PROGRAMS=";".join(programs))
        yield []
    finally:
        powershell("Get-NetFirewallRule -Group $env:RULE_GROUP -ErrorAction SilentlyContinue | Remove-NetFirewallRule")


def unpack_config(root):
    """Exercise the documented native ZIP update and rollback in a disposable profile."""
    parent = root / "config"
    cfg = parent / "nvim"
    cfg.mkdir(parents=True)
    marker = bytes(range(256))
    (cfg / "init.lua").write_bytes(marker)
    sibling = parent / "sibling"
    sibling.write_bytes(marker)
    archive = root / "nvim-config.zip"
    subprocess.run(["git", "archive", "--format=zip", "--prefix=nvim/", "-o", str(archive), "HEAD"],
                   cwd=REPO, env=performance.git_environment(), check=True)
    def shell(posix, windows):
        if WINDOWS:
            command = ["powershell", "-NoProfile", "-Command", "$ErrorActionPreference='Stop'; " + windows]
        else:
            command = ["zsh", "-efc", posix]
        subprocess.run(command, cwd=parent, check=True)

    shell('mv nvim nvim.bak && unzip -q ../nvim-config.zip',
          'Move-Item nvim nvim.bak; Expand-Archive ../nvim-config.zip -DestinationPath .')
    assert (cfg / "lazy-lock.json").read_text() == (REPO / "lazy-lock.json").read_text()
    assert (parent / "nvim.bak/init.lua").read_bytes() == marker
    shell('mv nvim nvim.new && mv nvim.bak nvim',
          'Move-Item nvim nvim.new; Move-Item nvim.bak nvim')
    assert (cfg / "init.lua").read_bytes() == marker
    shell('rm -rf ./nvim', 'Remove-Item -Recurse -Force -LiteralPath ./nvim')
    assert not cfg.exists() and sibling.read_bytes() == marker
    (parent / "nvim.new").rename(cfg)
    return cfg


def verify_offline_help(root, cfg, profile):
    """Follow the first-launch recovery hint with no Git or installed plugins."""
    config = root / "config with spaces"
    app = "nvim-offline"
    shutil.copytree(cfg, config / app, ignore=shutil.ignore_patterns(".git"))
    empty_path = root / "empty-path"
    empty_path.mkdir()
    env = dict(profile, NVIM_APPNAME=app, PATH=str(empty_path), XDG_CONFIG_HOME=str(config),
               XDG_DATA_HOME=str(root / "empty-data"), XDG_CACHE_HOME=str(root / "empty-cache"),
               XDG_STATE_HOME=str(root / "empty-state"))
    probe = root / "offline-help.lua"
    probe.write_text(r"""
assert(vim.fn.executable("git") == 0)
local messages = vim.api.nvim_exec2("messages", { output = true }).output
assert(messages:find(":ConfigHelp offline", 1, true), messages)
vim.cmd("checkhealth config")
-- Neovim sets the filetype after the asynchronous checks finish writing.
local health = vim.api.nvim_get_current_buf()
assert(vim.wait(5000, function() return vim.bo[health].filetype == "checkhealth" end),
       "Timed out waiting for :checkhealth config")
local report = table.concat(vim.api.nvim_buf_get_lines(health, 0, -1, false), "\n")
local command = assert(report:match("(:ConfigHelp offline)"), report)
vim.api.nvim_feedkeys("q", "mx", false)
assert(vim.api.nvim_get_current_buf() ~= health, "q left the health report open")
vim.cmd(command)
assert(vim.api.nvim_get_current_line() == "## 2. Install (on the offline machine)")
assert(not package.loaded.lazy)
""", encoding="utf-8")
    subprocess.run([shutil.which("nvim"), "--headless", "-i", "NONE", "-c",
                    "lua local ok,e=pcall(dofile,vim.env.HELP_PROBE); "
                    "if not ok then print(e); vim.cmd('cquit 1') end", "-c", "qa!"],
                   env=dict(env, HELP_PROBE=str(probe)), check=True, timeout=30)


def main():
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        cfg = unpack_config(root)
        runner = runpy.run_path(str(REPO / "scripts/portable-smoke.py"))
        env = runner["isolated_environment"](root, Path(os.environ["PORTABLE_DATA_HOME"]))
        verify_offline_help(root, cfg, env)
        prefs = runner["PREFERENCES"]
        prefs = ("local prefs = (function()\n" + prefs + "end)()\n"
                 "prefs.ui.reduced_motion = false\n"
                 "prefs.tools.packages = { 'stylua' }\n"
                 "prefs.tools.parsers = { 'lua', 'javascript' }\nreturn prefs\n")
        (cfg / "local.lua").write_text(prefs, encoding="utf-8")
        fixture = cfg / "tests/manual/seed_roundtrip.lua"
        def run(*args, prefix=(), **extra):
            subprocess.run([*prefix, *args], cwd=cfg, env=dict(env, **extra), check=True, timeout=240)
        def editor(phase, prefix=()):
            run("nvim", "--headless", "-i", "NONE", "-c",
                "lua local ok,e=pcall(dofile,vim.env.SEED_FIXTURE); if not ok then print(e); vim.cmd('cquit 1') end",
                "-c", "qa!", prefix=prefix, SEED_PHASE=phase, SEED_FIXTURE=str(fixture),
                NVIM_OFFLINE="1" if phase == "offline" else "0")
        editor("prepare")
        seed = [sys.executable, "scripts/offline-seed.py"]
        run(*seed, "build", "--out-dir", str(root / "transfer"))
        archive, = [p for p in (root / "transfer").iterdir() if p.suffix != ".sha256"]
        # A launcher that still points to the source would otherwise pass
        # on the builder. Hide that disposable copy before testing relocation.
        data_name = "nvim-data" if WINDOWS else "nvim"
        server = Path(env["XDG_DATA_HOME"]) / data_name / "mason/packages/lua-language-server"
        server.rename(server.with_name("builder-lua-language-server"))
        # Exercise the public kit entry points too. Build while online, then
        # use a separate home under the same network restrictions as the seed.
        kits = root / "kits"
        subprocess.run([sys.executable, "scripts/offline-kit.py", "build",
                        "--profile", "core", "--lua", "--out-dir", str(kits)],
                       cwd=REPO, env=env, check=True, timeout=150)
        kit, = kits.glob("nvim-core-*")
        home = root / "kit user"
        home.mkdir()
        env["XDG_DATA_HOME"] = str(root / "destination")
        # The destination must start using only the transferred data and a fresh cache.
        env["XDG_CACHE_HOME"] = str(root / "destination-cache")
        env["XDG_STATE_HOME"] = str(root / "destination-state")
        dest = Path(env["XDG_DATA_HOME"]) / data_name
        (dest / "lazy").mkdir(parents=True)
        marker = bytes(range(256))
        (dest / "lazy/previous").write_bytes(marker)
        (dest / "unrelated").write_bytes(marker[::-1])
        probe = "import socket; socket.create_connection(('1.1.1.1',443),4).close()"
        run(sys.executable, "-c", probe)
        with offline() as prefix:
            run(sys.executable, "-c", "import socket\ntry: socket.create_connection(('1.1.1.1',443),4)\nexcept OSError: pass\nelse: raise RuntimeError('network still reachable')", prefix=prefix)
            run(*seed, "install", str(archive), "--force", prefix=prefix)
            run(*seed, "check", prefix=prefix)
            editor("offline", prefix)
            launcher = dest / "mason/bin" / ("lua-language-server.cmd" if WINDOWS else "lua-language-server")
            run(str(launcher), "--version", prefix=prefix)
            # Path.home() uses USERPROFILE on Windows and HOME on POSIX.
            # The native wrappers must also cope with a home containing spaces.
            def portable(*command, expected=0):
                result = subprocess.run([*prefix, *command], cwd=kit, timeout=90,
                                        env=dict(env, USERPROFILE=str(home), HOME=str(home)))
                if result.returncode != expected:
                    raise RuntimeError(f"{command} returned {result.returncode}, expected {expected}")
            # Reject ambiguous runtime roots before extraction, on the
            # actual target filesystem and with the complete transfer kit.
            for name in ("team,tools", "path [x]"):
                parent = root / name
                parent.mkdir()
                portable(sys.executable, "kit.py", "install", "--parent", str(parent), expected=1)
                if any(parent.iterdir()):
                    raise RuntimeError("unsafe destination modified before preflight")
            if WINDOWS:
                portable("pwsh", "-NoProfile", "-File", "./Install.ps1")
                portable("cmd.exe", "/d", "/c", "python kit.py verify")
            else:
                portable("zsh", "-fc", "python3 kit.py install")
                portable("bash", "-c", "python3 kit.py verify")
            # Stop the real installer just after moving the config, with
            # the old seed still in place. Recovery must work from the media.
            root_dir = home / "nvim-offline"
            session = root_dir / "data" / data_name / "example-session.vim"
            session.write_bytes(marker)
            portable(sys.executable, "-c", """
import os, runpy, sys
from pathlib import Path
rename = Path.rename
def stop(src, dst):
    result = rename(src, dst)
    if src == Path.home().resolve() / "nvim-offline/app":
        os._exit(72)
    return result
Path.rename = stop
sys.argv = ["kit.py", "update"]
runpy.run_path("kit.py", run_name="__main__")
""", expected=72)
            portable(sys.executable, "kit.py", "recover")
            portable(sys.executable, "kit.py", "verify")
            assert session.read_bytes() == marker
            # Verify must catch a damaged plugin even when its directory
            # and lockfile still exist. A fresh update should repair it.
            source = session.parent / "lazy/flash.nvim/lua/flash/init.lua"
            original = source.read_bytes()
            source.write_bytes(b"damaged")
            portable(sys.executable, "kit.py", "verify", expected=1)
            # Reusing the media must not fail because a previous preflight
            # created a stray Neovim log inside the transfer folder.
            portable(sys.executable, "kit.py", "update")
            assert source.read_bytes() == original and session.read_bytes() == marker
            portable(sys.executable, "kit.py", "run", "--headless", "-i", "NONE",
                     "+lua if not vim.g.nvim_offline or not package.loaded.lazy then vim.cmd('cquit 1') end",
                     "+qa!")
            assert (home / "nvim-offline/app/installed.json").is_file()
        previous, = dest.glob("offline-seed-backup-*/lazy/previous")
        assert previous.read_bytes() == marker and (dest / "unrelated").read_bytes() == marker[::-1]
        if WINDOWS:
            editor("reinstall")
        print("Verified native seed, Core kit crash recovery, plugin repair, Lua/JavaScript highlighting and StyLua.")


if __name__ == "__main__":
    main()
