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
import runpy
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


def git_environment():
    # This script also ships standalone. Preserve transport and Git configuration
    # overrides, but never read or refresh the invoking project's index.
    env = os.environ.copy()
    for name in ("GIT_CONFIG", "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR",
                 "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES",
                 "GIT_IMPLICIT_WORK_TREE", "GIT_PREFIX", "GIT_GRAFT_FILE", "GIT_SHALLOW_FILE",
                 "GIT_REPLACE_REF_BASE", "GIT_QUARANTINE_PATH", "GIT_NAMESPACE"):
        env.pop(name, None)
    return env


def environment(root, offline=True):
    # XDG roots alone cannot isolate startup. Neovim sources a remote-plugin
    # manifest named by the parent even if it belongs to another profile.
    env = os.environ.copy() if offline else git_environment()
    for key in ("NVIM", "NVIM_LISTEN_ADDRESS", "NVIM_LOG_FILE", "NVIM_RPLUGIN_MANIFEST",
                "VIMINIT", "EXINIT",
                "VIMRUNTIME", "VIM", "NVIM_KIT_LUA", "NVIM_OFFLINE"):
        env.pop(key, None)
    env.update(NVIM_APPNAME="nvim", XDG_CONFIG_HOME=str(root / "app/config"),
               XDG_CACHE_HOME=str(root / "cache"), XDG_DATA_HOME=str(root / "data"),
               XDG_STATE_HOME=str(root / "state"),
               XDG_CONFIG_DIRS=str(root / "system-config"), XDG_DATA_DIRS=str(root / "system-data"))
    if offline:
        env["NVIM_OFFLINE"] = "1"
    else:
        env.pop("SCOPER_STATE_DIR", None)
        env.pop("SCOPER_EXECUTABLE", None)
    if not offline and not WINDOWS:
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
                                  cwd=plugin, env=git_environment(), text=True).strip()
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
    if env is None:
        env = git_environment()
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
    # The same directory reaches Neovim through runtimepath (comma
    # separated), glob searches and Lazy's Ex commands. Shell quoting
    # cannot protect those later lookups. Check the actual destination
    # before creating a staging directory, journal or backup.
    # A pipe can split an Ex command. Even "$-" breaks module lookup,
    # but a trailing dollar sign (e.g. a hidden share) is literal.
    location = path.resolve().as_posix()
    unsafe = re.search(r"[,#%*?|]|\$[^/]|\[[^/]*\]|\{[^/]*\}", location)
    require(not unsafe and (WINDOWS or "\\" not in location),
            f"Neovim can expand parts of {path}. Use {option} to choose a folder "
            "without commas, pipes, glob patterns, #, % or $ expressions. Spaces are fine.")


def launcher_bytes():
    if WINDOWS:
        return (b'@echo off\r\nwhere py >nul 2>&1\r\n'
                b'if errorlevel 1 goto python\r\npy -3 "%~dp0kit.py" run %*\r\n'
                b'exit /b %errorlevel%\r\n:python\r\npython "%~dp0kit.py" run %*\r\n')
    return b'#!/bin/sh\nexec python3 "$(dirname "$0")/kit.py" run "$@"\n'


def program_files(root):
    # Record shipped code, not whole profiles. Git metadata, personal settings,
    # generated help tags and Mason's relocated wrappers change on purpose.
    files = {LAUNCHER: hashlib.sha256(launcher_bytes()).hexdigest(),
             "kit.py": digest(root / CONFIG / "scripts/offline-kit.py")}
    for folder in (CONFIG / "lua", CONFIG / "scripts", "app/runtime",
                   DATA / "lazy", DATA / "site/parser"):
        for parent, dirs, names in os.walk(root / folder):
            dirs[:] = [d for d in dirs if d != ".git"]
            for name in names:
                path = Path(parent) / name
                if folder != "app/runtime" and path.suffix not in (
                        ".lua", ".vim", ".py", ".scm", ".so", ".dll", ".dylib", ".wasm"):
                    continue
                if path.is_file() and not linked(path):
                    files[path.relative_to(root).as_posix()] = digest(path)
    files[(CONFIG / "init.lua").as_posix()] = digest(root / CONFIG / "init.lua")
    return files


