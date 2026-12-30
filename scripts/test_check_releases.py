#!/usr/bin/env python3
"""Tests scripts/check_releases.py in throwaway git repositories with two released modules."""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
SCRIPTS = Path(__file__).resolve().parent
WORKFLOW = "concurrency:\n  group: release\n  cancel-in-progress: false\n  queue: max\n\njobs: {}\n"


def pin(module, version, end=" # x-release-please-version"):
    return f'  source = "git::https://example.com/m.git//modules/{module}?ref={module.replace("/", "-")}-v{version}"{end}\n'


class Releases(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        self.env = {
            "PATH": os.environ["PATH"],
            "PYTHONDONTWRITEBYTECODE": "1",
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_CONFIG_NOSYSTEM": "1",
            **{f"GIT_{who}_{what}": "t@example.com" for who in ("AUTHOR", "COMMITTER") for what in ("NAME", "EMAIL")},
        }
        for name in ("check_releases.py", "check_interface.py", "check_invariants.py"):
            self.write(f"scripts/{name}", (SCRIPTS / name).read_text())
        self.write(".github/workflows/release.yaml", WORKFLOW)
        self.config = {
            "extra-files": ["README.md"],
            "packages": {
                "modules/gcp/a": {"component": "gcp-a", "extra-files": ["README.md", "/README.md"]},
                "modules/gcp/b": {"component": "gcp-b"},
            },
        }
        self.manifest = {"modules/gcp/a": "0.10.0", "modules/gcp/b": "0.1.0"}
        self.save()
        self.write("README.md", pin("gcp/a", "0.10.0"))
        self.write("modules/gcp/a/README.md", pin("gcp/a", "0.10.0"))
        self.write("modules/gcp/b/README.md", pin("gcp/b", "0.1.0"))
        self.write("modules/gcp/a/CHANGELOG.md", "# Changelog\n\n## [0.10.0](x) (d)\n\n### Features\n\n## 0.9.0 (d)\n")
        self.write("modules/gcp/b/CHANGELOG.md", "# Changelog\n\n## 0.1.0 (d)\n")
        self.git("init", "-q", "-b", "main")
        self.commit()
        for tag in ("gcp-a-v0.9.0", "gcp-a-v0.10.0", "gcp-b-v0.1.0"):
            self.git("tag", tag)

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.root, env=self.env, check=True, capture_output=True)

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-q", "--allow-empty", "-m", "chore: x")

    def write(self, name, text):
        (self.root / name).parent.mkdir(parents=True, exist_ok=True)
        (self.root / name).write_text(text)

    def save(self):
        self.write("release-please-config.json", json.dumps(self.config))
        self.write(".release-please-manifest.json", json.dumps(self.manifest))

    def check(self, want, *lines, root=None):
        root = root or self.root
        done = subprocess.run([sys.executable, "scripts/check_releases.py"], cwd=root, env=self.env, capture_output=True, text=True)
        out = done.stdout + done.stderr
        self.assertEqual(done.returncode, want, out)
        for line in lines:
            self.assertIn(line, out)

    def test_current(self):
        self.check(0, "releases: ok (2 module(s))")

    def test_manifest_behind_its_tag(self):
        # 0.9.0 is lower than 0.10.0, although it sorts after it as text.
        self.manifest["modules/gcp/a"] = "0.9.0"
        self.save()
        (self.root / "modules/gcp/a/CHANGELOG.md").unlink()
        self.check(1, "modules/gcp/a: .release-please-manifest.json says 0.9.0, but 0.10.0 was released")

    def test_manifest_behind_a_release_not_tagged_yet(self):
        self.git("tag", "-d", "gcp-a-v0.10.0")
        self.manifest["modules/gcp/a"] = "0.9.0"
        self.save()
        self.check(1, "says 0.9.0, but 0.10.0 was released")

    def test_release_pull_request_is_ahead_of_its_tag(self):
        self.manifest["modules/gcp/b"] = "0.2.0"
        self.save()
        self.write("modules/gcp/b/README.md", pin("gcp/b", "0.2.0"))
        self.write("modules/gcp/b/CHANGELOG.md", "## [0.2.0](x) (d)\n\n## 0.1.0 (d)\n")
        self.check(0)

    def test_release_elsewhere_is_ignored(self):
        self.git("switch", "-q", "-c", "ahead")
        self.commit()
        self.git("tag", "gcp-b-v0.2.0")
        self.git("switch", "-q", "main")
        self.check(0)

    def test_missing_tags_fail(self):
        self.git("tag", "-d", "gcp-a-v0.9.0")
        self.check(1, "modules/gcp/a: no tag for released version(s) 0.9.0; run git fetch --tags")

    def test_no_tags_at_all_fails(self):
        for module in "ab":
            (self.root / f"modules/gcp/{module}/CHANGELOG.md").unlink()
        self.commit()
        clone = self.root / "clone"
        self.git("clone", "-q", "--no-tags", f"file://{self.root}", str(clone))
        self.check(1, "has no release tags", root=clone)

    def test_shallow_clone_fails(self):
        self.commit()
        clone = self.root / "clone"
        self.git("clone", "-q", "--depth", "1", f"file://{self.root}", str(clone))
        self.check(1, "clone is shallow", root=clone)

    def test_old_pin(self):
        self.write("modules/gcp/a/examples/minimal/main.tf", "#" + pin("gcp/a", "0.9.0"))
        self.check(1, "examples/minimal/main.tf:1: pins gcp-a-v0.9.0; the current release is gcp-a-v0.10.0")

    def test_pin_without_marker(self):
        self.write("modules/gcp/b/README.md", pin("gcp/b", "0.1.0", end="") + "# x-release-please-version\n")
        self.check(1, "README.md:1: end the line with", "README.md:2: x-release-please-version on a line that pins no module")

    def test_pin_in_a_file_release_please_does_not_update(self):
        self.write("modules/gcp/b/examples/minimal/main.tf", "#" + pin("gcp/b", "0.1.0"))
        self.check(1, "must list the file in extra-files of modules/gcp/b, and of no other")

    def test_pin_of_another_module_in_the_file(self):
        self.write("modules/gcp/b/README.md", pin("gcp/b", "0.1.0") + pin("gcp/a", "0.10.0"))
        self.check(1, "modules/gcp/b/README.md:2: release-please-config.json must list")

    def test_extra_file_without_a_pin(self):
        self.write("modules/gcp/b/README.md", "# b\n")
        self.check(1, "modules/gcp/b lists modules/gcp/b/README.md in extra-files, which has no pin")

    def test_new_module_names_its_first_release(self):
        self.manifest["modules/gcp/c"] = "0.0.0"
        self.config["packages"]["modules/gcp/c"] = {"component": "gcp-c"}
        self.save()
        self.write("modules/gcp/c/README.md", pin("gcp/c", "0.1.0"))
        self.check(0)
        self.write("modules/gcp/c/README.md", pin("gcp/c", "0.0.0"))
        self.check(1, "the current release is gcp-c-v0.1.0")

    def test_release_runs_queue(self):
        for old, new in ((WORKFLOW, "jobs: {}\n"), ("queue: max", "queue: single"), ("progress: false", "progress: true")):
            with self.subTest(new):
                self.write(".github/workflows/release.yaml", WORKFLOW.replace(old, new))
                self.check(1, ".github/workflows/release.yaml: concurrency needs ")


if __name__ == "__main__":
    unittest.main()
