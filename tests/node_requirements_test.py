"""Offline contract tests for the Node evidence audit. No editor or registry required."""

import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.parse import unquote
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("node_audit", ROOT / "scripts/audit-node-requirements.py")
audit = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(audit)


def registry(data):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as archive:
        archive.writestr("registry.json", json.dumps(data))
    return buf.getvalue()


def spec(name, source, **kwargs):
    return dict(name=name, source=dict(id=source, **kwargs))


class NodeRequirements(unittest.TestCase):
    def setUp(self):
        # Build a matching registry from the shipped evidence. Changes to the
        # release table should not require maintaining a second release table.
        defaults, evidence = audit.inventory(ROOT)
        self.specs = {name: spec(name, f"pkg:github/example/{name}@1") for name in defaults}
        self.engines = {}
        for name, (source, floor) in evidence.items():
            self.specs[name] = spec(name, source)
            if source.startswith("pkg:npm/"):
                self.engines[audit.release(source[8:])] = ">=" + floor if floor else None
            else:
                self.specs[name]["bin"] = {"tool": "node:extension/adapter.js"}
        self.urls = []
        opener = patch.object(audit, "urlopen", self.open)
        opener.start()
        self.addCleanup(opener.stop)

    def open(self, url, timeout):
        self.assertEqual(timeout, 10)
        self.urls.append(url)
        if url == audit.REGISTRY:
            return io.BytesIO(registry(list(self.specs.values())))
        self.assertTrue(url.startswith(audit.NPM))
        name, version = url[len(audit.NPM):].split("/")
        name = unquote(name)
        engine = self.engines[name, version]
        data = dict(name=name, version=version)
        if engine is not None:
            data["engines"] = {"node": engine}
        return io.BytesIO(json.dumps(data).encode())

    def command(self, *args, status=0, root=ROOT):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(audit.main([*args, "--json"], root), status)
        return json.loads(out.getvalue())

    def one(self, name="prettierd"):
        row, = self.command("check", "--package", name)["findings"]
        return row

    def test_current_releases_scope_shared_manifests_and_order(self):
        with patch.dict(os.environ, {}, clear=True):
            report = self.command("check", "--check-docs")
        rows = report["findings"]
        names = [r["package"] for r in rows]
        self.assertEqual(names, sorted(names))
        self.assertEqual(len(rows), 9)
        self.assertEqual(report["defaults"], 22)
        self.assertEqual(sum(r["status"] == "VERIFIED" for r in rows), 5)
        self.assertEqual(sum(r["status"] == "UNDECLARED" for r in rows), 3)
        self.assertEqual(rows[0]["status"], "RUNTIME ONLY")
        self.assertTrue(any("%40fsouza%2Fprettierd/" in url for url in self.urls))
        self.assertEqual(len(set(self.urls)), len(self.urls))
        self.assertEqual(len(self.urls), 7)
        self.specs = dict(reversed(list(self.specs.items())))
        self.assertEqual(report, self.command("check"))
        self.assertEqual([], self.command("check", "--actionable")["findings"])

    def test_release_changes_never_extend_evidence(self):
        for version in ("0.1.0", "3.2.1", "4.0.0-beta.1"):
            for engine in (">=22", ">=26", ">=10", None, "^20 || ^22"):
                self.specs["prettierd"] = spec("prettierd", f"pkg:npm/%40fsouza/prettierd@{version}")
                self.engines["@fsouza/prettierd", version] = engine
                row = self.one()
                self.assertEqual(row["status"], "REVIEW REQUIRED")
                self.assertEqual(row["engine"], engine)
                self.assertNotEqual(row["reviewed"], row["selected"])

    def test_exact_declaration_changes(self):
        key = audit.release(self.specs["prettierd"]["source"]["id"][8:])
        for engine, status in ((">= 22", "VERIFIED"), (">=23", "REQUIREMENT CHANGED"),
                               (None, "REQUIREMENT CHANGED"), ("^22 || >=24", "UNSUPPORTED EXPRESSION")):
            self.engines[key] = engine
            self.assertEqual(self.one()["status"], status)
        key = audit.release(self.specs["html-lsp"]["source"]["id"][8:])
        self.engines[key] = ">=20"
        self.assertEqual(self.one("html-lsp")["status"], "REQUIREMENT CHANGED")

    def test_new_consumers_and_distribution_rename(self):
        self.specs["stylua"] = spec("stylua", "pkg:npm/new@1.0.0")
        self.engines["new", "1.0.0"] = None
        self.assertEqual(self.one("stylua")["status"], "NEW CONSUMER")
        self.specs["clangd"]["bin"] = {"tool": "node:tool.js"}
        self.assertEqual(self.one("clangd")["status"], "NEW CONSUMER")
        self.specs["pyright"] = spec("pyright", "pkg:npm/new@1.0.0")
        self.assertEqual(self.one("pyright")["status"], "REVIEW REQUIRED")
        self.specs["bash-debug-adapter"]["source"]["id"] += "-new"
        self.assertEqual(self.one("bash-debug-adapter")["status"], "REVIEW REQUIRED")
        del self.specs["pyright"]
        self.assertEqual(self.one("pyright")["status"], "REVIEW REQUIRED")

    def test_registry_alias_changes(self):
        self.specs["different"] = spec("different", "pkg:npm/another@1.0.0")
        self.specs["different"]["neovim"] = {"lspconfig": "pyright"}
        row = self.one("pyright")
        self.assertEqual(row["status"], "REVIEW REQUIRED")
        self.assertIn("different", row["reason"])

    def test_extra_packages_and_ranges(self):
        name = "typescript-language-server"
        self.specs[name]["source"]["extra_packages"] = ["ts@1.2.3", "@scope/lib@1.2.3", "more@^2"]
        self.engines["ts", "1.2.3"] = ">=14.17"
        self.engines["@scope/lib", "1.2.3"] = ">=30"
        rows = self.command("check", "--package", name)["findings"]
        self.assertEqual([r["status"] for r in rows],
                         ["VERIFIED", "REVIEW REQUIRED", "REVIEW REQUIRED", "ADDITIONAL"])
        self.assertEqual(len(self.urls), 4)

    def test_failure_is_advisory_and_rate_limits_stop_requests(self):
        for failure in (TimeoutError(), *(HTTPError("", code, "", {}, None) for code in (404, 429, 503))):
            with patch.object(audit, "urlopen", side_effect=[self.open(audit.REGISTRY, 10)] + [failure] * 8) as get:
                rows = self.command("check", "--actionable")["findings"]
                self.assertEqual(len(rows), 8)
                self.assertEqual({r["status"] for r in rows}, {"UNAVAILABLE"})
                self.assertEqual(get.call_count, 2 if getattr(failure, "code", 0) == 429 else 7)

    def test_invalid_remote_documents(self):
        for data in (b"bad zip", registry({}), registry([None]), registry([{"name": "a"}] * 2)):
            with patch.object(audit, "urlopen", return_value=io.BytesIO(data)):
                self.assertEqual(self.one()["status"], "UNAVAILABLE")
        for data in (b"{", b"[]", b'{"name":"other"}', b'{"name":1,"name":2}'):
            with patch.object(audit, "urlopen", side_effect=[self.open(audit.REGISTRY, 10), io.BytesIO(data)]):
                self.assertEqual(self.one()["status"], "UNAVAILABLE")
        self.specs["prettierd"]["source"] = {}
        self.assertEqual(self.one()["status"], "UNAVAILABLE")

    def test_report_and_invalid_arguments(self):
        self.specs["pyright"]["source"]["extra_packages"] = {"unsupported": "form"}
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "summary.json"
            with contextlib.redirect_stdout(io.StringIO()) as out:
                self.assertEqual(audit.main(["check", "--json-out", str(path)]), 0)
            self.assertIn("1 actionable", out.getvalue())
            self.assertIn("UNAVAILABLE  pyright", out.getvalue())
            self.assertEqual(json.loads(path.read_text()), self.command("check"))
        with self.assertRaises(SystemExit) as error, contextlib.redirect_stderr(io.StringIO()):
            audit.main(["offline", "--package", "not-in-defaults"])
        self.assertEqual(error.exception.code, 2)

    def test_budget(self):
        client = audit.Metadata()
        for _ in range(32):
            client.get(audit.REGISTRY)
        with self.assertRaises(audit.Unavailable):
            client.get(audit.REGISTRY)
        self.assertEqual(len(self.urls), 32)

    def test_offline_evidence_and_read_only_commands(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for name in ("lua/config/tooling.lua", "lua/config/tool_intent.lua", "lua/plugins/mason.lua",
                         "docs/configuration/tooling-configuration.md", "lazy-lock.json"):
                (root / name).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(ROOT / name, root / name)
            def snapshot():
                return {p: p.read_bytes() for p in root.rglob("*") if p.is_file()}
            before = snapshot()
            with patch.object(audit, "urlopen", side_effect=AssertionError("network access")):
                self.assertEqual(self.command("offline", "--check-docs", root=root)["requests"], 0)
            self.command("check", root=root)
            self.assertEqual(before, snapshot())
            mason = root / "lua/plugins/mason.lua"
            mason.write_text(mason.read_text().replace('"prettierd",', ""))
            row, = self.command("offline", "--actionable", root=root)["findings"]
            self.assertEqual(row["status"], "OBSOLETE")
            tooling = root / "lua/config/tooling.lua"
            text = tooling.read_text()
            row = next(s for s in text.splitlines() if s.startswith("review_npm("))
            for bad in (row + "\n" + row, row.replace("20.0.0", "^20"), row.replace("5.8.1", "latest"),
                        row.replace('", "bash-language-server")', '", "prettierd")'), "arbitrary()"):
                tooling.write_text(text.replace(row, bad))
                self.assertEqual(self.command("offline", root=root, status=1)["findings"][0]["status"],
                                 "INTEGRITY ERROR")
            tooling.write_text(text)
            docs = root / "docs/configuration/tooling-configuration.md"
            docs.write_text(docs.read_text().replace("prettierd@", "old@"))
            self.command("offline", "--check-docs", root=root, status=1)
