"""OS observations for portable C++ runs. Only imported after opting in."""

import os
from pathlib import Path
import threading
import time

import psutil


def counters(process):
    with process.oneshot():
        memory = process.memory_info()
        result = {"threads": process.num_threads()}
        if os.name == "nt":
            result.update(working_set_bytes=memory.rss, private_bytes=memory.private,
                          handles=process.num_handles())
        else:
            result.update(rss_bytes=memory.rss, fds=process.num_fds())
    return result


def live(process):
    # psutil checks creation time as well as PID. A Unix zombie no longer
    # owns resources and may be waiting for the host's init to reap it.
    try:
        return process.is_running() and process.status() != psutil.STATUS_ZOMBIE
    except psutil.NoSuchProcess:
        return False


def wait_exit(processes, seconds):
    deadline = time.monotonic() + seconds
    pending = list(processes)
    while pending:
        pending = [child for child in pending if live(child)]
        if time.monotonic() >= deadline:
            break
        if pending:
            time.sleep(.02)
    return pending


class Children:
    """Remember detached descendants even if their parent subsequently exits."""

    def __init__(self, process):
        self.parent = psutil.Process(process.pid)
        self.seen = set()
        self.lock = threading.Lock()
        self.stop = threading.Event()
        self.thread = threading.Thread(target=self.watch, daemon=True)
        self.thread.start()

    def scan(self):
        with self.lock:
            try:
                if live(self.parent):
                    self.seen.update(self.parent.children(recursive=True))
            except psutil.NoSuchProcess:
                pass
            # Drop reaped Git helpers after each pass. Otherwise a long run
            # would spend progressively more time polling thousands of PIDs.
            self.seen = {child for child in self.seen if live(child)}
            return list(self.seen)

    def watch(self):
        while not self.stop.wait(.15):
            self.scan()

    def server(self, executable, project, evidence):
        servers = []
        for child in self.scan():
            try:
                if Path(child.exe()).samefile(executable):
                    servers.append(child)
            except (psutil.NoSuchProcess, FileNotFoundError):
                pass
        if len(servers) != 1:
            raise RuntimeError(f"expected one live clangd process, found {len(servers)}")
        verify_command(servers[0], executable, project, evidence)
        return servers[0]

    def cleanup(self):
        self.stop.set()
        self.thread.join(timeout=2)
        pending = self.scan()
        for child in pending:
            try:
                # kill() rechecks identity. Never signal a PID read from a log.
                child.kill()
            except psutil.NoSuchProcess:
                pass
        if wait_exit(pending, 3):
            raise RuntimeError("fixture descendants survived forced cleanup")


def verify_command(server, executable, project, evidence):
    """Record only known flags and path identity, never a raw command line."""
    args = server.cmdline()[1:]
    directories = [arg.split("=", 1)[1] for arg in args if arg.startswith("--compile-commands-dir=")]
    known = {"--background-index", "--clang-tidy", "--completion-style=detailed",
             "--header-insertion=iwyu", "--log=error"}
    evidence.update(executable_matches=Path(server.exe()).samefile(executable),
                    database_flags=len(directories), database_matches=False,
                    flags=[arg for arg in args if arg in known])
    if not evidence["executable_matches"]:
        raise RuntimeError("unexpected clangd executable")
    if len(directories) == 1:
        supplied = Path(directories[0]) / "compile_commands.json"
        evidence["database_matches"] = supplied.is_file() and supplied.samefile(project / "compile_commands.json")
    if not evidence["database_matches"]:
        raise RuntimeError(f"expected the generated database on clangd argv, found {len(directories)} directory flags")
