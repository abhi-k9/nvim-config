"""Tests for scripts/offline-seed.py: hostile seeds, install safety, fail-closed check.

    python3 -m unittest discover -s tests -p "offline_seed_test.py" -v

The harness uses the standard library; the native Windows launcher case also
reads pip's vendored distlib launcher resource (without installing anything).
Everything happens in temporary folders; the real
Neovim data folder and the real nvim are never touched (the completeness
check runs against a fake nvim put first on PATH).
"""

import argparse
import importlib.util
import io
import json
import os
import shlex
import shutil
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import unittest
import warnings
import zipfile
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("offline_seed", ROOT / "scripts" / "offline-seed.py")
S = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(S)

WINDOWS = os.name == "nt"
FILES = {
    "lazy/plug/": None,
    "lazy/plug/init.lua": b"return 1\n",
    "mason/packages/tool/tool": b"#!/bin/sh\necho ok\n",
    "site/parser/lua.so": b"so",
}


def manifest(**over):
    m = {"platform": S.this_platform(), "lockfile_sha256": S.read_lock()[1], "contents": ["test"]}
    m.update(over)
    return json.dumps(m).encode()


def make_zip(path, files=FILES, man=None, extra=(), sidecar=True):
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")  # duplicate-name tests
        with zipfile.ZipFile(path, "w") as z:
            z.writestr(S.MANIFEST, man if man is not None else manifest())
            for name, data in files.items():
                z.writestr(name, b"" if data is None else data)
            for info, data in extra:
                z.writestr(info, data)
    if sidecar:
        S.write_checksum(path)
    return path


def tar_member(name, kind="file", data=b"", link="", mode=0o644):
    info = tarfile.TarInfo(name)
    info.mode = mode
    info.type = {"file": tarfile.REGTYPE, "dir": tarfile.DIRTYPE, "symlink": tarfile.SYMTYPE,
                 "hardlink": tarfile.LNKTYPE, "chr": tarfile.CHRTYPE, "fifo": tarfile.FIFOTYPE}[kind]
    info.linkname = link
    if kind == "file":
        info.size = len(data)
    return info, (io.BytesIO(data) if kind == "file" else None)


def make_tar(path, members, man=None):
    with tarfile.open(path, "w:gz") as t:
        t.addfile(*tar_member(S.MANIFEST, data=man if man is not None else manifest()))
        for args in members:
            t.addfile(*tar_member(*args))
    S.write_checksum(path)
    return path


def can_symlink(tmp):
    try:
        os.symlink(tmp, os.path.join(tmp, ".probe"), target_is_directory=True)
    except (OSError, NotImplementedError):
        return False
    os.unlink(os.path.join(tmp, ".probe"))
    return True


def dir_link(target, link):
    """A directory symlink, or on Windows without the privilege, a junction."""
    try:
        os.symlink(target, link, target_is_directory=True)
        return True
    except OSError:
        if not WINDOWS:
            return False
    import _winapi

    try:
        _winapi.CreateJunction(str(target), str(link))
    except OSError:
        return False
    return True


class Base(unittest.TestCase):
    def setUp(self):
        # macOS commonly exposes its temp directory through /var -> /private/var.
        # Relocation intentionally uses real interpreter paths, so compare the
        # fixture against that same filesystem identity instead of its alias.
        self.tmp = Path(tempfile.mkdtemp(prefix="seed-test-")).resolve()
        self.addCleanup(shutil.rmtree, self.tmp, True)
        # The checkout supplies the app name. Give it its own data home so
        # names like "config" or "bin" cannot alias sibling test fixtures.
        self.data = self.tmp / "data" / S.data_dir_name()
        self.data.parent.mkdir()

    def install(self, seed, **kw):
        """Exit code of `install`: 0, or the failure message."""
        args = dict(seed=str(seed), data_dir=str(self.data), force=False, sha256=None, no_verify=False,
                    allow_lock_mismatch=False, allow_platform_mismatch=False, max_total_mb=S.MAX_TOTAL_MB,
                    max_file_mb=S.MAX_FILE_MB, max_entries=S.MAX_ENTRIES)
        args.update(kw)
        with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            try:
                return S.cmd_install(argparse.Namespace(**args))
            except SystemExit as e:
                return e.code

    def assertRefused(self, code, words):
        self.assertIsInstance(code, str, "install should have failed")
        self.assertIn(words, code)

    def leftovers(self):
        if not self.data.exists():
            return []
        return [p.name for p in self.data.iterdir() if p.name.startswith((".offline-seed-staging", "offline-seed-backup"))]

    def outside(self):
        """Check for writes outside the install, including siblings in the data home."""
        allowed = {self.data.parent, self.data, self.tmp / "seed.zip", self.tmp / "seed.zip.sha256"}
        return sorted(str(p.relative_to(self.tmp)) for p in self.tmp.rglob("*")
                      if p not in allowed and self.data not in p.parents)


