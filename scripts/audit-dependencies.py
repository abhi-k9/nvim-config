#!/usr/bin/env python3
"""Read-only inventory of shipped Lazy specs, lock integrity and GitHub drift."""

import argparse
import hashlib
import json
from http.client import HTTPException
import os
from pathlib import Path
import re
from urllib.error import HTTPError
from urllib.parse import quote, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

ROOT = Path(__file__).resolve().parents[1]
OWNER = "abhi-k9"
RESPONSE_LIMIT = 4_000_000
EXCEPTIONS = {
    "diffview-plus.nvim": "deliberately upstream, review branches only",
}
SLUG = r"[\w.-]+/[\w.-]+"
SOURCE_LINK = re.compile(rf'https://github\.com/({SLUG})/(?:blob|tree)/([\w.-]+)', re.I)
# Read literal specs and adjacent identity fields without executing plugin
# options or the network bootstrap. Used by docs, CI caches and drift reports.
SPEC = re.compile(rf'(?:^\s*|[{{,]\s*|\bdependencies\s*=\s*)["\']({SLUG})["\']', re.M)
OPTION = re.compile(r'''\s*,\s*(name|main|branch|commit|version)\s*=\s*["']([^"']+)["']''')


def inventory(root):
    errors, specs = [], {}
    bootstrap = (root / "lua/config/lazy.lua").read_text(encoding="utf-8")
    repo = re.search(rf'github\.com/({SLUG})\.git', bootstrap)
    if repo:
        specs[repo[1]] = {}
    for path in sorted((root / "lua/plugins").rglob("*.lua")):
        source = re.sub(r"--[^\n]*", "", path.read_text(encoding="utf-8"))
        for match in SPEC.finditer(source):
            slug = match[1]
            options = specs.setdefault(slug, {})
            pos = match.end()
            while field := OPTION.match(source, pos):
                key, value = field.groups()
                if options.setdefault(key, value) != value:
                    errors.append(f"{slug}: conflicting {key} declarations")
                pos = field.end()

    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                errors.append(f"duplicate lock key: {key}")
            result[key] = value
        return result

    try:
        lock = json.loads((root / "lazy-lock.json").read_text(encoding="utf-8"), object_pairs_hook=unique)
    except (ValueError, FileNotFoundError):
        return [], ["missing or invalid lazy-lock.json"]
    if not isinstance(lock, dict):
        return [], ["expected a lock object"]
    rows = {}
    for slug, options in sorted(specs.items()):
        name = options.get("name", slug.split("/")[1])
        if name in rows:
            errors.append(f"{name}: multiple source repositories")
        pin = lock.get(name)
        if not isinstance(pin, dict):
            errors.append(f"{slug}: missing lock entry {name}")
            continue
        branch, commit = pin.get("branch"), pin.get("commit")
        if (not isinstance(branch, str) or not branch.strip() or not isinstance(commit, str)
                or not re.fullmatch("[0-9a-f]{40}", commit)):
            errors.append(f"{slug}: invalid locked branch or commit")
            continue
        for key in ("branch", "commit"):
            if key in options and options[key] != pin[key]:
                errors.append(f"{slug}: declared {key} differs from lock")
        rows[name] = dict(name=name, repo=slug, branch=branch, commit=commit, explicit="commit" in options,
                          maintained=slug.startswith(OWNER + "/"))
        if "version" in options:
            rows[name]["version"] = options["version"]
    errors.extend(f"{name}: undeclared lock entry" for name in sorted(lock.keys() - rows.keys()))
    return list(rows.values()), errors


def cache_key(rows):
    """Cover checkout identity, including aliases and forks that share a commit."""
    identities = sorted((row["name"], row["repo"], row["branch"], row["commit"]) for row in rows)
    return hashlib.sha256(json.dumps(identities, separators=(",", ":")).encode()).hexdigest()


def check_reference(root, rows):
    reference = (root / "docs/configuration/config-reference.md").read_text(encoding="utf-8")
    documented = set(re.findall(rf"^\| `({SLUG})`", reference, re.M))
    sources = {row["repo"] for row in rows}
    errors = [f"configuration reference lists undeclared plugin {slug}"
              for slug in sorted(documented - sources)]

    # Lazy aliases need not match the repository name. Check full origins,
    # including tree links that end at the revision without a trailing slash.
    pins = {row["repo"].lower(): row["commit"] for row in rows}
    guides = [root / "README.md", root / "CHANGES.md"]
    guides.extend(sorted((root / "docs").rglob("*")))
    for page in guides:
        if page.suffix not in {".md", ".html"} or not page.is_file():
            continue
        for number, line in enumerate(page.read_text(encoding="utf-8").splitlines(), 1):
            for repo, ref in SOURCE_LINK.findall(line):
                pin = pins.get(repo.lower())
                if pin and pin != ref:
                    location = page.relative_to(root).as_posix()
                    errors.append(f"{location}:{number}: {repo} links to {ref}, expected {pin}")
    return errors


