#!/usr/bin/env python3
"""Start the checkout containing this script. Pass normal file arguments to nvim."""

import hashlib
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile


def needs_alias(path):
    # Neovim expands variables while sourcing init.lua, then treats resolved
    # directories as patterns again in :runtime. Shell quoting cannot fix that.
    special = "[]{}*?,$%#|`" + ("\\" if os.name != "nt" else "")
    return any(c in special or not c.isprintable() for c in str(path))


def is_link(info):
    # Windows junctions are reparse points, but are not symbolic links.
    return stat.S_ISLNK(info.st_mode) or (
        os.name == "nt" and info.st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT
    )


def private_directory(path):
    path.mkdir(mode=0o700, exist_ok=True)
    info = path.lstat()
    if is_link(info) or not stat.S_ISDIR(info.st_mode):
        raise ValueError(f"Expected a private directory at {path}")
    if os.name != "nt" and (info.st_uid != os.getuid() or info.st_mode & 0o077):
        raise ValueError(f"Use a directory you own with mode 0700 at {path}")


def create_link(target, link):
    if os.name != "nt":
        link.symlink_to(target, target_is_directory=True)
        return

    # A junction needs no symlink privilege. Windows creates its directory
    # before setting the reparse point. Publish the finished junction in one
    # rename so a concurrent editor never sees an empty directory. On Windows
    # rename fails if the destination already exists.
    import _winapi

    with tempfile.TemporaryDirectory(dir=link.parent) as tmp:
        staged = Path(tmp) / "junction"
        _winapi.CreateJunction(str(target), str(staged))
        staged.rename(link)


def alias(target, app=None):
    """Give each target a stable spelling across concurrent editors and restarts."""
    root = Path(os.environ.get("NVIM_PROFILE_DIR", Path.home() / ".nvim-profile-paths"))
    if not root.is_absolute() or needs_alias(root) or ".." in root.parts:
        raise ValueError("Set NVIM_PROFILE_DIR to a plain absolute path in a private directory")
    directory, destination = root.resolve(), target.resolve()
    if os.name == "nt" and needs_alias(directory):
        raise ValueError("Use a plain physical directory for NVIM_PROFILE_DIR")
    if directory == destination or destination in directory.parents:
        raise ValueError("Set NVIM_PROFILE_DIR outside the profile directories")
    private_directory(root)
    # Plugin caches and tool launchers store absolute paths. A temporary
    # directory per launch would break those paths as soon as the editor exits.
    key = hashlib.sha256(os.fsencode(target)).hexdigest()[:24]
    link = root / key
    if app:
        # Give the application a real parent directory and put the link
        # one level down. This also supports an arbitrarily named checkout.
        link = root / ("home-" + key)
        private_directory(link)
        link /= app

    # Clearing an XDG cache can remove its target while the alias survives.
    # Create only the requested path, never a path read back from the link.
    target.mkdir(mode=0o700, parents=True, exist_ok=True)
    if not os.path.lexists(link):
        try:
            create_link(target, link)
        except FileExistsError:
            pass  # Another launch may have won. Verify its result below.
    # Never retarget or delete an existing entry, even a dangling link.
    if not is_link(link.lstat()) or not link.samefile(target):
        raise ValueError(f"Unexpected entry at {link}, expected a link to {target}")
    return link


def profile_environment(checkout):
    env = os.environ.copy()
    app = env.get("NVIM_APPNAME", "nvim")
    if not app or app in (".", "..") or Path(app).name != app or needs_alias(app):
        raise ValueError("Use one plain directory name for NVIM_APPNAME")

    # Preserve the entire XDG home when possible. Child tools may also use
    # sibling directories there, e.g. Git looks in XDG_CONFIG_HOME/git.
    if checkout.name == app:
        parent = checkout.parent
        env["XDG_CONFIG_HOME"] = str(alias(parent) if needs_alias(parent) else parent)
    else:
        env["XDG_CONFIG_HOME"] = str(alias(checkout, app).parent)

    # Mirror :help standard-path only to detect a special character in an
    # implicit home. Leave ordinary defaults unset for Neovim to choose.
    home = Path.home()
    if os.name == "nt":
        local = Path(env.get("LOCALAPPDATA") or home / "AppData/Local")
        cache = Path(env.get("TEMP") or home / "AppData/Local/Temp")
        defaults = {"DATA": local, "STATE": local, "CACHE": cache}
    else:
        defaults = {"DATA": home / ".local/share", "STATE": home / ".local/state",
                    "CACHE": home / ".cache"}
    for kind, default in defaults.items():
        name = "XDG_" + kind + "_HOME"
        path = Path(env.get(name) or default)
        if not path.is_absolute() or ".." in path.parts:
            raise ValueError(f"Use an absolute path without '..' for {name}")
        if os.name == "nt" and kind == "CACHE":
            # Neovim 0.13 resolves the cache home BEFORE appending the app
            # name (stdpaths_get_xdg_var). A junction at the home itself
            # would expose the original characters again.
            if needs_alias(path) or needs_alias(path.resolve()):
                env[name] = str(alias(path / app, app).parent)
        elif needs_alias(path):
            env[name] = str(alias(path))
    return env


def main():
    editor = shutil.which("nvim")
    if not editor:
        raise ValueError("Cannot find nvim on PATH")
    checkout = Path(__file__).absolute().parent.parent
    if not (checkout / "init.lua").is_file():
        raise ValueError(f"Missing init.lua in {checkout}")
    env = profile_environment(checkout)
    # Supply -u ourselves so even VIMINIT cannot select a different profile.
    init = Path(env["XDG_CONFIG_HOME"]) / env.get("NVIM_APPNAME", "nvim") / "init.lua"
    argv = [editor, "-u", str(init), *sys.argv[1:]]
    if os.name == "nt":
        return subprocess.call(argv, env=env)
    os.execve(editor, argv, env)  # Keep the terminal, process ID and exit status.


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError) as error:
        sys.exit(f"nvim-profile: {error}")
