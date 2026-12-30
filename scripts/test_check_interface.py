#!/usr/bin/env python3
"""Tests scripts/check_interface.py in throwaway git repositories, each with one released module."""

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

# Written to trip a careless reader: quotes, braces and # in a heredoc, a nested quote in a template.
INPUTS = '''
variable "name" {
  description = <<-EOT
    An odd " quote, an open { brace and a # that is no comment.
  EOT
  type = string
}

variable "note" { type = string } # one line

variable "size" {
  description = "Size, for example ${join("}", ["a"])}."
  type        = number
  default     = 1
  nullable    = false
}

variable "group" {
  type = object({
    enabled = optional(bool, true)
    count   = optional(number)
    items   = optional(map(object({ id = string })), {})
  })
  default = {}
  validation {
    condition     = var.group.count != 0
    error_message = "group.count must not be 0."
  }
}
'''
OUTPUTS = 'output "id" {\n  description = "Id."\n  value       = null\n}\n'


class Interface(unittest.TestCase):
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
        (self.root / "scripts").mkdir()
        for name in ("check_interface.py", "check_invariants.py"):
            shutil.copy(SCRIPTS / name, self.root / "scripts")
        self.module = self.root / "modules/gcp/thing"
        self.module.mkdir(parents=True)
        self.git("init", "-q", "-b", "main")
        self.write(INPUTS, OUTPUTS)
        self.commit("feat(gcp-thing): add module")
        self.git("tag", "gcp-thing-v0.1.0")

    def git(self, *args, cwd=None):
        done = subprocess.run(["git", *args], cwd=cwd or self.root, env=self.env, check=True, capture_output=True, text=True)
        return done.stdout.strip()

    def write(self, inputs=INPUTS, outputs=OUTPUTS):
        (self.module / "variables.tf").write_text(inputs)
        (self.module / "outputs.tf").write_text(outputs)

    def commit(self, message):
        self.git("add", "-A")
        self.git("commit", "-q", "--allow-empty", "-m", message)

    def check(self, want, *lines, root=None, **env):
        done = subprocess.run(
            [sys.executable, "scripts/check_interface.py"],
            cwd=root or self.root, env={**self.env, **env}, capture_output=True, text=True,
        )
        out = done.stdout + done.stderr
        self.assertEqual(done.returncode, want, out)
        for line in lines:
            self.assertIn(line, out)
        return out

    def edit(self, old, new):
        self.assertIn(old, INPUTS)
        self.write(INPUTS.replace(old, new))

    def pull_request(self, title, body=None):
        event = self.root / "event.json"
        base = self.git("rev-parse", "main")
        event.write_text(json.dumps({"pull_request": {"title": title, "body": body, "base": {"sha": base}}}))
        return {"GITHUB_EVENT_NAME": "pull_request", "GITHUB_EVENT_PATH": str(event)}

    def test_no_difference(self):
        out = self.check(0, "interface: ok (1 module(s)")
        self.assertNotIn("diff ", out)

    def test_layout_and_comments_are_not_differences(self):
        self.edit("object({ id = string })", "object({\n      # the id\n      id = string,\n    })")
        self.assertNotIn("diff ", self.check(0))

    def test_breaking(self):
        cases = {
            "input removed": ('variable "note" { type = string } # one line', "", "input note: removed or renamed"),
            "new required input": ('variable "note"', 'variable "extra" { type = string }\nvariable "note"', "input extra: new and required"),
            "default removed": ("  default     = 1\n", "", "input size: now required"),
            "type narrowed": ("{ type = string }", "{ type = number }", "input note: type changed from string to number"),
            "attribute removed": ("    count   = optional(number)\n", "", "input group.count: removed or renamed"),
            "attribute required": ("optional(number)", "number", "input group.count: now required"),
            "new required attribute": ("{ id = string }", "{ id = string, zone = string }", "input group.items[*].zone: new and required"),
            "nested type narrowed": ("{ id = string }", "{ id = bool }", "input group.items[*].id: type changed"),
            "null refused": ("{ type = string }", "{\n  type     = string\n  nullable = false\n}", "input note: no longer accepts null"),
        }
        for name, (old, new, line) in cases.items():
            with self.subTest(name):
                self.edit(old, new)
                self.check(1, "FAIL  modules/gcp/thing since gcp-thing-v0.1.0", f"breaking  {line}")

    def test_output_removed(self):
        self.write(outputs=OUTPUTS.replace('"id"', '"name"'))
        self.check(1, "breaking  output id: removed or renamed", "review    output name: new")

    def test_reported_but_not_breaking(self):
        cases = {
            "new optional input": ('variable "note"', 'variable "extra" {\n  default = null\n}\nvariable "note"', "input extra: new"),
            "default changed": ("= 1\n", "= 2\n", "input size: default changed from 1 to 2"),
            "attribute default changed": ("optional(bool, true)", "optional(bool, false)", "input group.enabled: default changed from true to false"),
            "new optional attribute": ("optional(number)\n", "optional(number)\n    zone = optional(string)\n", "input group.zone: new"),
            "type widened": ("= number\n", "= string\n", "input size: type widened from number to string"),
            "validation changed": ("count != 0", "count != 1", "input group: validation changed (1 before, 1 now)"),
            "null accepted": ("  nullable    = false\n", "", "input size: now accepts null"),
        }
        for name, (old, new, line) in cases.items():
            with self.subTest(name):
                self.edit(old, new)
                self.check(0, "diff  modules/gcp/thing", f"review    {line}")

    def test_declared_by_a_commit(self):
        for message in ("feat(gcp-thing)!: drop note", "fix: drop note\n\nBREAKING CHANGE: note is gone."):
            with self.subTest(message):
                self.git("reset", "-q", "--hard", "gcp-thing-v0.1.0")
                self.edit('variable "note" { type = string } # one line', "")
                self.commit(message)
                self.check(0, "diff  modules/gcp/thing", "breaking  input note")

    def test_not_declared(self):
        self.edit('variable "note" { type = string } # one line', "")
        self.commit("feat(gcp-thing): drop note\n\nThis is not a BREAKING CHANGE: honest.")
        self.check(1)
        self.git("commit", "-q", "--allow-empty", "-m", "feat!: touches no module")
        self.check(1)

    def test_a_release_ends_the_declaration(self):
        self.edit("= 1\n", "= 2\n")
        self.commit("feat!: new size")
        self.git("tag", "gcp-thing-v0.10.0")
        self.git("tag", "gcp-thing-v0.9.0", "HEAD~1")
        self.edit('variable "note" { type = string } # one line', "")
        self.check(1, "since gcp-thing-v0.10.0")

    def test_pull_request_title_and_body_decide(self):
        self.git("switch", "-q", "-c", "topic")
        self.edit('variable "note" { type = string } # one line', "")
        self.commit("feat(gcp-thing)!: drop note")
        self.check(0)
        # The squash drops the branch's own commit, so its `!` never reaches main.
        self.check(1, **self.pull_request("feat(gcp-thing): drop note"))
        self.check(0, **self.pull_request("feat(gcp-thing)!: drop note"))
        self.check(0, **self.pull_request("feat(gcp-thing): drop note", "Why.\r\n\r\nBREAKING CHANGE: note is gone.\r\n"))

    def test_pull_request_after_a_declared_break_on_main(self):
        self.edit('variable "note" { type = string } # one line', "")
        self.commit("feat(gcp-thing)!: drop note")
        self.git("switch", "-q", "-c", "topic")
        self.commit("chore(main): release gcp-thing 0.2.0")
        self.check(0, **self.pull_request("chore(main): release gcp-thing 0.2.0"))

    def test_title_names_the_modules_it_changes(self):
        for path in ("modules/gcp/other", "modules/_internal/shared"):
            (self.root / path).mkdir(parents=True)
            (self.root / path / "main.tf").write_text("")
        self.commit("feat(gcp-other): add module")
        self.git("switch", "-q", "-c", "topic")

        def titles(want, *cases):
            for title, line in cases:
                with self.subTest(title):
                    self.check(want, line, **self.pull_request(title))

        titles(0, ("docs: no module changed", "title: ok"), ("feat(root-gcp): no module changed", "title: ok"))
        titles(1, ("Update the README", "not a Conventional Commit"), ("fix(gcp-thing): nothing", "names gcp-thing, which this does not change"))

        (self.root / "modules/_internal/shared/main.tf").write_text("# changed\n")
        (self.root / "modules/gcp/other/.context-digest").write_text("new\n")
        self.commit("wip")
        titles(0, ("fix(shared): a", "title: ok"), ("fix(gcp-other): a", "title: ok"))
        titles(1, ("fix: a", "scope names no module"), ("fix(scripts): a", "scope names no module"))

        (self.module / "main.tf").write_text("# changed\n")
        self.commit("wip")
        titles(0, ("fix(gcp-thing): a", "title: ok"), ("fix(gcp-thing, gcp-other)!: a", "title: ok"), ("ci: a", "title: ok"))
        titles(
            1,
            ("fix(gcp-other): a", "does not name gcp-thing"),
            ("fix(thing): a", "does not name gcp-thing"),
            ("fix: a", "does not name gcp-thing"),
            ("refactor!: a", "does not name gcp-thing"),
        )

    def test_title_ignores_what_main_changed_since_the_event(self):
        event = self.pull_request("docs(x)!: a")
        self.git("switch", "-q", "-c", "topic")
        (self.root / "notes.md").write_text("a")
        self.commit("wip")
        self.git("switch", "-q", "main")
        (self.module / "main.tf").write_text("# changed\n")
        self.commit("fix(gcp-thing): a")
        self.git("merge", "-q", "--no-ff", "-m", "merge", "topic")
        self.check(0, "title: ok", **event)

    def test_title_is_reported_as_unchecked_outside_a_pull_request(self):
        self.check(0, "title: not checked, because this is not a pull request")

    def test_unreleased_module_passes(self):
        self.git("tag", "-d", "gcp-thing-v0.1.0")
        self.git("tag", "gcp-thing-extra-v0.1.0")
        self.check(0, "new   modules/gcp/thing")
        (self.module / "CHANGELOG.md").write_text("# Changelog\n\n## 0.1.0 (2026-01-01)\n")
        self.check(0, "new   modules/gcp/thing")

    def test_missing_tags_fail(self):
        self.git("tag", "-d", "gcp-thing-v0.1.0")
        (self.module / "CHANGELOG.md").write_text("## [0.2.0](https://example.com) (x)\n\n## 0.1.0 (x)\n")
        self.check(1, "no release tag found")

    def test_newer_release_elsewhere_is_ignored(self):
        self.git("switch", "-q", "-c", "ahead")
        self.write(INPUTS + 'variable "later" { default = 1 }\n')
        self.commit("feat: later")
        self.git("tag", "gcp-thing-v0.2.0")
        self.git("switch", "-q", "main")
        self.check(0, "interface: ok")

    def test_shallow_clone_fails(self):
        self.commit("chore: more")
        clone = self.root / "clone"
        self.git("clone", "-q", "--depth", "1", f"file://{self.root}", str(clone))
        self.check(1, "clone is shallow", root=clone)

    def test_unreadable_file_fails(self):
        self.write(INPUTS + 'variable "x" {\n  description = "never closed\n')
        self.check(1, "cannot read modules/gcp/thing/variables.tf")


if __name__ == "__main__":
    unittest.main()
