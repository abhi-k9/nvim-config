"""Deterministic sources for the portable editor and direct clangd profiles."""

import hashlib
import json
import os
from pathlib import Path
import subprocess

import performance


def unit(index):
    return f"src/g{index % 32:02d}/unit{index:05d}.cpp"


def generate(project, count, env):
    project.mkdir()
    env = performance.git_environment(env)
    digest = hashlib.sha256()

    def write(name, text):
        path = project / name
        path.parent.mkdir(parents=True, exist_ok=True)
        data = text.encode("utf-8")
        path.write_bytes(data)
        digest.update(name.encode() + b"\0" + data)

    # The call and its definition exist only with the database macro. A
    # fallback command must not be able to pass the navigation assertions.
    write("include/common.hpp", """#pragma once
#ifdef PORTABLE_DATABASE
template<class T> inline T combine(T a, T b) { return a + b; }
#else
#error missing_compilation_database
#endif
""")
    for group in range(32):
        write(f"include/group{group}.hpp", '#pragma once\n#include "common.hpp"\n' + "".join(
            f"inline int step{group}_{j}(int v) {{ return combine(v, {j}); }}\n" for j in range(32)))

    rows = []
    for i in range(count):
        group = i % 32
        name = unit(i)
        text = (f'#include "group{group}.hpp"\nnamespace fixture {{\nint unit{i}(int x) {{\n'
                '  int value = x;\n  value = combine(value, 1);\n')
        text += "".join(f"  value = step{group}_{j % 32}(value);\n" for j in range(88))
        text += "  return value;\n}\n}\n"
        if i == 0:
            # A substantial editable source below the large-file guard.
            text += "".join(f"int transform{j}(int x) {{\n  return combine(x, {j});\n}}\n\n"
                            for j in range(1500))
        write(name, text)
        flags = (["cl.exe", "/std:c++20", "/DPORTABLE_DATABASE=1", "/Iinclude", "/c"]
                 if os.name == "nt" else ["clang++", "-std=c++20", "-DPORTABLE_DATABASE=1", "-Iinclude", "-c"])
        rows.append(dict(directory=str(project), file=name, arguments=flags + [name]))
    write("generated.cpp", ("//" + "x" * 117 + "\n") * 20000)
    # Exclude the randomized absolute working directory from the fingerprint.
    digest.update(json.dumps([row["arguments"] for row in rows]).encode())
    (project / "compile_commands.json").write_bytes(json.dumps(rows).encode())

    def git(*args):
        subprocess.run(["git", "-c", "core.autocrlf=false", "-c", "core.hooksPath=.disabled", *args],
                       cwd=project, env=env, check=True, timeout=90)

    git("init", "-q")
    git("add", ".")
    git("-c", "user.name=Fixture", "-c", "user.email=test@example.invalid", "commit", "--no-gpg-sign",
        "-qm", "Generated C++ workspace")
    return digest.hexdigest()


def short_path(project):
    """Only the focused Windows probe enters through an 8.3 alias."""
    import ctypes
    buffer = ctypes.create_unicode_buffer(32768)
    size = ctypes.windll.kernel32.GetShortPathNameW(str(project), buffer, len(buffer))
    if 0 < size < len(buffer) and Path(buffer.value) != project and Path(buffer.value).samefile(project):
        return Path(buffer.value)
    return None