def check_programs(root, meta):
    launcher = root / LAUNCHER
    require((root / "kit.py").is_file(), "Missing kit.py. Run update from a trusted kit.")
    require(launcher.is_file() and os.access(launcher, os.X_OK), f"Missing or unusable launcher: {launcher}")
    index = root / "app/program-files.json"
    if "program_files_sha256" not in meta:
        # Version-one kits predate this optional field. Rollback to them
        # must still work, but don't silently promise the stronger check.
        require(not index.exists(), "Missing program checksum in installed.json.")
        print("Legacy kit. Only dependency and launcher checks are available.")
        return
    require(index.is_file() and digest(index) == meta["program_files_sha256"],
            "Damaged program file index. Run update from a trusted kit.")
    files = read_json(index)
    require(isinstance(files, dict) and LAUNCHER in files and "kit.py" in files,
            "Invalid program file index.")
    for name, sha in files.items():
        rel = Path(name)
        require(not rel.anchor and ".." not in rel.parts, "Invalid program file path.")
        path = root / rel
        require(not linked(path) and path.is_file() and digest(path) == sha,
                f"Missing or damaged {name}. Run update from a trusted kit.")


def build(args):
    repo = HERE.parent
    require(shutil.which("git"), "Run build from a Git checkout with Git on PATH.")
    check_prerequisites(args.profile)
    git = ["git", "-C", str(repo)]
    env = git_environment()
    top = subprocess.check_output(git + ["rev-parse", "--show-toplevel"], env=env, text=True).strip()
    require(Path(top).resolve() == repo.resolve(), "Build from the nvim-config Git checkout.")
    require(not subprocess.check_output(git + ["status", "--porcelain", "--untracked-files=no"], env=env),
            "Build from a clean Git checkout. Save tracked changes first.")
    commit = subprocess.check_output(git + ["rev-parse", "HEAD"], env=env, text=True).strip()
    name = f"nvim-{args.profile}-{platform_id()}-{commit[:8]}"
    out = args.out_dir.resolve() / name
    check_location(out, "--out-dir")
    out.parent.mkdir(parents=True, exist_ok=True)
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
                              "-o", str(archive), commit], env=env, check=True)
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
        write_json(work / "app/program-files.json", program_files(work))
        (work / "app").rename(kit / "app")
        shutil.copyfile(kit / CONFIG / "scripts/offline-kit.py", kit / "kit.py")
        # PowerShell shortcuts are convenience wrappers. Direct Python works
        # even where execution policy prohibits running unsigned .ps1 files.
        for action in ("Install", "Verify", "Update", "Rollback", "Recover", "Uninstall"):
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
            f"If interrupted, run {py} kit.py recover here and follow the instructions.\n"
            "For a custom location, repeat --parent with the same folder on every operation.\n"
            "See app/config/nvim/docs/workflows/offline-install.md for details.\n", encoding="utf-8")
        write_json(kit / "manifest.json", {
            "format": 1, "platform": platform_id(), "profile": args.profile,
            "commit": commit, "blink": matcher, "runtime": bool(args.nvim_dir),
            "program_files_sha256": digest(kit / "app/program-files.json"),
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
    require(isinstance(meta, dict) and meta.get("format") == 1 and "platform" in meta,
            "Missing or unsupported kit format.")
    require(meta["platform"] == platform_id(),
            f"This kit needs {meta['platform']}. Build one for {platform_id()}.")
    require("python" in meta and (meta["python"] is None or isinstance(meta["python"], list)),
            "Invalid kit Python requirement.")
    require(not meta["python"] or meta["python"] == list(sys.version_info[:2]),
            f"Use Python {'.'.join(map(str, meta['python'] or []))} for the packaged Python tools.")
    require(isinstance(meta.get("profile"), str) and meta["profile"] in PROFILES
            and isinstance(meta.get("runtime"), bool), "Unknown profile or runtime setting.")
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
    # Distinguish our profile from an unrelated nvim-offline folder. A
    # missing kit.py can be repaired using the original seed receipt.
    marker = root / "app/installed.json"
    if not marker.is_file() or linked(marker):
        return False
    try:
        meta = read_json(marker)
    except (OSError, ValueError):
        return False
    return (isinstance(meta, dict) and meta.get("format") == 1
            and meta.get("platform") == platform_id() and str(meta.get("profile")) in PROFILES
            and bool(re.fullmatch("[0-9a-f]{40}", str(meta.get("commit"))))
            and ((root / "kit.py").is_file() or (root / DATA / "offline-seed-manifest.json").is_file()))


def verify(root):
    meta = read_json(root / "app/installed.json")
    # Check code before asking the bundled editor and seed probe to run.
    check_programs(root, meta)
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
    # Keep the writer under the same process lock. Killing the installer
    # must not leave a separate extractor writing into a recovered profile.
    installer = runpy.run_path(str(root / CONFIG / "scripts/offline-seed.py"))
    require(installer["main"](["install", str(archive), "--data-dir", str(root / DATA)]) == 0,
            "Seed installation failed.")
    launcher = root / LAUNCHER
    launcher.write_bytes(launcher_bytes())
    if not WINDOWS:
        launcher.chmod(0o755)


JOURNAL = ".offline-kit-pending.json"


@contextmanager
def exclusive(root):
    # Keep the lock outside the profile so uninstall can rename it. A mkdir
    # lock survives a crash forever. Use kernel ownership instead. Windows
    # deletes the exclusive file when the process closes its last handle.
    lock = root.with_name("." + root.name + ".lock")
    busy = f"Another operation may be running. Check {lock} before retrying."
    require(not linked(lock) and not lock.is_dir(), busy)
    flags = os.O_CREAT | os.O_RDWR
    if WINDOWS:
        flags |= os.O_EXCL | os.O_TEMPORARY
    else:
        import fcntl
        flags |= os.O_NOFOLLOW
    try:
        fd = os.open(lock, flags, 0o600)
    except (FileExistsError, PermissionError):
        raise SystemExit(busy) from None
    try:
        if not WINDOWS:
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise SystemExit(busy) from None
            # We may have opened the previous holder's file just before it
            # unlinked it. Never proceed while another inode owns this name.
            info = os.fstat(fd)
            require(info.st_size == 0 and info.st_nlink == 1 and
                    lock.is_file() and os.path.samestat(info, lock.lstat()), busy)
        try:
            yield
        finally:
            if not WINDOWS and lock.exists() and os.path.samestat(info, lock.lstat()):
                lock.unlink()
    finally:
        os.close(fd)


def check_paths(root):
    # Check both ends of a move, including the intermediate data directories.
    for name in (".", "data", DATA, *PARTS, "app/config", CONFIG, "app/installed.json",
                 "cache", "state", JOURNAL):
        require(not linked(root / name), f"Refusing to manage a linked path: {root / name}")


def move_parts(src, dest, names=PARTS):
    for name in names:
        item, target = src / name, dest / name
        if os.path.lexists(item):
            require(not linked(item), f"Refusing to move linked path {item}")
            require(not os.path.lexists(target), f"Refusing to overwrite {target}.")
            target.parent.mkdir(parents=True, exist_ok=True)
            item.rename(target)


def record(root, pending):
    # Publish the next phase before its first rename. A partial JSON write
    # must never replace the last usable recovery instructions.
    f = tempfile.NamedTemporaryFile(dir=root, mode="w", encoding="utf-8", delete=False)
    try:
        with f:
            json.dump(pending, f)
            f.flush()
            os.fsync(f.fileno())
        Path(f.name).replace(root / JOURNAL)
    finally:
        Path(f.name).unlink(missing_ok=True)


def recover(root):
    journal = root / JOURNAL
    require(journal.is_file(), f"No interrupted installation in {root}.")
    pending = read_json(journal)
    require(isinstance(pending, dict) and pending.get("format") == 1, "Invalid recovery record.")
    phase = pending.get("phase")
    stamp = pending.get("stamp")
    require(isinstance(stamp, int) and stamp > 0, "Invalid recovery timestamp.")
    if phase == "install":
        saved = root.with_name(f"nvim-offline-failed-{stamp}")
        require(not os.path.lexists(saved), f"Refusing to overwrite {saved}.")
        root.rename(saved)
        print(f"Incomplete install saved in {saved}. Retry install when ready.", file=sys.stderr)
        return
    require(phase in ("backup", "deploy"), "Unknown recovery phase.")
    backup = root / f"backup-{stamp}"
    previous = pending.get("previous")
    require(previous is None or (isinstance(previous, str) and re.fullmatch(r"backup-[0-9]+", previous)),
            "Invalid rollback location.")
    holding = root / (previous or f"failed-{stamp}")
    require(holding != backup and backup.is_dir(), f"Cannot locate the original backup {backup}.")
    check_paths(backup)
    check_paths(holding)
    # Optional components differ between profiles. Remember exactly which
    # ones existed so a missing backup cannot silently become a successful
    # recovery, and never take a path to move from the record itself.
    originals = pending.get("parts")
    require(isinstance(originals, list) and "app" in originals,
            "Invalid recovery inventory.")
    for name in PARTS:
        saved = os.path.lexists(backup / name)
        active = phase == "backup" and os.path.lexists(root / name)
        require(saved + active == (Path(name).as_posix() in originals),
                f"Missing or conflicting original {name}. Inspect {backup} before retrying.")
    # An interrupted rename leaves each part on one side or the other.
    # Never restore a partial backup over the files of a new generation.
    if phase == "deploy":
        if previous:
            require(holding.is_dir(), f"Missing rollback source {holding}.")
        else:
            # Seed installation runs in this process. A hard stop during
            # extraction may leave its staging directory and mkdir lock.
            leftovers = [p.relative_to(root) for p in (root / DATA).glob(".offline-seed-staging-*")]
            move_parts(root, holding, [DATA / ".offline-seed-lock", *leftovers])
        move_parts(root, holding)
        # Mark the shift in direction before putting any originals back.
        # A second interruption can now resume without mixing generations.
        record(root, dict(pending, phase="backup"))
    move_parts(backup, root)
    journal.unlink()
    print(f"Restored the previous installation in {root}. Run kit.py verify.")
    if not previous and holding.exists():
        print(f"Files from the failed update are in {holding}.")


def transaction(root, action, kit, archive):
    previous = None
    if action == "rollback":
        backups = [p for p in root.glob("backup-*") if re.fullmatch(r"backup-[0-9]+", p.name)
                   and not linked(p) and installed(p)]
        require(backups, "No previous version found.")
        previous = max(backups, key=lambda p: int(p.name.split("-")[1]))
        check_paths(previous)
    stamp = time.time_ns()
    backup = root / f"backup-{stamp}"
    pending = {"format": 1, "phase": "install" if action == "install" else "backup",
               "stamp": stamp, "previous": previous.name if previous else None,
               "parts": [Path(n).as_posix() for n in PARTS if os.path.lexists(root / n)]}
    initial = root if action == "install" else backup
    initial.mkdir()
    try:
        record(root, pending)
        if action != "install":
            move_parts(root, backup)
            record(root, dict(pending, phase="deploy"))
        if previous:
            move_parts(previous, root)
        else:
            deploy(kit, root, archive)
        verify(root)
        (root / JOURNAL).unlink()  # The commit point. Keep the previous version for rollback.
    except BaseException:
        if (root / JOURNAL).is_file():
            try:
                recover(root)
            except BaseException as error:
                raise SystemExit(f"Rollback incomplete ({error}). Fix the problem and run kit.py recover. "
                                 f"Recovery record: {root / JOURNAL}") from error
        elif initial.is_dir() and not any(initial.iterdir()):
            initial.rmdir()  # No journal could be written, e.g. disk full.
        raise
    if action != "install":
        print(f"Previous version saved under {backup}")


EDITORS = ".offline-editors"


def require_idle(root):
    # A running Neovim may still write into its data directory. Don't swap
    # the files underneath it. All launches take exclusive() briefly, so a
    # new reader cannot race this check and the subsequent transaction.
    marker = root / EDITORS
    if not marker.exists():
        return
    require(not linked(marker) and marker.is_file() and marker.stat().st_size == 0,
            f"Unexpected editor marker {marker}.")
    try:
        if not WINDOWS:
            import fcntl
            with marker.open("rb") as f:
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        # Windows refuses unlink while the launcher holds a read handle.
        marker.unlink()
    except (BlockingIOError, PermissionError):
        raise SystemExit(f"Close the offline editors using {root} before making changes.") from None


def launch(root, args):
    with exclusive(root):
        require(not os.path.lexists(root / JOURNAL), "Installation incomplete. Use kit.py recover.")
        require(installed(root), f"No installation in {root}. Run kit.py install first.")
        env = environment(root)
        if read_json(root / "app/installed.json")["runtime"]:
            require((root / NVIM).is_file(), "Bundled Neovim is missing. Reinstall with kit.py update.")
        exe = executable(root, env)
        marker = root / EDITORS
        require(not linked(marker), f"Refusing linked marker {marker}.")
        fd = os.open(marker, os.O_RDONLY | os.O_CREAT, 0o600)
        if not WINDOWS:
            # execve preserves the editor PID and terminal signals. Only the
            # shared read lock survives exec, never the installer lock.
            import fcntl
            fcntl.flock(fd, fcntl.LOCK_SH)
            os.set_inheritable(fd, True)
    try:
        if WINDOWS:
            return subprocess.call([exe, *args], env=env)
        os.execve(exe, [exe, *args], env)
    finally:
        os.close(fd)


def manage(action, root=ROOT, kit=HERE):
    # Still allow recovery, rollback and removal from an old location.
    if action in ("install", "update", "verify"):
        check_location(root, "--parent")
    if action in ("install", "update"):
        source, dest = kit.resolve(), root.resolve()
        require(source != dest and dest not in source.parents and source not in dest.parents,
                "Keep the transfer folder and installation separate. Choose another --parent.")
    with exclusive(root):
        check_paths(root)
        if action == "recover":
            recover(root)
            return
        require(not os.path.lexists(root / JOURNAL), "Interrupted operation. Run kit.py recover first.")
        if action == "install":
            require(not root.exists(), f"{root} already exists. Use update for a managed installation.")
        else:
            require(installed(root), f"No managed installation in {root}.")
        if action == "verify":
            verify(root)
            return
        if action != "install":
            require_idle(root)
        if action == "uninstall":
            saved = root.with_name(f"nvim-offline-removed-{time.time_ns()}")
            require(not os.path.lexists(saved), f"Refusing to overwrite {saved}.")
            root.rename(saved)
            print(f"Uninstalled. Your files are safe in {saved}.")
            return
        if action == "update":
            data = root / DATA
            require(not os.path.lexists(data / ".offline-seed-lock") and
                    not any(data.glob(".offline-seed-staging-*")),
                    f"Existing seed operation in {data}. Inspect it before updating.")
        archive = validate(kit) if action in ("install", "update") else None
        transaction(root, action, kit, archive)


def main():
    # Preserve every argument after 'run', including Neovim options and --.
    if sys.argv[1:2] == ["run"]:
        # Launchers run the installed copy, including in a custom parent.
        # A command run from the transfer folder targets the default profile.
        # A damaged custom installation must never fall back to the
        # user's default profile while it is being repaired.
        transfer = (HERE / "manifest.json").is_file() and (HERE / "SHA256SUMS").is_file()
        root = HERE if not transfer and (HERE.name == ROOT.name or installed(HERE)) else ROOT
        return launch(root, sys.argv[2:])
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    builder = actions.add_parser("build", help="prepare a new kit online from a clean Git checkout")
    builder.add_argument("--profile", choices=PROFILES, default="cpp")
    builder.add_argument("--out-dir", type=Path, default=Path.cwd())
    builder.add_argument("--nvim-dir", type=Path, help="include an extracted portable Neovim directory")
    builder.add_argument("--lua", action="store_true", help="use Blink's portable Lua matcher")
    actions.add_parser("run", help="launch the default profile, forwarding Neovim arguments")
    for action in ("install", "verify", "update", "rollback", "recover", "uninstall"):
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
    except (KeyError, TypeError, OSError, ValueError, subprocess.SubprocessError) as error:
        sys.exit(f"offline-kit: {error}")
