#!/usr/bin/env python3
"""Tests for scripts/mirror_targets.py."""

import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import mirror_targets  # noqa: E402


def write_repo(root: Path, manifest: dict, packages: dict) -> None:
    (root / ".release-please-manifest.json").write_text(json.dumps(manifest))
    (root / "release-please-config.json").write_text(json.dumps({"packages": packages}))


class ReleasedTargets(unittest.TestCase):
    def test_each_released_path_at_the_release_commit(self):
        got = mirror_targets.released_targets('["modules/gcp/secret","modules/gcp/vpc-network"]', "abc123")
        self.assertEqual(got, [
            {"path": "modules/gcp/secret", "ref": "abc123"},
            {"path": "modules/gcp/vpc-network", "ref": "abc123"},
        ])

    def test_nothing_released(self):
        self.assertEqual(mirror_targets.released_targets("[]", "abc123"), [])
        self.assertEqual(mirror_targets.released_targets("", "abc123"), [])

    def test_rejects_non_list(self):
        with self.assertRaises(ValueError):
            mirror_targets.released_targets('{"path": "x"}', "abc123")


class AllTargets(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_released_modules_at_their_current_tag(self):
        write_repo(
            self.root,
            {"modules/gcp/gcs-bucket": "0.2.1", "modules/github/repository": "0.1.0"},
            {
                "modules/gcp/gcs-bucket": {"component": "gcp-gcs-bucket"},
                "modules/github/repository": {"component": "github-repository"},
            },
        )
        self.assertEqual(mirror_targets.all_targets(self.root), [
            {"path": "modules/gcp/gcs-bucket", "ref": "gcp-gcs-bucket-v0.2.1"},
            {"path": "modules/github/repository", "ref": "github-repository-v0.1.0"},
        ])

    def test_skips_unreleased_internal_and_non_module_packages(self):
        write_repo(
            self.root,
            {
                "modules/gcp/secret": "0.0.0",
                "modules/_internal/context": "0.3.0",
                "templates/root-gcp": "0.1.0",
                "modules/gcp/service-account": "0.2.0",
            },
            {
                "modules/gcp/secret": {"component": "gcp-secret"},
                "modules/_internal/context": {"component": "internal-context"},
                "templates/root-gcp": {"component": "template-root-gcp"},
                "modules/gcp/service-account": {"component": "gcp-service-account"},
            },
        )
        self.assertEqual(mirror_targets.all_targets(self.root), [
            {"path": "modules/gcp/service-account", "ref": "gcp-service-account-v0.2.0"},
        ])

    def test_rejects_a_released_module_without_a_package(self):
        write_repo(self.root, {"modules/gcp/orphan": "0.1.0"}, {})
        with self.assertRaises(ValueError):
            mirror_targets.all_targets(self.root)

    def test_cli_prints_compact_json(self):
        write_repo(self.root, {"modules/gcp/gcs-bucket": "0.2.1"}, {"modules/gcp/gcs-bucket": {"component": "gcp-gcs-bucket"}})
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            rc = mirror_targets.main(["--all", "--root", str(self.root)])
        self.assertEqual(rc, 0)
        self.assertEqual(out.getvalue().strip(), '[{"path":"modules/gcp/gcs-bucket","ref":"gcp-gcs-bucket-v0.2.1"}]')

    def test_cli_released_needs_sha(self):
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            mirror_targets.main(["--released", "[]"])


if __name__ == "__main__":
    unittest.main()