class Unavailable(Exception):
    pass


class GitHubRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if urlsplit(newurl)[:2] != ("https", "api.github.com"):
            raise Unavailable("unexpected GitHub redirect")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


class GitHub:
    def __init__(self):
        self.open = build_opener(GitHubRedirect()).open
        self.remaining = 250

    def __call__(self, path):
        if self.remaining <= 0:
            raise Unavailable("request budget exhausted")
        self.remaining -= 1
        headers = {"Accept": "application/vnd.github+json"}
        token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
        if token:
            headers["Authorization"] = "Bearer " + token
        try:
            with self.open(Request("https://api.github.com/" + path, headers=headers), timeout=10) as response:
                # A truncated prefix can itself be valid JSON.
                data = response.read(RESPONSE_LIMIT + 1)
                if len(data) > RESPONSE_LIMIT:
                    raise Unavailable("oversized GitHub response")
                return json.loads(data)
        except HTTPError as exc:
            if exc.code in (403, 429) and (exc.code == 429 or exc.headers.get("X-RateLimit-Remaining") == "0"
                                          or exc.headers.get("Retry-After")):
                self.remaining = 0
                raise Unavailable("rate limited, retry later or supply GH_TOKEN") from None
            raise Unavailable(f"HTTP {exc.code}") from None
        except (OSError, ValueError, HTTPException, RecursionError):
            raise Unavailable("network or response error") from None


def repository_slug(info):
    # The name becomes both an API path and a field in the report.
    slug = info.get("full_name") if isinstance(info, dict) else None
    if not isinstance(slug, str) or not re.fullmatch(SLUG, slug) or set(slug.split("/")) & {".", ".."}:
        raise Unavailable("invalid repository name")
    return slug


def forks(get, rows):
    used = {row["repo"] for row in rows}
    skipped = 0
    for page in range(1, 11):
        repos = get(f"users/{OWNER}/repos?type=owner&per_page=100&page={page}")
        if not isinstance(repos, list):
            raise Unavailable("expected a list of repositories")
        for repo in repos:
            try:
                slug = repository_slug(repo)
            except Unavailable:
                skipped += 1
                continue
            if not isinstance(repo.get("fork"), bool):
                skipped += 1
                continue
            if slug in used or not repo["fork"]:
                continue
            name = slug.split("/")[1]
            if name in EXCEPTIONS or repo.get("language") == "Lua" or any(
                    s.endswith("/" + name) for s in used):
                rows.append(dict(repo=slug, maintained=True, unused=True))
        if len(repos) < 100:
            return skipped
    raise Unavailable("repository page limit reached")


def compare(get, repo, base, head):
    refs = quote(base, safe="") + "..." + quote(head, safe=":")
    return get(f"repos/{repo}/compare/{refs}?per_page=1")


def stable_tag(get, repo):
    """Lazy's '*' selects the highest stable version, regardless of tag dates."""
    best = None
    for page in range(1, 11):
        tags = get(f"repos/{repo}/tags?per_page=100&page={page}")
        if not isinstance(tags, list):
            raise Unavailable("expected a list of tags")
        for tag in tags:
            match = re.fullmatch(r"v?([0-9]+)(?:\.([0-9]+))?(?:\.([0-9]+))?(?:\+[\w.-]+)?", tag["name"])
            if not match:
                continue
            version = tuple(int(part) for part in match.groups("0"))
            if best is None or version > best[0]:
                best = version, tag
        if len(tags) < 100:
            if best is None:
                raise Unavailable("no stable version tags")
            # The tags endpoint resolves annotated tags to the commit we lock.
            sha = best[1]["commit"]["sha"]
            if not re.fullmatch("[0-9a-f]{40}", sha):
                raise Unavailable("invalid tag commit")
            return best[1]["name"], sha
    raise Unavailable("tag page limit reached")


