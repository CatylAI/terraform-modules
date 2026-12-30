#!/usr/bin/env python3
"""Audits a Terraform root against the modules of this repository. It reads; it changes nothing.

    python3 scripts/audit_root.py <root>            # tables
    python3 scripts/audit_root.py <root> --json     # the same findings as JSON, and nothing else
    python3 scripts/audit_root.py <root> --strict   # exit 1 when there is a finding

It reports three things:

- every `resource` block in the root, and the modules here that manage that resource type
- every `module` call: whether its source is this repository, the version it pins, and the module's
  current release in .release-please-manifest.json
- the root rules a directory listing can show (MS-7.2, MS-11.2, MS-11.3)

The resource-type-to-module map is read from the modules' own `resource` blocks each run, following
the `_internal` modules they call, so it cannot drift from the code. The current release is the
manifest of the checkout this script runs from, so update that checkout first.

It is an audit, not a gate: exit 0 whatever it finds, unless --strict. Exit 2 means it could not run.
It reads text, not a plan, and docs/guides/auditing-a-root.md lists what that cannot see. Standard
library only.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

sys.dont_write_bytecode = True

from check_invariants import OWN_SOURCE, ROOT

SCHEMA_VERSION = 1
UNRELEASED = "0.0.0"
BLOCK = re.compile(r'(?m)^[ \t]*(resource|module)[ \t]+"([^"]+)"(?:[ \t]+"([^"]+)")?[ \t]*\{')
SOURCE_ATTR = re.compile(r"(?m)^[ \t]*source[ \t]*=[ \t]*(.*?)[ \t]*$")
MODULE_PATH = re.compile(r"//modules/([a-z0-9]+)/([a-z0-9-]+)(?:\?(.*))?$")
OWN_TAG = re.compile(r"^v(\d+)\.(\d+)\.(\d+)$")
ANY_TAG = re.compile(r"^[a-z0-9-]+-v\d+\.\d+\.\d+$")
COMMIT = re.compile(r"^[0-9a-f]{7,40}$")
HEREDOC = re.compile(r"<<-?([A-Za-z_][A-Za-z0-9_]*)[ \t]*\n")
# Statuses of a module call. The first three are findings.
UNPINNED, BEHIND, UNKNOWN = "unpinned", "behind", "unknown-module"
CURRENT, AHEAD, LOCAL, EXTERNAL, UNREADABLE = "current", "ahead", "local", "external", "unreadable"


# --- reading HCL ----------------------------------------------------------------------------------


def blank(text: str) -> str:
    """Replaces comments and heredoc bodies with nothing but their line breaks, so a block quoted in
    either is not read as code and every offset still falls on its own line."""
    out, i, n = [], 0, len(text)
    in_str = False

    def skip(end: int) -> int:
        out.append("\n" * text.count("\n", i, end))
        return end

    while i < n:
        c = text[i]
        if in_str:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 1
            elif c == '"' or c == "\n":
                in_str = False
            i += 1
        elif c == '"':
            in_str = True
            out.append(c)
            i += 1
        elif c == "#" or text.startswith("//", i):
            end = text.find("\n", i)
            i = n if end == -1 else end
        elif text.startswith("/*", i):
            end = text.find("*/", i + 2)
            i = skip(n if end == -1 else end + 2)
        elif (m := HEREDOC.match(text, i)) is not None:
            close = re.compile(rf"(?m)^[ \t]*{m.group(1)}[ \t]*$").search(text, m.end())
            out.append('""')
            i = skip(n if close is None else close.end())
        else:
            out.append(c)
            i += 1
    return "".join(out)


def find_blocks(text: str) -> list[dict]:
    """Every `resource "type" "name" {` and `module "name" {` block of blanked text: its kind, labels,
    line and body."""
    found = []
    for m in BLOCK.finditer(text):
        kind, first, second = m.groups()
        if (kind == "resource") != (second is not None):
            continue
        depth, i, in_str = 1, m.end(), False
        while i < len(text) and depth:
            c = text[i]
            if in_str:
                if c == "\\":
                    i += 1
                elif c == '"':
                    in_str = False
            elif c == '"':
                in_str = True
            else:
                depth += {"{": 1, "}": -1}.get(c, 0)
            i += 1
        found.append(
            {"kind": kind, "labels": (first, second), "line": text.count("\n", 0, m.start()) + 1, "body": text[m.end() : i - 1]}
        )
    return found


def tf_files(directory: Path) -> list[Path]:
    return sorted(p for p in directory.rglob("*.tf") if ".terraform" not in p.relative_to(directory).parts)


# --- the modules repository -----------------------------------------------------------------------


def source_of(body: str) -> str | None:
    """A module call's source when it is a plain string, else None."""
    m = SOURCE_ATTR.search(body)
    literal = re.fullmatch(r'"([^"$%]*)"', m.group(1)) if m else None
    return literal.group(1) if literal else None


