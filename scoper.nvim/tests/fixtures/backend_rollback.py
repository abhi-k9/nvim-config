"""Run from any directory: python3 backend_rollback.py RELEASE_CLI RELEASE_LIBRARY."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

FIXTURE = Path(__file__).with_suffix(".lua").resolve()
REPO = FIXTURE.parents[3]


def main(executable, library):
    editor = shutil.which("nvim")
    with tempfile.TemporaryDirectory() as profile:
        root = Path(profile)
        project = root / "project"
        project.mkdir()
        (project / "compile_commands.json").write_text("[]")
        install = root / "bin"
        install.mkdir()
        env = dict(os.environ, NVIM_APPNAME="nvim", SCOPER_TEST_REPO=str(REPO),
                   SCOPER_STATE_DIR=str(root / "portable"), PATH=str(install) + os.pathsep + os.environ["PATH"])
        for kind in ("DATA", "STATE", "CONFIG", "CACHE"):
            env["XDG_" + kind + "_HOME"] = str(root / kind.lower())
        settings = root / "config/nvim/local.lua"
        settings.parent.mkdir(parents=True)

        def run(phase):
            subprocess.run([editor, "--clean", "--headless", "-i", "NONE", "-l", str(FIXTURE), phase],
                           env=env, cwd=project, check=True, timeout=45)

        run("create")
        store, = (root / "data").rglob("*.json")
        for artifact in (executable, library):
            shutil.copy2(artifact, install)
        settings.write_text('return { scoper = { backend = { mode = "rust" } } }')
        before = store.read_bytes()
        run("inspect-rust")
        assert store.read_bytes() == before
        run("edit-rust")
        settings.write_text('return { scoper = { backend = { mode = "legacy" } } }')
        shutil.rmtree(install)
        before = store.read_bytes()
        run("inspect-legacy")
        assert store.read_bytes() == before
        run("edit-legacy")
        run("verify")
        assert list((root / "data").rglob("*.json")) == [store]
        assert not list((root / "portable").rglob("*.json"))
        print("Verified Lua -> released Rust -> Lua across six editor processes.")


if __name__ == "__main__":
    main(*sys.argv[1:])
