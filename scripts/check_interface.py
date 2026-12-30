#!/usr/bin/env python3
"""Compares every module's inputs and outputs with its last release (MS-10.6).

    python3 scripts/check_interface.py

Prints each difference and exits 1 when a breaking one is not declared. Breaking means a call that
worked at the last release can now fail, or have a setting silently dropped: an input or output
removed or renamed, a new required input, a type that accepts less, or null no longer accepted.
Changed defaults and validations are printed for the reviewer and never fail.

A break is declared the way release-please reads it: `!` before the colon of a Conventional Commit
subject, or a `BREAKING CHANGE:` line in the body, on a commit since the last release that touches the
module. Pull requests are squashed with their title and body as the message, so on a pull request
those are read instead of the branch's own commits. The title's scope is checked too (MS-10.5).

The last release is the newest tag that is an ancestor of HEAD. The check needs full history and tags,
and fails rather than passes when they are missing. Standard library only. It has its own HCL reader
because the one in check_invariants.py does not know heredocs, which descriptions here use.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

# check_invariants scans the whole repository, so leave it no compiled files to read.
sys.dont_write_bytecode = True

from check_invariants import ROOT, internal_modules, module_id, public_modules, tf_files

DECLARED = re.compile(r"\A\w+(\([^)\n]*\))?!:|^BREAKING[ -]CHANGE: ", re.MULTILINE)

SUBJECT = re.compile(r"(?P<type>[a-z]+)(?:\((?P<scope>[^()\n]+)\))?(?P<breaking>!)?: \S")
# The types release-please puts in a changelog, which is what makes it cut a release.
RELEASING = ("feat", "fix", "perf", "revert", "deps")

# --- HCL: enough to read variable and output blocks ------------------------------------------------

TOKEN = re.compile(
    r"""(?P<skip>[ \t\r]+|(?:\#|//)[^\n]*|/\*.*?\*/)
      | (?P<newline>\n)
      | (?P<heredoc><<-?(?P<tag>\w+)\n.*?^[ \t]*(?P=tag)[ \t]*$)
      | (?P<word>[A-Za-z_][\w-]*|\d[\w.]*)
      | (?P<op>[=!<>]=|=>|&&|\|\||\.\.\.|[^"\s])""",
    re.VERBOSE | re.DOTALL | re.MULTILINE,
)
PAIRS = {"{": "}", "(": ")", "[": "]"}


def string_end(text: str, i: int) -> int:
    """Index just past the string that opens at i. A quote inside ${ } or %{ } opens a nested one."""
    i += 1
    depth = 0
    while i < len(text):
        c = text[i]
        if depth == 0 and c == "\\":
            i += 2
        elif depth == 0 and text.startswith(("$${", "%%{"), i):
            i += 3
        elif text.startswith(("${", "%{"), i):
            depth += 1
            i += 2
        elif c == '"':
            if depth == 0:
                return i + 1
            i = string_end(text, i)
        else:
            if depth:
                depth += {"{": 1, "}": -1}.get(c, 0)
            i += 1
    raise ValueError("unterminated string")


def tokenize(text: str) -> list[str]:
    tokens, i = [], 0
    while i < len(text):
        if text[i] == '"':
            end = string_end(text, i)
            tokens.append(text[i:end])
        else:
            m = TOKEN.match(text, i)
            if not m:
                raise ValueError(f"cannot read {text[i : i + 20]!r}")
            end = m.end()
            if m.lastgroup != "skip" and not m.group("skip"):
                tokens.append(m.group())
        i = end
    return tokens


def tidy(tokens: list[str]) -> list[str]:
    """One expression without layout: inside braces a line break is a comma, elsewhere it is nothing."""
    out: list[str] = []
    stack: list[str] = []
    for t in tokens:
        if t == "\n":
            if not stack or stack[-1] != "{":
                continue
            t = ","
        if t == "," and (not out or out[-1] in ("{", "[", "(", ",")):
            continue
        if t in PAIRS:
            stack.append(t)
        elif t in PAIRS.values():
            stack.pop()
            if out and out[-1] == ",":
                out.pop()
        out.append(t)
    return out


def parse_body(tokens: list[str], i: int = 0) -> tuple[dict, list, int]:
    """Returns the attributes, the nested blocks as (kind, labels, attributes, blocks), and the index
    just past the closing brace."""
    attrs: dict[str, list[str]] = {}
    nested = []
    while i < len(tokens) and tokens[i] != "}":
        if tokens[i] == "\n":
            i += 1
            continue
        name = tokens[i]
        i += 1
        if tokens[i] == "=":
            start = i = i + 1
            depth = 0
            while i < len(tokens) and (depth or tokens[i] not in ("\n", "}")):
                depth += (tokens[i] in PAIRS) - (tokens[i] in PAIRS.values())
                i += 1
            attrs[name] = tidy(tokens[start:i])
        else:
            labels = []
            while tokens[i] != "{":
                labels.append(tokens[i].strip('"'))
                i += 1
            inner, blocks, i = parse_body(tokens, i + 1)
            nested.append((name, labels, inner, blocks))
    return attrs, nested, i + 1


# --- types ------------------------------------------------------------------------------------------


def split(tokens: list[str]) -> list[list[str]]:
    """Splits at the top-level commas."""
    parts: list[list[str]] = [[]]
    depth = 0
    for t in tokens:
        depth += (t in PAIRS) - (t in PAIRS.values())
        if t == "," and depth == 0:
            parts.append([])
        else:
            parts[-1].append(t)
    return [p for p in parts if p]


def parse_type(tokens: list[str]) -> tuple:
    """("string",), ("list", type), ("tuple", [types]) or ("object", {key: (type, required, default)})."""
    kind, rest = tokens[0], tokens[1:]
    if not rest:
        return (kind,)
    inner = rest[1:-1]
    if kind == "tuple":
        return (kind, [parse_type(p) for p in split(inner[1:-1])])
    if kind != "object":
        return (kind, parse_type(inner))
    attributes = {}
    for part in split(inner[1:-1]):
        key, value = part[0].strip('"'), part[2:]
        if value[0] == "optional":
            args = split(value[2:-1])
            attributes[key] = (parse_type(args[0]), False, " ".join(args[1]) if args[1:] else "null")
        else:
            attributes[key] = (parse_type(value), True, None)
    return (kind, attributes)


def compare_types(old: tuple, new: tuple, path: str) -> tuple[list[str], list[str]]:
    """Returns (breaking, other) differences."""
    if old == new:
        return [], []
    if new[0] == "any" or (new[0] == "string" and old[0] in ("number", "bool")):
        return [], [f"{path}: type widened from {old[0]} to {new[0]}"]
    if old[0] != new[0]:
        return [f"{path}: type changed from {old[0]} to {new[0]}"], []
    if old[0] == "tuple":
        return [f"{path}: tuple changed"], []
    if old[0] != "object":
        return compare_types(old[1], new[1], f"{path}[*]")

    breaking, other = [], []
    for key, (old_type, old_required, old_default) in old[1].items():
        at = f"{path}.{key}"
        if key not in new[1]:
            # Terraform drops an unknown attribute without a word, so the caller's setting is lost.
            breaking.append(f"{at}: removed or renamed")
            continue
        new_type, new_required, new_default = new[1][key]
        if new_required and not old_required:
            breaking.append(f"{at}: now required")
        elif old_required and not new_required:
            other.append(f"{at}: now optional")
        elif old_default != new_default:
            other.append(f"{at}: default changed from {old_default} to {new_default}")
        inner = compare_types(old_type, new_type, at)
        breaking += inner[0]
        other += inner[1]
    for key, (_, required, _) in new[1].items():
        if key not in old[1]:
            (breaking if required else other).append(f"{path}.{key}: new{' and required' if required else ''}")
    return breaking, other


# --- interfaces -------------------------------------------------------------------------------------


def interface(sources: dict[str, str]) -> tuple[dict, set]:
    """Reads the inputs and output names from {file name: text}."""
    inputs, outputs = {}, set()
    for name, text in sources.items():
        try:
            _, blocks, _ = parse_body(tokenize(text))
            for kind, labels, attrs, nested in blocks:
                if kind == "output":
                    outputs.add(labels[0])
                elif kind == "variable":
                    inputs[labels[0]] = {
                        "type": parse_type(attrs.get("type", ["any"])),
                        "default": " ".join(attrs["default"]) if "default" in attrs else None,
                        "nullable": attrs.get("nullable") != ["false"],
                        "validations": sorted(" ".join(b[2]["condition"]) for b in nested if b[0] == "validation"),
                    }
        except (ValueError, IndexError, KeyError) as e:
            raise ValueError(f"cannot read {name}: {e}") from e
    return inputs, outputs


def compare(old: tuple[dict, set], new: tuple[dict, set]) -> tuple[list[str], list[str]]:
    """Returns (breaking, other) differences between two interfaces."""
    breaking, other = [], []
    for name, was in old[0].items():
        at = f"input {name}"
        if name not in new[0]:
            breaking.append(f"{at}: removed or renamed")
            continue
        now = new[0][name]
        inner = compare_types(was["type"], now["type"], at)
        breaking += inner[0]
        other += inner[1]
        if now["default"] is None and was["default"] is not None:
            breaking.append(f"{at}: now required")
        elif now["default"] != was["default"]:
            other.append(f"{at}: default changed from {was['default'] or 'none'} to {now['default']}")
        if was["nullable"] and not now["nullable"]:
            # With a default, null now means the default. Without one, null is refused.
            (breaking if now["default"] is None else other).append(f"{at}: no longer accepts null")
        elif now["nullable"] and not was["nullable"]:
            other.append(f"{at}: now accepts null")
        if was["validations"] != now["validations"]:
            counts = f"{len(was['validations'])} before, {len(now['validations'])} now"
            other.append(f"{at}: validation changed ({counts}); breaking if it refuses a value that worked")
    for name, now in new[0].items():
        if name not in old[0]:
            required = now["default"] is None
            (breaking if required else other).append(f"input {name}: new{' and required' if required else ''}")
    breaking += [f"output {n}: removed or renamed" for n in sorted(old[1] - new[1])]
    other += [f"output {n}: new" for n in sorted(new[1] - old[1])]
    return breaking, other


# --- git --------------------------------------------------------------------------------------------


def git(*args: str) -> str:
    return subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True, encoding="utf-8").stdout


def last_release(component: str, tags: list[str]) -> str | None:
    found = []
    for tag in tags:
        m = re.fullmatch(rf"{re.escape(component)}-v(\d+)\.(\d+)\.(\d+)", tag)
        if m:
            found.append((tuple(map(int, m.groups())), tag))
    return max(found)[1] if found else None


def released_sources(tag: str, path: str) -> dict[str, str]:
    names = git("ls-tree", "--name-only", tag, "--", f"{path}/").splitlines()
    return {n: git("show", f"{tag}:{n}") for n in names if n.endswith(".tf")}


def pull_request() -> dict | None:
    if os.environ.get("GITHUB_EVENT_NAME") != "pull_request":
        return None
    return json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))["pull_request"]