def declared_types(module: Path, seen: set[Path] | None = None) -> set[str]:
    """The resource types a module manages: its own `resource` blocks, and those of every module it
    calls by a relative path (the `_internal` ones)."""
    seen = set() if seen is None else seen
    module = module.resolve()
    if module in seen or not module.is_dir():
        return set()
    seen.add(module)
    types: set[str] = set()
    for f in sorted(module.glob("*.tf")):
        for block in find_blocks(blank(f.read_text(encoding="utf-8"))):
            if block["kind"] == "resource":
                types.add(block["labels"][0])
            elif (source_of(block["body"]) or "").startswith("."):
                types |= declared_types(module / source_of(block["body"]), seen)
    return types


def adoption_link(module_dir: Path, key: str) -> str:
    """The module's README on GitHub, at its "Adopting ..." section when it has one."""
    url = f"https://{OWN_SOURCE}/tree/main/modules/{key}"
    readme = module_dir / "README.md"
    heading = re.search(r"(?m)^##[ \t]+(Adopting\b.*?)[ \t]*$", readme.read_text(encoding="utf-8")) if readme.is_file() else None
    if not heading:
        return url
    slug = re.sub(r"[^a-z0-9 -]", "", heading.group(1).lower()).replace(" ", "-")
    return f"{url}#{slug}"


def source_line(key: str, version: str) -> str:
    return f"git::https://{OWN_SOURCE}.git//modules/{key}?ref={key.replace('/', '-')}-v{version}"


def catalogue(repo: Path) -> dict[str, dict]:
    """Every module in the release manifest, keyed `<provider>/<name>`: its current release, the source
    line that pins it, its adoption section and the resource types it manages."""
    manifest = json.loads((repo / ".release-please-manifest.json").read_text(encoding="utf-8"))
    modules = {}
    for path, version in sorted(manifest.items()):
        key = path.removeprefix("modules/")
        released = version != UNRELEASED
        modules[key] = {
            "version": version if released else None,
            "source": source_line(key, version) if released else None,
            "adoption": adoption_link(repo / path, key),
            "types": declared_types(repo / path),
        }
    return modules


# --- the root -------------------------------------------------------------------------------------


def version_tuple(text: str) -> tuple[int, ...]:
    return tuple(map(int, text.split(".")))


def classify(source: str | None, modules: dict[str, dict]) -> dict:
    """What a module call's source says: which module of this repository, pinned how."""
    call = {"module": None, "ref": None, "pinned_version": None, "current_version": None, "status": EXTERNAL, "reason": "", "fix": None}
    if source is None:
        return call | {"status": UNREADABLE, "reason": "the source is missing or is not a plain string, so it was not read"}
    # As tf.sh reads it: GitHub ignores case, and the ssh form writes the host as github.com:<owner>.
    norm = source.lower().replace("github.com:", "github.com/")
    if not re.search(re.escape(OWN_SOURCE.lower()) + r"(?:\.git)?(?:$|[/?])", norm):
        return call | ({"status": LOCAL} if source.startswith(".") else {})
    path = MODULE_PATH.search(source)
    if not path:
        return call | {"status": UNPINNED, "reason": "names this repository but no //modules/<provider>/<name>"}
    key, tag_prefix = f"{path.group(1)}/{path.group(2)}", f"{path.group(1)}-{path.group(2)}-"
    ref = next((part[4:] for part in (path.group(3) or "").split("&") if part.startswith("ref=")), None)
    call |= {"module": key, "ref": ref}
    if key not in modules:
        return call | {"status": UNKNOWN, "reason": f"{key} is not a module in the release manifest"}
    current = modules[key]["version"]
    call |= {"current_version": current, "fix": modules[key]["source"]}
    own = OWN_TAG.match(ref.removeprefix(tag_prefix)) if ref and ref.startswith(tag_prefix) else None
    if not own:
        reason = (
            "no ref, so it follows the default branch" if not ref
            else "another module's tag" if ANY_TAG.match(ref)
            else "a commit, not a release tag" if COMMIT.match(ref)
            else "a branch or another ref, not the module's release tag"
        )  # fmt: skip
        return call | {"status": UNPINNED, "reason": reason}
    pinned = ".".join(own.groups())
    call |= {"pinned_version": pinned}
    if current is None or version_tuple(pinned) > version_tuple(current):
        return call | {"status": AHEAD, "fix": None, "reason": "newer than the manifest this audit read; update the modules checkout"}
    if pinned == current:
        return call | {"status": CURRENT, "fix": None}
    return call | {"status": BEHIND, "reason": f"{current} is released"}


