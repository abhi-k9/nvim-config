#!/usr/bin/env python3
"""Review the shipped Mason defaults. Never load the editor or install a package."""

import argparse
from http.client import HTTPException
import io
import json
from pathlib import Path
import re
import sys
from urllib.error import HTTPError
from urllib.parse import quote, unquote
from urllib.request import urlopen
import zipfile
import zlib

ROOT = Path(__file__).resolve().parents[1]
REGISTRY = "https://github.com/mason-org/mason-registry/releases/latest/download/registry.json.zip"
NPM = "https://registry.npmjs.org/"
NAME = r"[a-zA-Z0-9_][a-zA-Z0-9_.-]*"
VERSION = r"(?:0|[1-9][0-9]*)"
TRIPLE = rf"{VERSION}\.{VERSION}\.{VERSION}"
LIMIT = 4 * 1024 * 1024


def unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate key {key}")
        result[key] = value
    return result


def literals(path, start, end):
    # Only accept the named, one-literal-per-line sections. A change to
    # their shape must fail offline rather than silently shrink coverage.
    lines = [s.strip() for s in path.read_text(encoding="utf-8").splitlines()]
    if lines.count(start) != 1:
        raise ValueError(f"expected one {start} in {path.name}")
    for line in lines[lines.index(start) + 1:]:
        if line == end:
            return
        if line and not line.startswith("--"):
            yield line.split(" --", 1)[0].strip()
    raise ValueError(f"unterminated {start}")


def identifier(name):
    if not isinstance(name, str) or not re.fullmatch(NAME, name):
        raise ValueError(f"invalid package name {name!r}")
    return name


def literal(line):
    if not line.endswith(","):
        raise ValueError(f"expected a literal with trailing comma: {line}")
    return json.loads(line[:-1])


def release(spec):
    # Mason uses a percent-encoded scope in the PURL and plain npm syntax
    # for extra_packages. Neither tags nor ranges identify an exact manifest.
    if len(spec) > 256:
        raise ValueError("oversized npm release")
    name, _, version = unquote(spec).rpartition("@")
    if (not re.fullmatch(rf"(?:@{NAME}/)?{NAME}", name)
            or not re.fullmatch(rf"{TRIPLE}(?:-[0-9A-Za-z.-]+)?", version)):
        raise ValueError("expected an exact npm release")
    return name, version


def inventory(root):
    config = root / "lua/config"
    mason = root / "lua/plugins/mason.lua"
    aliases = unique((identifier(k), identifier(literal(v))) for k, v in (
        line.split(" = ") for line in literals(config / "tool_intent.lua", "M.server_packages = {", "}")
    ))
    defaults = {}
    for kind in ("servers", "packages"):
        start = f'ensure_installed = require("config.tool_intent").option("{kind}", {{'
        for line in literals(mason, start, "}),"):
            name = identifier(literal(line))
            package = aliases[name] if kind == "servers" else name
            if package in defaults:
                raise ValueError(f"duplicate selection {package}")
            defaults[package] = name if kind == "servers" else None

    evidence = []
    seen = set()
    tooling = config / "tooling.lua"
    for line in literals(tooling, "-- audit: npm", "-- audit: end"):
        if not line.startswith("review_npm(") or not line.endswith(")"):
            raise ValueError(f"invalid npm evidence: {line}")
        source, floor, *packages = json.loads("[" + line.removeprefix("review_npm(")[:-1] + "]")
        if not packages or not isinstance(source, str) or not source.startswith("pkg:npm/"):
            raise ValueError("missing npm source or consumer")
        dist, version = release(source[8:])
        if source != f"pkg:npm/{dist.replace('@', '%40')}@{version}" or dist in seen:
            raise ValueError(f"duplicate or noncanonical distribution {source}")
        seen.add(dist)
        if floor is not False and (not isinstance(floor, str) or not re.fullmatch(TRIPLE, floor)):
            raise ValueError(f"invalid minimum for {source}")
        for name in packages:
            evidence.append((identifier(name), (source, floor or None)))
    for line in literals(tooling, "local node_runtime = {", "}"):
        key, value = line.split(" = ")
        name, = json.loads(key)
        source = literal(value)
        if not isinstance(source, str) or not re.fullmatch(r"pkg:github/[\w.-]+/[\w.-]+@[\w.-]+", source):
            raise ValueError("invalid runtime-only source")
        evidence.append((identifier(name), (source, None)))
    if tooling.read_text(encoding="utf-8").count("review_npm(") != len(seen) + 1:
        raise ValueError("keep all review_npm rows together in the audit section")
    if not defaults or not seen:
        raise ValueError("empty inventory")
    return defaults, unique(evidence)