class RoundTrip(Base):
    def test_mason_exec_wrappers_move_to_the_destination(self):
        # Include live shell expansion characters and run the actual launcher.
        dest = self.tmp / "new $USER %name% dir"
        package = "mason/packages/example/"
        if WINDOWS:
            name = "example.cmd"
            wrapper = b'@ECHO off\r\n\r\n"C:\\\\old\\\\mason\\\\packages\\\\example\\\\bin\\\\target.cmd" %*'
            target = "bin/target.cmd"
            script = b'@echo off\r\necho %~1\r\n'
        else:
            name = "example"
            wrapper = b'#!/usr/bin/env bash\n\nexec "/old/mason/packages/example/bin/target" "$@"'
            target = "bin/target"
            script = b'#!/bin/sh\necho "$1"\n'
        seed = make_zip(self.tmp / "seed.zip", {package + name: wrapper, package + target: script})
        self.assertEqual(self.install(seed, data_dir=str(dest)), 0)
        executable = dest / package / name
        if not WINDOWS:
            executable.chmod(0o755)
            (dest / package / target).chmod(0o755)
        result = subprocess.check_output([str(executable), "with space"], text=True)
        self.assertEqual(result.strip(), "with space")

    def test_wrapper_repairs_are_narrow(self):
        wrapper = b'#!/usr/bin/env bash\n\nexec "/old/mason/packages/debugpy/venv/bin/python" -m debugpy.adapter "$@"'
        repaired = S.relocated_wrapper(wrapper, "debugpy", self.data)
        self.assertNotIn(b"/old/", repaired)
        self.assertTrue(repaired.endswith(b'/venv/bin/python" -m debugpy.adapter "$@"'))
        node = b'@ECHO off\n\nnode "D:/old/mason/packages/js/extension/script.js" %*'
        self.assertEqual(S.relocated_wrapper(node, "js", self.data),
                         b'@ECHO off\n\nnode "%~dp0extension\\script.js" %*')
        for raw in (wrapper + b"\necho extra", wrapper.replace(b"venv/", b"../"),
                    wrapper.replace(b"/debugpy/", b"/other/"), b"\x00" + wrapper):
            self.assertEqual(S.relocated_wrapper(raw, "debugpy", self.data), raw)

    def test_zip_refuses_to_copy_external_file_contents(self):
        if not can_symlink(str(self.tmp)):
            self.skipTest("no symlink privilege")
        site = self.data / "site"
        site.mkdir(parents=True)
        private = self.data / "private"
        private.write_text("outside selection")
        (site / "alias").symlink_to(private)
        seed = self.tmp / "seed.zip"
        with self.assertRaisesRegex(SystemExit, "outside the selected"):
            S.write_zip(seed, self.data, [Path("site")], manifest())
        with zipfile.ZipFile(seed) as archive:
            self.assertNotIn("site/alias", archive.namelist())
        self.assertEqual("outside selection", private.read_text())

    def test_zip_materializes_internal_file_links(self):
        if not can_symlink(str(self.tmp)):
            self.skipTest("no symlink privilege")
        tool = self.data / "mason/packages/tool"
        tool.parent.mkdir(parents=True)
        tool.write_bytes(b"fixture")
        bins = self.data / "mason/bin"
        bins.mkdir()
        (bins / "tool").symlink_to(tool)
        seed = self.tmp / "seed.zip"
        S.write_zip(seed, self.data, [Path("mason/packages"), Path("mason/bin")], manifest())
        with zipfile.ZipFile(seed) as archive:
            self.assertEqual(b"fixture", archive.read("mason/bin/tool"))

    def test_zip_rejects_unexpected_directory_links_including_junctions(self):
        site = self.data / "site"
        site.mkdir(parents=True)
        private = self.tmp / "private"
        private.mkdir()
        (private / "personal").write_text("outside selection")
        if not dir_link(private, site / "extra"):
            self.skipTest("no directory link support")
        for root in (Path("site"), Path("site/extra")):
            with self.subTest(root=root), self.assertRaisesRegex(SystemExit, "linked directory"):
                S.write_zip(self.tmp / "seed.zip", self.data, [root], manifest())

    def test_bundled_parser_queries_relocate_with_the_plugin(self):
        source = self.tmp / "builder"
        plugin_query = Path("lazy/nvim-treesitter/runtime/queries/lua")
        linked_query = Path("site/queries/lua")
        target = source / plugin_query
        target.mkdir(parents=True)
        (target / "highlights.scm").write_bytes(b"(identifier) @variable")
        (source / linked_query.parent).mkdir(parents=True)
        if not dir_link(target, source / linked_query):
            self.skipTest("cannot create a query directory link")
        for writer, extension in ((S.write_tgz, ".tar.gz"), (S.write_zip, ".zip")):
            if WINDOWS and extension == ".tar.gz":
                continue  # Windows builds ZIP seeds and can use junctions
            with self.subTest(extension=extension):
                seed = self.tmp / ("seed" + extension)
                writer(seed, source, [Path("lazy/nvim-treesitter"), Path("site")], manifest().decode())
                dest = self.tmp / ("installed" + extension)
                self.assertEqual(self.install(seed, data_dir=str(dest), no_verify=True), 0)
                query = dest / linked_query
                self.assertEqual((query / "highlights.scm").read_bytes(), b"(identifier) @variable")
                if extension == ".tar.gz":
                    self.assertEqual(query.resolve(), dest / plugin_query)
                else:
                    self.assertFalse(query.is_symlink())

    def test_symlinked_config_keeps_its_installed_app_name(self):
        if not can_symlink(str(self.tmp)):
            self.skipTest("no symlink privilege")
        config = self.tmp / "config" / "nvim"
        config.parent.mkdir()
        config.symlink_to(ROOT, target_is_directory=True)
        spec = importlib.util.spec_from_file_location("seed_alias", config / "scripts" / "offline-seed.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        self.assertEqual(module.app_name(), "nvim")
        data = self.tmp / module.data_dir_name()
        env = module.nvim_env(data)
        self.assertIsNotNone(env)
        self.assertEqual(env["XDG_CONFIG_HOME"], str(config.parent))
        self.assertEqual(module.read_lock(), S.read_lock())

    def test_zip_installs_and_verifies_sidecar(self):
        seed = make_zip(self.tmp / "seed.zip")
        self.assertEqual(self.install(seed), 0)
        self.assertEqual((self.data / "lazy" / "plug" / "init.lua").read_bytes(), b"return 1\n")
        self.assertTrue((self.data / "site" / "parser" / "lua.so").is_file())
        self.assertTrue((self.data / S.MANIFEST).is_file())
        self.assertEqual(self.leftovers(), [])

    def test_tar_keeps_links_and_modes(self):
        if WINDOWS and not can_symlink(str(self.tmp)):
            self.skipTest("no symlink privilege")
        seed = make_tar(self.tmp / "seed.tar.gz", [
            ("mason/packages/tool/tool", "file", b"#!/bin/sh\n", "", 0o755),
            ("mason/bin/tool", "symlink", b"", "../packages/tool/tool"),
            ("mason/packages/tool/copy", "hardlink", b"", "mason/packages/tool/tool", 0o755),
            ("mason/packages/py/venv/" + ("Scripts/python.exe" if WINDOWS else "bin/python"),
             "symlink", b"", "/nonexistent/python3"),
        ])
        self.assertEqual(self.install(seed), 0)
        self.assertEqual(os.readlink(self.data / "mason" / "bin" / "tool"), "../packages/tool/tool")
        if not WINDOWS:
            self.assertTrue(os.stat(self.data / "mason" / "packages" / "tool" / "tool").st_mode & stat.S_IXUSR)
        self.assertTrue((self.data / "mason" / "packages" / "tool" / "copy").is_file())


class HostileSeeds(Base):
    def test_manifest_size_is_bounded_before_decoding_for_both_archives(self):
        raw = manifest(padding="x" * S.MAX_MANIFEST_BYTES)
        for format in ("zip", "tar"):
            with self.subTest(format=format):
                seed = (make_zip(self.tmp / "seed.zip", man=raw) if format == "zip"
                        else make_tar(self.tmp / "seed.tar.gz", [], man=raw))
                with mock.patch.object(S.json, "loads", side_effect=AssertionError("must not decode")):
                    self.assertRefused(self.install(seed), "metadata limit")
                self.assertFalse(self.data.exists())

    def test_manifest_requires_an_object_and_string_contents(self):
        for raw, reason in ((b"[]", "JSON object"), (b"null", "JSON object"),
                            (manifest(contents=[1]), "list of strings")):
            with self.subTest(raw=raw):
                seed = make_zip(self.tmp / "seed.zip", man=raw)
                self.assertRefused(self.install(seed), reason)
                self.assertFalse(self.data.exists())

    def test_zip_paths_outside_are_refused(self):
        for name in ("../evil.txt", "lazy/../../evil.txt", "/abs.txt", "C:/evil.txt", "lazy\\..\\..\\evil.txt"):
            with self.subTest(name=name):
                seed = make_zip(self.tmp / "seed.zip", {**FILES, name: b"x"})
                self.assertRefused(self.install(seed), "unsafe path")
                self.assertEqual(self.outside(), [])
                self.assertEqual(self.leftovers(), [])

    def test_unexpected_top_level_is_refused(self):
        seed = make_zip(self.tmp / "seed.zip", {**FILES, "sessions/x.vim": b"x"})
        self.assertRefused(self.install(seed), "unexpected entry")

    def test_top_level_file_where_folder_belongs_is_refused(self):
        seed = make_zip(self.tmp / "seed.zip", {"lazy": b"x"})
        self.assertRefused(self.install(seed), "wrong type")

    def test_duplicate_entries_are_refused(self):
        seed = make_zip(self.tmp / "seed.zip", extra=[(zipfile.ZipInfo("lazy/plug/init.lua"), b"two")])
        self.assertRefused(self.install(seed), "duplicate")

    def test_zip_symlink_entry_is_refused(self):
        info = zipfile.ZipInfo("lazy/plug/link")
        info.external_attr = (stat.S_IFLNK | 0o777) << 16
        seed = make_zip(self.tmp / "seed.zip", extra=[(info, b"/etc")])
        self.assertRefused(self.install(seed), "unexpected entry type")

    def test_tar_write_through_archive_symlink_is_refused(self):
        seed = make_tar(self.tmp / "seed.tar.gz", [
            ("mason/link", "symlink", b"", "../site"),
            ("mason/link/x", "file", b"x"),
        ])
        self.assertRefused(self.install(seed), "goes through the symlink")

    def test_tar_symlink_out_of_seed_is_refused(self):
        for link in ("/bin/sh", "../../../etc", "../../outside"):
            with self.subTest(link=link):
                seed = make_tar(self.tmp / "seed.tar.gz", [("mason/bin/x", "symlink", b"", link)])
                self.assertRefused(self.install(seed), "points outside the seed")

    def test_tar_venv_exemption_applies_only_to_python_executables(self):
        victim = self.tmp / "outside.cfg"
        original = f"home = /missing/python\nversion = {sys.version_info[0]}.{sys.version_info[1]}.0\n"
        victim.write_text(original)
        for name in ("pyvenv.cfg", "bin/not-python", "lib/anything"):
            with self.subTest(name=name):
                seed = make_tar(self.tmp / "seed.tar.gz", [
                    (f"mason/packages/tool/venv/{name}", "symlink", b"", str(victim)),
                ])
                self.assertRefused(self.install(seed), "points outside the seed")
                self.assertEqual(victim.read_text(), original)

    def test_repair_does_not_follow_existing_external_venv_cfg(self):
        if not can_symlink(str(self.tmp)):
            self.skipTest("no symlink privilege")
        victim = self.tmp / "outside.cfg"
        original = f"home = /missing/python\nversion = {sys.version_info[0]}.{sys.version_info[1]}.0\n"
        victim.write_text(original)
        cfg = self.data / "mason" / "packages" / "tool" / "venv" / "pyvenv.cfg"
        cfg.parent.mkdir(parents=True)
        cfg.symlink_to(victim)
        with mock.patch.object(S.subprocess, "run") as run, redirect_stderr(io.StringIO()):
            S.repair_venvs(self.data)
        run.assert_not_called()
        self.assertEqual(victim.read_text(), original)

    def test_repair_skips_a_cyclic_venv_cfg(self):
        if not can_symlink(str(self.tmp)):
            self.skipTest("no symlink privilege")
        cfg = self.data / "mason" / "packages" / "tool" / "venv" / "pyvenv.cfg"
        cfg.parent.mkdir(parents=True)
        cfg.symlink_to(cfg.name)
        with mock.patch.object(S.subprocess, "run") as run, redirect_stderr(io.StringIO()):
            S.repair_venvs(self.data)
        run.assert_not_called()
        self.assertTrue(cfg.is_symlink())

    def test_tar_hard_link_out_of_seed_is_refused(self):
        for link in ("/etc/passwd", "../etc/passwd", "mason/absent"):
            with self.subTest(link=link):
                seed = make_tar(self.tmp / "seed.tar.gz", [("mason/x", "hardlink", b"", link)])
                self.assertRefused(self.install(seed), "unsafe hard link")

    def test_tar_devices_are_refused(self):
        for kind in ("chr", "fifo"):
            with self.subTest(kind=kind):
                seed = make_tar(self.tmp / "seed.tar.gz", [("mason/dev", kind)])
                self.assertRefused(self.install(seed), "unexpected entry type")


class Limits(Base):
    def test_entry_count(self):
        self.assertRefused(self.install(make_zip(self.tmp / "seed.zip"), max_entries=2), "--max-entries")

    def test_file_size(self):
        seed = make_zip(self.tmp / "seed.zip", {**FILES, "site/big": b"x" * 4096})
        self.assertRefused(self.install(seed, max_file_mb=0.001), "--max-file-mb")

    def test_total_size(self):
        seed = make_zip(self.tmp / "seed.zip", {f"site/f{i}": b"x" * 800 for i in range(3)})
        self.assertRefused(self.install(seed, max_total_mb=0.002), "--max-total-mb")

    def test_free_space_checked_before_writing(self):
        full = shutil._ntuple_diskusage(100, 100, 0)
        with mock.patch.object(S.shutil, "disk_usage", return_value=full):
            self.assertRefused(self.install(make_zip(self.tmp / "seed.zip")), "free")
        self.assertEqual(list(self.data.iterdir()), [])


class Authenticity(Base):
    def test_sidecar_mismatch(self):
        seed = make_zip(self.tmp / "seed.zip")
        Path(str(seed) + ".sha256").write_text("0" * 64 + "  seed.zip\n")
        self.assertRefused(self.install(seed), "checksum mismatch")
        self.assertFalse(self.data.exists())

    def test_explicit_hash(self):
        seed = make_zip(self.tmp / "seed.zip", sidecar=False)
        self.assertRefused(self.install(seed, sha256="f" * 64), "checksum mismatch")
        self.assertEqual(self.install(seed, sha256=S.sha256_of(seed).upper()), 0)

    def test_no_checksum_needs_no_verify(self):
        seed = make_zip(self.tmp / "seed.zip", sidecar=False)
        self.assertRefused(self.install(seed), "--no-verify")
        self.assertEqual(self.install(seed, no_verify=True), 0)

    def test_lock_mismatch(self):
        seed = make_zip(self.tmp / "seed.zip", man=manifest(lockfile_sha256="0" * 64))
        self.assertRefused(self.install(seed), "--allow-lock-mismatch")
        self.assertEqual(self.install(seed, allow_lock_mismatch=True), 0)

    def test_missing_config_lock_requires_explicit_override(self):
        seed = make_zip(self.tmp / "seed.zip")
        with mock.patch.object(S, "CONFIG_DIR", self.tmp):
            self.assertRefused(self.install(seed), "lazy-lock.json")
            self.assertFalse(self.data.exists())
            self.assertEqual(self.install(seed, allow_lock_mismatch=True), 0)

    def test_platform_mismatch(self):
        seed = make_zip(self.tmp / "seed.zip", man=manifest(platform="plan9-mips"))
        self.assertRefused(self.install(seed), "--allow-platform-mismatch")
        self.assertEqual(self.install(seed, allow_platform_mismatch=True), 0)


class ExistingData(Base):
    def test_second_writer_cannot_force_install_while_destination_is_locked(self):
        seed = make_zip(self.tmp / "seed.zip")
        self.data.mkdir()
        with S.exclusive_directory(self.data):
            self.assertRefused(self.install(seed, force=True), ".offline-seed-lock")
            self.assertFalse((self.data / "lazy").exists())
        self.assertEqual(self.install(seed), 0)

    def test_refused_without_force(self):
        (self.data / "lazy").mkdir(parents=True)
        (self.data / "lazy" / "mine.txt").write_text("keep")
        self.assertRefused(self.install(make_zip(self.tmp / "seed.zip")), "--force")
        self.assertEqual((self.data / "lazy" / "mine.txt").read_text(), "keep")

    def test_dangling_link_counts_as_existing(self):
        self.data.mkdir()
        if not dir_link(self.tmp / "gone", self.data / "lazy"):
            self.skipTest("no directory links here")
        self.assertRefused(self.install(make_zip(self.tmp / "seed.zip")), "--force")

    def test_refuses_target_created_while_extracting_without_force(self):
        extract = S.extract_zip

        def concurrent(z, entries, dest):
            extract(z, entries, dest)
            (self.data / "lazy").mkdir()
            (self.data / "lazy" / "peer.txt").write_text("peer data")

        with mock.patch.object(S, "extract_zip", side_effect=concurrent):
            code = self.install(make_zip(self.tmp / "seed.zip"))
        self.assertRefused(code, "--force")
        self.assertEqual((self.data / "lazy" / "peer.txt").read_text(), "peer data")
        self.assertEqual(self.leftovers(), [])

    def test_older_install_cannot_displace_a_newer_publication_at_the_same_path(self):
        seed = make_zip(self.tmp / "transfer.zip", {"site/version": b"old"})
        candidate = make_zip(self.tmp / "candidate.zip", {"site/version": b"new"})
        verify = S.verify_checksum

        def publish_and_install(*args):
            verify(*args)
            # The first installer has the old archive open. A second builder
            # and installer finish before the first takes the destination lock.
            try:
                os.replace(candidate, seed)
            except PermissionError:
                if WINDOWS:
                    self.skipTest("this filesystem prevents replacing an open archive")
                raise
            os.replace(str(candidate) + ".sha256", str(seed) + ".sha256")
            with mock.patch.object(S, "verify_checksum", verify):
                self.assertEqual(self.install(seed, force=True), 0)

        with mock.patch.object(S, "verify_checksum", side_effect=publish_and_install):
            self.assertRefused(self.install(seed, force=True), "replaced")
        self.assertEqual((self.data / "site/version").read_bytes(), b"new")
        self.assertEqual(self.leftovers(), [])

    def test_config_update_during_extraction_preserves_existing_install(self):
        cfg = self.tmp / "config"
        cfg.mkdir()
        lock = cfg / "lazy-lock.json"
        lock.write_bytes((S.CONFIG_DIR / lock.name).read_bytes())
        (self.data / "lazy").mkdir(parents=True)
        previous = self.data / "lazy/local.lua"
        previous.write_bytes(b"prior install")
        seed = make_zip(self.tmp / "seed.zip")
        extract = S.extract_zip

        def change_config(*args):
            extract(*args)
            lock.write_bytes(b"{}")

        with mock.patch.object(S, "CONFIG_DIR", cfg), mock.patch.object(S, "extract_zip", side_effect=change_config):
            self.assertRefused(self.install(seed, force=True), "lazy-lock.json")
            self.assertEqual(previous.read_bytes(), b"prior install")
            self.assertEqual(self.leftovers(), [])
            self.assertCountEqual(self.data.iterdir(), [self.data / "lazy"])
            self.assertEqual(self.install(seed, force=True, allow_lock_mismatch=True), 0)

    def test_reports_incomplete_rollback_and_preserves_backup(self):
        (self.data / "lazy").mkdir(parents=True)
        (self.data / "lazy" / "stale.txt").write_text("old")
        real = os.replace

        def flaky(src, dst):
            if Path(src).name == "mason" or "offline-seed-backup" in str(src):
                raise PermissionError("in use")
            return real(src, dst)

        with mock.patch.object(S.os, "replace", side_effect=flaky):
            code = self.install(make_zip(self.tmp / "seed.zip"), force=True)
        self.assertRefused(code, "rollback incomplete")
        self.assertNotIn("left as it was", code)
        backup = next(self.data.glob("offline-seed-backup-*"))
        self.assertIn(str(backup), code)
        self.assertEqual((backup / "lazy" / "stale.txt").read_text(), "old")

    def test_force_moves_old_parts_to_backup(self):
        (self.data / "lazy").mkdir(parents=True)
        (self.data / "lazy" / "stale.txt").write_text("old")
        self.assertEqual(self.install(make_zip(self.tmp / "seed.zip"), force=True), 0)
        self.assertFalse((self.data / "lazy" / "stale.txt").exists())
        backups = [p for p in self.data.iterdir() if p.name.startswith("offline-seed-backup")]
        self.assertEqual(len(backups), 1)
        self.assertEqual((backups[0] / "lazy" / "stale.txt").read_text(), "old")

    def test_force_never_writes_through_existing_link(self):
        """S2-001: data/lazy is a link to a folder outside; --force must not write there."""
        victim = self.tmp / "victim"
        victim.mkdir()
        (victim / "precious.txt").write_text("mine")
        self.data.mkdir()
        if not dir_link(victim, self.data / "lazy"):
            self.skipTest("no directory links here")
        self.assertEqual(self.install(make_zip(self.tmp / "seed.zip"), force=True), 0)
        self.assertEqual(sorted(p.name for p in victim.iterdir()), ["precious.txt"])
        lazy = self.data / "lazy"
        self.assertFalse(lazy.is_symlink())
        self.assertTrue((lazy / "plug" / "init.lua").is_file())
        backup = next(p for p in self.data.iterdir() if p.name.startswith("offline-seed-backup"))
        self.assertEqual(sorted(p.name for p in (backup / "lazy").iterdir()), ["precious.txt"])
        if WINDOWS:
            os.rmdir(backup / "lazy")  # removes the link, not the victim
        else:
            os.unlink(backup / "lazy")

    def test_interrupted_replace_restores_all_prior_parts(self):
        seed = make_zip(self.tmp / "seed.zip")
        for after_move in (False, True):
            with self.subTest(after_move=after_move):
                dest = self.tmp / ("existing install " + str(after_move))
                for part in ("lazy", "mason"):
                    (dest / part).mkdir(parents=True)
                    (dest / part / "previous").write_bytes(part.encode())
                replace = os.replace

                def interrupt(src, dst):
                    if Path(dst) == dest / "mason" and ".offline-seed-staging-" in Path(src).parent.name:
                        if after_move:
                            replace(src, dst)
                        raise KeyboardInterrupt
                    return replace(src, dst)

                with mock.patch.object(S.os, "replace", side_effect=interrupt), self.assertRaises(KeyboardInterrupt):
                    self.install(seed, data_dir=str(dest), force=True)
                self.assertCountEqual([p.name for p in dest.iterdir()], ["lazy", "mason"])
                for part in ("lazy", "mason"):
                    self.assertEqual((dest / part / "previous").read_bytes(), part.encode())

    def test_failed_swap_rolls_back(self):
        (self.data / "lazy").mkdir(parents=True)
        (self.data / "lazy" / "stale.txt").write_text("old")
        real = os.replace

        def flaky(src, dst):
            if Path(src).name == "mason" and ".offline-seed-staging" in str(src):
                raise PermissionError("in use")
            return real(src, dst)

        with mock.patch.object(S.os, "replace", side_effect=flaky):
            code = self.install(make_zip(self.tmp / "seed.zip"), force=True)
        self.assertRefused(code, "left as it was")
        self.assertEqual((self.data / "lazy" / "stale.txt").read_text(), "old")
        self.assertFalse((self.data / "lazy" / "plug").exists())
        self.assertFalse((self.data / "mason").exists())
        self.assertEqual(self.leftovers(), [])


FAKE_NVIM = """\
import json, os, sys, time
mode = os.environ["FAKE_NVIM_MODE"]
out = os.environ.get("OFFLINE_SEED_CHECK_OUT")
if mode == "crash":
    sys.exit(13)
if mode == "silent":
    sys.exit(0)
if mode == "hang":
    time.sleep(5)
    sys.exit(0)
text = {
    "partial": "{",
    "error": json.dumps({"version": 1, "error": "boom"}),
    "wrongtype": json.dumps({"version": 1, "missing": "everything"}),
    "gaps": json.dumps({"version": 1, "missing": ["missing parser gitcommit"]}),
    "complete": json.dumps({"version": 1, "missing": {}}),
}[mode]
with open(out, "w") as f:
    f.write(text)
sys.exit(1 if mode == "error" else 0)
"""


@unittest.skipUnless(shutil.which("git"), "requires Git")
class PluginRevisions(Base):
    def setUp(self):
        super().setUp()
        self.plugin = self.data / "lazy" / "test-plugin"
        self.plugin.mkdir(parents=True)
        self.git("init", "-q")
        self.source = self.plugin / "init.lua"
        self.source.write_text("return 1\n")
        self.git("add", "init.lua")
        self.git("-c", "user.name=Seed", "-c", "user.email=seed@example.org",
                 "commit", "--no-gpg-sign", "-qm", "fixture")
        self.lock = {"test-plugin": {"commit": self.git("rev-parse", "HEAD")}}

    def git(self, *args):
        return subprocess.check_output(["git", "-C", str(self.plugin), *args],
                                       env=S.git_environment(), text=True).strip()

    def test_git_writes_stay_in_the_fixture_even_inside_a_hook(self):
        caller = self.tmp / "caller"
        shutil.copytree(self.plugin, caller)
        git = caller / ".git"
        (caller / "init.lua").write_bytes(b"staged caller edits")
        subprocess.run(["git", "-C", str(caller), "add", "init.lua"], env=S.git_environment(), check=True)
        (caller / "init.lua").write_bytes(b"caller edits")
        (caller / "untracked").write_bytes(b"private")
        shutil.copyfile(git / "index", git / "alternate")

        def snapshot():
            return {p.relative_to(caller): p.read_bytes() for p in caller.rglob("*") if p.is_file()}

        before = snapshot()
        paths = dict(GIT_DIR=str(git), GIT_WORK_TREE=str(caller), GIT_COMMON_DIR=str(git),
                     GIT_INDEX_FILE=str(git / "alternate"), GIT_CONFIG=str(git / "config"),
                     GIT_OBJECT_DIRECTORY=str(git / "objects"))
        transport = dict(GIT_ASKPASS="fixture-askpass", GIT_SSH_COMMAND="fixture-ssh",
                         GIT_CONFIG_COUNT="1", GIT_CONFIG_KEY_0="credential.helper", GIT_CONFIG_VALUE_0="fixture")
        with mock.patch.dict(os.environ, {**paths, **transport}):
            self.source.write_bytes(b"fixture edits")
            self.git("add", "init.lua")
            self.git("config", "fixture.owner", "test")
            self.assertEqual(before, snapshot())
            self.assertEqual("fixture edits", self.git("show", ":init.lua"))
            for module in (S, K):
                env = module.git_environment()
                self.assertTrue(paths.keys().isdisjoint(env))
                self.assertEqual(transport, {key: env[key] for key in transport})
            self.assertEqual(paths, {key: os.environ[key] for key in paths})

    def test_both_formats_drop_local_git_state_but_keep_a_working_checkout(self):
        private = ("hooks/post-checkout", "logs/HEAD", "FETCH_HEAD", "COMMIT_EDITMSG", "ORIG_HEAD")
        for name in private:
            path = self.plugin / ".git" / name
            path.parent.mkdir(exist_ok=True)
            path.write_bytes(b"private fixture")
        for writer, suffix in ((S.write_tgz, ".tar.gz"), (S.write_zip, ".zip")):
            seed = self.tmp / ("seed" + suffix)
            writer(seed, self.data, [Path("lazy/test-plugin")], manifest().decode())
            if suffix == ".tar.gz":
                with tarfile.open(seed) as archive:
                    for member in archive:
                        self.assertEqual(("", "", 0, 0), (member.uname, member.gname, member.uid, member.gid))
            original = self.data
            self.data = self.tmp / ("restored" + suffix)
            try:
                self.assertEqual(0, self.install(seed, no_verify=True))
                restored = self.data / "lazy/test-plugin"
                for name in private:
                    self.assertFalse((restored / ".git" / name).exists(), name)
                    self.assertTrue((self.plugin / ".git" / name).exists())
                self.assertIsNone(S.plugin_problem(restored, self.lock["test-plugin"]["commit"]))
            finally:
                self.data = original

    def test_zip_rejects_indirect_references_to_private_git_state(self):
        if not can_symlink(str(self.tmp)):
            self.skipTest("no symlink privilege")
        (self.plugin / "alias").symlink_to(self.plugin / ".git/COMMIT_EDITMSG")
        with self.assertRaisesRegex(SystemExit, "private Git metadata"):
            S.write_zip(self.tmp / "seed.zip", self.data, [Path("lazy/test-plugin")], manifest())

    def test_private_git_settings_block_build_even_with_revision_override(self):
        for key, value in (("remote.origin.url", "https://fixture@example.org/repo"),
                           ("http.https://example.org/.extraHeader", "Authorization: fixture"),
                           ("user.email", "fixture@example.org")):
            self.git("config", key, value)
            with self.assertRaisesRegex(SystemExit, "private Git settings") as error:
                S.collect(self.data, ["lazy"], self.lock, True)
            self.assertNotIn("fixture", str(error.exception))
            self.git("config", "--unset", key)

    def test_fresh_kit_restores_only_tracked_help_indexes(self):
        tags = self.plugin / "doc/tags"
        tags.parent.mkdir()
        tags.write_bytes(b"generated")
        K.restore_help_tags(self.plugin.parent)
        self.assertEqual(tags.read_bytes(), b"generated")
        self.git("add", "-f", "doc/tags")
        tags.write_bytes(b"regenerated")
        self.source.write_bytes(b"edited")
        K.restore_help_tags(self.plugin.parent)
        self.assertEqual(tags.read_bytes(), b"generated")
        self.assertEqual(self.source.read_bytes(), b"edited")
        self.assertIn("tracked changes", S.plugin_problem(self.plugin, self.lock["test-plugin"]["commit"]))

    def test_tracked_edits_at_locked_head_require_an_explicit_override(self):
        # Native builds add files without changing the plugin's tracked source.
        (self.plugin / "build.so").write_bytes(b"generated")
        S.collect(self.data, ["lazy"], self.lock, False)
        self.source.write_text("return 2\n")
        for state in ("unstaged", "staged"):
            if state == "staged":
                self.git("add", "init.lua")
            with self.subTest(state=state):
                with self.assertRaisesRegex(SystemExit, "test-plugin .*tracked changes"):
                    S.collect(self.data, ["lazy"], self.lock, False)
                with redirect_stderr(io.StringIO()) as warnings_out:
                    S.collect(self.data, ["lazy"], self.lock, True)
                self.assertIn("tracked changes", warnings_out.getvalue())

    def test_other_revisions_and_failed_inspections_are_not_clean(self):
        head = self.lock["test-plugin"]["commit"]
        self.assertIn(head, S.plugin_problem(self.plugin, "0" * 40))
        with mock.patch.object(S, "git", return_value=""):
            self.assertIn("cannot verify", S.plugin_problem(self.plugin, head))

    def test_plugin_directory_cannot_borrow_its_parent_revision(self):
        # Place the locked name inside another Git checkout.
        nested = self.plugin / "lazy" / "test-plugin"
        nested.mkdir(parents=True)
        with self.assertRaisesRegex(SystemExit, "test-plugin .*checkout"):
            S.collect(self.plugin, ["lazy"], self.lock, False)


class CompletenessCheck(Base):
    def setUp(self):
        super().setUp()
        bin_dir = self.tmp / "bin"
        bin_dir.mkdir()
        (bin_dir / "fake_nvim.py").write_text(FAKE_NVIM)
        if WINDOWS:
            (bin_dir / "nvim.cmd").write_text(f'@"{sys.executable}" "{bin_dir / "fake_nvim.py"}" %*\n')
        else:
            sh = bin_dir / "nvim"
            sh.write_text(f'#!/bin/sh\nexec "{sys.executable}" "{bin_dir / "fake_nvim.py"}" "$@"\n')
            sh.chmod(0o755)
        path = mock.patch.dict(os.environ, {"PATH": f"{bin_dir}{os.pathsep}{os.environ['PATH']}"})
        path.start()
        self.addCleanup(path.stop)
        self.data.mkdir()

    def check(self, mode):
        with mock.patch.dict(os.environ, {"FAKE_NVIM_MODE": mode}):
            return S.run_check(self.data)

    def test_inspection_uses_only_the_selected_profile_and_disposable_history(self):
        inherited = ("VIMINIT", "EXINIT", "NVIM", "NVIM_LISTEN_ADDRESS", "NVIM_RPLUGIN_MANIFEST",
                     "SCOPER_STATE_DIR", "SCOPER_EXECUTABLE")
        with mock.patch.dict(os.environ, dict.fromkeys(inherited, "parent")), \
                mock.patch.object(S.subprocess, "run", wraps=subprocess.run) as run:
            self.assertEqual(self.check("complete"), [])
            command = run.call_args.args[0]
            env = run.call_args.kwargs["env"]
            self.assertEqual(command[command.index("-i") + 1], "NONE")
            self.assertEqual(Path(command[command.index("-u") + 1]), S.CONFIG_DIR / "init.lua")
            self.assertEqual(Path(env["XDG_DATA_HOME"]), self.data.parent)
            self.assertFalse(set(inherited).intersection(env))
            self.assertEqual(os.environ["VIMINIT"], "parent")
            root = Path(env["OFFLINE_SEED_CHECK_OUT"]).parent
            for key in ("XDG_STATE_HOME", "XDG_CACHE_HOME", "NVIM_LOG_FILE",
                        "XDG_DATA_DIRS", "XDG_CONFIG_DIRS"):
                self.assertEqual(Path(env[key]).parent, root)
            self.assertFalse(root.exists())

    def test_failures_never_read_as_complete(self):
        for mode, words in (("crash", "without writing"), ("silent", "without writing"),
                            ("partial", "without writing"), ("error", "boom"), ("wrongtype", "malformed")):
            with self.subTest(mode=mode):
                with self.assertRaises(S.CheckFailed) as cm:
                    self.check(mode)
                self.assertIn(words, str(cm.exception))

    def test_timeout(self):
        with mock.patch.object(S, "CHECK_TIMEOUT", 1), self.assertRaises(S.CheckFailed):
            self.check("hang")

    def test_reports(self):
        self.assertEqual(self.check("gaps"), ["missing parser gitcommit"])
        self.assertEqual(self.check("complete"), [])

    def test_bad_lock_is_refused_before_the_editor_or_archive_writer_runs(self):
        (self.data / "lazy").mkdir()
        lock = self.tmp / "lazy-lock.json"
        out = self.tmp / "out"
        args = argparse.Namespace(data_dir=str(self.data), out_dir=str(out), only="lazy",
                                  no_check=False, allow_mismatch=True)
        pin = {"commit": "a" * 40}
        for raw in ("{", "[]", "{}", '{"plug":{}, "plug":' + json.dumps(pin) + '}',
                    json.dumps({"../other": pin}), json.dumps({"plug": {"commit": "main"}})):
            with self.subTest(raw=raw), mock.patch.object(S, "CONFIG_DIR", self.tmp), \
                    mock.patch.object(S, "run_check", return_value=[]) as check:
                lock.write_text(raw)
                with self.assertRaisesRegex(SystemExit, "lazy-lock.json"):
                    S.cmd_build(args)
                check.assert_not_called()
                self.assertFalse(out.exists())

    def test_lock_change_during_the_probe_invalidates_the_build(self):
        (self.data / "lazy").mkdir()
        (self.data / "site").mkdir()
        out = self.tmp / "out"
        lock = self.tmp / "lazy-lock.json"
        lock.write_bytes(b"{}")
        args = argparse.Namespace(data_dir=str(self.data), out_dir=str(out), only="site",
                                  no_check=False, allow_mismatch=False)

        def change_lock(_):
            lock.write_bytes(b"{}\n")
            return []

        with mock.patch.object(S, "CONFIG_DIR", self.tmp), mock.patch.object(S, "run_check", change_lock), \
                self.assertRaisesRegex(SystemExit, "lazy-lock.json"), redirect_stdout(io.StringIO()):
            S.cmd_build(args)
        self.assertFalse(out.exists() and any(out.iterdir()))

    def test_build_and_install_with_concurrent_output_writer(self):
        out = self.tmp / "out"
        out.mkdir()
        (self.data / "lazy").mkdir()
        site = self.data / "site"
        site.mkdir()
        (site / "sample").write_bytes(b"parser fixture")
        args = argparse.Namespace(data_dir=str(self.data), out_dir=str(out), only="site",
                                  no_check=True, allow_mismatch=False)
        with redirect_stdout(io.StringIO()):
            with S.exclusive_directory(out), self.assertRaisesRegex(SystemExit, "offline-seed-lock"):
                S.cmd_build(args)
            self.assertEqual(S.cmd_build(args), 0)
        seed, = (p for p in out.iterdir() if not p.name.endswith(".sha256"))
        dest = self.tmp / "installed"
        self.assertEqual(self.install(seed, data_dir=str(dest)), 0)
        self.assertEqual((dest / "site" / "sample").read_bytes(), b"parser fixture")

    def test_failed_rebuild_preserves_published_seed_and_checksum(self):
        out = self.tmp / "transfer with spaces"
        (self.data / "lazy").mkdir()
        site = self.data / "site"
        site.mkdir()
        sample = site / "sample"
        args = argparse.Namespace(data_dir=str(self.data), out_dir=str(out), only="site",
                                  no_check=True, allow_mismatch=False)
        with redirect_stdout(io.StringIO()):
            sample.write_bytes(b"first generation")
            S.cmd_build(args)
            seed, = (p for p in out.iterdir() if p.suffix != ".sha256")
            checksum = Path(str(seed) + ".sha256")
            original = seed.read_bytes(), checksum.read_bytes()
            sample.write_bytes(b"second generation")
            replace = os.replace
            for busy in (checksum, seed):
                with self.subTest(busy=busy.name):
                    def refuse(src, dst):
                        if Path(dst) == busy:
                            raise PermissionError("destination in use")
                        return replace(src, dst)

                    with mock.patch.object(S.os, "replace", side_effect=refuse):
                        with self.assertRaises(OSError):
                            S.cmd_build(args)
                    self.assertEqual((seed.read_bytes(), checksum.read_bytes()), original)
                    self.assertCountEqual(out.iterdir(), [seed, checksum])
            restored = self.tmp / "restored"
            self.assertEqual(self.install(seed, data_dir=str(restored)), 0)
            self.assertEqual((restored / "site/sample").read_bytes(), b"first generation")

    def test_build_rechecks_lock_before_replacing_an_existing_archive(self):
        source = self.data / "site"
        source.mkdir()
        (self.data / "lazy").mkdir()
        sample = source / "sample"
        sample.write_bytes(b"first")
        out = self.tmp / "transfer"
        cfg = self.tmp / "config"
        cfg.mkdir()
        lock = cfg / "lazy-lock.json"
        lock.write_bytes(b"{}")
        args = argparse.Namespace(data_dir=str(self.data), out_dir=str(out), only="site",
                                  no_check=True, allow_mismatch=False)
        pack = "write_zip" if WINDOWS else "write_tgz"
        writer = getattr(S, pack)

        def update_lock(*args):
            writer(*args)
            lock.write_bytes(b'{"next": {}}')

        with mock.patch.object(S, "CONFIG_DIR", cfg), redirect_stdout(io.StringIO()):
            S.cmd_build(args)
            original = {p.name: p.read_bytes() for p in out.iterdir()}
            sample.write_bytes(b"second")
            with mock.patch.object(S, pack, side_effect=update_lock), self.assertRaisesRegex(SystemExit, "lazy-lock.json"):
                S.cmd_build(args)
            self.assertEqual({p.name: p.read_bytes() for p in out.iterdir()}, original)

    def test_build_refuses_output_inside_archived_tree(self):
        (self.data / "lazy").mkdir()
        site = self.data / "site"
        site.mkdir()
        args = argparse.Namespace(data_dir=str(self.data), out_dir=str(site / "out"),
                                  only="site", no_check=True, allow_mismatch=False)
        with self.assertRaisesRegex(SystemExit, "outside the folders"):
            S.cmd_build(args)
        self.assertFalse((site / "out").exists())

    def test_wrong_data_dir_name(self):
        with self.assertRaisesRegex(S.CheckFailed, "data dir must be named"):
            S.run_check(self.data.with_name(self.data.name + "-other"))

    def test_check_and_build_exit_codes(self):
        ns = argparse.Namespace(data_dir=str(self.data))
        for mode, code in (("crash", 2), ("gaps", 1), ("complete", 0)):
            with self.subTest(mode=mode), mock.patch.dict(os.environ, {"FAKE_NVIM_MODE": mode}), \
                    redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                self.assertEqual(S.cmd_check(ns), code)
        (self.data / "lazy").mkdir()
        build = argparse.Namespace(data_dir=str(self.data), out_dir=str(self.tmp / "out"), only=None,
                                   allow_mismatch=False, no_check=False)
        with mock.patch.dict(os.environ, {"FAKE_NVIM_MODE": "crash"}), redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit) as cm:
                S.cmd_build(build)
        self.assertIn("--no-check", str(cm.exception.code))


