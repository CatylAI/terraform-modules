#!/usr/bin/env python3
"""Holds the release-please manifest and the pins in the docs to what was really released.

    python3 scripts/check_releases.py

- MS-10.8: a module's version in .release-please-manifest.json is never below its newest release tag.
  Release pull requests all edit that one file, so one built from an older copy puts another module's
  version back. release-please then offers a version that is already tagged.
- MS-10.9: every `?ref=` pin in README.md, a module's README or its examples names the module's current
  release, and release-please is set up to move it with the next one.
- The release workflow runs one at a time and drops no run (MS-10.8).

The newest release is the newest tag that is an ancestor of HEAD, or the newest CHANGELOG.md heading
when that is higher: a release's changelog reaches main a moment before its tag. The check needs full
history and tags, and fails rather than passes when they are missing. Standard library only.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys

sys.dont_write_bytecode = True

from check_interface import git, last_release
from check_invariants import ROOT

MARKER = "x-release-please-version"
PIN = re.compile(r"//(modules/[\w-]+/[\w-]+)\?ref=([^\"\s]+)")
HEADING = re.compile(r"(?m)^##+ \[?(\d+\.\d+\.\d+)\b")
UNRELEASED, FIRST_RELEASE = "0.0.0", "0.1.0"


def version(text: str) -> tuple[int, ...]:
    return tuple(map(int, text.split(".")))


def check_manifest(packages: dict, manifest: dict, tags: list[str]) -> list[str]:
    failures = []
    for path, package in packages.items():
        component = package["component"]
        changelog = ROOT / path / "CHANGELOG.md"
        history = HEADING.findall(changelog.read_text(encoding="utf-8")) if changelog.exists() else []
        history.sort(key=version, reverse=True)
        # Only the newest release may still wait for its tag.
        untagged = [v for v in history[1:] if f"{component}-v{v}" not in tags]
        if untagged:
            failures.append(f"{path}: no tag for released version(s) {', '.join(untagged)}; run git fetch --tags")
            continue
        tag = last_release(component, tags)
        released = history[:1] + ([tag.removeprefix(f"{component}-v")] if tag else [])
        newest = max(released, key=version, default=UNRELEASED)
        if version(manifest[path]) < version(newest):
            failures.append(
                f"{path}: .release-please-manifest.json says {manifest[path]}, but {newest} was released; set it to {newest}"
            )
    return failures


def check_pins(packages: dict, manifest: dict, default_extra: list[str]) -> list[str]:
    owners: dict[str, list[str]] = {}
    for path, package in packages.items():
        for extra in package.get("extra-files", default_extra):
            # As release-please reads it: a leading slash means the repository's root.
            owners.setdefault(extra[1:] if extra.startswith("/") else f"{path}/{extra}", []).append(path)

    failures = []
    marked = set()
    files = [ROOT / "README.md", *ROOT.glob("modules/*/*/README.md"), *ROOT.glob("modules/*/*/examples/**/*.tf")]
    for f in sorted(f for f in files if ".terraform" not in f.parts):
        name = f.relative_to(ROOT).as_posix()
        for n, line in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
            at = f"{name}:{n}"
            pin = PIN.search(line)
            if MARKER in line:
                marked.add(name)
            if not pin:
                if MARKER in line:
                    failures.append(f"{at}: {MARKER} on a line that pins no module")
                continue
            path, ref = pin.groups()
            if path not in packages:
                failures.append(f"{at}: {path} is not a released module")
                continue
            # A new module's snippet names the release it is about to get.
            current = FIRST_RELEASE if manifest[path] == UNRELEASED else manifest[path]
            want = f"{packages[path]['component']}-v{current}"
            if ref != want:
                failures.append(f"{at}: pins {ref}; the current release is {want}")
            if MARKER not in line:
                failures.append(f"{at}: end the line with # {MARKER}, so the next release moves the pin")
            # release-please writes the version of every package that lists the file on every marked line.
            if owners.get(name) != [path]:
                failures.append(f"{at}: release-please-config.json must list the file in extra-files of {path}, and of no other")
    for name, paths in owners.items():
        if name not in marked:
            failures.append(f"release-please-config.json: {paths[0]} lists {name} in extra-files, which has no pin to update")
    return failures


def check_workflow() -> list[str]:
    path = ".github/workflows/release.yaml"
    block = re.search(r"(?m)^concurrency:\n((?:[ \t]+.*\n)+)", (ROOT / path).read_text(encoding="utf-8"))
    settings = set(block.group(1).split("\n")) if block else set()
    missing = {"  group: release", "  cancel-in-progress: false", "  queue: max"} - settings
    return [f"{path}: concurrency needs {line.strip()}" for line in sorted(missing)]


def main() -> int:
    if git("rev-parse", "--is-shallow-repository").strip() != "false":
        print("releases: this clone is shallow, so the releases are unknown; run git fetch --unshallow --tags")
        return 1
    tags = git("tag", "--merged", "HEAD").splitlines()
    config = json.loads((ROOT / "release-please-config.json").read_text(encoding="utf-8"))
    packages = config["packages"]
    manifest = json.loads((ROOT / ".release-please-manifest.json").read_text(encoding="utf-8"))
    if not any(last_release(p["component"], tags) for p in packages.values()):
        print("releases: this clone has no release tags, so the releases are unknown; run git fetch --tags")
        return 1
    failures = [f"MS-10.8  {f}" for f in check_manifest(packages, manifest, tags) + check_workflow()]
    failures += [f"MS-10.9  {f}" for f in check_pins(packages, manifest, config.get("extra-files", []))]
    if failures:
        print("\n".join(failures))
        print(f"\nreleases: {len(failures)} failed")
        return 1
    print(f"releases: ok ({len(packages)} module(s))")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as e:
        print(f"releases: git failed: {e.stderr.strip()}")
        sys.exit(1)