def check_docs(root, evidence):
    path = root / "docs/configuration/tooling-configuration.md"
    text = path.read_text(encoding="utf-8")
    header = "| Mason package | npm release | Node.js minimum |"
    expected = set()
    for package, (source, floor) in evidence.items():
        if floor:
            expected.add(f"| `{package}` | `{unquote(source[8:])}` | {floor.removesuffix('.0.0')} |")
        elif source.startswith("pkg:npm/") and f"`{unquote(source[8:])}`" not in text:
            raise ValueError(f"missing undeclared release for {package} in {path.name}")
    rows = text.partition(header)[2].strip().split("\n\n")[0].splitlines()[1:]
    if len(rows) != len(expected) or set(rows) != expected:
        raise ValueError(f"synchronize the Node release table in {path.name}")


class Unavailable(Exception):
    """Remote evidence is inconclusive. This is never a local integrity error."""


def read_json(data):
    try:
        return json.loads(data, object_pairs_hook=unique)
    except (ValueError, RecursionError):
        raise Unavailable("invalid JSON") from None


class Metadata:
    def __init__(self):
        self.requests = 0
        self.limited = False
        self.cache = {}

    def get(self, url):
        if self.limited or self.requests >= 32:
            raise Unavailable("request budget or rate limit reached")
        self.requests += 1
        try:
            with urlopen(url, timeout=10) as response:
                data = response.read(LIMIT + 1)
        except HTTPError as exc:
            self.limited = exc.code == 429
            raise Unavailable(f"HTTP {exc.code}") from None
        except (OSError, HTTPException):
            raise Unavailable("network error or timeout") from None
        if len(data) > LIMIT:
            raise Unavailable("oversized response")
        return data

    def registry(self):
        try:
            with zipfile.ZipFile(io.BytesIO(self.get(REGISTRY))) as archive:
                with archive.open("registry.json") as stream:
                    raw = stream.read(LIMIT + 1)
        except (KeyError, RuntimeError, zipfile.BadZipFile, OSError, zlib.error, EOFError, ValueError):
            raise Unavailable("invalid registry archive") from None
        if len(raw) > LIMIT:
            raise Unavailable("oversized registry")
        specs = read_json(raw)
        if not isinstance(specs, list) or not specs:
            raise Unavailable("invalid registry")
        try:
            return unique((identifier(spec["name"]), spec) for spec in specs)
        except (ValueError, TypeError, KeyError):
            raise Unavailable("invalid registry entries") from None

    def engine(self, name, version):
        key = name, version
        if key not in self.cache:
            try:
                data = read_json(self.get(f"{NPM}{quote(name, safe='')}/{version}"))
                if not isinstance(data, dict) or (data.get("name"), data.get("version")) != key:
                    raise Unavailable("npm name or version mismatch")
                engines = data.get("engines", {})
                if not isinstance(engines, dict):
                    raise Unavailable("invalid engines")
                engine = engines.get("node")
                if engine is not None and (not isinstance(engine, str) or len(engine) > 200):
                    raise Unavailable("invalid engines.node")
                self.cache[key] = engine
            except Unavailable as exc:
                self.cache[key] = exc
        result = self.cache[key]
        if isinstance(result, Unavailable):
            raise result
        return result


def compare(client, source, previous, minimum, extra=False):
    try:
        dist, version = release(source[8:])
    except ValueError:
        return "REVIEW REQUIRED", None, "Resolve the selected npm version manually"
    engine = client.engine(dist, version)
    # Release drift takes precedence even if the new minimum is identical.
    # Only a human can confirm the new package actually works at its floor.
    if not extra and not previous:
        return "NEW CONSUMER", engine, "Classify this npm installation and verify its runtime"
    if not extra and source != previous:
        return "REVIEW REQUIRED", engine, "Source changed. Verify the exact release before replacing evidence"
    if engine is None:
        if minimum and not extra:
            return "REQUIREMENT CHANGED", None, "Declaration removed. Recheck the published manifest"
        return "UNDECLARED", None, "No engines.node. Leave compatibility unknown"
    match = re.fullmatch(rf">=\s*({VERSION}(?:\.{VERSION}){{0,2}})", engine)
    if not match:
        return "UNSUPPORTED EXPRESSION", engine, "Interpret the range manually"
    parts = match[1].split(".")
    floor = ".".join(parts + ["0"] * (3 - len(parts)))
    if extra:
        if not minimum or tuple(map(int, floor.split("."))) > tuple(map(int, minimum.split("."))):
            return "REVIEW REQUIRED", engine, "Check this additional dependency against the primary minimum"
        return "ADDITIONAL", engine, "Bundled dependency within the primary minimum. Project versions vary"
    if minimum != floor:
        return "REQUIREMENT CHANGED", engine, "Check the new minimum and exercise the boundary"
    return "VERIFIED", engine, "Reviewed source and minimum match"


