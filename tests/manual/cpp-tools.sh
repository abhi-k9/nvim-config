#!/usr/bin/env bash
# Preparation for the manual CI job only. Local runs accept existing tools.
set -euo pipefail
cd "$RUNNER_TEMP"
case "$RUNNER_OS" in
  Linux)
    platform=linux
    digest=e53b1a96196095faedb7642cf64964f7fb9ad4a0c1f00dd2c172a3d9dcbafdfd ;;
  macOS)
    platform=mac
    digest=1082e6638223b785ca2daf0939f13afcd0bb95c84ee9a4bbaff4745365159253 ;;
  Windows)
    platform=windows
    digest=23412a240756a162e7b98a282f36aa2a23a88db5ce16a0cbc4fef7253768c810 ;;
  *) exit 1 ;;
esac
curl --fail -sSL --retry 3 --retry-all-errors -o clangd.zip \
  "https://github.com/clangd/clangd/releases/download/23.1.0/clangd-$platform-23.1.0.zip?run=$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
"$PORTABLE_PYTHON" - "$digest" <<'PY'
import hashlib
import os
import sys
import zipfile
from pathlib import Path

archive = Path("clangd.zip")
if hashlib.sha256(archive.read_bytes()).hexdigest() != sys.argv[1]:
    raise SystemExit("clangd archive digest mismatch")
with zipfile.ZipFile(archive) as bundle:
    bundle.extractall()
exe = next(Path.cwd().glob("clangd*/bin/" + ("clangd.exe" if os.name == "nt" else "clangd")))
exe.chmod(0o755)
with open(os.environ["GITHUB_ENV"], "a", encoding="utf-8") as env:
    print("CPP_CLANGD=" + str(exe), file=env)
PY
if [[ "$CPP_PROFILE" == direct ]]; then exit 0; fi
pin=70095df84e82f9d022ed884aaf6d002dca0cc11d
# Do not let a parent hook redirect the grammar checkout or its index.
unset GIT_CONFIG GIT_DIR GIT_COMMON_DIR GIT_WORK_TREE GIT_IMPLICIT_WORK_TREE \
  GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES \
  GIT_PREFIX GIT_GRAFT_FILE GIT_SHALLOW_FILE GIT_REPLACE_REF_BASE GIT_QUARANTINE_PATH GIT_NAMESPACE
git init -q cpp-grammar
git -C cpp-grammar fetch -q --depth 1 --no-tags https://github.com/tree-sitter/tree-sitter-cpp.git "$pin"
git -C cpp-grammar checkout -q --detach "$pin"
gcc -O2 -shared -fPIC -Icpp-grammar/src cpp-grammar/src/{parser,scanner}.c -o cpp.so
