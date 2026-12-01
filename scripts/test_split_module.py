#!/usr/bin/env python3
"""Tests scripts/split_module.py against a small fake repository built in a temp dir, so no case
depends on the real modules. Run by the gate."""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_module  # noqa: E402

OWNER = "acme"


def write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


class SplitModuleTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name) / "repo"
        self.out = Path(self.tmp.name) / "mirror"
        write(self.root / "modules/_internal/context/main.tf", 'locals { name = "x" }\n')
        write(self.root / "modules/_internal/context/tests/unit.tftest.hcl", "# context tests\n")
        write(self.root / ".release-please-manifest.json", json.dumps({
            "modules/gcp/bucket": "0.2.1",
            "modules/gcp/account": "1.4.0",
            "modules/gcp/draft": "0.0.0",
        }))
        mod = self.root / "modules/gcp/bucket"
        write(mod / "main.tf", 'module "context" {\n  source = "../../_internal/context"\n}\n')
        write(mod / ".context-digest", "abc\n")
        write(mod / "examples/minimal/main.tf",
              '# A consumer sources the module by tag:\n'
              '#   source = "git::https://github.com/acme/terraform-modules.git//modules/gcp/bucket?ref=gcp-bucket-v0.2.1"\n'
              'module "bucket" {\n  source = "../.."\n}\n')
        write(mod / "tests/fixtures/same-apply/main.tf", 'module "bucket" {\n  source = "../../.."\n}\n')
        write(mod / "README.md",
              "# gcp/bucket\n\nIt follows [the module standard](../../../docs/spec/module-standard.md).\n\n"
              "```hcl\nmodule \"b\" {\n"
              '  source = "git::https://github.com/acme/terraform-modules.git//modules/gcp/bucket?ref=gcp-bucket-v0.1.0"\n'
              "}\nmodule \"a\" {\n"
              '  source = "git::https://github.com/acme/terraform-modules.git//modules/gcp/account?ref=gcp-account-v1.3.0"\n'
              "}\n```\n")
        self.module = mod

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def split(self, module: Path | None = None, owner: str = OWNER) -> str:
        return split_module.split(module or self.module, self.out, owner, root=self.root)

    def test_returns_the_manifest_version(self) -> None:
        self.assertEqual(self.split(), "0.2.1")

    def test_vendors_context_and_rewrites_its_source(self) -> None:
        self.split()
        self.assertIn('source = "./modules/context"', (self.out / "main.tf").read_text())
        self.assertTrue((self.out / "modules/context/main.tf").exists())

    def test_leaves_context_tests_and_digest_out(self) -> None:
        self.split()
        self.assertFalse((self.out / "modules/context/tests").exists())
        self.assertFalse((self.out / ".context-digest").exists())

    def test_keeps_sources_inside_the_module(self) -> None:
        self.split()
        self.assertIn('source = "../.."', (self.out / "examples/minimal/main.tf").read_text())
        self.assertIn('source = "../../.."', (self.out / "tests/fixtures/same-apply/main.tf").read_text())

    def test_rewrites_a_reference_to_another_module_as_a_registry_source(self) -> None:
        write(self.module / "iam.tf", 'module "sa" {\n  source = "../account"\n}\n')
        self.split()
        text = (self.out / "iam.tf").read_text()
        self.assertIn('  source  = "acme/account/google"\n', text)
        self.assertIn('  version = "~> 1.4"\n', text)

    def test_refuses_a_reference_to_an_unreleased_module(self) -> None:
        write(self.module / "iam.tf", 'module "d" {\n  source = "../draft"\n}\n')
        with self.assertRaisesRegex(split_module.SplitError, "has not been released"):
            self.split()

    def test_refuses_a_reference_to_a_module_without_a_package(self) -> None:
        write(self.module / "iam.tf", 'module "x" {\n  source = "../unknown"\n}\n')
        with self.assertRaisesRegex(split_module.SplitError, "no release-please package"):
            self.split()

    def test_refuses_a_source_outside_the_modules(self) -> None:
        write(self.module / "iam.tf", 'module "x" {\n  source = "../../../templates/root"\n}\n')
        with self.assertRaisesRegex(split_module.SplitError, "outside"):
            self.split()

    def test_rewrites_git_sources_in_the_readme(self) -> None:
        self.split()
        text = (self.out / "README.md").read_text()
        self.assertTrue(text.startswith("> Read-only mirror of `modules/gcp/bucket`"))
        self.assertIn('  source  = "acme/bucket/google"\n  version = "0.2.1"\n', text)
        self.assertNotIn("git::", text)

    def test_readme_pins_the_published_version_for_its_own_module_only(self) -> None:
        self.split()
        text = (self.out / "README.md").read_text()
        self.assertNotIn('"0.1.0"', text)
        self.assertIn('  source  = "acme/account/google"\n  version = "1.3.0"\n', text)

    def test_readme_links_to_docs_point_at_the_monorepo(self) -> None:
        self.split()
        text = (self.out / "README.md").read_text()
        self.assertIn("](https://github.com/acme/terraform-modules/blob/main/docs/spec/module-standard.md)", text)

    def test_rewrites_commented_git_sources_in_examples(self) -> None:
        self.split()
        text = (self.out / "examples/minimal/main.tf").read_text()
        self.assertIn('#   source  = "acme/bucket/google"\n#   version = "0.2.1"\n', text)
        self.assertNotIn("git::", text)

    def test_refuses_an_unreleased_module(self) -> None:
        draft = self.root / "modules/gcp/draft"
        write(draft / "main.tf", "")
        with self.assertRaisesRegex(split_module.SplitError, "no released version"):
            self.split(draft)

    def test_refuses_a_path_that_is_not_a_module(self) -> None:
        with self.assertRaisesRegex(split_module.SplitError, "modules/<provider>/<name>"):
            self.split(self.root / "modules/_internal/context")

    def test_refuses_a_bad_owner(self) -> None:
        with self.assertRaisesRegex(split_module.SplitError, "owner"):
            self.split(owner="acme/evil")

    def test_mirror_repo_name_uses_the_registry_provider(self) -> None:
        self.assertEqual(split_module.mirror_repo(self.module, root=self.root), "terraform-google-bucket")
        gh = self.root / "modules/github/repository"
        write(gh / "main.tf", "")
        self.assertEqual(split_module.mirror_repo(gh, root=self.root), "terraform-github-repository")

    def test_refuses_a_non_empty_output_dir(self) -> None:
        write(self.out / "stale.tf", "")
        with self.assertRaisesRegex(split_module.SplitError, "not empty"):
            self.split()


if __name__ == "__main__":
    unittest.main(verbosity=1)
