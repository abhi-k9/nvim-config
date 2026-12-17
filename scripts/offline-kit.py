#!/usr/bin/env python3
"""Build a portable Neovim kit or manage its isolated offline installation.

Only build uses the network. The same file travels as kit.py so the target
needs Python 3.8+ but no package manager or particular shell.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
from contextlib import contextmanager

HERE = Path(__file__).absolute().parent
ROOT = Path.home() / "nvim-offline"
WINDOWS = os.name == "nt"
DATA = Path("data") / ("nvim-data" if WINDOWS else "nvim")
CONFIG = Path("app/config/nvim")
NVIM = Path("app/runtime/bin") / ("nvim.exe" if WINDOWS else "nvim")
LAUNCHER = "nvim.cmd" if WINDOWS else "nvim"
# Keep user data (sessions, scopes, etc.) outside this list. Never move a
# complete Neovim data directory just to update plugins.
PARTS = ("app", "kit.py", LAUNCHER, DATA / "offline-seed-manifest.json",
         DATA / "lazy", DATA / "site", DATA / "mason")
PROFILES = {
    "core": {"servers": [], "packages": [], "parsers": []},
    "cpp": {"servers": ["clangd"], "packages": ["clang-format", "codelldb", "cpptools"],
            "parsers": ["c", "cpp", "doxygen", "diff", "lua"]},
    "full": {},  # Resolve the shipped lists in Neovim. Do not duplicate them here.
}


def require(ok, message):
    if not ok:
        raise SystemExit("offline-kit: " + message)


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def platform_id():
    cpu = platform.machine().lower()
    cpu = {"x86_64": "x64", "amd64": "x64", "aarch64": "arm64"}.get(cpu, cpu)
    return ("windows" if WINDOWS else "macos" if sys.platform == "darwin" else "linux") + "-" + cpu


def write_json(path, obj):
    path.write_text(json.dumps(obj, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def environment(root, offline=True):
    # Isolate every Neovim root, including caches used by native modules.
    env = os.environ.copy()
    for key in ("NVIM", "NVIM_LISTEN_ADDRESS", "NVIM_LOG_FILE", "VIMINIT", "EXINIT",
                "VIMRUNTIME", "VIM", "NVIM_KIT_LUA", "NVIM_OFFLINE"):
        env.pop(key, None)
    env.update(NVIM_APPNAME="nvim", XDG_CONFIG_HOME=str(root / "app/config"),
               XDG_CACHE_HOME=str(root / "cache"), XDG_DATA_HOME=str(root / "data"),
               XDG_STATE_HOME=str(root / "state"))
    if offline:
        env["NVIM_OFFLINE"] = "1"
    elif not WINDOWS:
        # A Git config shared with Windows may request CRLF even on POSIX.
        # Neovim can then misread Vimscript plugins. Override only our child
        # Git processes, preserving any other inherited command settings.
        index = int(env.get("GIT_CONFIG_COUNT", "0"))
        env[f"GIT_CONFIG_KEY_{index}"] = "core.autocrlf"
        env[f"GIT_CONFIG_VALUE_{index}"] = "false"
        env["GIT_CONFIG_COUNT"] = str(index + 1)
    if (root / NVIM).is_file():
        env["PATH"] = str((root / NVIM).parent) + os.pathsep + env.get("PATH", "")
    return env


def executable(root, env):
    if (root / NVIM).is_file():
        require(os.access(root / NVIM, os.X_OK), "Copy the Neovim runtime with executable permissions.")
        return str(root / NVIM)
    exe = shutil.which("nvim", path=env["PATH"])
    require(exe, "Install Neovim 0.13+ or build with --nvim-dir.")
    return exe


def editor(root):
    # Even --version can create a state log. Never write into the transfer
    # directory, which may be read-only or reused for several installations.
    with tempfile.TemporaryDirectory() as tmp:
        env = environment(Path(tmp))
        exe = executable(root, env)
        version = subprocess.check_output([exe, "--version"], env=env, text=True).splitlines()[0]
    match = re.match(r"NVIM v(\d+)\.(\d+)", version)
    require(match and tuple(map(int, match.groups())) >= (0, 13),
            "Neovim 0.13+ required, found " + version)
    return exe


def seed(root, env, *args):
    # Keep archive validation, symlink policy and Python launcher relocation
    # in the existing installer. Its config folder name selects the data root.
    subprocess.run([sys.executable, "scripts/offline-seed.py", *args],
                   cwd=root / CONFIG, env=env, check=True)


def check_prerequisites(profile):
    if profile == "full":
        require(shutil.which("node"), "Full needs Node.js on PATH for the JS-based tools.")
    for name in ("git", "rg"):
        if not shutil.which(name):
            print(f"Warning: {name} is unavailable. Related commands will be limited.")


def pin_matcher(root):
    # Blink's tagged downloads still go through its downloader at startup.
    # Verify the release against its own checksum and exact Git tag, then use
    # Blink's local-build marker in this disposable copy only.
    plugin = root / DATA / "lazy/blink.cmp"
    release = plugin / "target/release"
    suffix = "dll" if WINDOWS else "dylib" if sys.platform == "darwin" else "so"
    lib = release / ("libblink_cmp_fuzzy." + suffix)
    marker = release / "version"
    tag = subprocess.check_output(["git", "describe", "--exact-match", "--tags", "HEAD"],
                                  cwd=plugin, text=True).strip()
    require(marker.read_text().strip() == tag, "Blink release tag mismatch")
    sha = digest(lib)
    require(sha == Path(str(lib) + ".sha256").read_text().split()[0], "Blink checksum mismatch")
    commit = read_json(root / CONFIG / "lazy-lock.json")["blink.cmp"]["commit"]
    marker.write_text(commit, encoding="ascii")
    return sha


def restore_help_tags(lazy, env=None):
    # Lazy runs :helptags on new plugins. On Windows that can rewrite a
    # checked-in doc/tags (notably nvim-scrollview) even in an empty profile.
    # Only touch the disposable builder. Keep untracked, generated tags and
    # let the seed reject changes to any tracked source as usual.
    for tags in lazy.glob("*/doc/tags"):
        plugin = tags.parent.parent
        if not (plugin / ".git").is_dir() or tags.is_symlink() or tags.parent.is_symlink():
            continue
        git = ["git", "-C", str(plugin)]
        if subprocess.check_output(git + ["ls-files", "--", "doc/tags"], env=env):
            # Use the same line endings as the clone and refresh Git's stat
            # data. The read-only seed audit deliberately skips index writes.
            subprocess.run(git + ["checkout-index", "-u", "--force", "--", "doc/tags"],
                           env=env, check=True)


def prepare(root, profile, lua):
    config = root / CONFIG
    env = environment(root, offline=False)
    if lua:
        env["NVIM_KIT_LUA"] = "1"
    # The preparation script explicitly waits for the parser builds. There
    # must not be a second, deferred installation racing it on first boot.
    prefs = {"tools": PROFILES[profile], "globals": {"treesitter_auto_install": False}}
    write_json(config / "local.json", prefs)
    print(f"Preparing {profile} in an empty profile. Wait for the downloads to finish.", flush=True)
    # Lazy prints Git progress for every file. Keep successful runs readable
    # and show the last failure without publishing build logs in the kit.
    with tempfile.TemporaryFile() as log:
        result = subprocess.run([editor(root), "--headless", "-i", "NONE", "+luafile scripts/offline-kit.lua",
                                 "+cquit 2"], cwd=config, env=env, timeout=1800,
                                stdout=log, stderr=subprocess.STDOUT)
        if result.returncode:
            log.seek(max(0, log.tell() - 4000))
            raise SystemExit(log.read().decode("utf-8", errors="replace") + "\nKit preparation failed.")
    restore_help_tags(root / DATA / "lazy", env)
    # Restore parser *requirements* before the strict seed check. Offline mode
    # suppresses provisioning independently of those requirements.
    prefs["globals"] = {"nvim_offline": True}
    write_json(config / "local.json", prefs)
    return None if lua else pin_matcher(root)


def inventory(folder):
    # Compare the actual file list too. An extra Lua module could change startup.
    files = {}
    for file in folder.rglob("*"):
        require(not linked(file), f"Unexpected link in kit: {file}")
        if file.name in (".DS_Store", "Thumbs.db", "desktop.ini"):
            continue  # Finder and Explorer may add these when opening the folder.
        if file.is_file() and file != folder / "SHA256SUMS":
            files[file.relative_to(folder).as_posix()] = digest(file)
    return files


def linked(path):
    # pathlib.is_junction isn't available before Python 3.12.
    return path.is_symlink() or (WINDOWS and os.path.lexists(path)
                                and getattr(path.lstat(), "st_file_attributes", 0) & 0x400)


def check_location(path, option):
    # Lazy sources plugin files through Ex, where % and # expand to other
    # filenames. Neovim itself expands $NAME in runtime paths. A seed check
    # alone can still pass while the affected plugins fail at first use.
    require(not re.search(r"[#%]|\$\w", str(path.resolve())),
            f"Neovim can expand parts of {path}. Choose a folder without #, % or $NAME using {option}.")


def build(args):
    repo = HERE.parent
    require(shutil.which("git"), "Run build from a Git checkout with Git on PATH.")
    check_prerequisites(args.profile)
    git = ["git", "-C", str(repo)]
    top = subprocess.check_output(git + ["rev-parse", "--show-toplevel"], text=True).strip()
    require(Path(top).resolve() == repo.resolve(), "Build from the nvim-config Git checkout.")
    require(not subprocess.check_output(git + ["status", "--porcelain", "--untracked-files=no"]),
            "Build from a clean Git checkout. Save tracked changes first.")
    commit = subprocess.check_output(git + ["rev-parse", "HEAD"], text=True).strip()
    args.out_dir.mkdir(parents=True, exist_ok=True)
    name = f"nvim-{args.profile}-{platform_id()}-{commit[:8]}"
    out = args.out_dir.resolve() / name
    check_location(out, "--out-dir")
    require(not os.path.lexists(out), f"{out} exists. Choose another --out-dir.")
    with tempfile.TemporaryDirectory(dir=out.parent) as tmp:
        work = Path(tmp)
        kit = work / "publish"
        deps = kit / "dependencies"
        deps.mkdir(parents=True)
        # Git exports tracked files only. Never ship the builder's local.lua,
        # home, projects, credentials, sessions, or untracked plugin copies.
        archive = work / "source.zip"
        subprocess.run(git + ["archive", "--format=zip", "--prefix=nvim/",
                              "-o", str(archive), commit], check=True)
        with zipfile.ZipFile(archive) as source:
            source.extractall(work / "app/config")
        if args.nvim_dir:
            runtime = args.nvim_dir.resolve()
            require((runtime / NVIM.relative_to("app/runtime")).is_file(),
                    "--nvim-dir must be an extracted Neovim distribution containing bin/nvim.")
            require(runtime not in work.parents, "Keep --out-dir outside the Neovim distribution.")
            # Never recursively package a system prefix such as /usr.
            require((runtime / "share/nvim/runtime/doc/help.txt").is_file(),
                    "Use an unpacked official Neovim archive with its runtime.")
            dest = work / "app/runtime"
            (dest / "bin").mkdir(parents=True)
            shutil.copy2(runtime / NVIM.relative_to("app/runtime"), work / NVIM)
            if WINDOWS:
                for dll in (runtime / "bin").glob("*.dll"):
                    shutil.copy2(dll, dest / "bin")
                if (runtime / "bin/win32yank.exe").is_file():
                    shutil.copy2(runtime / "bin/win32yank.exe", dest / "bin")
            for subdir in ("lib/nvim", "share/nvim"):
                if (runtime / subdir).is_dir():
                    shutil.copytree(runtime / subdir, dest / subdir)
        lock = digest(work / CONFIG / "lazy-lock.json")
        matcher = prepare(work, args.profile, args.lua)
        require(digest(work / CONFIG / "lazy-lock.json") == lock,
                "Plugin installation changed the committed lockfile. Check the pinned revisions.")
        # Mason may find a different Python first on PATH. Record a usable
        # interpreter requirement, not a guess based on the shell command.
        venvs = list((work / DATA).glob("mason/packages/*/venv/pyvenv.cfg"))
        for cfg in venvs:
            version = re.search(r"(?m)^version(?:_info)?\s*=\s*(\d+)\.(\d+)", cfg.read_text(encoding="utf-8"))
            require(version and tuple(map(int, version.groups())) == sys.version_info[:2],
                    f"Run build with the same Python version Mason uses in {cfg.parent.parent.name}.")
        print("Checking dependencies and compressing the seed...", flush=True)
        seed(work, environment(work), "build", "--out-dir", str(deps))
        # The installer can check packaged native sorters after relocation.
        sorter = work / DATA / "lazy/telescope-fzf-native.nvim/build"
        native = {p.name: digest(p) for p in sorter.glob("libfzf.*") if p.is_file()}
        (work / "app").rename(kit / "app")
        shutil.copyfile(kit / CONFIG / "scripts/offline-kit.py", kit / "kit.py")
        # PowerShell shortcuts are convenience wrappers. Direct Python works
        # even where execution policy prohibits running unsigned .ps1 files.
        for action in ("Install", "Verify", "Update", "Rollback", "Uninstall"):
            (kit / (action + ".ps1")).write_text(
                '$kit = Join-Path $PSScriptRoot "kit.py"\n'
                f'if (Get-Command py -ErrorAction SilentlyContinue) {{ py -3 $kit {action.lower()} }}\n'
                f'elseif (Get-Command python3 -ErrorAction SilentlyContinue) {{ python3 $kit {action.lower()} }}\n'
                f'else {{ python $kit {action.lower()} }}\nexit $LASTEXITCODE\n',
                encoding="ascii")
        py = "py -3" if WINDOWS else "python3"
        required = f"{sys.version_info.major}.{sys.version_info.minor}.x" if venvs else "3.8+"
        (kit / "README.txt").write_text(
            f"Offline Neovim ({args.profile}, {platform_id()}, {commit[:8]})\n"
            f"Use Python {required}.\n"
            + ("" if args.nvim_dir else "Install Neovim 0.13+ on PATH first.\n")
            + ("Full needs Node.js on PATH.\n" if args.profile == "full" else "")
            + f"Open a terminal in this folder and run {py} kit.py install\n"
            f"Check with {py} kit.py verify and start with {py} kit.py run\n"
            "Close the editor before update, rollback or uninstall.\n"
            "See app/config/nvim/docs/workflows/offline-install.md for details.\n", encoding="utf-8")
        write_json(kit / "manifest.json", {
            "format": 1, "platform": platform_id(), "profile": args.profile,
            "commit": commit, "blink": matcher, "runtime": bool(args.nvim_dir),
            "sorter": native, "lock_sha256": lock,
            "python": list(sys.version_info[:2]) if venvs else None,
        })
        sums = kit / "SHA256SUMS"
        sums.write_text("".join(f"{sha}  {file}\n" for file, sha in sorted(inventory(kit).items())),
                        encoding="utf-8")
        require(not os.path.lexists(out), f"{out} appeared during the build.")
        kit.rename(out)
    print(f"Copy the entire folder {out}\nSHA256SUMS digest: {digest(out / 'SHA256SUMS')}")


def compatible(root, meta):
    require(meta["format"] == 1 and meta["platform"] == platform_id(),
            f"This kit needs {meta['platform']}. Build one for {platform_id()}.")
    require(not meta["python"] or meta["python"] == list(sys.version_info[:2]),
            f"Use Python {'.'.join(map(str, meta['python'] or []))} for the packaged Python tools.")
    check_prerequisites(meta["profile"])
    require(not meta["runtime"] or (root / NVIM).is_file(), "Bundled Neovim is missing.")
    editor(root)


def validate(kit):
    sums = kit / "SHA256SUMS"
    require(sums.is_file(), "Run this command from the complete transfer folder.")
    expected = "".join(f"{sha}  {file}\n" for file, sha in sorted(inventory(kit).items()))
    require(sums.read_text(encoding="utf-8") == expected, "Kit contents changed. Copy it again.")
    compatible(kit, read_json(kit / "manifest.json"))
    archives = [f for f in (kit / "dependencies").iterdir() if f.name.endswith((".zip", ".tar.gz"))]
    require(len(archives) == 1, "Expected one dependency archive.")
    return archives[0]


def installed(root):
    return (root / "app/installed.json").is_file() and (root / "kit.py").is_file()


def verify(root):
    meta = read_json(root / "app/installed.json")
    env = environment(root)
    compatible(root, meta)
    require(digest(root / CONFIG / "lazy-lock.json") == meta["lock_sha256"], "Lockfile changed.")
    require(read_json(root / DATA / "offline-seed-manifest.json")["lockfile_sha256"] == meta["lock_sha256"],
            "Installed seed and config belong to different builds.")
    for name, sha in meta["sorter"].items():
        require(Path(name).name == name and digest(root / DATA / "lazy/telescope-fzf-native.nvim/build" / name) == sha,
                "Native Telescope sorter damaged.")
    seed(root, env, "check")
    if meta["blink"]:
        release = root / DATA / "lazy/blink.cmp/target/release"
        expected = read_json(root / CONFIG / "lazy-lock.json")["blink.cmp"]["commit"]
        require((release / "version").read_text().strip() == expected, "Blink version marker changed.")
        libs = [f for f in release.glob("libblink_cmp_fuzzy.*") if f.suffix in (".so", ".dylib", ".dll")]
        require(len(libs) == 1 and digest(libs[0]) == meta["blink"], "Blink native matcher damaged.")
    print(f"Verified {meta['profile']} at {meta['commit'][:8]}. Start with {root / LAUNCHER}")


def deploy(kit, root, archive):
    # Install at the final path. Python console scripts can embed an absolute
    # interpreter path, so renaming an already repaired profile would break it.
    shutil.copytree(kit / "app", root / "app")
    shutil.copyfile(kit / "manifest.json", root / "app/installed.json")
    shutil.copyfile(kit / "kit.py", root / "kit.py")
    seed(root, environment(root), "install", str(archive))
    launcher = root / LAUNCHER
    if WINDOWS:
        launcher.write_text('@echo off\nwhere py >nul 2>&1\n'
                            'if errorlevel 1 goto python\npy -3 "%~dp0kit.py" run %*\n'
                            'exit /b %errorlevel%\n:python\npython "%~dp0kit.py" run %*\n', encoding="ascii")
    else:
        launcher.write_text('#!/bin/sh\nexec python3 "$(dirname "$0")/kit.py" run "$@"\n', encoding="ascii")
        launcher.chmod(0o755)


@contextmanager
def exclusive(root):
    # Keep the lock outside the installation so uninstall can rename it too.
    lock = root.with_name("." + root.name + ".lock")
    try:
        lock.mkdir()
    except FileExistsError:
        raise SystemExit(f"Another operation may be running. Check {lock} before retrying.") from None
    try:
        yield
    finally:
        lock.rmdir()


def move_parts(src, dest, moves):
    for name in PARTS:
        item = src / name
        require(not linked(item), f"Refusing to move linked path {item}")
        if os.path.lexists(item):
            target = dest / name
            require(not os.path.lexists(target), f"Refusing to overwrite {target}.")
            target.parent.mkdir(parents=True, exist_ok=True)
            item.rename(target)
            moves.append((item, target))


def transaction(root, action, kit, archive):
    # A rollback is also an update. Keep the displaced version so a second
    # rollback can undo the first. Never delete a user's backup on failure.
    previous = None
    if action == "rollback":
        backups = [p for p in root.glob("backup-*") if not linked(p) and installed(p)]
        require(backups, "No previous version found.")
        previous = max(backups, key=lambda p: p.name)
        for path in (previous / "data", previous / DATA):
            require(not linked(path), f"Refusing linked backup path {path}")
    backup = root / f"backup-{time.time_ns()}"
    moves = []
    deploying = False
    try:
        if action != "install":
            backup.mkdir()
            move_parts(root, backup, moves)
        if previous:
            move_parts(previous, root, moves)
        else:
            deploying = True
            deploy(kit, root, archive)
        verify(root)
    except BaseException:
        # Move aside the failed installation instead of deleting files that
        # could have appeared while Neovim or a native tool was running.
        if action == "install":
            saved = root.with_name(f"nvim-offline-failed-{time.time_ns()}")
            root.rename(saved)
            print(f"Incomplete install saved in {saved}. Fix the error and retry.", file=sys.stderr)
        elif deploying:
            failed = root / f"failed-{time.time_ns()}"
            move_parts(root, failed, [])
            print(f"Failed installation saved under {failed}", file=sys.stderr)
        for src, dst in reversed(moves):
            dst.rename(src)
        raise
    if moves:
        print(f"Previous version saved under {backup}")


def manage(action, root=ROOT, kit=HERE):
    if action in ("install", "update"):
        check_location(root, "--parent")
    with exclusive(root):
        for path in (root, root / "data", root / DATA, root / "app", root / "app/config",
                     root / CONFIG, root / "kit.py", root / "cache", root / "state"):
            require(not linked(path), f"Refusing to manage a linked path: {path}")
        if action == "install":
            require(not root.exists(), f"{root} already exists. Use update for a managed installation.")
        else:
            require(installed(root), f"No managed installation in {root}.")
        if action == "verify":
            verify(root)
            return
        if action == "uninstall":
            saved = root.with_name(f"nvim-offline-removed-{time.time_ns()}")
            root.rename(saved)
            print(f"Uninstalled. Your files are safe in {saved}.")
            return
        archive = None
        if action in ("install", "update"):
            require(root.resolve() not in kit.resolve().parents, "Keep the transfer folder outside the installation.")
            archive = validate(kit)
        if action == "install":
            root.mkdir()
        transaction(root, action, kit, archive)


def main():
    # Preserve every argument after 'run', including Neovim options and --.
    if sys.argv[1:2] == ["run"]:
        # Launchers run the installed copy, including in a custom parent.
        # A command run from the transfer folder targets the default profile.
        root = HERE if installed(HERE) else ROOT
        require(installed(root), f"No installation in {root}. Run kit.py install first.")
        env = environment(root)
        if read_json(root / "app/installed.json")["runtime"]:
            require((root / NVIM).is_file(), "Bundled Neovim is missing. Reinstall with kit.py update.")
        exe = executable(root, env)
        if WINDOWS:
            return subprocess.call([exe, *sys.argv[2:]], env=env)
        os.execve(exe, [exe, *sys.argv[2:]], env)
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    builder = actions.add_parser("build", help="prepare a new kit online from a clean Git checkout")
    builder.add_argument("--profile", choices=PROFILES, default="cpp")
    builder.add_argument("--out-dir", type=Path, default=Path.cwd())
    builder.add_argument("--nvim-dir", type=Path, help="include an extracted portable Neovim directory")
    builder.add_argument("--lua", action="store_true", help="use Blink's portable Lua matcher")
    actions.add_parser("run", help="launch the default profile, forwarding Neovim arguments")
    for action in ("install", "verify", "update", "rollback", "uninstall"):
        command = actions.add_parser(action)
        command.add_argument("--parent", type=Path, default=ROOT.parent,
                             help="existing directory for nvim-offline (default: your home)")
    args = parser.parse_args()
    if args.action == "build":
        build(args)
    else:
        require(args.parent.is_dir(), f"Choose an existing parent folder: {args.parent}")
        manage(args.action, args.parent.resolve() / ROOT.name)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        sys.exit(f"offline-kit: {error}")
