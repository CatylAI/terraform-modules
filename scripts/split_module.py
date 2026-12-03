#!/usr/bin/env python3
"""Build one module's registry mirror tree (ADR-0014, ADR-0018).

    python3 scripts/split_module.py <module-dir> <out-dir> <owner>
    python3 scripts/split_module.py --target <module-dir>     # prints repo=terraform-<p>-<name>

<module-dir> is modules/<provider>/<name>. The mirror is a standalone copy that the Terraform
Registry can publish as <owner>/<name>/<registry-provider>:

- `_internal/context` is vendored as `modules/context`, and every relative source that pointed at
  it is rewritten to the vendored copy.
- A relative source that points at another module in this repository becomes a registry source,
  `<owner>/<name>/<registry-provider>`, pinned with `~> <major>.<minor>` to that module's version
  in `.release-please-manifest.json`. An unreleased (0.0.0) target fails the split.
- Source lines that pin this repository by git tag (README usage, commented example sources)
  become registry sources. The module's own source takes the version being published.
- README links to the monorepo's docs become absolute links to the monorepo.
- `.context-digest` is dropped; it means nothing outside the monorepo.

The version published is the module's version in the manifest. The script prints it on stdout,
and writes nothing outside <out-dir>.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REGISTRY_PROVIDER = {"gcp": "google", "github": "github"}
SOURCE_LINE = re.compile(r'^(?P<indent>\s*)source(?P<pad>\s*)=\s*"(?P<src>[^"]+)"\s*$')
GIT_SOURCE = re.compile(
    r'^(?P<lead>\s*(?:#\s*)?)source(?P<pad>\s*)=\s*"git::https://github\.com/[^/]+/terraform-modules\.git'
    r'//modules/(?P<provider>[a-z]+)/(?P<name>[a-z0-9-]+)\?ref=[a-z0-9-]+-v(?P<version>\d+\.\d+\.\d+)"(?P<tail>.*)$'
)
SEMVER = re.compile(r"^\d+\.\d+\.\d+$")


class SplitError(Exception):
    pass


def manifest_versions(root: Path) -> dict[str, str]:
    return json.loads((root / ".release-please-manifest.json").read_text(encoding="utf-8"))


def registry_source(owner: str, provider: str, name: str) -> str:
    if provider not in REGISTRY_PROVIDER:
        raise SplitError(f"no registry provider for modules/{provider}")
    return f"{owner}/{name}/{REGISTRY_PROVIDER[provider]}"


def rewrite_hcl(text: str, file_dir: Path, module_dir: Path, mirror_file_dir: Path, mirror_root: Path,
                root: Path, owner: str, versions: dict[str, str]) -> str:
    """Rewrite relative module sources in one .tf or .hcl file. file_dir is the file's directory in
    the monorepo; mirror_file_dir is the same directory in the mirror."""
    out: list[str] = []
    for line in text.splitlines(keepends=True):
        m = SOURCE_LINE.match(line.rstrip("\n"))
        if not m or not m.group("src").startswith("."):
            out.append(line)
            continue
        target = (file_dir / m.group("src")).resolve()
        indent, src = m.group("indent"), m.group("src")
        if target == (root / "modules/_internal/context").resolve():
            # A local path must start with ./ or ../, or Terraform reads it as a registry address.
            rel = _relpath(mirror_root / "modules/context", mirror_file_dir).replace("\\", "/")
            out.append(f'{indent}source{m.group("pad")}= "{rel}"\n')
        elif target == module_dir or module_dir in target.parents:
            out.append(line)  # inside the module itself (examples, test fixtures): unchanged
        elif target.parent.parent == (root / "modules").resolve():
            provider, name = target.parent.name, target.name
            key = f"modules/{provider}/{name}"
            version = versions.get(key)
            if version is None:
                raise SplitError(f"{src} points at {key}, which has no release-please package")
            if version == "0.0.0":
                raise SplitError(f"{src} points at {key}, which has not been released")
            major, minor, _ = version.split(".")
            out.append(f'{indent}source  = "{registry_source(owner, provider, name)}"\n')
            out.append(f'{indent}version = "~> {major}.{minor}"\n')
        else:
            raise SplitError(f"{src} resolves outside this repository's modules")
    return "".join(out)


def rewrite_readme(text: str, owner: str, self_key: str = "", self_version: str = "") -> str:
    """Git-tag sources become registry sources. A source for the module being split takes the
    version being published, so a stale pin in the monorepo README is not copied."""
    out: list[str] = []
    for line in text.splitlines(keepends=True):
        m = GIT_SOURCE.match(line.rstrip("\n"))
        if not m:
            out.append(line)
            continue
        lead = m.group("lead")
        version = m.group("version")
        if f'modules/{m.group("provider")}/{m.group("name")}' == self_key and self_version:
            version = self_version
        out.append(f'{lead}source  = "{registry_source(owner, m.group("provider"), m.group("name"))}"{m.group("tail")}\n')
        out.append(f'{lead}version = "{version}"\n')
    return "".join(out)


def _relpath(target: Path, start: Path) -> str:
    import os

    rel = os.path.relpath(target, start)
    return rel if rel.startswith(".") else f"./{rel}"


def split(module: Path, out: Path, owner: str, root: Path = ROOT) -> str:
    module = module.resolve()
    rel = module.relative_to(root.resolve())
    parts = rel.parts
    if len(parts) != 3 or parts[0] != "modules" or parts[1] not in REGISTRY_PROVIDER:
        raise SplitError(f"{rel} is not modules/<provider>/<name>")
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]*", owner):
        raise SplitError(f"owner {owner!r} is not a GitHub owner name")
    versions = manifest_versions(root)
    version = versions.get(rel.as_posix())
    if version is None or not SEMVER.match(version) or version == "0.0.0":
        raise SplitError(f"{rel} has no released version in .release-please-manifest.json")
    if out.exists() and any(out.iterdir()):
        raise SplitError(f"{out} is not empty")

    out.mkdir(parents=True, exist_ok=True)
    ignore = shutil.ignore_patterns(".context-digest", ".terraform", ".terraform.lock.hcl", "*.tfstate*")
    shutil.copytree(module, out, dirs_exist_ok=True, ignore=ignore)
    shutil.copytree(root / "modules/_internal/context", out / "modules/context",
                    ignore=shutil.ignore_patterns(".terraform", ".terraform.lock.hcl", "*.tfstate*", "tests"))

    for src_file in sorted(module.rglob("*")):
        if src_file.suffix not in (".tf", ".hcl") or ".terraform" in src_file.parts:
            continue
        dest = out / src_file.relative_to(module)
        text = rewrite_hcl(src_file.read_text(encoding="utf-8"), src_file.parent, module, dest.parent, out,
                           root.resolve(), owner, versions)
        dest.write_text(rewrite_readme(text, owner, rel.as_posix(), version), encoding="utf-8")  # also fixes commented sources

    readme = out / "README.md"
    if readme.exists():
        notice = (
            f"> Read-only mirror of `modules/{parts[1]}/{parts[2]}` in "
            f"[{owner}/terraform-modules](https://github.com/{owner}/terraform-modules). "
            "Open issues and pull requests there.\n\n"
        )
        body = rewrite_readme(readme.read_text(encoding="utf-8"), owner, rel.as_posix(), version)
        # Links to the monorepo's docs point back at the monorepo.
        body = body.replace("](../../../docs/", f"](https://github.com/{owner}/terraform-modules/blob/main/docs/")
        readme.write_text(notice + body, encoding="utf-8")
    return version


def mirror_repo(module: Path, root: Path = ROOT) -> str:
    """Registry repository name for a module: terraform-<registry-provider>-<name>."""
    parts = module.resolve().relative_to(root.resolve()).parts
    if len(parts) != 3 or parts[0] != "modules" or parts[1] not in REGISTRY_PROVIDER:
        raise SplitError(f"{module} is not modules/<provider>/<name>")
    return f"terraform-{REGISTRY_PROVIDER[parts[1]]}-{parts[2]}"


def main(argv: list[str]) -> int:
    # SPLIT_ROOT points at another checkout of this repository, such as an older release tag
    # checked out beside this one, so this splitter can split modules released before it existed.
    root = Path(os.environ.get("SPLIT_ROOT") or ROOT)
    if len(argv) == 3 and argv[1] == "--target":
        try:
            print(f"repo={mirror_repo(Path(argv[2]), root)}")
        except SplitError as exc:
            print(f"split_module: {exc}", file=sys.stderr)
            return 1
        return 0
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 64
    try:
        print(split(Path(argv[1]), Path(argv[2]), argv[3], root))
    except SplitError as exc:
        print(f"split_module: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
