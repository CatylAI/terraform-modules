#!/usr/bin/env python3
"""Tests the checks of scripts/check_invariants.py that hold each module to the standard's written rules
(MS-1.2, MS-2.7, MS-2.8, MS-7.1, MS-7.3, MS-13, MS-14.5), the mark on each rule, and the sign-off on each ADR. Each test breaks one rule in a
scratch copy of two real modules."""

import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.dont_write_bytecode = True

import check_invariants

REPO = check_invariants.ROOT
SECRET = "modules/gcp/secret"
SERVICE = "modules/gcp/cloud-run-service"


class ModuleRules(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        for name in ("modules/_internal/context", SECRET, SERVICE, "docs/adr", "docs/spec"):
            shutil.copytree(REPO / name, self.root / name, ignore=shutil.ignore_patterns(".terraform*"))
        paths = {"ROOT": "", "MODULES": "modules", "INTERNAL": "modules/_internal", "CONTEXT_MODULE": "modules/_internal/context"}
        for name, path in paths.items():
            self.addCleanup(setattr, check_invariants, name, getattr(check_invariants, name))
            setattr(check_invariants, name, self.root / path)

    def edit(self, name, old, new):
        text = (self.root / name).read_text(encoding="utf-8")
        self.assertIn(old, text)
        (self.root / name).write_text(text.replace(old, new, 1), encoding="utf-8")

    def assert_fails(self, check, *fragments):
        check_invariants.failures.clear()
        check()
        found = list(check_invariants.failures)
        check_invariants.failures.clear()
        self.assertEqual(len(found), len(fragments), found)
        for line, fragment in zip(found, fragments):
            self.assertIn(fragment, line)

    def test_the_modules_as_they_are_pass(self):
        for check in ("module_paths", "validation_tests", "nullable", "versions", "rule_marks", "readme_sections", "adr_index"):
            with self.subTest(check):
                self.assert_fails(getattr(check_invariants, f"check_{check}"))

    # MS-1.2

    def move(self, old, new):
        (self.root / new).parent.mkdir(parents=True, exist_ok=True)
        (self.root / old).rename(self.root / new)

    def test_unknown_provider_directory(self):
        self.move(SECRET, "modules/google/secret")
        self.assert_fails(check_invariants.check_module_paths, "google is not a provider")

    def test_module_names(self):
        for name, message in (("Secret_Store", "not kebab-case"), ("gcp-secret", "repeats the provider"), ("google-secret", "repeats the provider")):
            with self.subTest(name):
                self.move(SECRET, f"modules/gcp/{name}")
                self.assert_fails(check_invariants.check_module_paths, message)
                self.move(f"modules/gcp/{name}", SECRET)

    def test_terraform_outside_a_module(self):
        (self.root / "modules/gcp/stray.tf").write_text("")
        self.assert_fails(check_invariants.check_module_paths, "not in a module")

    def test_module_with_no_file_at_its_root(self):
        self.move(f"{SECRET}/examples", "modules/gcp/nested/examples")
        self.assert_fails(check_invariants.check_module_paths, "modules/gcp/nested: has no .tf file at its root")

    def test_no_modules_at_all(self):
        shutil.rmtree(self.root / "modules/gcp")
        self.assert_fails(check_invariants.check_module_paths, "no public module found")

    # MS-2.7

    def test_validation_with_no_run_that_expects_it(self):
        self.edit(f"{SECRET}/tests/unit.tftest.hcl", "expect_failures = [var.version_destroy_ttl]", "")
        self.assert_fails(
            check_invariants.check_validation_tests, "version_destroy_ttl has 1 validation(s) and 0 run(s) that expect it to fail"
        )

    def test_second_validation_with_no_run_of_its_own(self):
        extra = '  default     = "86400s"\n\n  validation {\n    condition     = true\n    error_message = "x"\n  }\n'
        self.edit(f"{SECRET}/variables.tf", '  default     = "86400s"\n', extra)
        self.assert_fails(check_invariants.check_validation_tests, "version_destroy_ttl has 2 validation(s) and 1 run(s)")

    def test_unreadable_test_file(self):
        self.edit(f"{SECRET}/tests/unit.tftest.hcl", "expect_failures = [var.version_destroy_ttl]", 'expect_failures = "')
        self.assert_fails(check_invariants.check_validation_tests, "cannot read its inputs or tests")

    def test_no_validation_anywhere(self):
        shutil.rmtree(self.root / "modules")
        (self.root / "modules/_internal").mkdir(parents=True)
        self.assert_fails(check_invariants.check_validation_tests, "no validation found")

    # MS-2.8

    def test_default_that_accepts_null(self):
        self.edit(f"{SECRET}/variables.tf", "  default     = true\n  nullable    = false", "  default     = true")
        self.assert_fails(check_invariants.check_nullable, "variable enabled has a default and accepts null")

    def test_allowed_input_that_no_longer_needs_it(self):
        self.edit(f"{SECRET}/variables.tf", '  default     = "86400s"', '  default     = "86400s"\n  nullable    = false')
        self.assert_fails(check_invariants.check_nullable, "version_destroy_ttl no longer needs its entry")

    def test_allowed_input_whose_record_is_gone(self):
        next((self.root / "docs/adr").glob("0038-*")).unlink()
        self.assert_fails(
            check_invariants.check_nullable, "execution_environment accepts null under ADR-0038", "version_destroy_ttl accepts null under ADR-0038"
        )

    # MS-7.1

    def test_versions(self):
        for old, new, message in (
            (">= 1.14, < 2.0", ">= 1.14", 'required_version is ">= 1.14"'),
            (">= 1.14, < 2.0", ">= 1.10, < 2.0", 'required_version is ">= 1.10, < 2.0"; the standard sets'),
            ('  required_version = ">= 1.14, < 2.0"\n', "", "no required_version"),
            (">= 8.3, < 9.0", "~> 8.3", 'google is "~> 8.3"'),
            ('version = ">= 8.3, < 9.0"', "", 'google is "no version"'),
            ("google = {", "random = {", None),
            ("google = {", "google = { }\n    other = {", 'google is "no version"'),
        ):
            with self.subTest(new or "removed"):
                kept = (self.root / SECRET / "versions.tf").read_text()
                self.edit(f"{SECRET}/versions.tf", old, new)
                self.assert_fails(check_invariants.check_versions, *([message] if message else []))
                (self.root / SECRET / "versions.tf").write_text(kept)

    def test_provider_the_standard_does_not_list(self):
        self.edit(f"{SECRET}/versions.tf", "google = {", "random = {")
        for version in (">= 8.3, < 10.0", ">= 8.3", "= 8.3.0"):
            with self.subTest(version):
                kept = (self.root / SECRET / "versions.tf").read_text()
                self.edit(f"{SECRET}/versions.tf", ">= 8.3, < 9.0", version)
                self.assert_fails(check_invariants.check_versions, "use a floor capped at the next major")
                (self.root / SECRET / "versions.tf").write_text(kept)

    def test_floors_missing_from_the_standard(self):
        self.edit("docs/spec/module-standard.md", "  - `google >= 8.3, < 9.0`\n", "")
        self.assert_fails(check_invariants.check_versions, "cannot read the version floors")

    # MS-7.3

    def test_lock_files(self):
        self.assert_fails(check_invariants.check_lock_files, "git lists no files here")
        lock = f"{SECRET}/.terraform.lock.hcl"
        (self.root / lock).write_text("")
        shutil.copy(REPO / ".gitignore", self.root)
        for args in (["init", "-q"], ["add", "-A"]):
            subprocess.run(["git", *args], cwd=self.root, check=True)
        self.assert_fails(check_invariants.check_lock_files)
        subprocess.run(["git", "add", "-f", lock], cwd=self.root, check=True)
        self.assert_fails(check_invariants.check_lock_files, f"{lock}: lock file is tracked")

    # The mark on each rule

    def test_rule_without_a_mark(self):
        spec = "docs/spec/module-standard.md"
        for old, new, rule in (
            ("source directly. They are not released on their own (MS-10.4). **[review]**", "", "MS-1.3 has"),
            ("**[gate]**: grep for", "grep for", "MS-6.1 has"),
            ("How the rules above deliver each factor. **[review]**", "", "MS-12 has"),
            ("## MS-14 ", "- **MS-13.9** A new rule.\n\n## MS-14 ", "MS-13.9 has"),
        ):
            with self.subTest(rule):
                kept = (self.root / spec).read_text()
                self.edit(spec, old, new)
                self.assert_fails(check_invariants.check_rule_marks, rule)
                (self.root / spec).write_text(kept)

    def test_standard_with_no_rules(self):
        (self.root / "docs/spec/module-standard.md").write_text("# The standard\n")
        self.assert_fails(check_invariants.check_rule_marks, "no rules found")

    # MS-13 and MS-14.5

    def test_readme_sections(self):
        for old, new, message in (
            ("## Architecture Framework", "## Pillars", "the last written section must be"),
            ("<!-- BEGIN_TF_DOCS -->", "## More\n\n<!-- BEGIN_TF_DOCS -->", "the last written section must be"),
            ("| Sustainability |", "| Other |", 'no row for "Sustainability"'),
            ("## Cost shape\n", "## Price\n", "MS-14.5"),
            ("## Cost shape\n", "## Cost shape\n\n## Price\n", "MS-14.5"),
        ):
            with self.subTest(message):
                kept = (self.root / SECRET / "README.md").read_text()
                self.edit(f"{SECRET}/README.md", old, new)
                self.assert_fails(check_invariants.check_readme_sections, message)
                (self.root / SECRET / "README.md").write_text(kept)

    # The sign-off on each ADR

    def test_adr_sign_off(self):
        accepted = "docs/adr/0001-monorepo-per-module-tags.md"
        proposed = "docs/adr/0038-null-as-a-value-of-its-own.md"
        for name, old, new, message in (
            (accepted, "Decided by: ", "Author: ", 'no "Decided by:" line'),
            (accepted, "Decided by: ", "Decided by: pending: ", "goes with"),
            (proposed, "Decided by: pending: ", "Decided by: ", "goes with"),
        ):
            with self.subTest(new):
                kept = (self.root / name).read_text()
                self.edit(name, old, new)
                self.assert_fails(check_invariants.check_adr_index, message)
                (self.root / name).write_text(kept)

    def test_no_records(self):
        for f in (self.root / "docs/adr").glob("0*.md"):
            f.unlink()
        self.assert_fails(check_invariants.check_adr_index, "no decision record found")


if __name__ == "__main__":
    unittest.main()
