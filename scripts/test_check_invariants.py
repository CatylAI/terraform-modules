#!/usr/bin/env python3
"""Tests the module index check of scripts/check_invariants.py (MS-10.10) on throwaway copies of the two
lists. The other invariants are proven by breaking them in a scratch copy of a module."""

import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.dont_write_bytecode = True

import check_invariants

SOURCE = "git::https://github.com/CatylAI/terraform-modules.git//modules"


def index_row(module, ref=None, shown=None):
    ref = ref or f"{module.replace('/', '-')}-vX.Y.Z"
    return f"| a need | [`{shown or module}`](../modules/{module}) | `{SOURCE}/{module}?ref={ref}` |\n"


def readme_row(module):
    return f"| [`{module}`](modules/{module}) | a purpose | `{module.replace('/', '-')}-v` |\n"


class ModuleIndex(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        self.addCleanup(setattr, check_invariants, "ROOT", check_invariants.ROOT)
        check_invariants.ROOT = self.root
        (self.root / "docs").mkdir()
        self.write(".release-please-manifest.json", json.dumps({"modules/gcp/one": "0.1.0", "modules/gcp/two": "1.2.3"}))
        self.write("docs/index.md", "# Index\n\n| I need | Module | Source |\n|---|---|---|\n" + index_row("gcp/one") + index_row("gcp/two"))
        self.write("README.md", "| Module | Purpose | Tag prefix |\n|---|---|---|\n" + readme_row("gcp/one") + readme_row("gcp/two"))

    def write(self, name, text):
        (self.root / name).write_text(text, encoding="utf-8")

    def append(self, name, text):
        self.write(name, (self.root / name).read_text(encoding="utf-8") + text)

    def failures(self):
        check_invariants.failures.clear()
        check_invariants.check_module_index()
        found = list(check_invariants.failures)
        check_invariants.failures.clear()
        return found

    def assert_fails(self, *fragments):
        found = self.failures()
        self.assertEqual(len(found), len(fragments), found)
        for line, fragment in zip(found, fragments):
            self.assertIn("MS-10.10", line)
            self.assertIn(fragment, line)

    def test_every_released_module_listed_passes(self):
        self.assertEqual(self.failures(), [])

    def test_two_needs_may_name_one_module(self):
        self.append("docs/index.md", index_row("gcp/one"))
        self.assertEqual(self.failures(), [])

    def test_released_module_missing_from_the_index(self):
        self.write(".release-please-manifest.json", json.dumps({"modules/gcp/one": "0.1.0", "modules/gcp/two": "1.2.3", "modules/gcp/three": "0.0.0"}))
        self.append("README.md", readme_row("gcp/three"))
        self.assert_fails("docs/index.md: no row for gcp/three")

    def test_released_module_missing_from_the_readme(self):
        self.write("README.md", readme_row("gcp/one"))
        self.assert_fails("README.md: no row for gcp/two")

    def test_index_names_a_module_that_does_not_exist(self):
        self.append("docs/index.md", index_row("gcp/gone"))
        self.assert_fails("docs/index.md: line 7 names gcp/gone, which is not a released module")

    def test_readme_names_a_module_that_does_not_exist(self):
        self.append("README.md", readme_row("gcp/gone"))
        self.assert_fails("README.md: line 5 names gcp/gone")

    def test_source_with_another_modules_tag(self):
        self.append("docs/index.md", index_row("gcp/one", ref="gcp-two-vX.Y.Z"))
        self.assert_fails("line 7 must give the source of gcp/one with ?ref=gcp-one-vX.Y.Z")

    def test_source_with_a_version_that_a_release_would_leave_behind(self):
        self.append("docs/index.md", index_row("gcp/one", ref="gcp-one-v0.1.0"))
        self.assert_fails("line 7 must give the source of gcp/one with ?ref=gcp-one-vX.Y.Z")

    def test_row_without_a_source(self):
        self.append("docs/index.md", "| a need | [`gcp/one`](../modules/gcp/one) | see the README |\n")
        self.assert_fails("line 7 must give the source of gcp/one")

    def test_text_that_differs_from_its_link(self):
        self.append("docs/index.md", index_row("gcp/one", shown="gcp/two"))
        self.assert_fails("line 7 shows gcp/two and links to gcp/one")

    def test_module_named_outside_a_row(self):
        self.append("docs/index.md", "See [gcp/gone](../modules/gcp/gone) too.\n")
        self.assert_fails("line 7 is not a row")

    def test_missing_index(self):
        (self.root / "docs/index.md").unlink()
        self.assert_fails("docs/index.md: missing")


if __name__ == "__main__":
    unittest.main()