def committed(root: Path, name: str) -> tuple[bool, str]:
    """Whether a file is in the root, and tracked when the root is in a git work tree."""
    if not (root / name).is_file():
        return False, "missing"
    try:
        tracked = subprocess.run(
            ["git", "-C", str(root), "ls-files", "--error-unmatch", "--", name], capture_output=True, text=True, check=False
        )
    except OSError:
        return True, "present; git is not installed, so whether it is committed is unknown"
    if tracked.returncode == 0:
        return True, "committed"
    if "not a git repository" in tracked.stderr:
        return True, "present; the root is not in a git work tree, so whether it is committed is unknown"
    return False, "present but not committed"


def root_rules(root: Path) -> list[dict]:
    rules = []

    def rule(rule_id: str, check: str, ok: bool, detail: str) -> None:
        rules.append({"rule": rule_id, "check": check, "ok": ok, "detail": detail})

    script = (root / "scripts/tf.sh").is_file()
    rule("MS-11.3", "scripts/tf.sh is the entry point", script, "present" if script else "missing; copy it from templates/root-gcp")
    rule("MS-7.2", ".terraform-version pins the CLI", *committed(root, ".terraform-version"))
    rule("MS-7.2", ".terraform.lock.hcl is committed", *committed(root, ".terraform.lock.hcl"))
    setters = [
        f"{f.relative_to(root).as_posix()}:{n}"
        for f in sorted(root.glob("envs/*.tfvars"))
        for n, line in enumerate(blank(f.read_text(encoding="utf-8")).splitlines(), 1)
        if re.match(r"[ \t]*environment[ \t]*=", line)
    ]
    rule("MS-11.2", "no tfvars file sets environment", not setters, f"set at {', '.join(setters)}" if setters else "none does")
    return rules


def audit(root: Path, repo: Path = ROOT) -> dict:
    """The whole report, in the shape --json prints. Lists are in file and line order."""
    modules = catalogue(repo)
    by_type: dict[str, list[str]] = {}
    for key, module in modules.items():
        for rtype in module["types"]:
            by_type.setdefault(rtype, []).append(key)

    resources, calls = [], []
    for f in tf_files(root):
        name = f.relative_to(root).as_posix()
        for block in find_blocks(blank(f.read_text(encoding="utf-8"))):
            at = {"file": name, "line": block["line"]}
            if block["kind"] == "resource":
                rtype, rname = block["labels"]
                covering = by_type.get(rtype, [])
                resources.append(
                    at
                    | {
                        "type": rtype,
                        "name": rname,
                        "covered": bool(covering),
                        "modules": [{"module": k, "source": modules[k]["source"], "adoption": modules[k]["adoption"]} for k in covering],
                    }
                )
            else:
                source = source_of(block["body"])
                calls.append(at | {"name": block["labels"][0], "source": source} | classify(source, modules))

    rules = root_rules(root)
    count = lambda status: sum(c["status"] == status for c in calls)  # noqa: E731
    summary = {
        "resources": len(resources),
        "resources_covered": sum(r["covered"] for r in resources),
        "resources_uncovered": sum(not r["covered"] for r in resources),
        "module_calls": len(calls),
        "module_calls_unpinned": count(UNPINNED),
        "module_calls_behind": count(BEHIND),
        "module_calls_unknown": count(UNKNOWN),
        "root_rules_failed": sum(not r["ok"] for r in rules),
    }
    summary["findings"] = sum(v for k, v in summary.items() if k not in ("resources", "resources_uncovered", "module_calls"))
    return {
        "schema_version": SCHEMA_VERSION,
        "root": str(root),
        "modules_repository": OWN_SOURCE,
        "resources": resources,
        "module_calls": calls,
        "root_rules": rules,
        "summary": summary,
    }