def windows_launcher(interpreter, stub=None, body=b"print('fixture')\n"):
    if stub is None:
        # Minimal bounded PE layout for parser tests; native execution below
        # uses the actual distlib launcher bundled with the runner's pip.
        raw = bytearray(512)
        raw[:2] = b"MZ"
        struct.pack_into("<I", raw, 60, 64)
        raw[64:68] = b"PE\0\0"
        struct.pack_into("<HH", raw, 68, 0x8664, 1)
        struct.pack_into("<H", raw, 84, 240)
        struct.pack_into("<H", raw, 88, 0x20b)
        struct.pack_into("<I", raw, 88 + 60, 512)
        struct.pack_into("<I", raw, 88 + 108, 16)
        stub = bytes(raw)
    overlay = io.BytesIO()
    with zipfile.ZipFile(overlay, "w", compression=zipfile.ZIP_STORED) as archive:
        archive.writestr("__main__.py", body)
    return stub + ('#!"' + interpreter + '"\n').encode("utf-8") + overlay.getvalue()


class WindowsEntrypoints(Base):
    old = r"C:\builder space\packages\tool\venv"
    new = r"D:\final & 100% é\packages\tool\venv"

    def launcher(self, root=None):
        return windows_launcher((root or self.old) + r"\Scripts\python.exe")

    def test_rebase_preserves_pe_and_zip_bytes_and_is_idempotent(self):
        raw = self.launcher()
        rebased = S.rebase_windows_launcher(raw, self.old, self.new)
        self.assertEqual(raw[:512], rebased[:512])
        self.assertEqual(raw[raw.index(b"PK\x03\x04"):], rebased[rebased.index(b"PK\x03\x04"):])
        self.assertIn(('#!"' + self.new + '\\Scripts\\python.exe"\n').encode(), rebased)
        self.assertEqual(S.rebase_windows_launcher(rebased, None, self.new), rebased)

    def test_unrelated_native_binaries_are_unchanged(self):
        self.assertIsNone(S.rebase_windows_launcher(b"MZnative executable", self.old, self.new))

    def test_unknown_and_mismatched_source_roots_are_refused(self):
        for root in (None, r"C:\other\venv"):
            with self.subTest(root=root), self.assertRaisesRegex(ValueError, "not established"):
                S.rebase_windows_launcher(self.launcher(), root, self.new)

    def test_legacy_creation_command_establishes_only_the_exact_venv(self):
        command = r"C:\Python\python.exe -m venv " + self.old
        self.assertIsInstance(S.rebase_windows_launcher(self.launcher(), None, self.new, command), bytes)
        with self.assertRaisesRegex(ValueError, "not established"):
            S.rebase_windows_launcher(self.launcher(), None, self.new, command + "extra")

    def test_signed_images_are_refused_and_unsigned_checksums_are_refreshed(self):
        raw = bytearray(self.launcher())
        struct.pack_into("<I", raw, 88 + 112 + 32, 1)
        with self.assertRaisesRegex(ValueError, "signed launchers"):
            S.rebase_windows_launcher(bytes(raw), self.old, self.new)
        raw = bytearray(self.launcher())
        struct.pack_into("<I", raw, 88 + 64, 1)
        rebased = S.rebase_windows_launcher(bytes(raw), self.old, self.new)
        self.assertGreater(struct.unpack_from("<I", rebased, 88 + 64)[0], len(rebased))
        self.assertEqual(raw[:88 + 64], rebased[:88 + 64])
        self.assertEqual(raw[88 + 68:512], rebased[88 + 68:512])

    def test_custom_arguments_and_corrupt_overlays_are_refused(self):
        raw = self.launcher()
        custom = raw.replace(b'python.exe"\n', b'python.exe" -I\n')
        with self.assertRaisesRegex(ValueError, "arguments"):
            S.rebase_windows_launcher(custom, self.old, self.new)
        corrupt = raw.replace(b"print('fixture')", b"print('changed')")
        with self.assertRaisesRegex(ValueError, "overlay"):
            S.rebase_windows_launcher(corrupt, self.old, self.new)

    def test_manifest_rejects_unsafe_or_ambiguous_provenance(self):
        for roots in ([], {"../tool": self.old}, {"tool": "relative/venv"}, {"tool": self.old + "\n"}):
            seed = make_zip(self.tmp / "seed.zip", man=manifest(python_venv_roots=roots))
            self.assertRefused(self.install(seed), "python_venv_roots")

    def test_install_reports_incomplete_relocation_without_claiming_success(self):
        seed = make_zip(self.tmp / "seed.zip")
        with mock.patch.object(S, "repair_venvs", return_value=False):
            self.assertRefused(self.install(seed), "relocation is incomplete")
        self.assertTrue((self.data / "mason").is_dir())

    @unittest.skipUnless(WINDOWS, "actual distlib launcher requires native Windows")
    def test_native_launcher_runs_after_builder_venv_is_removed(self):
        # pip's vendored distlib provides its native launcher as a resource;
        # no network, pip invocation, or package installation occurs.
        from pip._vendor.distlib.scripts import ScriptMaker
        self.data = self.tmp / "final & 100% é" / S.data_dir_name()
        builder = self.tmp / "old builder" / "venv"
        subprocess.run([sys.executable, "-m", "venv", "--without-pip", str(builder)],
                       check=True, capture_output=True, timeout=30)
        maker = ScriptMaker(None, str(builder / "Scripts"))
        body = b"import json, sys\nprint(json.dumps(sys.argv[1:], ensure_ascii=False))\n"
        raw = windows_launcher(str(builder / "Scripts" / "python.exe"), maker._get_launcher("t"), body)
        (builder / "Scripts" / "probe.exe").write_bytes(raw)
        target = self.data / "mason" / "packages" / "tool" / "venv"
        target.parent.mkdir(parents=True)
        shutil.copytree(builder, target)
        shutil.rmtree(builder)
        with mock.patch.object(S, "WINDOWS", True):
            self.assertTrue(S.repair_venvs(self.data, {"tool": str(builder)}))
        # Compare checksum handling against Windows itself, independently of
        # the parser/relocator's arithmetic, before executing the image.
        import ctypes
        relocated = (target / "Scripts" / "probe.exe").read_bytes()
        checksum_offset = struct.unpack_from("<I", relocated, 60)[0] + 24 + 64
        if struct.unpack_from("<I", relocated, checksum_offset)[0]:
            image = ctypes.create_string_buffer(relocated)
            header, computed = ctypes.c_uint32(), ctypes.c_uint32()
            checksum = ctypes.WinDLL("imagehlp").CheckSumMappedFile
            checksum.argtypes = [ctypes.c_void_p, ctypes.c_uint32,
                                ctypes.POINTER(ctypes.c_uint32), ctypes.POINTER(ctypes.c_uint32)]
            checksum.restype = ctypes.c_void_p
            self.assertTrue(checksum(image, len(relocated), ctypes.byref(header), ctypes.byref(computed)))
            self.assertEqual(header.value, computed.value)
        literal = ["with spaces", "literal&argument", "%DO_NOT_EXPAND%", 'a"quoted"argument', "é漢字"]
        result = subprocess.run([str(target / "Scripts" / "probe.exe"), *literal],
                                check=True, capture_output=True, text=True, encoding="utf-8", timeout=15,
                                env={**os.environ, "PYTHONIOENCODING": "utf-8"})
        self.assertEqual(json.loads(result.stdout), literal)


