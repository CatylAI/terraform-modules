#!/usr/bin/env python3
"""Print the registry-mirror publish targets as a JSON list of {"path", "ref"} (ADR-0018).

Two modes:

  --released '<json list of module paths>' --sha <commit>
      A release push: each module release-please just released, at the release commit.

  --all [--root <repo root>]
      A backfill: every released module (manifest version above 0.0.0), at its current release
      tag, <component>-v<version>. Publishing is idempotent, so re-running it is safe.
"""

import argparse
import json
import sys
from pathlib import Path


def released_targets(paths_json: str, sha: str) -> list:
    paths = json.loads(paths_json or "[]")
    if not isinstance(paths, list) or not all(isinstance(p, str) for p in paths):
        raise ValueError("--released must be a JSON list of module paths")
    return [{"path": p, "ref": sha} for p in paths]


def all_targets(root: Path) -> list:
    manifest = json.loads((root / ".release-please-manifest.json").read_text())
    config = json.loads((root / "release-please-config.json").read_text())
    targets = []
    for path, version in sorted(manifest.items()):
        if not path.startswith("modules/") or path.startswith("modules/_internal/"):
            continue
        if version == "0.0.0":
            continue
        package = config["packages"].get(path)
        if package is None:
            raise ValueError(f"{path} is in the manifest but has no release-please package")
        targets.append({"path": path, "ref": f"{package['component']}-v{version}"})
    return targets


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--released")
    mode.add_argument("--all", action="store_true")
    parser.add_argument("--sha")
    parser.add_argument("--root", default=".")
    args = parser.parse_args(argv)

    try:
        if args.all:
            targets = all_targets(Path(args.root))
        else:
            if not args.sha:
                parser.error("--released needs --sha")
            targets = released_targets(args.released, args.sha)
    except (ValueError, json.JSONDecodeError) as err:
        print(f"mirror_targets: {err}", file=sys.stderr)
        return 1

    print(json.dumps(targets, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