# --- output ---------------------------------------------------------------------------------------


def table(headers: tuple[str, ...], rows: list[tuple[str, ...]]) -> str:
    if not rows:
        return "  (none)"
    widths = [max(len(str(row[i])) for row in [headers, *rows]) for i in range(len(headers))]
    return "\n".join("  " + "  ".join(str(cell).ljust(w) for cell, w in zip(row, widths)).rstrip() for row in [headers, *rows])


def render(report: dict) -> str:
    s = report["summary"]
    dash = lambda value: value or "-"  # noqa: E731
    out = [f"Root: {report['root']}", f"Modules: {report['modules_repository']}", ""]

    out.append(f"Resources written in the root: {s['resources']} ({s['resources_covered']} a module covers, {s['resources_uncovered']} no module covers)")
    rows = [
        (f"{r['file']}:{r['line']}", f"{r['type']}.{r['name']}", ", ".join(m["module"] for m in r["modules"]) or "-")
        for r in report["resources"]
    ]
    out += [table(("LOCATION", "RESOURCE", "MODULE"), rows), ""]

    use = {m["module"]: m for r in report["resources"] for m in r["modules"]}
    if use:
        out.append("Modules to use in their place:")
        for key in sorted(use):
            out += [f"  {key}", f"    source = \"{dash(use[key]['source'])}\"", f"    adopt:   {use[key]['adoption']}"]
        out.append("")

    out.append(f"Module calls: {s['module_calls']} ({s['module_calls_unpinned']} unpinned, {s['module_calls_behind']} behind, {s['module_calls_unknown']} unknown)")
    rows = [
        (f"{c['file']}:{c['line']}", f"module.{c['name']}", dash(c["module"]), dash(c["pinned_version"]), dash(c["current_version"]), c["status"])
        for c in report["module_calls"]
    ]
    out += [table(("LOCATION", "CALL", "MODULE", "PINNED", "CURRENT", "STATUS"), rows), ""]
    notes = [c for c in report["module_calls"] if c["reason"]]
    if notes:
        for c in notes:
            out.append(f"  {c['file']}:{c['line']} module.{c['name']}: {c['status']}: {c['reason']}")
            if c["fix"]:
                out.append(f"    source = \"{c['fix']}\"")
        out.append("")

    out.append(f"Root rules: {s['root_rules_failed']} failed")
    rows = [(r["rule"], r["check"], "ok" if r["ok"] else "FAIL", r["detail"]) for r in report["root_rules"]]
    out += [table(("RULE", "CHECK", "RESULT", "DETAIL"), rows), ""]
    out.append(f"Findings: {s['findings']}")
    return "\n".join(out)


def main(argv: list[str] | None = None, repo: Path = ROOT) -> int:
    parser = argparse.ArgumentParser(description="Audit a Terraform root against the modules of this repository.")
    parser.add_argument("root", type=Path, help="the root's directory, the one that holds main.tf")
    parser.add_argument("--json", action="store_true", help="print the report as JSON instead of tables")
    parser.add_argument("--strict", action="store_true", help="exit 1 when the audit has a finding")
    args = parser.parse_args(argv)
    if not args.root.is_dir():
        print(f"audit_root: {args.root} is not a directory", file=sys.stderr)
        return 2
    report = audit(args.root, repo)
    print(json.dumps(report, indent=2) if args.json else render(report))
    return 1 if args.strict and report["summary"]["findings"] else 0


if __name__ == "__main__":
    sys.exit(main())
