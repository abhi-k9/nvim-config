#!/usr/bin/env python3
"""Start the checkout containing this script, preserving the caller's working directory.

Neovim can expand a profile path before it reads init.lua. Prepare a safe
spelling for each affected home, then pass the selected init.lua with -u.
Pass --no-links first to refuse any profile that requires a launcher link.
See docs/workflows/install-update-uninstall.md for launch examples.
"""

import hashlib
import os
from pathlib import Path
import shutil
import stat
import sys


def needs_alias(path):
    # Neovim expands variables while sourcing init.lua, then treats resolved
    # directories as patterns again in :runtime. Commas are already escaped
    # in runtimepath. Passing argv directly keeps #, % and | out of Ex commands.
    special = "[]{}*?$`" + ("\\" if os.name != "nt" else "")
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
    import tempfile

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
    if app:
        # Give the application a real parent directory and put the link
        # one level down. This also supports an arbitrarily named checkout.
        link = root / ("home-" + key)
        private_directory(link)
        link /= app
    else:
        link = root / key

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


def default_homes(env):
    """Mirror :help standard-path to detect unsafe implicit paths.

    Ordinary defaults stay unset in the editor's environment. Windows
    uses LOCALAPPDATA for data and state, but TEMP for the cache.
    """
    home = Path.home()
    if os.name == "nt":
        local = Path(env.get("LOCALAPPDATA") or home / "AppData/Local")
        cache = Path(env.get("TEMP") or home / "AppData/Local/Temp")
        return {"XDG_DATA_HOME": local, "XDG_STATE_HOME": local, "XDG_CACHE_HOME": cache}
    return {
        "XDG_DATA_HOME": home / ".local/share",
        "XDG_STATE_HOME": home / ".local/state",
        "XDG_CACHE_HOME": home / ".cache",
    }


def prepare_profile(checkout, *, allow_links):
    """Return the child environment and init file using the same config path."""
    def linked_home(name, target, app=None):
        # Check before alias() touches either the store or the target.
        if not allow_links:
            if name == "XDG_CONFIG_HOME" and app:
                raise ValueError(f"--no-links requires the checkout name to match NVIM_APPNAME ({app})")
            raise ValueError(f"--no-links requires a plain path for {name}: {target}")
        return alias(target, app)

    env = os.environ.copy()
    app = env.get("NVIM_APPNAME", "nvim")
    if not app or app in (".", "..") or Path(app).name != app or needs_alias(app):
        raise ValueError("Use one plain directory name for NVIM_APPNAME")

    # Preserve the entire XDG home when possible. Child tools may also use
    # sibling directories there, e.g. Git looks in XDG_CONFIG_HOME/git.
    if checkout.name == app:
        parent = checkout.parent
        config = linked_home("XDG_CONFIG_HOME", parent) / app if needs_alias(parent) else checkout
    else:
        config = linked_home("XDG_CONFIG_HOME", checkout, app)
    env["XDG_CONFIG_HOME"] = str(config.parent)

    defaults = default_homes(env)
    for name, default in defaults.items():
        path = Path(env.get(name) or default)
        if not path.is_absolute() or ".." in path.parts:
            raise ValueError(f"Use an absolute path without '..' for {name}")
        if os.name == "nt" and name == "XDG_CACHE_HOME":
            # Neovim 0.13 resolves the cache home BEFORE appending the app
            # name (stdpaths_get_xdg_var). A junction at the home itself
            # would expose the original characters again.
            physical = path.resolve()
            if needs_alias(path) or needs_alias(physical):
                env[name] = str(linked_home(name, path / app, app).parent)
            elif env.get(name):
                # Neovim's realpath only succeeds after the cache exists.
                # Resolve the existing parent now so an 8.3 spelling does
                # not turn into a different cache key on the next launch.
                env[name] = str(physical)
        elif needs_alias(path):
            env[name] = str(linked_home(name, path))

    # Neovim 0.13 escapes commas in its default log filename as though it
    # were a list option. Opening that filename can fall back to ./nvim.log
    # before init.lua runs. An explicit log path is opened literally.
    state = Path(env.get("XDG_STATE_HOME") or defaults["XDG_STATE_HOME"])
    profile = state / (app + "-data" if os.name == "nt" else app)
    if "," in str(profile) and not env.get("NVIM_LOG_FILE"):
        # Only prepare storage after every --no-links check has passed.
        profile.mkdir(mode=0o700, parents=True, exist_ok=True)
        logs = profile / "logs"
        logs.mkdir(mode=0o700, exist_ok=True)
        env["NVIM_LOG_FILE"] = str(logs / "nvim.log")
    return env, config / "init.lua"


def main():
    editor = shutil.which("nvim")
    if not editor:
        raise ValueError("Cannot find nvim on PATH")
    checkout = Path(__file__).absolute().parent.parent
    if not (checkout / "init.lua").is_file():
        raise ValueError(f"Missing init.lua in {checkout}")
    # Consume only the leading launcher option. Leave Neovim flags, -- and
    # filenames (including a literal "--no-links") in their original order.
    args = sys.argv[1:]
    no_links = args[:1] == ["--no-links"]
    if no_links:
        args = args[1:]
    env, init = prepare_profile(checkout, allow_links=not no_links)
    # Supply -u ourselves so even VIMINIT cannot select a different profile.
    argv = [editor, "-u", str(init), *args]
    if os.name == "nt":
        import subprocess

        return subprocess.call(argv, env=env)
    os.execve(editor, argv, env)  # Keep the terminal, process ID and exit status.


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError) as error:
        sys.exit(f"nvim-profile: {error}")
