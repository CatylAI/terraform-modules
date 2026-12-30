#!/usr/bin/env python3
"""Tests scripts/audit_root.py on fixture roots written into a throwaway directory, against a
throwaway modules repository with two released modules, one unreleased one and an internal one. The
fixtures are written here and not kept as files, so the gate's own scans do not read them as code."""

import contextlib
import io
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.dont_write_bytecode = True

import audit_root

REPO = "git::https://github.com/CatylAI/terraform-modules.git"
BUCKET = f"{REPO}//modules/gcp/bucket"


def call(name, source):
    return f'module "{name}" {{\n  source = {source}\n}}\n'


class AuditRoot(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        self.repo, self.root = self.tmp / "repo", self.tmp / "root"
        self.write(self.repo / ".release-please-manifest.json", json.dumps({"modules/gcp/bucket": "1.2.0", "modules/gcp/board": "0.3.1", "modules/gcp/new": "0.0.0"}))
        self.write(
            self.repo / "modules/gcp/bucket/main.tf",
            'module "context" {\n  source = "../../_internal/context"\n}\n'
            'resource "google_storage_bucket" "this" {\n  count = 1\n}\n'
            'resource "google_storage_bucket_iam_member" "this" {}\n',
        )
        self.write(self.repo / "modules/gcp/bucket/README.md", "# bucket\n\n## Adopting an existing bucket\n\nText.\n")
        # Not the module's own code: neither file may add a type to the map.
        self.write(self.repo / "modules/gcp/bucket/examples/minimal/main.tf", 'resource "google_kms_crypto_key" "example" {}\n')
        self.write(self.repo / "modules/gcp/bucket/tests/setup/main.tf", 'resource "google_project" "test" {}\n')
        self.write(self.repo / "modules/gcp/board/main.tf", call("board", '"../../_internal/board"'))
        self.write(self.repo / "modules/gcp/board/README.md", "# board\n")
        self.write(self.repo / "modules/gcp/new/main.tf", 'resource "google_new_thing" "this" {}\n')
        self.write(self.repo / "modules/_internal/context/main.tf", "locals {}\n")
        self.write(self.repo / "modules/_internal/board/main.tf", 'resource "google_monitoring_dashboard" "this" {}\n')
        # A root that follows every rule and calls one module at its current release.
        self.write(self.root / "main.tf", call("uploads", f'"{BUCKET}?ref=gcp-bucket-v1.2.0"'))
        self.write(self.root / "scripts/tf.sh", "#!/usr/bin/env bash\n")
        self.write(self.root / ".terraform-version", "1.16.4\n")
        self.write(self.root / ".terraform.lock.hcl", "")
        self.write(self.root / "envs/common.tfvars", 'tenant = "acme"\n')

    def write(self, path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def audit(self):
        return audit_root.audit(self.root, self.repo)

    def only_call(self, source):
        self.write(self.root / "main.tf", call("m", source))
        (found,) = self.audit()["module_calls"]
        return found

    # --- the map --------------------------------------------------------------------------------

    def test_map_comes_from_the_modules_own_resource_blocks(self):
        modules = audit_root.catalogue(self.repo)
        self.assertEqual(modules["gcp/bucket"]["types"], {"google_storage_bucket", "google_storage_bucket_iam_member"})

    def test_map_follows_internal_modules(self):
        self.assertEqual(audit_root.catalogue(self.repo)["gcp/board"]["types"], {"google_monitoring_dashboard"})

    def test_new_resource_type_in_a_module_is_covered_without_another_edit(self):
        self.write(self.root / "extra.tf", 'resource "google_storage_notification" "n" {}\n')
        self.assertFalse(self.audit()["resources"][0]["covered"])
        self.write(self.repo / "modules/gcp/bucket/notify.tf", 'resource "google_storage_notification" "this" {}\n')
        self.assertTrue(self.audit()["resources"][0]["covered"])

    def test_adoption_link_points_at_the_readme_section(self):
        modules = audit_root.catalogue(self.repo)
        self.assertEqual(modules["gcp/bucket"]["adoption"], "https://github.com/CatylAI/terraform-modules/tree/main/modules/gcp/bucket#adopting-an-existing-bucket")
        self.assertEqual(modules["gcp/board"]["adoption"], "https://github.com/CatylAI/terraform-modules/tree/main/modules/gcp/board")

    # --- resources ------------------------------------------------------------------------------

    def test_clean_root_has_no_findings(self):
        report = self.audit()
        self.assertEqual(report["summary"]["findings"], 0, report)
        self.assertEqual(report["resources"], [])
        self.assertEqual([c["status"] for c in report["module_calls"]], ["current"])
        self.assertTrue(all(r["ok"] for r in report["root_rules"]))

    def test_raw_resource_a_module_covers(self):
        self.write(self.root / "storage.tf", '# why\n\nresource "google_storage_bucket" "raw" {\n  name = "acme-${var.x}-}"\n}\n')
        report = self.audit()
        self.assertEqual(
            report["resources"],
            [
                {
                    "file": "storage.tf",
                    "line": 3,
                    "type": "google_storage_bucket",
                    "name": "raw",
                    "covered": True,
                    "modules": [
                        {
                            "module": "gcp/bucket",
                            "source": f"{BUCKET}?ref=gcp-bucket-v1.2.0",
                            "adoption": "https://github.com/CatylAI/terraform-modules/tree/main/modules/gcp/bucket#adopting-an-existing-bucket",
                        }
                    ],
                }
            ],
        )
        self.assertEqual(report["summary"]["findings"], 1)

    def test_raw_resource_no_module_covers_is_listed_and_is_not_a_finding(self):
        self.write(self.root / "other.tf", 'resource "acme_widget" "w" {}\n')
        report = self.audit()
        self.assertEqual([(r["type"], r["covered"], r["modules"]) for r in report["resources"]], [("acme_widget", False, [])])
        self.assertEqual(report["summary"]["resources_uncovered"], 1)
        self.assertEqual(report["summary"]["findings"], 0)

    def test_type_covered_through_an_internal_module(self):
        self.write(self.root / "board.tf", 'resource "google_monitoring_dashboard" "d" {}\n')
        self.assertEqual([m["module"] for m in self.audit()["resources"][0]["modules"]], ["gcp/board"])

    def test_unreleased_module_covers_but_has_no_source_to_write(self):
        self.write(self.root / "new.tf", 'resource "google_new_thing" "n" {}\n')
        (module,) = self.audit()["resources"][0]["modules"]
        self.assertEqual((module["module"], module["source"]), ("gcp/new", None))

    def test_resources_in_a_local_module_of_the_root_are_read(self):
        self.write(self.root / "modules/glue/main.tf", 'resource "google_storage_bucket" "inner" {}\n')
        self.assertEqual([r["file"] for r in self.audit()["resources"]], ["modules/glue/main.tf"])

    def test_comments_heredocs_data_blocks_and_downloaded_modules_are_not_resources(self):
        self.write(
            self.root / "noise.tf",
            '# resource "google_storage_bucket" "a" {}\n'
            '// resource "google_storage_bucket" "b" {}\n'
            '/*\nresource "google_storage_bucket" "c" {}\n*/\n'
            'locals {\n  doc = <<-EOT\nresource "google_storage_bucket" "d" {\n  EOT\n}\n'
            'data "google_storage_bucket" "e" {}\n'
            'resource "acme_widget" "last" {}\n',
        )
        self.write(self.root / ".terraform/modules/x/main.tf", 'resource "google_storage_bucket" "f" {}\n')
        self.assertEqual([(r["name"], r["line"]) for r in self.audit()["resources"]], [("last", 12)])

    # --- module calls ---------------------------------------------------------------------------

    def test_call_behind_the_current_release(self):
        found = self.only_call(f'"{BUCKET}?ref=gcp-bucket-v1.1.9"')
        self.assertEqual(
            found,
            {
                "file": "main.tf",
                "line": 1,
                "name": "m",
                "source": f"{BUCKET}?ref=gcp-bucket-v1.1.9",
                "module": "gcp/bucket",
                "ref": "gcp-bucket-v1.1.9",
                "pinned_version": "1.1.9",
                "current_version": "1.2.0",
                "status": "behind",
                "reason": "1.2.0 is released",
                "fix": f"{BUCKET}?ref=gcp-bucket-v1.2.0",
            },
        )

    def test_versions_compare_as_numbers(self):
        self.write(self.repo / ".release-please-manifest.json", json.dumps({"modules/gcp/bucket": "1.10.0"}))
        self.assertEqual(self.only_call(f'"{BUCKET}?ref=gcp-bucket-v1.9.0"')["status"], "behind")

    def test_unpinned_calls(self):
        cases = {
            f"{BUCKET}?ref=main": "a branch",
            f"{BUCKET}": "no ref",
            f"{BUCKET}?ref=0123abc": "a commit",
            f"{BUCKET}?ref=gcp-board-v0.3.1": "another module's tag",
            f"{BUCKET}?ref=gcp-bucket-v1.2": "a branch or another ref",
            f"{REPO}?ref=gcp-bucket-v1.2.0": "no //modules/<provider>/<name>",
            "git::ssh://git@github.com:catylai/terraform-modules//modules/gcp/bucket?ref=main": "a branch",
        }
        for source, reason in cases.items():
            with self.subTest(source=source):
                found = self.only_call(f'"{source}"')
                self.assertEqual(found["status"], "unpinned")
                self.assertIn(reason, found["reason"])
                self.assertEqual(self.audit()["summary"]["findings"], 1)
        self.assertEqual(self.only_call(f'"{BUCKET}?ref=main"')["fix"], f"{BUCKET}?ref=gcp-bucket-v1.2.0")

    def test_ref_among_other_query_arguments(self):
        self.assertEqual(self.only_call(f'"{BUCKET}?depth=1&ref=gcp-bucket-v1.2.0"')["status"], "current")

    def test_call_newer_than_the_manifest_is_not_a_finding(self):
        found = self.only_call(f'"{BUCKET}?ref=gcp-bucket-v2.0.0"')
        self.assertEqual((found["status"], found["fix"]), ("ahead", None))
        self.assertEqual(self.audit()["summary"]["findings"], 0)

    def test_module_this_repository_does_not_have(self):
        found = self.only_call(f'"{REPO}//modules/gcp/gone?ref=gcp-gone-v1.0.0"')
        self.assertEqual((found["status"], found["module"]), ("unknown-module", "gcp/gone"))
        self.assertEqual(self.audit()["summary"]["findings"], 1)

    def test_other_sources_are_listed_and_are_not_findings(self):
        self.assertEqual(self.only_call('"./modules/glue"')["status"], "local")
        self.assertEqual(self.only_call('"terraform-google-modules/network/google"')["status"], "external")
        self.assertEqual(self.only_call('"git::https://github.com/acme/terraform-modules.git//modules/gcp/bucket?ref=main"')["status"], "external")
        self.assertEqual(self.audit()["summary"]["findings"], 0)

    def test_source_that_is_not_a_plain_string_is_reported_unread(self):
        for source in ("var.bucket_module", '"${var.base}//modules/gcp/bucket"'):
            with self.subTest(source=source):
                found = self.only_call(source)
                self.assertEqual((found["status"], found["source"]), ("unreadable", None))

    # --- root rules -----------------------------------------------------------------------------

    def failed_rules(self):
        return [(r["rule"], r["detail"]) for r in self.audit()["root_rules"] if not r["ok"]]

    def test_missing_script_version_file_and_lock_file(self):
        for name in ("scripts/tf.sh", ".terraform-version", ".terraform.lock.hcl"):
            (self.root / name).unlink()
        self.assertEqual([rule for rule, _ in self.failed_rules()], ["MS-11.3", "MS-7.2", "MS-7.2"])
        self.assertEqual(self.audit()["summary"]["findings"], 3)

    def test_environment_set_in_tfvars(self):
        self.write(self.root / "envs/uat.tfvars", '# environment = "x"\nregion = "r"\nenvironment = "uat"\n')
        self.assertEqual(self.failed_rules(), [("MS-11.2", "set at envs/uat.tfvars:3")])

    def test_lock_file_present_but_not_committed(self):
        git = ["git", "-C", str(self.root), "-c", "user.name=t", "-c", "user.email=t@example.com"]
        subprocess.run([*git, "init", "-q"], check=True)
        subprocess.run([*git, "add", ".terraform-version"], check=True)
        self.assertEqual(self.failed_rules(), [("MS-7.2", "present but not committed")])
        subprocess.run([*git, "add", ".terraform.lock.hcl"], check=True)
        self.assertEqual(self.failed_rules(), [])

    # --- the command ----------------------------------------------------------------------------

    def run_main(self, *args):
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()):
            code = audit_root.main([str(self.root), *args], self.repo)
        return code, out.getvalue()

    def dirty(self):
        self.write(self.root / "main.tf", call("uploads", f'"{BUCKET}?ref=main"') + 'resource "google_storage_bucket" "raw" {}\n')

    def test_findings_exit_zero_unless_strict(self):
        self.dirty()
        self.assertEqual(self.run_main()[0], 0)
        self.assertEqual(self.run_main("--strict")[0], 1)

    def test_strict_exits_zero_on_a_clean_root(self):
        self.assertEqual(self.run_main("--strict")[0], 0)

    def test_a_path_that_is_not_a_directory_exits_two(self):
        self.root = self.root / "main.tf"
        self.assertEqual(self.run_main()[0], 2)

    def test_json_output_is_the_report_and_keeps_its_shape(self):
        self.dirty()
        code, out = self.run_main("--json")
        report = json.loads(out)
        self.assertEqual(report, json.loads(json.dumps(self.audit())))
        self.assertEqual(list(report), ["schema_version", "root", "modules_repository", "resources", "module_calls", "root_rules", "summary"])
        self.assertEqual(report["schema_version"], 1)
        self.assertEqual(list(report["resources"][0]), ["file", "line", "type", "name", "covered", "modules"])
        self.assertEqual(list(report["resources"][0]["modules"][0]), ["module", "source", "adoption"])
        self.assertEqual(
            list(report["module_calls"][0]),
            ["file", "line", "name", "source", "module", "ref", "pinned_version", "current_version", "status", "reason", "fix"],
        )
        self.assertEqual(list(report["root_rules"][0]), ["rule", "check", "ok", "detail"])
        self.assertEqual(
            report["summary"],
            {
                "resources": 1,
                "resources_covered": 1,
                "resources_uncovered": 0,
                "module_calls": 1,
                "module_calls_unpinned": 1,
                "module_calls_behind": 0,
                "module_calls_unknown": 0,
                "root_rules_failed": 0,
                "findings": 2,
            },
        )

    def test_table_names_the_module_and_the_fix(self):
        self.dirty()
        _, out = self.run_main()
        for expected in (
            "main.tf:4  google_storage_bucket.raw  gcp/bucket",
            f'source = "{BUCKET}?ref=gcp-bucket-v1.2.0"',
            "adopt:   https://github.com/CatylAI/terraform-modules/tree/main/modules/gcp/bucket#adopting-an-existing-bucket",
            "main.tf:1  module.uploads  gcp/bucket  -       1.2.0    unpinned",
            "Findings: 2",
        ):
            self.assertIn(expected, out)


class ThisRepository(unittest.TestCase):
    """The real modules and the real template, so a change to either that the audit cannot read shows."""

    def test_every_released_module_declares_a_resource_type_and_has_an_adoption_section(self):
        for key, module in audit_root.catalogue(audit_root.ROOT).items():
            with self.subTest(module=key):
                self.assertTrue(module["types"])
                self.assertIn("#adopting-", module["adoption"])

    def test_the_template_writes_no_resource_and_pins_its_modules(self):
        report = audit_root.audit(audit_root.ROOT / "templates/root-gcp")
        self.assertEqual(report["resources"], [])
        self.assertTrue(report["module_calls"])
        # The template may trail a release until its pin is moved; it is never unpinned.
        self.assertLessEqual({c["status"] for c in report["module_calls"]}, {"current", "behind"})
        # The template has no lock file: a root commits its own after the first init.
        self.assertEqual([r["check"] for r in report["root_rules"] if not r["ok"]], [".terraform.lock.hcl is committed"])


if __name__ == "__main__":
    unittest.main()