def declared(tag: str, path: str, pr: dict | None) -> bool:
    if pr and DECLARED.search(f"{pr['title']}\n\n{pr['body'] or ''}"):
        return True
    head = pr["base"]["sha"] if pr else "HEAD"
    messages = git("log", "-z", "--format=%B", f"{tag}..{head}", "--", path).split("\0")
    return any(DECLARED.search(m.strip()) for m in messages)


def title_problems(title: str, changed: list[str]) -> list[str]:
    """MS-10.5: the scope of a releasing title names the modules whose files changed, and no other."""
    m = SUBJECT.match(title)
    if not m:
        return ["not a Conventional Commit: <type>(<scope>): <what changed>"]
    if m["type"] not in RELEASING and not m["breaking"]:
        return []
    scope = {s.strip() for s in (m["scope"] or "").split(",")}
    touched, refreshed = set(), set()
    for module in public_modules():
        prefix = f"{module.relative_to(ROOT).as_posix()}/"
        files = {f.removeprefix(prefix) for f in changed if f.startswith(prefix)}
        if files:
            (refreshed if files == {".context-digest"} else touched).add(module_id(module))
    problems = [f"scope does not name {name}, which this changes" for name in sorted(touched - scope)]
    if refreshed and not touched and not scope & (refreshed | {d.name for d in internal_modules()}):
        problems.append("scope names no module; use the one changed under modules/_internal")
    others = {module_id(d) for d in public_modules()} - touched - refreshed
    return problems + [f"scope names {name}, which this does not change" for name in sorted(scope & others)]