def audit(defaults, evidence, client, package=None):
    rows = []
    registry = {}
    if client:
        try:
            registry = client.registry()
        except Unavailable as exc:
            return [dict(package=package or "Mason registry", status="UNAVAILABLE",
                         reason=f"{exc}. Retry later")]
    # Mirror the bridge's registry override without reading a user's
    # registry or invoking the installer. Keep the shipped name visible.
    live_aliases = {info["lspconfig"]: name for name, spec in registry.items()
                    if isinstance(info := spec.get("neovim"), dict)
                    and isinstance(info.get("lspconfig"), str)}
    for name in sorted(set(defaults) | set(evidence)):
        if package and name != package:
            continue
        previous, minimum = evidence.get(name, (None, None))
        source = None

        def add(status, reason, engine=None, extra=None):
            rows.append(dict(package=name, status=status, reviewed=previous, minimum=minimum,
                             selected=source, extra=extra, engine=engine, reason=reason))

        if name not in defaults:
            add("OBSOLETE", "Outside the defaults. Review removal or a deliberate custom profile")
            continue
        if not client:
            if previous:
                add("LOCAL", "Reviewed entry. No remote comparison")
            continue
        server = defaults[name]
        if server in live_aliases and live_aliases[server] != name:
            add("REVIEW REQUIRED", f"Check {server} mapping to {live_aliases[server]}")
            continue
        if name not in registry:
            add("REVIEW REQUIRED", "Package absent from registry. Check for a rename")
            continue
        spec = registry[name]
        try:
            source = spec["source"]["id"]
            if not isinstance(source, str) or not source.startswith("pkg:") or len(source) > 300:
                source = None
                raise ValueError
            if server and spec.get("neovim", {}).get("lspconfig", server) != server:
                add("REVIEW REQUIRED", "Check the server alias against Mason")
            if not source.startswith("pkg:npm/"):
                if previous:
                    if previous == source and any(cmd.startswith("node:") for cmd in spec.get("bin", {}).values()):
                        add("RUNTIME ONLY", "Reviewed non-npm source. Test the adapter independently")
                    else:
                        add("REVIEW REQUIRED", "Distribution or launcher changed. Recheck runtime and installer")
                elif any(cmd.startswith(("node:", "npm:")) for cmd in spec.get("bin", {}).values()):
                    add("NEW CONSUMER", "Classify the Node executable in this distribution")
                continue
            extras = spec["source"].get("extra_packages", [])
            if not isinstance(extras, list) or len(extras) > 16 or not all(
                    isinstance(s, str) and len(s) <= 256 for s in extras):
                add("UNAVAILABLE", "Inspect unsupported extra_packages metadata")
                extras = []
            for extra in [None, *sorted(extras)]:
                try:
                    status, engine, reason = compare(client, source if extra is None else "pkg:npm/" + extra,
                                                     previous, minimum, extra is not None)
                    add(status, reason, engine, extra)
                except Unavailable as exc:
                    add("UNAVAILABLE", f"{exc}. Retry or inspect this release manually", extra=extra)
        except (AttributeError, KeyError, TypeError, ValueError):
            add("UNAVAILABLE", "Unexpected Mason metadata. Inspect the registry entry")
    return rows


def main(argv=None, root=ROOT):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("offline", "check"))
    parser.add_argument("--package")
    parser.add_argument("--check-docs", action="store_true")
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--json-out", type=Path, help="also create a new JSON report file")
    parser.add_argument("--actionable", action="store_true")
    args = parser.parse_args(argv)
    client = Metadata() if args.mode == "check" else None
    count = 0
    try:
        defaults, evidence = inventory(root)
        count = len(defaults)
        if args.check_docs:
            check_docs(root, evidence)
        if args.package and args.package not in defaults.keys() | evidence.keys():
            parser.error("unknown Mason package")
        rows = audit(defaults, evidence, client, args.package)
    except (OSError, KeyError, TypeError, ValueError) as exc:
        rows = [dict(package="inventory", status="INTEGRITY ERROR", reason=str(exc))]
    expected = {"LOCAL", "VERIFIED", "RUNTIME ONLY", "UNDECLARED", "ADDITIONAL"}
    actionable = [r for r in rows if r["status"] not in expected]
    if args.actionable:
        rows = actionable
    requests = client.requests if client else 0
    report = json.dumps(dict(defaults=count, requests=requests, actionable=len(actionable), findings=rows),
                        indent=2, sort_keys=True)
    if args.json_out:
        with args.json_out.open("x", encoding="utf-8") as output:
            print(report, file=output)
    if args.json:
        print(report)
    else:
        print(f"{count} Mason defaults, {requests} metadata requests, {len(actionable)} actionable")
        for row in rows:
            print(f'{row["status"]}  {row["package"]}')
            for key in ("reviewed", "selected", "extra", "minimum", "engine"):
                if key == "selected" and row.get(key) == row.get("reviewed"):
                    continue
                if row.get(key) is not None:
                    print(f"  {key}={json.dumps(row[key])}")
            print(f'  {row["reason"]}')
    return int(any(r["status"] == "INTEGRITY ERROR" for r in rows))


if __name__ == "__main__":
    sys.exit(main())
