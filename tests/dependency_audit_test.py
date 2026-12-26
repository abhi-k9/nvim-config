"""Offline controls for inventory discovery and advisory GitHub results."""

import importlib.util
import io
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

MODULE = Path(__file__).resolve().parents[1] / "scripts" / "audit-dependencies.py"
SPEC = importlib.util.spec_from_file_location("audit", MODULE)
audit = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(audit)
SHA = "a" * 40


class AuditTests(unittest.TestCase):
    def inventory(self, pin):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "lua/plugins").mkdir(parents=True)
            (root / "lua/config").mkdir()
            (root / "lua/config/lazy.lua").write_text("", encoding="utf-8")
            (root / "lua/plugins/a.lua").write_text(
                '-- "ignored/comment"\nreturn { "one/repo", name="alias", branch="v1.x", '
                f'commit="{SHA}", dependencies={{ "one/repo" }} }}', encoding="utf-8")
            (root / "lazy-lock.json").write_text(audit.json.dumps(pin), encoding="utf-8")
            return audit.inventory(root)

    def test_alias_and_explicit_branch(self):
        rows, errors = self.inventory({"alias": {"branch": "v1.x", "commit": SHA}})
        self.assertEqual([], errors)
        self.assertEqual(["one/repo"], [row["repo"] for row in rows])
        self.assertEqual("alias", rows[0]["name"])

    def test_checkout_identity_is_order_independent_and_sensitive_to_same_sha_forks(self):
        base = dict(name="alias", repo="one/repo", branch="main", commit=SHA)
        other = dict(name="other", repo="two/other", branch="dev", commit=SHA)
        key = audit.cache_key([base, other])
        self.assertEqual(key, audit.cache_key([other, dict(base, explicit=True)]))
        for field, value in (("name", "new"), ("repo", "fork/repo"), ("branch", "next"),
                             ("commit", "b" * 40)):
            with self.subTest(field=field):
                self.assertNotEqual(key, audit.cache_key([{**base, field: value}, other]))

    def test_fixture_resolves_the_declared_origin_even_for_shared_commits(self):
        rows, errors = self.inventory({"alias": {"branch": "v1.x", "commit": SHA}})
        for origin in ("one/repo", "fork/repo"):
            rows[0]["repo"] = origin
            with patch.object(audit, "inventory", return_value=(rows, errors)), \
                    patch.object(audit, "GitHub", side_effect=AssertionError), \
                    patch("sys.stdout", new_callable=io.StringIO) as output, \
                    patch("sys.argv", ["audit", "offline", "--resolve", "alias"]):
                self.assertEqual(0, audit.main())
                self.assertEqual(f"{origin} {SHA}\n", output.getvalue())

    def test_missing_fixture_or_invalid_inventory_never_emits_a_checkout(self):
        rows, _ = self.inventory({"alias": {"branch": "v1.x", "commit": SHA}})
        for plugin, errors in (("missing", []), ("alias", ["bad pin"])):
            with patch.object(audit, "inventory", return_value=(rows, errors)), \
                    patch("sys.stdout", new_callable=io.StringIO) as output, \
                    patch("sys.stderr", new_callable=io.StringIO) as messages, \
                    patch("sys.argv", ["audit", "--resolve", plugin]):
                with self.assertRaises(SystemExit) as failed:
                    audit.main()
                self.assertEqual(2, failed.exception.code)
                self.assertIn("bad pin" if errors else "missing", messages.getvalue())
                self.assertEqual("", output.getvalue())

    def test_bad_pin_cannot_emit_cache_key_or_start_remote_checks(self):
        with patch.object(audit, "inventory", return_value=([], ["bad pin"])), \
                patch.object(audit, "GitHub", side_effect=AssertionError), \
                patch("sys.stdout", new_callable=io.StringIO) as output, \
                patch("sys.stderr", new_callable=io.StringIO) as errors, \
                patch("sys.argv", ["audit", "offline", "--cache-key"]):
            with self.assertRaises(SystemExit) as failed:
                audit.main()
            self.assertEqual(2, failed.exception.code)
            self.assertIn("bad pin", errors.getvalue())
            self.assertEqual("", output.getvalue())

    def test_documented_sources_must_be_actual_specs(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            reference = root / "docs/configuration/config-reference.md"
            reference.parent.mkdir(parents=True)
            reference.write_text("| `one/repo` | example |\n| `old/repo` | retired |\n",
                                 encoding="utf-8")
            rows, errors = self.inventory({"alias": {"branch": "v1.x", "commit": SHA}})
            self.assertEqual([], errors)
            self.assertEqual(["configuration reference lists undeclared plugin old/repo"],
                             audit.check_reference(root, rows))

    def test_guide_links_use_the_actual_repository_and_locked_commit(self):
        rows, _ = self.inventory({"alias": {"branch": "v1.x", "commit": SHA}})
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            guide = root / "docs/configuration/config-reference.md"
            guide.parent.mkdir(parents=True)
            guide.write_text(f"[File](https://github.com/ONE/repo/blob/{SHA}/doc/a.txt)",
                             encoding="utf-8")
            (root / "README.md").write_text(
                f"[Tree](https://github.com/one/repo/tree/{SHA})", encoding="utf-8")
            sheet = root / "docs/guide.html"
            sheet.write_text('<a href="https://github.com/other/repo/blob/main/a">a</a>',
                             encoding="utf-8")
            self.assertEqual([], audit.check_reference(root, rows))
            for url in ("tree/" + "b" * 40, "blob/main/doc/a.txt", "blob/" + SHA[:7] + "/a"):
                with self.subTest(url=url):
                    sheet.write_text(f'<a href="https://github.com/one/repo/{url}">a</a>',
                                     encoding="utf-8")
                    errors = audit.check_reference(root, rows)
                    self.assertEqual(1, len(errors))
                    self.assertIn("docs/guide.html:1", errors[0])
                    self.assertIn(SHA, errors[0])

    def test_lock_integrity(self):
        for lock, reason in [
            ({}, "missing lock"), ({"alias": {}}, "invalid locked"),
            ({"alias": {"branch": "main", "commit": SHA}}, "declared branch"),
            ({"alias": {"branch": "v1.x", "commit": "b" * 40}}, "declared commit"),
            ({"old": {}}, "undeclared lock"),
        ]:
            with self.subTest(lock=lock):
                self.assertIn(reason, str(self.inventory(lock)[1]))

    def test_renamed_archived_and_divergent(self):
        responses = {
            "users/abhi-k9/repos?type=owner&per_page=100&page=1": [],
            "repos/abhi-k9/old": dict(full_name="abhi-k9/new", default_branch="dev", archived=True,
                                      parent=dict(full_name="other/plugin", default_branch="master")),
            "repos/abhi-k9/new/branches/v1%2Fx": {"commit": {"sha": "b"}},
            "repos/abhi-k9/new/branches/dev": {"commit": {"sha": "c"}},
            f"repos/abhi-k9/new/compare/{SHA}...b?per_page=1": dict(status="ahead", ahead_by=2, behind_by=0),
            "repos/other/plugin/compare/master...abhi-k9:dev?per_page=1":
                dict(status="diverged", ahead_by=3, behind_by=4),
        }
        row = dict(repo="abhi-k9/old", commit=SHA, branch="v1/x", maintained=True)
        audit.inspect_remote(responses.__getitem__, [row], "all", [])
        self.assertTrue(row["archived"])
        self.assertEqual("abhi-k9/new", row["renamed"])
        self.assertEqual(("c", 2, 3, 4), (row["default_head"], row["new"], row["fork_only"], row["upstream_only"]))

    def test_updates_reports_third_party_changes_without_scanning_forks(self):
        rows, errors = self.inventory({"alias": {"branch": "v1.x", "commit": SHA}})
        responses = {
            "repos/one/repo": dict(full_name="one/repo", default_branch="v1.x", archived=False),
            "repos/one/repo/branches/v1.x": {"commit": {"sha": "b"}},
            f"repos/one/repo/compare/{SHA}...b?per_page=1": dict(status="ahead", ahead_by=1, behind_by=0),
        }
        with patch.object(audit, "inventory", return_value=(rows, errors)), \
                patch.object(audit, "GitHub", return_value=responses.__getitem__), \
                patch("sys.stdout", new_callable=io.StringIO) as output, \
                patch("sys.argv", ["audit", "updates", "--json"]):
            self.assertEqual(0, audit.main())
        report = audit.json.loads(output.getvalue())
        self.assertEqual([], report["warnings"])
        self.assertEqual([("one/repo", 1)], [(r["repo"], r["new"]) for r in report["rows"]])

    def test_blink_compares_to_highest_stable_tag_instead_of_branch(self):
        rows, errors = audit.inventory(audit.ROOT)
        self.assertEqual([], errors)
        row = next(r for r in rows if r["name"] == "blink.cmp")
        self.assertEqual("*", row["version"])
        repo = row["repo"]
        responses = {
            f"repos/{repo}": dict(full_name=repo, default_branch="dev", archived=False),
            f"repos/{repo}/tags?per_page=100&page=1": [dict(name="v2.0.0-alpha")] * 99 + [dict(name="v1.9.0")],
            f"repos/{repo}/tags?per_page=100&page=2": [dict(name="v1.10.2", commit=dict(sha=SHA))],
            f"repos/{repo}/compare/{'b' * 40}...{SHA}?per_page=1": dict(status="ahead", ahead_by=3, behind_by=0),
        }
        for locked, new in [(SHA, None), ("b" * 40, 3)]:
            candidate = dict(row, commit=locked)
            warnings = []
            audit.inspect_remote(responses.__getitem__, [candidate], "updates", warnings)
            self.assertEqual([], warnings)
            self.assertEqual(("v1.10.2", SHA, new), (candidate["tag"], candidate["head"], candidate.get("new")))
            self.assertNotIn("branch_mismatch", candidate)

    def test_incomplete_tag_scans_cannot_claim_a_stable_target(self):
        for tags in ([], [dict(name="v2.0.0-rc.1")], [dict(name="1.0.0")] * 100):
            with self.assertRaises(audit.Unavailable):
                audit.stable_tag(lambda path: tags, "one/repo")

    def test_pagination_unused_and_intentional_upstream(self):
        def get(path):
            if path.endswith("page=1"):
                return [dict(full_name="other/repo", fork=False)] * 100
            if path.endswith("page=2"):
                return [dict(full_name="abhi-k9/sample.nvim", name="sample.nvim", language="Lua", fork=True)]
        rows = []
        audit.forks(get, rows)
        self.assertTrue(rows[0]["unused"])
        self.assertEqual("abhi-k9/sample.nvim", rows[0]["repo"])
        self.assertIn("upstream", audit.EXCEPTIONS["diffview-plus.nvim"])

    def test_unavailable_is_advisory(self):
        def get(_):
            raise audit.Unavailable("HTTP 404")
        warnings = []
        audit.inspect_remote(get, [dict(repo="owner/repo", maintained=True)], "updates", warnings)
        self.assertEqual(["owner/repo: HTTP 404"], warnings)

    def test_bad_metadata_does_not_hide_later_repositories(self):
        def get(path):
            if path.startswith("users/"):
                return {"message": "private details"}
            if path.endswith("/bad"):
                return {"full_name": "owner/bad"}
            return dict(full_name="owner/good", archived=False, default_branch="main")

        rows = [dict(repo=f"owner/{name}", maintained=False) for name in ("bad", "good")]
        warnings = []
        audit.inspect_remote(get, rows, "all", warnings)
        self.assertEqual("main", rows[1]["default"])
        self.assertEqual(2, len(warnings))
        self.assertIn("owner/bad", warnings[1])
        self.assertNotIn("private", str(warnings))

    def test_invalid_forks_cannot_enter_the_report_or_hide_valid_neighbors(self):
        def get(path):
            if path.startswith("users/"):
                return [
                    dict(full_name="private", name="bad", language="Lua", fork=True),
                    None,
                    dict(full_name="abhi-k9/valid", language="Lua", fork=True),
                ]
            return dict(full_name="abhi-k9/valid", archived=False, default_branch="main")

        rows, warnings = [], []
        audit.inspect_remote(get, rows, "all", warnings)
        self.assertEqual(["abhi-k9/valid"], [row["repo"] for row in rows])
        self.assertEqual("main", rows[0]["default"])
        self.assertEqual(1, len(warnings))
        self.assertNotIn("private", str(warnings))

    def test_oversized_and_deep_responses_are_advisory(self):
        client = audit.GitHub()
        oversized = b"{}" + b" " * audit.RESPONSE_LIMIT
        with patch.object(client, "open", return_value=io.BytesIO(oversized)):
            with self.assertRaisesRegex(audit.Unavailable, "oversized"):
                client("repos/owner/repo")
        # The decoder's nesting limit depends on the Python runtime.
        with patch.object(client, "open", return_value=io.BytesIO(b"[]")), \
                patch.object(audit.json, "loads", side_effect=RecursionError):
            with self.assertRaises(audit.Unavailable):
                client("repos/owner/repo")

    def test_redirects_cannot_forward_credentials_to_another_origin(self):
        request = audit.Request("https://api.github.com/repos/owner/repo",
                                headers={"Authorization": "Bearer synthetic"})
        for url in ("http://api.github.com/", "https://example.org/", "https://api.github.com.example.org/"):
            with self.assertRaises(audit.Unavailable):
                audit.GitHubRedirect().redirect_request(request, None, 302, "", {}, url)

    def test_credentials_and_rate_limits(self):
        for code in [401, 403, 429, 503]:
            with self.subTest(code=code), patch.dict(os.environ, {}, clear=True):
                client = audit.GitHub()
                with patch.object(client, "open", side_effect=HTTPError(
                        "url", code, "private error", {"X-RateLimit-Remaining": "0"}, None)) as request:
                    with self.assertRaises(audit.Unavailable) as error:
                        client("repos/owner/repo")
                    self.assertFalse(request.call_args.args[0].has_header("Authorization"))
                    self.assertNotIn("private", str(error.exception))
                    self.assertEqual(code in (403, 429), client.remaining == 0)
