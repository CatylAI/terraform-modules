#!/usr/bin/env python3
"""Tests three checks of scripts/check_invariants.py on throwaway copies: the module index (MS-10.10),
the adoption table (MS-10.11) and the root template's agent guidance (MS-11.6). The other invariants are proven by breaking them in a
scratch copy of a module."""

import json
import re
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


def adoption_row(module, consumers="not recorded", migrations="0 (2026-01-02, ADR-0001)", blocker="a reason"):
    return f"| [`{module}`](../modules/{module}) | {consumers} | {migrations} | {blocker} |\n"


class Adoption(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        self.addCleanup(setattr, check_invariants, "ROOT", check_invariants.ROOT)
        check_invariants.ROOT = self.root
        (self.root / "docs").mkdir()
        (self.root / ".release-please-manifest.json").write_text('{"modules/gcp/one": "0.1.0", "modules/gcp/two": "1.0.0"}')

    def assert_fails(self, rows, *fragments):
        if rows is not None:
            head = "| Module | Consumers | Zero-diff migrations | What blocks 1.0.0 |\n|---|---|---|---|\n"
            (self.root / "docs/adoption.md").write_text(head + "".join(rows), encoding="utf-8")
        check_invariants.failures.clear()
        check_invariants.check_adoption()
        found = list(check_invariants.failures)
        check_invariants.failures.clear()
        self.assertEqual(len(found), len(fragments), found)
        for line, fragment in zip(found, fragments):
            self.assertIn("MS-10.11", line)
            self.assertIn(fragment, line)

    def test_a_row_for_each_released_module_passes(self):
        self.assert_fails([adoption_row("gcp/one"), adoption_row("gcp/two", "at least 1 (2026-01-02, #3)")])

    def test_missing_rows(self):
        self.assert_fails([adoption_row("gcp/one")], "no row for gcp/two")
        self.assert_fails([], "no row for gcp/one", "no row for gcp/two")

    def test_missing_file(self):
        self.assert_fails(None, "missing")

    def test_bad_third_row(self):
        for row, message in (
            (adoption_row("gcp/gone"), "line 5 names gcp/gone, which is not a released module"),
            (adoption_row("gcp/two"), "line 5 is a second row for gcp/two"),
            ("| gcp/two | 1 | 1 | x |\n", "line 5 is not a row"),
        ):
            with self.subTest(message):
                self.assert_fails([adoption_row("gcp/one"), adoption_row("gcp/two"), row], message)

    def test_cells(self):
        for cells, message in (
            ({"consumers": "orders-service"}, "consumers must be"),
            ({"consumers": "2"}, "consumers must be"),
            ({"consumers": ""}, "consumers must be"),
            ({"migrations": "1 (2026-01-02, orders-service)"}, "migrations must be"),
            ({"blocker": ""}, "does not say what blocks 1.0.0"),
        ):
            with self.subTest(cells):
                self.assert_fails([adoption_row("gcp/one", **cells), adoption_row("gcp/two")], message)


class RootTemplate(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        self.template = self.root / check_invariants.TEMPLATE
        shutil.copytree(check_invariants.ROOT / check_invariants.TEMPLATE, self.template)
        self.addCleanup(setattr, check_invariants, "ROOT", check_invariants.ROOT)
        check_invariants.ROOT = self.root

    def edit(self, name, old, new):
        text = (self.template / name).read_text(encoding="utf-8")
        self.assertIn(old, text)
        (self.template / name).write_text(text.replace(old, new), encoding="utf-8")

    def failures(self):
        check_invariants.failures.clear()
        check_invariants.check_root_template()
        found = list(check_invariants.failures)
        check_invariants.failures.clear()
        return found

    def assert_fails(self, rule, *fragments):
        found = self.failures()
        self.assertEqual(len(found), len(fragments), found)
        for line, fragment in zip(found, fragments):
            self.assertIn(rule, line)
            self.assertIn(fragment, line)

    def test_the_template_as_shipped_passes(self):
        self.assertEqual(self.failures(), [])

    def test_guidance_removed(self):
        (self.template / "CLAUDE.md").unlink()
        self.assert_fails("MS-11.6", "missing CLAUDE.md")

    def test_another_template_file_removed(self):
        (self.template / "scripts/tf.sh").unlink()
        self.assert_fails("MS-11.6", "missing scripts/tf.sh")

    def test_readme_that_no_longer_mentions_the_guidance(self):
        self.edit("README.md", "CLAUDE.md", "the rules file")
        self.assert_fails("MS-11.6", "README.md: does not mention CLAUDE.md")

    def test_guidance_without_the_index(self):
        self.edit("CLAUDE.md", "/blob/main/docs/index.md", "/blob/main/docs/")
        self.assert_fails("MS-11.6", "does not name https://github.com/CatylAI/terraform-modules/blob/main/docs/index.md")

    def test_guidance_without_the_source_form(self):
        self.edit("CLAUDE.md", "?ref=<provider>-<name>-vX.Y.Z", "?ref=main")
        self.assert_fails("MS-11.6", "does not name git::https://")

    def test_guidance_without_the_script(self):
        self.edit("CLAUDE.md", "scripts/tf.sh <env> <command>", "terraform")
        self.assert_fails("MS-11.6", "does not name scripts/tf.sh <env> <command>")

    def test_guidance_without_a_place_to_ask_for_a_module(self):
        self.edit("CLAUDE.md", "terraform-modules/issues", "terraform-modules")
        self.assert_fails("MS-11.6", "does not name https://github.com/CatylAI/terraform-modules/issues")

    def test_rule_without_an_enforcer(self):
        self.edit("CLAUDE.md", "prerequisites and inputs. (review)", "prerequisites and inputs.")
        self.assert_fails("MS-11.6", "rule 1 does not name its enforcer")

    def test_rule_enforced_by_the_script_passes(self):
        self.edit("CLAUDE.md", "prerequisites and inputs. (review)", "prerequisites and inputs. (`scripts/tf.sh`: exit 78)")
        self.assertEqual(self.failures(), [])

    def test_guidance_with_no_rules(self):
        text = (self.template / "CLAUDE.md").read_text(encoding="utf-8")
        (self.template / "CLAUDE.md").write_text(re.sub(r"(?m)^(\d+)\. ", "- ", text), encoding="utf-8")
        self.assert_fails("MS-11.6", "has no numbered rules")

    def test_markdown_that_names_the_organisation(self):
        self.edit("CLAUDE.md", "Rules for a coding agent", "Rules at CatylAI for a coding agent")
        self.assert_fails("MS-15.1", "CLAUDE.md: line 3 names the organisation")


if __name__ == "__main__":
    unittest.main()
