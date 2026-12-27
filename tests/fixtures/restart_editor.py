"""Collect both sides of a Linux :restart! in a private process tree."""

import ctypes
import os
from pathlib import Path
import subprocess
import sys


def main():
    # A detached replacement can outlive the first editor. Adopt it here so
    # the spec can await its exit even in containers without a reaping init.
    # This process runs one case and has no other children to interfere with.
    PR_SET_CHILD_SUBREAPER = 36
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.prctl(PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0) != 0:
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error))

    original = subprocess.run(sys.argv[1:])
    statuses = {}
    while True:
        try:
            pid, status = os.wait()
        except ChildProcessError:
            break
        statuses[pid] = os.waitstatus_to_exitcode(status)

    original.check_returncode()
    # Git helpers can have nonzero exits. Require the replacement's own
    # successful exit, even if it had already published a passing result.
    replacement = int(Path(".git/replacement-pid").read_text())
    if replacement not in statuses:
        raise RuntimeError("did not collect the restarted editor")
    if statuses[replacement]:
        raise RuntimeError(f"restarted editor exited with {statuses[replacement]}")


if __name__ == "__main__":
    main()