def main() -> int:
    if git("rev-parse", "--is-shallow-repository").strip() != "false":
        print("interface: this clone is shallow, so the last releases are unknown; run git fetch --unshallow --tags")
        return 1
    tags = git("tag", "--merged", "HEAD").splitlines()
    pr = pull_request()
    failed = compared = 0
    if pr:
        # CI checks out the merge of the pull request into main, so its first parent is what main holds
        # now. The event's base can be older, and would count other people's changes as this one's.
        merged = len(git("log", "-1", "--format=%P").split()) == 2
        base = "HEAD^1" if merged else f"{pr['base']['sha']}..."
        changed = git("diff", "--name-only", "--no-renames", *([base, "HEAD"] if merged else [base])).splitlines()
        problems = title_problems(pr["title"], changed)
        for problem in problems:
            print(f"FAIL  title (MS-10.5): {problem}")
        if problems:
            print("After editing the title, push again: a re-run still sees the old one.")
            return 1
        print("title: ok")
    else:
        print("title: not checked, because this is not a pull request; CI checks it there")
    for module in public_modules():
        path = module.relative_to(ROOT).as_posix()
        tag = last_release(module_id(module), tags)
        if tag is None:
            # One changelog heading is the first release, cut but not tagged yet. More than one means
            # there are tags this clone does not have.
            changelog = module / "CHANGELOG.md"
            text = changelog.read_text(encoding="utf-8") if changelog.exists() else ""
            if len(re.findall(r"(?m)^##+ \[?\d", text)) > 1:
                print(f"FAIL  {path}: released before, but no release tag found; run git fetch --tags")
                failed += 1
            else:
                print(f"new   {path}: no release to compare with")
            continue
        compared += 1
        now = {f.relative_to(ROOT).as_posix(): f.read_text(encoding="utf-8") for f in tf_files(module)}
        breaking, other = compare(interface(released_sources(tag, path)), interface(now))
        if not breaking and not other:
            continue
        undeclared = bool(breaking) and not declared(tag, path, pr)
        failed += undeclared
        print(f"{'FAIL ' if undeclared else 'diff '} {path} since {tag}")
        for line in breaking:
            print(f"        breaking  {line}")
        for line in other:
            print(f"        review    {line}")
    if failed:
        print(
            "\ninterface: undeclared breaking change, or no release to compare with.\n"
            "Keep the old name or default if you can (docs/guides/renaming-and-removal.md). Otherwise put `!`\n"
            "before the colon of the commit subject and of the pull request title, which is what main keeps.\n"
            "After editing only the title, push again: a re-run still sees the old one."
        )
        return 1
    print(f"interface: ok ({compared} module(s) compared with their last release)")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as e:
        print(f"interface: git failed: {e.stderr.strip()}")
        sys.exit(1)
    except ValueError as e:
        print(f"interface: {e}")
        sys.exit(1)