@unittest.skipIf(WINDOWS, "POSIX console scripts")
class VenvRelocation(Base):
    def make_relocated_venv(self, destination=None, shell_wrapper=False):
        old = self.tmp / "builder" / "venv"
        old.parent.mkdir()
        result = S.subprocess.run(
            [sys.executable, "-m", "venv", "--without-pip", str(old)],
            capture_output=True, text=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        body = b"import sys\nprint('ENTRYPOINT_OK:' + sys.prefix)\n"
        if shell_wrapper:
            header = ("#!/bin/sh\n'''exec' " + shlex.quote(str(old / "bin" / "python"))
                      + ' "$0" "$@"\n\' \'\'\'\n').encode()
        else:
            header = ("#!" + str(old / "bin" / "python") + "\n").encode()
        (old / "bin" / "report").write_bytes(header + body)
        (old / "bin" / "report").chmod(0o751)
        destination = destination or self.data / "mason" / "packages" / "tool" / "venv"
        destination.parent.mkdir(parents=True, exist_ok=True)
        old.rename(destination)
        return destination, body

    def assert_launcher_works(self, venv):
        result = S.subprocess.run([str(venv / "bin" / "report")], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "ENTRYPOINT_OK:" + str(venv))

    def test_relocates_console_script_even_when_base_python_still_exists(self):
        venv, body = self.make_relocated_venv()
        with self.assertRaises(FileNotFoundError):
            self.assert_launcher_works(venv)
        S.repair_venvs(self.data)
        self.assert_launcher_works(venv)
        script = venv / "bin" / "report"
        self.assertTrue(script.read_bytes().endswith(body))
        self.assertEqual(stat.S_IMODE(script.stat().st_mode), 0o751)
        before = (script.read_bytes(), script.stat().st_ino)
        S.repair_venvs(self.data)
        self.assertEqual((script.read_bytes(), script.stat().st_ino), before)

    def test_failed_launcher_write_reports_incomplete_relocation_and_can_retry(self):
        venv, _ = self.make_relocated_venv()
        script = venv / "bin/report"
        before = script.read_bytes()
        with mock.patch.object(S, "replace_entrypoint", side_effect=PermissionError("busy")), \
                redirect_stderr(io.StringIO()):
            self.assertFalse(S.repair_venvs(self.data))
        self.assertEqual(script.read_bytes(), before)
        self.assertTrue(S.repair_venvs(self.data))
        self.assert_launcher_works(venv)

    def test_relocates_distlib_wrapper_to_long_path_with_spaces_and_quotes(self):
        destination = (self.data / "mason" / "packages" / ("long space's " + "x" * 130) / "venv")
        venv, body = self.make_relocated_venv(destination, shell_wrapper=True)
        S.repair_venvs(self.data)
        self.assert_launcher_works(venv)
        self.assertTrue((venv / "bin" / "report").read_bytes().endswith(body))

    def test_relocates_entrypoint_after_interpreter_upgrade(self):
        venv, _ = self.make_relocated_venv()
        cfg = venv / "pyvenv.cfg"
        text = cfg.read_text()
        text = "\n".join("home = /missing/build-python" if line.startswith("home =") else line
                         for line in text.splitlines()) + "\n"
        cfg.write_text(text)
        with redirect_stdout(io.StringIO()):
            S.repair_venvs(self.data)
        self.assert_launcher_works(venv)

    def test_preserves_latin1_source_encoding_across_repair_and_repeat(self):
        destination = self.data / "mason" / "packages" / "latin1 space" / "venv"
        venv, _ = self.make_relocated_venv(destination)
        script = venv / "bin" / "report"
        body = b"# -*- coding: latin-1 -*-\nprint('caf\xe9')\n"
        script.write_bytes(b"#!/old/venv/bin/python\n" + body)
        script.chmod(0o751)

        S.repair_venvs(self.data)
        result = S.subprocess.run([str(script)], capture_output=True,
                                  env=dict(os.environ, PYTHONIOENCODING="utf-8"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.decode("utf-8").strip(), "caf\u00e9")
        self.assertTrue(script.read_bytes().endswith(body))
        self.assertEqual(script.read_bytes().splitlines()[1], b"# coding: latin-1")
        self.assertEqual(stat.S_IMODE(script.stat().st_mode), 0o751)
        before = (script.read_bytes(), script.stat().st_ino)

        S.repair_venvs(self.data)
        self.assertEqual((script.read_bytes(), script.stat().st_ino), before)
        result = S.subprocess.run([str(script)], capture_output=True,
                                  env=dict(os.environ, PYTHONIOENCODING="utf-8"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.decode("utf-8").strip(), "caf\u00e9")

    def test_keeps_direct_shebang_for_docstrings_and_future_imports(self):
        # Test the direct-shebang branch without adding the full Mason layout
        # to macOS's already long temporary-directory prefix. Discovery and
        # unsafe long-path conversion are exercised by separate cases.
        venv, _ = self.make_relocated_venv(self.tmp / "v")
        header = os.fsencode("#!" + str(venv / "bin/python") + "\n")
        if len(header) > 127:
            self.skipTest("temporary path is too long for a direct Python shebang")
        script = venv / "bin" / "report"
        body = b'"""original module documentation"""\nfrom __future__ import annotations\nprint(__doc__)\n'
        script.write_bytes(b"#!/old/venv/bin/python\n" + body)
        script.chmod(0o751)
        S.repair_posix_entrypoints(venv)
        result = S.subprocess.run([str(script)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "original module documentation")
        self.assertEqual(script.read_bytes(), header + body)

    def test_leaves_an_already_correct_direct_launcher_and_flag_untouched(self):
        venv, body = self.make_relocated_venv()
        script = venv / "bin" / "report"
        script.write_bytes(os.fsencode("#!" + str(venv / "bin/python") + " -s\n") + body)
        before = (script.read_bytes(), script.stat().st_ino)
        S.repair_venvs(self.data)
        self.assertEqual((script.read_bytes(), script.stat().st_ino), before)
        self.assert_launcher_works(venv)

    def test_refuses_unsafe_wrapper_conversion_for_a_custom_docstring(self):
        destination = self.data / "mason" / "packages" / "custom space" / "venv"
        venv, _ = self.make_relocated_venv(destination)
        script = venv / "bin" / "report"
        body = b'"""custom docs"""\nfrom __future__ import annotations\nprint(__doc__)\n'
        script.write_bytes(b"#!/old/venv/bin/python\n" + body)
        before = (script.read_bytes(), script.stat().st_ino)
        errors = io.StringIO()
        with redirect_stderr(errors):
            S.repair_venvs(self.data)
        self.assertEqual((script.read_bytes(), script.stat().st_ino), before)
        self.assertIn("leaving custom Python launcher", errors.getvalue())
        self.assertIn("reinstall this package at its final path", errors.getvalue())

    def test_skips_linked_scripts_and_unrelated_interpreters(self):
        venv, _ = self.make_relocated_venv()
        outside = self.tmp / "outside.py"
        original = b"#!/old/venv/bin/python\nprint('must remain unchanged')\n"
        outside.write_bytes(original)
        (venv / "bin" / "linked-script").symlink_to(outside)
        unrelated = venv / "bin" / "system-script"
        unrelated.write_bytes(b"#!/usr/bin/python3\nprint('system script')\n")
        S.repair_venvs(self.data)
        self.assertTrue((venv / "bin" / "linked-script").is_symlink())
        self.assertEqual(outside.read_bytes(), original)
        self.assertEqual(unrelated.read_bytes(), b"#!/usr/bin/python3\nprint('system script')\n")



kit_spec = importlib.util.spec_from_file_location("offline_kit", ROOT / "scripts" / "offline-kit.py")
K = importlib.util.module_from_spec(kit_spec)
kit_spec.loader.exec_module(K)


class KitTests(unittest.TestCase):
    """Exercise the real transaction with tiny substitute managed files."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name) / "user profile"
        self.kit = Path(tmp.name) / "transfer"
        self.kit.mkdir()
        self.version = b"original"
        for name, effect in (("deploy", self.deploy), ("verify", None), ("validate", None)):
            patcher = mock.patch.object(K, name, side_effect=effect)
            setattr(self, name + "_mock", patcher.start())
            self.addCleanup(patcher.stop)
        self.manage("install")
        self.version = b"updated"
        self.user = self.root / K.DATA / "session.vim"
        self.user.write_bytes(b"keep")

    def manage(self, action):
        with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            K.manage(action, self.root, self.kit)

    def deploy(self, kit, root, archive):
        for name in ("app/version", "kit.py", K.LAUNCHER, K.PARTS[3],
                     K.DATA / "mason/tool", K.DATA / "site/lang", K.DATA / "lazy/plugin"):
            path = root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(self.version)
        K.write_json(root / "app/installed.json", dict(format=1, platform=K.platform_id(),
                                                      profile="core", runtime=False, commit="a" * 40))

    def assert_version(self, expected):
        self.assertEqual(self.user.read_bytes(), b"keep")
        for name in ("app/version", "kit.py", K.LAUNCHER, K.PARTS[3],
                     K.DATA / "mason/tool", K.DATA / "site/lang", K.DATA / "lazy/plugin"):
            self.assertEqual((self.root / name).read_bytes(), expected)

    def crash(self, action, point):
        # Run the actual transaction in a second process. os._exit bypasses
        # finally blocks just like a killed installer on Windows and POSIX.
        script = r"""
import os, runpy, sys
from pathlib import Path
source, root, kit, action, point = sys.argv[1:]
root = Path(root)
k = runpy.run_path(source)
mod = k["manage"].__globals__
rename = Path.rename
def stop(src, dst):
    result = rename(src, dst)
    if ((point == "backup" and src == root / "app") or
        (point == "restore" and dst == root / "app") or
        (point == "unwind" and src == root / "app" and dst.parent.name.startswith("failed-"))):
        os._exit(72)
    return result

def deploy(kit, root, archive):
    (root / "app").mkdir()
    (root / "app/installed.json").write_bytes(b"incomplete")
    (root / "kit.py").write_bytes(b"incomplete")
    (root / k["DATA"] / ".offline-seed-lock").mkdir(parents=True)
    (root / k["DATA"] / ".offline-seed-staging-test").mkdir()
    os._exit(72)

Path.rename = stop
mod.update(validate=lambda kit: None, deploy=deploy)
k["manage"](action, root, Path(kit))
"""
        result = subprocess.run([sys.executable, "-c", script, K.__file__, str(self.root),
                                 str(self.kit), action, point], capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 72, result.stderr)

    def test_hard_stop_during_backup_and_recovery(self):
        self.crash("update", "backup")
        for action in ("uninstall", "install", "update", "verify", "rollback"):
            with self.assertRaisesRegex(SystemExit, "recover"):
                self.manage(action)
        self.crash("recover", "restore")
        self.manage("recover")
        self.assert_version(b"original")
        with self.assertRaisesRegex(SystemExit, "No interrupted"):
            self.manage("recover")

    def test_recover_partial_seed_and_retry(self):
        self.crash("update", "deploy")
        self.crash("recover", "unwind")
        self.manage("recover")
        self.assert_version(b"original")
        self.assertFalse((self.root / K.DATA / ".offline-seed-lock").exists())
        self.manage("update")
        self.assert_version(b"updated")

    def test_recover_interrupted_first_install(self):
        self.manage("uninstall")
        self.crash("install", "deploy")
        self.manage("recover")
        self.assertFalse(self.root.exists())
        saved, = self.root.parent.glob("nvim-offline-failed-*")
        self.assertEqual((saved / "kit.py").read_bytes(), b"incomplete")
        self.manage("install")

    def test_recover_interrupted_rollback_keeps_both_versions(self):
        self.manage("update")
        self.crash("rollback", "restore")
        self.manage("recover")
        self.assert_version(b"updated")
        self.manage("rollback")
        self.assert_version(b"original")

    def test_recovery_refuses_collisions_and_missing_originals(self):
        self.crash("update", "backup")
        conflict = self.root / "app"
        conflict.mkdir()
        with self.assertRaisesRegex(SystemExit, "conflicting"):
            self.manage("recover")
        self.assertTrue(conflict.is_dir())
        conflict.rmdir()
        backup, = self.root.glob("backup-*")
        (backup / "app").rename(backup / "elsewhere")
        with self.assertRaisesRegex(SystemExit, "Missing"):
            self.manage("recover")
        (backup / "elsewhere").rename(backup / "app")
        self.manage("recover")
        self.assert_version(b"original")

    def test_live_installer_blocks_recovery_across_processes(self):
        script = ('import runpy,sys,pathlib; k=runpy.run_path(sys.argv[1]); '
                  'k["manage"]("recover", pathlib.Path(sys.argv[2]))')
        with K.exclusive(self.root):
            result = subprocess.run([sys.executable, "-c", script, K.__file__, str(self.root)],
                                    capture_output=True, text=True, timeout=15)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("operation may be running", result.stderr)
        self.assert_version(b"original")

    def test_no_recursive_install_or_update(self):
        for root, kit in ((self.root, self.root), (self.root, self.root / "inside"),
                          (self.kit / "app" / "nvim-offline", self.kit)):
            with self.assertRaisesRegex(SystemExit, "separate"):
                K.manage("update", root, kit)
        self.assert_version(b"original")

    def test_failed_journal_write_does_not_strand_an_empty_installation(self):
        self.manage("uninstall")
        with mock.patch.object(K.os, "fsync", side_effect=OSError("no space")), self.assertRaises(OSError):
            self.manage("install")
        self.assertFalse(self.root.exists())
        self.manage("install")

    def test_multiple_editors_block_changes_until_the_last_one_exits(self):
        # Substitute a stdin-driven process for Neovim. On Unix execve must
        # carry the read lock across the process image change.
        script = r"""
import pathlib, runpy, sys
k = runpy.run_path(sys.argv[1])
k['launch'].__globals__['executable'] = lambda *args: sys.executable
sys.exit(k['launch'](pathlib.Path(sys.argv[2]), ['-c', 'print("ready",flush=True);input()']))
"""
        readers = []
        try:
            for _ in range(2):
                p = subprocess.Popen([sys.executable, "-c", script, K.__file__, str(self.root)],
                                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
                readers.append(p)
                self.assertEqual(p.stdout.readline().strip(), "ready")
            for p in readers:
                for action in ("update", "rollback", "uninstall"):
                    with self.assertRaisesRegex(SystemExit, "Close the offline editors"):
                        self.manage(action)
                self.assert_version(b"original")
                p.communicate("\n", timeout=10)
                self.assertEqual(p.returncode, 0)
            self.manage("update")
            self.assert_version(b"updated")
        finally:
            for p in readers:
                if p.poll() is None:
                    p.communicate("\n", timeout=10)

    def test_same_filenames_do_not_make_an_unrelated_folder_managed(self):
        (self.root / "app/installed.json").write_text("{}")
        for action in ("uninstall", "update"):
            with self.assertRaisesRegex(SystemExit, "No managed installation"):
                self.manage(action)
        self.assert_version(b"original")

    def test_update_can_repair_a_missing_manager(self):
        (self.root / "kit.py").unlink()
        self.manage("update")
        self.assert_version(b"updated")

    def test_update_rollback_and_recoverable_uninstall(self):
        self.manage("update")
        self.assert_version(b"updated")
        self.manage("rollback")
        self.assert_version(b"original")
        self.manage("rollback")
        self.assert_version(b"updated")
        self.manage("uninstall")
        self.assertFalse(self.root.exists())
        saved, = self.root.parent.glob("nvim-offline-removed-*")
        self.assertEqual((saved / K.DATA / "session.vim").read_bytes(), b"keep")

    def test_validation_and_post_install_failure_restore_old_version(self):
        self.validate_mock.side_effect = SystemExit("corrupt transfer")
        with self.assertRaisesRegex(SystemExit, "corrupt transfer"):
            self.manage("update")
        self.assertFalse(list(self.root.glob("backup-*")))
        self.validate_mock.side_effect = None
        self.verify_mock.side_effect = SystemExit("missing tool")
        with self.assertRaisesRegex(SystemExit, "missing tool"):
            self.manage("update")
        self.assert_version(b"original")
        self.assertFalse(any(K.installed(p) for p in self.root.glob("backup-*")))

    def test_partial_move_failure_and_failed_rollback(self):
        rename = Path.rename
        def fail_at_site(src, dest):
            if src == self.root / K.DATA / "site":
                raise PermissionError("busy")
            return rename(src, dest)
        with mock.patch.object(Path, "rename", fail_at_site), self.assertRaises(PermissionError):
            self.manage("update")
        self.assert_version(b"original")
        self.manage("update")
        self.verify_mock.side_effect = RuntimeError("bad backup")
        with self.assertRaises(RuntimeError):
            self.manage("rollback")
        self.assert_version(b"updated")
        self.verify_mock.side_effect = None
        self.manage("rollback")
        self.assert_version(b"original")

    def test_install_is_exclusive_and_retryable(self):
        with self.assertRaisesRegex(SystemExit, "already exists"):
            self.manage("install")
        with K.exclusive(self.root), self.assertRaisesRegex(SystemExit, "operation"):
            self.manage("uninstall")
        self.assert_version(b"original")
        self.manage("uninstall")
        self.deploy_mock.side_effect = OSError("disk full")
        with self.assertRaises(OSError):
            self.manage("install")
        self.assertFalse(self.root.exists())
        self.deploy_mock.side_effect = self.deploy
        self.manage("install")
        self.assertTrue(K.installed(self.root))

    @unittest.skipIf(WINDOWS, "symlinks require a privilege on Windows")
    def test_symlinked_data_is_refused(self):
        data = self.root / "data"
        data.rename(self.kit / "elsewhere")
        data.symlink_to(self.kit / "elsewhere", target_is_directory=True)
        with self.assertRaisesRegex(SystemExit, "linked"):
            self.manage("update")
        self.assert_version(b"original")


class KitPreflightTests(unittest.TestCase):
    def test_verify_launchers_and_runtime_code_before_execution(self):
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(K, "editor") as editor:
            root = Path(tmp)
            files = [K.CONFIG / "init.lua", K.CONFIG / "scripts/offline-kit.py",
                     K.DATA / "lazy/plug/lua/plug.lua", K.DATA / "site/parser/test.so",
                     K.NVIM, Path("kit.py")]
            for name in files:
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(b"shipped")
            launcher = root / K.LAUNCHER
            launcher.write_bytes(K.launcher_bytes())
            launcher.chmod(0o755)
            index = root / "app/program-files.json"
            K.write_json(index, K.program_files(root))
            meta = {"program_files_sha256": K.digest(index)}
            K.write_json(root / "app/installed.json", meta)
            (root / K.CONFIG / "local.lua").write_bytes(b"personal")
            K.check_programs(root, meta)
            for name in files:
                with self.subTest(name=name):
                    path = root / name
                    path.write_bytes(b"changed")
                    with self.assertRaisesRegex(SystemExit, "Missing or damaged"):
                        K.verify(root)
                    path.write_bytes(b"shipped")
            index.write_bytes(b"{}")
            with self.assertRaisesRegex(SystemExit, "index"):
                K.verify(root)
            launcher.unlink()
            with self.assertRaisesRegex(SystemExit, "launcher"):
                K.verify(root)
            editor.assert_not_called()

    def test_custom_parent_avoids_runtime_expansion(self):
        for path in ("$user", "with#number", "with%filename"):
            with self.assertRaisesRegex(SystemExit, "--parent"):
                K.manage("install", ROOT / path / "nvim-offline")
        with tempfile.TemporaryDirectory(prefix="kit parent ") as folder:
            args = ["kit.py", "verify", "--parent", folder]
            with mock.patch.object(sys, "argv", args), mock.patch.object(K, "manage") as manage:
                K.main()
            manage.assert_called_once_with("verify", Path(folder).resolve() / "nvim-offline")

    def test_runtime_path_syntax_is_rejected_before_writes(self):
        names = ["team,tools", "path [x]", "path {x}", "${USER}", "a$-b"]
        if not WINDOWS:
            names.extend(["path?", "kit*", "pipe|test", r"kit\tools"])
        with tempfile.TemporaryDirectory() as directory:
            for name in names:
                with self.subTest(name=name):
                    parent = Path(directory) / name
                    parent.mkdir()
                    profile = parent / "nvim-offline"
                    with self.assertRaisesRegex(SystemExit, "--out-dir"):
                        K.check_location(parent, "--out-dir")
                    with self.assertRaisesRegex(SystemExit, "--parent"):
                        K.manage("install", profile)
                    self.assertEqual(list(parent.iterdir()), [])
                    profile.mkdir()
                    sentinel = profile / "keep"
                    sentinel.write_bytes(b"previous")
                    with self.assertRaisesRegex(SystemExit, "--parent"):
                        K.manage("update", profile)
                    with self.assertRaisesRegex(SystemExit, "--parent"):
                        K.manage("verify", profile)
                    self.assertEqual(list(profile.iterdir()), [sentinel])
                    self.assertEqual(sentinel.read_bytes(), b"previous")
        K.check_location(ROOT / "Tools 東京" / "test$" / "user's files (C++)", "--parent")

    def test_reusable_folder_corruption_and_extra_files(self):
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(K, "editor") as editor:
            kit = Path(tmp)
            (kit / "dependencies").mkdir()
            archive = kit / "dependencies/test.zip"
            archive.write_bytes(b"data")
            K.write_json(kit / "manifest.json", dict(format=1, platform=K.platform_id(),
                                                     profile="core", runtime=False, python=None))
            checks = "".join(f"{sha}  {name}\n" for name, sha in sorted(K.inventory(kit).items()))
            (kit / "SHA256SUMS").write_text(checks, encoding="utf-8")
            self.assertEqual(K.validate(kit), archive)
            (kit / ".DS_Store").touch()
            self.assertEqual(K.validate(kit), archive)
            extra = kit / "extra.lua"
            extra.touch()
            with self.assertRaisesRegex(SystemExit, "changed"):
                K.validate(kit)
            extra.unlink()
            archive.write_bytes(b"oops")
            with self.assertRaisesRegex(SystemExit, "changed"):
                K.validate(kit)
            self.assertEqual(editor.call_count, 2)

    def test_platform_and_python_mismatch_stop_before_running_code(self):
        with mock.patch.object(K, "editor") as editor:
            with self.assertRaisesRegex(SystemExit, "Build one for"):
                K.compatible(ROOT, dict(format=1, platform="wrong"))
            with self.assertRaisesRegex(SystemExit, "Python"):
                K.compatible(ROOT, dict(format=1, platform=K.platform_id(), python=[1, 0]))
            editor.assert_not_called()

    @unittest.skipIf(WINDOWS, "POSIX checkout policy")
    def test_posix_builder_preserves_existing_git_options_and_requests_lf(self):
        with mock.patch.dict(os.environ, dict(GIT_CONFIG_COUNT="1", GIT_CONFIG_KEY_0="core.autocrlf",
                                              GIT_CONFIG_VALUE_0="true")):
            env = K.environment(ROOT, offline=False)
            self.assertEqual(env["GIT_CONFIG_COUNT"], "2")
            self.assertEqual(env["GIT_CONFIG_VALUE_0"], "true")
            self.assertEqual(env["GIT_CONFIG_KEY_1"], "core.autocrlf")
            self.assertEqual(env["GIT_CONFIG_VALUE_1"], "false")
            self.assertEqual(K.environment(ROOT)["GIT_CONFIG_COUNT"], "1")

    def test_environment_is_process_local(self):
        with mock.patch.dict(os.environ, dict(VIMINIT="unsafe", NVIM="parent", NVIM_APPNAME="custom",
                                              NVIM_RPLUGIN_MANIFEST="personal.vim",
                                              XDG_CONFIG_HOME="regular", NVIM_OFFLINE="1",
                                              SCOPER_STATE_DIR="state", SCOPER_EXECUTABLE="tool",
                                              XDG_CONFIG_DIRS="outside", XDG_DATA_DIRS="other")):
            env = K.environment(ROOT)
            self.assertEqual(env["NVIM_APPNAME"], "nvim")
            self.assertEqual(env["XDG_CONFIG_HOME"], str(ROOT / "app/config"))
            self.assertNotIn("VIMINIT", env)
            self.assertNotIn("NVIM", env)
            self.assertEqual(env["NVIM_OFFLINE"], "1")
            builder = K.environment(ROOT, offline=False)
            self.assertNotIn("NVIM_OFFLINE", builder)
            for key in ("SCOPER_STATE_DIR", "SCOPER_EXECUTABLE"):
                self.assertNotIn(key, builder)
                self.assertEqual(env[key], os.environ[key])
            for child in (builder, env):
                self.assertNotIn("NVIM_RPLUGIN_MANIFEST", child)
                for key in ("XDG_CONFIG_DIRS", "XDG_DATA_DIRS"):
                    self.assertEqual(Path(child[key]).parent, ROOT)
            self.assertEqual(os.environ["NVIM_RPLUGIN_MANIFEST"], "personal.vim")
            self.assertEqual(os.environ["XDG_CONFIG_HOME"], "regular")


if __name__ == "__main__":
    unittest.main()