def inspect_remote(get, rows, mode, warnings):
    # Missing or mistyped fields are advisory. Keep checking independent
    # repositories without copying response bodies into the CI summary.
    if mode != "updates":
        try:
            skipped = forks(get, rows)
            if skipped:
                warnings.append(f"fork discovery skipped {skipped} invalid entries")
        except Unavailable as exc:
            warnings.append(f"fork discovery incomplete: {exc}")
    used = {r["repo"] for r in rows if not r.get("unused")}
    for row in rows:
        repo = row["repo"]
        if mode in ("maintained", "forks") and not row["maintained"]:
            continue
        try:
            info = get("repos/" + repo)
            canonical = repository_slug(info)
            if canonical != repo:
                row["renamed"] = canonical
            if info["archived"]:
                row["archived"] = True
            default = row["default"] = info["default_branch"]
            if "commit" in row and mode != "forks":
                branch = row["branch"]
                if row.get("version") == "*":
                    row["tag"], head = stable_tag(get, canonical)
                else:
                    head = get(f"repos/{canonical}/branches/{quote(branch, safe='')}")["commit"]["sha"]
                row["head"] = head
                if head != row["commit"]:
                    try:
                        delta = compare(get, canonical, row["commit"], head)
                    except Unavailable as exc:
                        raise Unavailable(f"verify locked commit and history ({exc})") from None
                    row.update(drift=delta["status"], new=delta["ahead_by"], lock_only=delta["behind_by"])
                if "tag" not in row and branch != default:
                    row["branch_mismatch"] = True
                    path = f"repos/{canonical}/branches/{quote(default, safe='')}"
                    row["default_head"] = get(path)["commit"]["sha"]
            if row["maintained"] and mode != "updates":
                parent = info.get("parent")
                if parent:
                    upstream = row["parent"] = repository_slug(parent)
                    if upstream in used:
                        row["using_upstream"] = True
                    diff = compare(get, upstream, parent["default_branch"], f"{OWNER}:{default}")
                    row.update(fork_only=diff["ahead_by"], upstream_only=diff["behind_by"],
                               relation=diff["status"])
                else:
                    row["standalone"] = True
        except (AttributeError, KeyError, TypeError, ValueError):
            warnings.append(f"{repo}: invalid repository metadata")
        except Unavailable as exc:
            warnings.append(f"{repo}: {exc}")
            if not getattr(get, "remaining", 1):
                warnings.append("remote scan incomplete")
                break


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["offline", "all", "maintained", "forks", "updates"], default="offline", nargs="?")
    output = parser.add_mutually_exclusive_group()
    output.add_argument("--json", action="store_true", help="emit a JSON report")
    output.add_argument("--cache-key", action="store_true", help="print the offline checkout digest")
    output.add_argument("--resolve", metavar="NAME", help="print the declared GitHub repository and locked commit")
    output.add_argument("--check-docs", action="store_true", help="also validate documented plugin sources")
    args = parser.parse_args()
    offline_output = args.cache_key or args.check_docs or args.resolve is not None
    if offline_output and args.mode != "offline":
        parser.error("--resolve, --cache-key and --check-docs require offline mode")
    rows, errors = inventory(ROOT)
    if args.check_docs:
        errors.extend(check_reference(ROOT, rows))
    if offline_output:
        if errors:
            parser.error("\n".join(errors))
        if args.cache_key:
            print(cache_key(rows))
        if args.resolve is not None:
            match = next((row for row in rows if row["name"] == args.resolve), None)
            if match is None:
                parser.error(f"undeclared plugin: {args.resolve}")
            print(match["repo"], match["commit"])
        return 0
    warnings = []
    if args.mode != "offline" and not errors:
        inspect_remote(GitHub(), rows, args.mode, warnings)
    for row in rows:
        name = row["repo"].split("/")[1]
        if name in EXCEPTIONS:
            row["policy"] = EXCEPTIONS[name]
    if args.mode in ("maintained", "forks"):
        rows = [row for row in rows if row["maintained"]]
    if args.mode == "updates":
        rows = [r for r in rows if r.get("new") or r.get("default_head") or r.get("lock_only")]
    if args.json:
        print(json.dumps(dict(rows=rows, errors=errors, warnings=warnings), indent=2))
    else:
        for row in rows:
            print(row["repo"], *(f"{k}={v}" for k, v in row.items() if k != "repo" and v is not False))
        print(f"{len(rows)} rows, {len(errors)} integrity errors, {len(warnings)} warnings")
        for message in errors + warnings:
            print(message)
    return int(bool(errors))


if __name__ == "__main__":
    raise SystemExit(main())
