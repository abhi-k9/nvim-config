#!/usr/bin/env python3
"""Compare installed terminal plugins in disposable, UI-attached Neovim processes."""

import argparse
import importlib.util
from pathlib import Path
import subprocess
import tempfile


REPO = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--plugin-root", required=True, type=Path,
                        help="directory containing dedicated test checkouts of both plugins")
    parser.add_argument("--nvim", default="nvim")
    parser.add_argument("--backend", choices=("toggleterm", "snacks"),
                        help="check only one backend (default: both)")
    args = parser.parse_args()
    spec = importlib.util.spec_from_file_location("portable_smoke", REPO / "scripts/portable-smoke.py")
    portable = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(portable)
    nvim, _ = portable.ui_requirements(parser, args.nvim)
    backends = (args.backend,) if args.backend else ("toggleterm", "snacks")
    try:
        for backend in backends:
            plugin = args.plugin_root.resolve() / (backend + ".nvim")
            if not (plugin / "lua" / backend).exists() and not (plugin / "lua" / (backend + ".lua")).exists():
                parser.error(f"missing plugin checkout: {plugin}")
            with tempfile.TemporaryDirectory(prefix="nvim-terminal-parity-") as temporary:
                root = Path(temporary)
                env = portable.isolated_environment(root)
                pin = subprocess.check_output(["git", "-C", str(plugin), "rev-parse", "HEAD"],
                                              env=env, text=True, timeout=10).strip()
                print(f"{backend}: {pin}", flush=True)
                env["NVIM_TERMINAL_AUDIT_ROOT"] = str(root)
                env["NVIM_TERMINAL_AUDIT_PLUGINS"] = str(args.plugin_root.resolve())
                portable.run_ui(nvim, REPO / "tests/manual/terminal_parity.lua", backend, REPO, env)
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        print(f"Terminal comparison failed: {error}", flush=True)
        return 1
    except KeyboardInterrupt:
        return 130
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
