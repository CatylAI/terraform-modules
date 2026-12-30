#!/usr/bin/env python3
"""Enforces the [gate] rules of docs/spec/module-standard.md that no off-the-shelf tool checks.

Standard library only. Exit 0 when every rule holds, 1 when any is broken. Each failure names
the rule id, the file and what is wrong, never a value that could be sensitive.

    python3 scripts/check_invariants.py                  # check
    python3 scripts/check_invariants.py --write-digests  # refresh every module's .context-digest

PLATFORM_LIBS_DIR, when set, points at a lib-platform checkout; the environment contract is then
also held equal to its source (ADR-0002).
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

# check_no_internal_identifiers reads the whole repository, so leave it no compiled files.
sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parent.parent
MODULES = ROOT / "modules"
INTERNAL = MODULES / "_internal"
CONTEXT_MODULE = INTERNAL / "context"
PROVIDERS = ("gcp", "github", "gws", "aws", "datadog", "grafana")
REQUIRED_FILES = ("versions.tf", "variables.tf", "outputs.tf", "README.md")
REQUIRED_PUBLIC = ("examples/minimal", "examples/complete", ".context-digest")
LEADING_INPUTS = ("context", "name", "enabled")
CONTEXT_TYPE = (
    "object({ tenant = string environment = string component = string repo = string "
    "labels = optional(map(string), {}) allowed_environments = optional(list(string)) "
    "name_prefix = optional(string) })"
)
# MS-15.1: no organisation-specific value in anything a stranger would copy. The repository's own
# source URL is the one allowed mention.
ORG_STRINGS = re.compile(r"catyl|pimpmynines", re.IGNORECASE)
OWN_SOURCE = "github.com/CatylAI/terraform-modules"
PUBLIC_SUFFIXES = (".tf", ".hcl", ".tfvars", ".tfbackend", ".sh")
# MS-15.1, repository-wide: this repository is public (ADR-0014), so no file may carry the owning
# organisation's infrastructure identifiers. Naming the organisation as owner (CatylAI in a URL, in
# CODEOWNERS or as an ADR's decider) and lib-platform as the contract source are allowed.
INTERNAL_IDS = re.compile(
    r"catylai-[a-z0-9]|gcp-infra|web-catylai|\bcortex\b|homelab|arc-catylai|\bpmn-|pimpmynines"
    r"|state_stacks|aft-networking|ct-management|catyl\.ai",
    re.IGNORECASE,
)
# MS-11.6: what a root copied from the template must receive. CLAUDE.md is the agent guidance.
TEMPLATE = "templates/root-gcp"
TEMPLATE_FILES = (
    ".terraform-version",
    "CLAUDE.md",
    "README.md",
    "envs/common.tfvars",
    "locals.tf",
    "main.tf",
    "outputs.tf",
    "providers.tf",
    "scripts/tf.sh",
    "variables.tf",
    "versions.tf",
)
# What the guidance must point at: the index, the pinned source form, the script, where a gap goes.
GUIDANCE_NAMES = (
    f"https://{OWN_SOURCE}/blob/main/docs/index.md",
    f"git::https://{OWN_SOURCE}.git//modules/<provider>/<name>?ref=<provider>-<name>-vX.Y.Z",
    "scripts/tf.sh <env> <command>",
    f"https://{OWN_SOURCE}/issues",
)
ENFORCER = re.compile(r"\((?:review|`scripts/tf\.sh`[^()]*|CI\b[^()]*)\)")
SECRET_NAME = re.compile(r"(password|passwd|secret|token|private_key)", re.IGNORECASE)

failures: list[str] = []


def fail(rule: str, path: Path | str, message: str) -> None:
    rel = path.relative_to(ROOT) if isinstance(path, Path) else path
    failures.append(f"{rule:<8} {rel}: {message}")


# --- a deliberately small HCL reader -------------------------------------------------------------


def strip_comments(text: str) -> str:
    """Removes # and // line comments and /* */ blocks, leaving string contents intact."""
    out, i, n = [], 0, len(text)
    in_str = False
    while i < n:
        c = text[i]
        if in_str:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if c == '"':
                in_str = False
            i += 1
            continue
        if c == '"':
            in_str = True
            out.append(c)
            i += 1
        elif c == "#" or text.startswith("//", i):
            while i < n and text[i] != "\n":
                i += 1
        elif text.startswith("/*", i):
            end = text.find("*/", i + 2)
            i = n if end == -1 else end + 2
        else:
            out.append(c)
            i += 1
    return "".join(out)


def blocks(text: str, kind: str) -> list[tuple[str, str]]:
    """Returns (label, body) for every top-level `kind "label" {` block, braces matched."""
    found = []
    for m in re.finditer(rf'(?m)^{kind}\s+"([^"]+)"\s*(?:"[^"]+"\s*)?\{{', text):
        depth, i = 1, m.end()
        while i < len(text) and depth:
            depth += {"{": 1, "}": -1}.get(text[i], 0)
            i += 1
        found.append((m.group(1), text[m.end() : i - 1]))
    return found


def attr_present(body: str, name: str) -> bool:
    return re.search(rf"(?m)^\s*{name}\s*=", body) is not None


def type_expr(body: str) -> str:
    m = re.search(r"(?m)^\s*type\s*=\s*", body)
    if not m:
        return ""
    i, depth, out = m.end(), 0, []
    while i < len(body):
        c = body[i]
        if c in "({[":
            depth += 1
        elif c in ")}]":
            depth -= 1
        if c == "\n" and depth == 0:
            break
        out.append(c)
        i += 1
    return " ".join("".join(out).split())


def tf_files(directory: Path, recursive: bool = False) -> list[Path]:
    pattern = "**/*.tf" if recursive else "*.tf"
    return sorted(p for p in directory.glob(pattern) if ".terraform" not in p.parts)


def read(path: Path) -> str:
    return strip_comments(path.read_text(encoding="utf-8"))


# --- discovery ------------------------------------------------------------------------------------


def public_modules() -> list[Path]:
    found = []
    for provider in PROVIDERS:
        base = MODULES / provider
        if base.is_dir():
            found += sorted(d for d in base.iterdir() if d.is_dir() and tf_files(d))
    return found


def check_module_paths() -> None:
    """MS-1.2: every Terraform file under modules/ belongs to a module that public_modules() or
    internal_modules() returns. One under a misspelled provider would otherwise be checked by nothing."""
    known = {*public_modules(), *internal_modules()}
    if not public_modules():
        fail("MS-1.2", "modules", "no public module found, so nothing would be checked")
    seen = set()
    for f in tf_files(MODULES, recursive=True):
        parts = f.relative_to(MODULES).parts
        module = MODULES.joinpath(*parts[:2])
        if len(parts) < 3:
            fail("MS-1.2", f, "not in a module; use modules/<provider>/<name>/")
        elif module not in seen:
            seen.add(module)
            if parts[0] not in (*PROVIDERS, "_internal"):
                fail("MS-1.2", module, f"{parts[0]} is not a provider; use one of {', '.join(PROVIDERS)}")
            elif module not in known:
                fail("MS-1.2", module, "has no .tf file at its root, so it is not seen as a module")
            if not re.fullmatch(r"[a-z][a-z0-9]*(-[a-z0-9]+)*", parts[1]):
                fail("MS-1.2", module, "name is not kebab-case")
            elif parts[0] != "_internal" and parts[1].split("-")[0] in (*PROVIDERS, "google"):
                fail("MS-1.2", module, "name repeats the provider; name the thing (gcs-bucket)")


def module_id(module: Path) -> str:
    return f"{module.parent.name}-{module.name}"


# --- digests (MS-10.4, ADR-0012) -----------------------------------------------------------------


def internal_modules() -> list[Path]:
    return sorted(d for d in INTERNAL.iterdir() if d.is_dir() and tf_files(d))


def internal_digest(module: Path) -> str:
    """Hashes every _internal module the module sources, directly or through another one, so a change
    to one of them releases exactly its callers. context is hashed first under its bare file names, the
    rest under their own."""
    called: list[Path] = []
    pending = [module]
    while pending:
        source = "".join(read(f) for f in tf_files(pending.pop()))
        for d in internal_modules():
            if d not in called and re.search(rf'"(?:\.\./\.\./_internal|\.\.)/{re.escape(d.name)}"', source):
                called.append(d)
                pending.append(d)
    called.sort(key=lambda d: (d != CONTEXT_MODULE, d.name))
    h = hashlib.sha256()
    for d in called:
        base = d if d == CONTEXT_MODULE else INTERNAL
        for f in tf_files(d):
            h.update(f.relative_to(base).as_posix().encode() + b"\0")
            h.update(f.read_bytes() + b"\0")
    return h.hexdigest()


def write_digests() -> None:
    for module in public_modules():
        (module / ".context-digest").write_text(internal_digest(module) + "\n", encoding="utf-8")
        print(f"wrote {(module / '.context-digest').relative_to(ROOT)}")


# --- checks ---------------------------------------------------------------------------------------


def check_structure(module: Path, public: bool) -> None:
    for name in REQUIRED_FILES:
        if not (module / name).exists():
            fail("MS-1.4", module, f"missing {name}")
    if not list((module / "tests").glob("*.tftest.hcl")):
        fail("MS-1.4", module, "missing tests/*.tftest.hcl")
    if public:
        for name in REQUIRED_PUBLIC:
            if not (module / name).exists():
                fail("MS-1.4", module, f"missing {name}")


def check_module_code(module: Path, public: bool) -> None:
    files = tf_files(module)
    text = {f: read(f) for f in files}

    for f, body in text.items():
        if re.search(r'(?m)^\s*provider\s+"', body):
            fail("MS-6.5", f, "provider block in a module")
        if re.search(r'(?m)^\s*backend\s+"', body):
            fail("MS-1.1", f, "backend block in a module")
        if "google_service_account_key" in body:
            fail("MS-6.1", f, "creates a service-account key")
        # Strings are stripped first: a description may mention context.environment; code may not.
        if public and re.search(r"\bcontext\.environment\b", re.sub(r'"(?:[^"\\]|\\.)*"', '""', body)):
            fail("MS-3.5", f, "branches on context.environment")

        for name, vbody in blocks(body, "variable"):
            t = type_expr(vbody)
            if not t:
                fail("MS-2.1", f, f"variable {name} has no type")
            elif re.search(r"(^|[(,\s])any($|[),\s])", t):
                fail("MS-2.1", f, f"variable {name} uses any")
            if not attr_present(vbody, "description"):
                fail("MS-2.1", f, f"variable {name} has no description")
            if SECRET_NAME.search(name) and not (
                attr_present(vbody, "ephemeral") or "Secret Manager reference" in vbody
            ):
                fail("MS-6.2", f, f"variable {name} looks like a secret value; take a Secret Manager reference or make it ephemeral")

        for name, obody in blocks(body, "output"):
            if not attr_present(obody, "description"):
                fail("MS-8.1", f, f"output {name} has no description")

    if not public:
        return

    variables_tf = module / "variables.tf"
    if variables_tf.exists():
        declared = blocks(read(variables_tf), "variable")
        names = [n for n, _ in declared]
        if tuple(names[:3]) != LEADING_INPUTS:
            fail("MS-2.2", variables_tf, f"first inputs must be {', '.join(LEADING_INPUTS)}; found {', '.join(names[:3])}")
        ctx = dict(declared).get("context")
        if ctx is not None and type_expr(ctx) != CONTEXT_TYPE:
            fail("MS-2.2", variables_tf, "context type differs from the standard shape")

    calls = [
        (f, b)
        for f, body in text.items()
        for name, b in blocks(body, "module")
        if name == "context"
    ]
    if len(calls) != 1 or '"../../_internal/context"' not in calls[0][1]:
        fail("MS-3.1", module, 'must call module "context" exactly once from ../../_internal/context')
    elif f'"{module_id(module)}"' not in calls[0][1]:
        fail("MS-3.1", module, f'module "context" must pass module = "{module_id(module)}"')

    digest_file = module / ".context-digest"
    if digest_file.exists() and digest_file.read_text(encoding="utf-8").strip() != internal_digest(module):
        fail("MS-10.4", digest_file, "stale; run python3 scripts/check_invariants.py --write-digests")


# MS-2.8: inputs where null is a value of its own, by module, each with the ADR that allows it.
NULL_IS_A_VALUE = {
    "modules/gcp/cloud-run-service": {"execution_environment": "ADR-0038"},
    "modules/gcp/secret": {"version_destroy_ttl": "ADR-0038"},
}


def check_nullable() -> None:
    from check_interface import interface  # imports this file, so it cannot be imported at the top

    unused = {(m, name) for m, names in NULL_IS_A_VALUE.items() for name in names}
    for module in internal_modules() + public_modules():
        key = module.relative_to(ROOT).as_posix()
        try:
            inputs, _ = interface({f.name: f.read_text(encoding="utf-8") for f in tf_files(module)})
        except ValueError as e:
            fail("MS-2.8", module, str(e))
            continue
        for name, v in inputs.items():
            if v["default"] in (None, "null") or not v["nullable"]:
                continue
            adr = NULL_IS_A_VALUE.get(key, {}).get(name)
            unused.discard((key, name))
            if not adr:
                fail("MS-2.8", module, f"variable {name} has a default and accepts null; set nullable = false")
            elif not any(f"`{name}`" in f.read_text(encoding="utf-8") for f in (ROOT / "docs/adr").glob(f"{adr[4:]}-*.md")):
                fail("MS-2.8", module, f"variable {name} accepts null under {adr}, which does not name it")
    for key, name in sorted(unused):
        fail("MS-2.8", key, f"variable {name} no longer needs its entry in NULL_IS_A_VALUE; remove it")


def check_validation_tests() -> None:
    """MS-2.7: an input has at least as many runs that expect it to be refused as it has validations. That
    each run breaks a different validation is for the reviewer: HCL does not say which one failed."""
    from check_interface import parse_body, tokenize  # as in check_nullable

    total = 0
    for module in internal_modules() + public_modules():
        try:
            tests = [parse_body(tokenize(f.read_text(encoding="utf-8")))[1] for f in sorted((module / "tests").glob("*.tftest.hcl"))]
            code = [parse_body(tokenize(f.read_text(encoding="utf-8")))[1] for f in tf_files(module)]
        except (ValueError, IndexError) as e:
            fail("MS-2.7", module, f"cannot read its inputs or tests: {e}")
            continue
        refused = [" ".join(attrs.get("expect_failures", [])) for blocks_ in tests for kind, _, attrs, _ in blocks_ if kind == "run"]
        for kind, labels, _, nested in (b for blocks_ in code for b in blocks_):
            validations = sum(b[0] == "validation" for b in nested) if kind == "variable" else 0
            runs = sum(bool(re.search(rf"\bvar \. {re.escape(labels[0])}(?![\w-])", r)) for r in refused) if validations else 0
            total += validations
            if runs < validations:
                fail("MS-2.7", module, f"variable {labels[0]} has {validations} validation(s) and {runs} run(s) that expect it to fail")
    if not total:
        fail("MS-2.7", "modules", "no validation found, so nothing was checked")


def check_versions() -> None:
    """MS-7.1: floors with a major cap. The standard's own list says which floor each name takes."""
    spec = ROOT / "docs/spec/module-standard.md"
    section = re.search(r"(?ms)^- \*\*MS-7\.1\*\*.*?(?=^- \*\*MS-7\.2\*\*)", spec.read_text(encoding="utf-8"))
    listed = dict(re.findall(r'`(\w+)(?: = ")? ?(>= [\d.]+, < [\d.]+)"?`', section.group(0))) if section else {}
    if not {"required_version", "google", "github"} <= listed.keys():
        fail("MS-7.1", spec, "cannot read the version floors listed under MS-7.1")
        return
    for module in internal_modules() + public_modules():
        text = "\n".join(read(f) for f in tf_files(module))
        found = re.findall(r'(?m)^\s*(required_version)\s*=\s*"([^"]*)"', text)
        if not found:
            fail("MS-7.1", module, "no required_version")
        for start in re.finditer(r"\brequired_providers\s*\{", text):
            providers = re.findall(r"([\w-]+)\s*=\s*\{([^{}]*)\}", text[start.end() :].split("\n  }", 1)[0])
            if not providers:
                fail("MS-7.1", module, "cannot read required_providers")
            for name, body in providers:
                version = re.search(r'\bversion\s*=\s*"([^"]*)"', body)
                found.append((name, version.group(1) if version else "no version"))
        for name, version in found:
            bounds = re.fullmatch(r">= (\d+)\.\d+(?:\.\d+)?, < (\d+)\.0", version)
            if name in listed and version != listed[name]:
                fail("MS-7.1", module, f'{name} is "{version}"; the standard sets "{listed[name]}"')
            elif not bounds or int(bounds.group(2)) != int(bounds.group(1)) + 1:
                fail("MS-7.1", module, f'{name} is "{version}"; use a floor capped at the next major, such as ">= 5.3, < 6.0"')


def check_lock_files() -> None:
    """MS-7.3: .gitignore keeps lock files out, and `git add -f` gets past it."""
    done = subprocess.run(["git", "ls-files", "--", "modules"], cwd=ROOT, capture_output=True, encoding="utf-8")
    tracked = done.stdout.splitlines()
    if not tracked:
        fail("MS-7.3", "modules", "git lists no files here, so lock files cannot be checked")
    for name in tracked:
        if name.endswith(".terraform.lock.hcl"):
            fail("MS-7.3", name, "lock file is tracked; the consumer's is the one that matters")


def check_rule_marks() -> None:
    """Every rule of the standard names what holds it. A section with no numbered rules is one rule."""
    spec = ROOT / "docs/spec/module-standard.md"
    sections = re.split(r"(?m)^## (MS-\d+) .*\n", spec.read_text(encoding="utf-8"))
    if len(sections) == 1:
        fail("standard", spec, "no rules found")
    for section, body in zip(sections[1::2], sections[2::2]):
        rules = re.split(r"(?m)^(?:- \*\*(?:MS-[\d.]+)\*\*|\d+\.) ", body)
        ids = re.findall(r"(?m)^(?:- \*\*MS-([\d.]+)\*\*|(\d+)\.) ", body)
        names = [f"MS-{a}" if a else f"{section}.{b}" for a, b in ids]
        for name, text in zip(names, rules[1:]) if names else [(section, body)]:
            if not re.search(r"\*\*\[(gate|test|review)\]\*\*", text):
                fail("standard", spec, f"{name} has no mark; add **[gate]**, **[test]** or **[review]**")


PILLARS = ("Security", "Reliability", "Cost optimization", "Operational excellence", "Performance", "Sustainability")


def check_readme_sections() -> None:
    for module in public_modules():
        readme = module / "README.md"
        if not readme.exists():
            continue  # MS-1.4 reports it
        written = readme.read_text(encoding="utf-8").split("<!-- BEGIN_TF_DOCS -->")[0]
        parts = re.split(r"(?m)^## (.+)\n", written)
        sections = dict(zip(parts[1::2], parts[2::2]))
        if list(sections)[-1:] != ["Architecture Framework"]:
            fail("MS-13", readme, 'the last written section must be "## Architecture Framework"')
        else:
            for pillar in PILLARS:
                if not re.search(rf"(?m)^\| {pillar} \| *[^| ]", sections["Architecture Framework"]):
                    fail("MS-13", readme, f'the Architecture Framework table has no row for "{pillar}"')
        if not sections.get("Cost shape", "").strip():
            fail("MS-14.5", readme, 'needs a "## Cost shape" section: what is billed, what drives it, which input changes it')


def env_literal(path: Path, pattern: str) -> list[str] | None:
    m = re.search(pattern, path.read_text(encoding="utf-8"))
    if not m:
        return None
    return re.findall(r'"([^"]+)"', m.group(1)) or m.group(1).replace("|", " ").split()


def check_contracts() -> None:
    contracts = sorted((ROOT / "contracts").glob("*.json"))
    for c in contracts:
        raw = c.read_text(encoding="utf-8")
        canonical = json.dumps(json.loads(raw), indent=2, sort_keys=True, ensure_ascii=False) + "\n"
        if raw != canonical:
            fail("contract", c, "not in canonical byte form (two-space, sorted keys, one trailing newline)")

    env_contract = json.loads((ROOT / "contracts/environments.v1.json").read_text(encoding="utf-8"))
    envs = env_contract["environments"]

    holders = {
        CONTEXT_MODULE / "variables.tf": r"coalesce\(var\.context\.allowed_environments,\s*\[([^\]]+)\]\),\s*var\.context\.environment\)",
        ROOT / "templates/root-gcp/variables.tf": r"contains\(\[([^\]]+)\],\s*var\.environment\)",
        ROOT / "templates/root-gcp/scripts/tf.sh": r"\n\s*([a-z| ]+)\)\s*;;\n",
    }
    for path, pattern in holders.items():
        found = env_literal(path, pattern)
        if found != envs:
            fail("ADR-0002", path, f"environment list {found} differs from contracts/environments.v1.json {envs}")

    libs = os.environ.get("PLATFORM_LIBS_DIR")
    if libs:
        source = Path(libs) / env_contract["source"]["path"]
        upstream = json.loads(source.read_text(encoding="utf-8"))
        for key in ("environments", "strict_environments"):
            if upstream.get(key) != env_contract[key]:
                fail("ADR-0002", "contracts/environments.v1.json", f"{key} differs from lib-platform {env_contract['source']['path']}")


def check_public_ready() -> None:
    for base in (MODULES, ROOT / "templates"):
        for f in sorted(base.rglob("*")):
            if not f.is_file() or ".terraform" in f.parts or f.suffix not in PUBLIC_SUFFIXES:
                continue
            for n, line in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
                if ORG_STRINGS.search(line.replace(OWN_SOURCE, "")):
                    fail("MS-15.1", f, f"line {n} names the organisation; use a neutral value (acme, example.com)")


def check_no_internal_identifiers() -> None:
    this_file = Path(__file__).resolve()
    for f in sorted(ROOT.rglob("*")):
        if not f.is_file() or f.resolve() == this_file:
            continue
        if any(part in (".git", ".terraform", ".gate-tmp") for part in f.parts):
            continue
        try:
            text = f.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        for n, line in enumerate(text.splitlines(), 1):
            m = INTERNAL_IDS.search(line)
            if m:
                fail("MS-15.1", f, f"line {n} carries an internal identifier ({m.group(0)!r}); keep it in the private docs repository")


# MS-5.4 / ADR-0011: resources whose provider destroy writes back to a live singleton keep a
# literal prevent_destroy. terraform test can't assert a prevent_destroy refusal (expect_failures
# doesn't catch it), so the gate checks the configuration instead.
REQUIRE_PREVENT_DESTROY = {
    "modules/github/org-settings": (
        "github_organization_settings",
        "github_actions_organization_permissions",
        "github_actions_organization_workflow_permissions",
    ),
    "modules/datadog/platform": ("datadog_logs_index",),
}


# Lifecycle settings terraform test can't assert either, required by name.
REQUIRE_IGNORE_CHANGES = {
    "modules/github/repository-environment": {"github_repository_environment": "can_admins_bypass"},
}


# ADR-0035: ignore_changes takes no variable, so a module that lets the caller choose who owns the
# image declares the resource twice, one ignoring the image and one not. Everything else in the two
# must stay equal, or the choice of owner would change the resource.
TWIN_RESOURCES = {
    "modules/gcp/cloud-run-service": "google_cloud_run_v2_service",
    "modules/gcp/cloud-run-job": "google_cloud_run_v2_job",
}


def check_twin_resources() -> None:
    for module, rtype in TWIN_RESOURCES.items():
        text = "".join(read(f) for f in tf_files(ROOT / module))
        bodies = [b for name, b in blocks(text, "resource") if name == rtype]
        if len(bodies) != 2:
            fail("ADR-0035", module, f"expected two {rtype} blocks, found {len(bodies)}")
            continue
        if sum("ignore_changes" in b for b in bodies) != 1:
            fail("ADR-0035", module, f"exactly one {rtype} block must ignore the image")
        shared = [
            re.sub(r"(?m)^\s*(count\s*=.*|ignore_changes\s*=\s*\[[^\n]*\]\s*)$", "", b).split() for b in bodies
        ]
        if shared[0] != shared[1]:
            fail("ADR-0035", module, f"the two {rtype} blocks differ in more than count and ignore_changes")


def check_prevent_destroy() -> None:
    for module, resource_types in REQUIRE_PREVENT_DESTROY.items():
        text = "".join(read(f) for f in tf_files(ROOT / module))
        for rtype in resource_types:
            bodies = [b for name, b in blocks(text, "resource") if name == rtype]
            if not bodies:
                fail("MS-5.4", module, f"{rtype} not found")
            elif not all(re.search(r"\bprevent_destroy\s*=\s*true\b", b) for b in bodies):
                fail("MS-5.4", module, f"{rtype} must keep a literal prevent_destroy = true (ADR-0011)")
    for module, required in REQUIRE_IGNORE_CHANGES.items():
        text = "".join(read(f) for f in tf_files(ROOT / module))
        for rtype, attr in required.items():
            bodies = [b for name, b in blocks(text, "resource") if name == rtype]
            if not bodies or not all(re.search(rf"ignore_changes\s*=\s*\[[^\]]*\b{attr}\b", b) for b in bodies):
                fail("lifecycle", module, f"{rtype} must keep ignore_changes = [{attr}] (see the comment in main.tf)")


def check_release_config() -> None:
    config = json.loads((ROOT / "release-please-config.json").read_text(encoding="utf-8"))
    manifest = json.loads((ROOT / ".release-please-manifest.json").read_text(encoding="utf-8"))
    packages = config.get("packages", {})
    for module in public_modules():
        key = module.relative_to(ROOT).as_posix()
        if packages.get(key, {}).get("component") != module_id(module):
            fail("MS-10.1", "release-please-config.json", f'{key} needs a package with component "{module_id(module)}"')
        if key not in manifest:
            fail("MS-10.1", ".release-please-manifest.json", f"{key} missing")
    for key in packages:
        if not (ROOT / key).is_dir() or key.startswith("modules/_internal"):
            fail("MS-10.1", "release-please-config.json", f"{key} is not a releasable module")


def check_module_index() -> None:
    """MS-10.10: the two lists a reader finds modules in, docs/index.md by need and the README's table by
    name, hold exactly the released modules. A row names a module by its link, and in the index also by
    its source line, whose tag is the module's own."""
    manifest = json.loads((ROOT / ".release-please-manifest.json").read_text(encoding="utf-8"))
    released = {key.removeprefix("modules/") for key in manifest}
    source = re.compile(rf"`git::https://{re.escape(OWN_SOURCE)}\.git//modules/([\w-]+/[\w-]+)\?ref=([^`\s]+)`")
    for name, link in (("docs/index.md", r"\.\./modules/"), ("README.md", "modules/")):
        path = ROOT / name
        if not path.exists():
            fail("MS-10.10", name, "missing")
            continue
        listed = set()
        for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            row = re.match(rf"\| .*\[`([\w-]+/[\w-]+)`\]\({link}([\w-]+/[\w-]+)/?\) \|", line)
            if not row:
                # A line that names a module without being a row would otherwise go unchecked.
                if (name == "docs/index.md" and "/modules/" in line) or line.startswith("| ["):
                    fail("MS-10.10", name, f"line {n} is not a row of the form | need | [`<provider>/<name>`](link) | ... |")
                continue
            module = row.group(2)
            listed.add(module)
            if module not in released:
                fail("MS-10.10", name, f"line {n} names {module}, which is not a released module")
            if row.group(1) != module:
                fail("MS-10.10", name, f"line {n} shows {row.group(1)} and links to {module}")
            if name != "docs/index.md":
                continue
            pin = source.search(line)
            want = f"{module.replace('/', '-')}-vX.Y.Z"
            if not pin or pin.groups() != (module, want):
                fail("MS-10.10", name, f"line {n} must give the source of {module} with ?ref={want}")
        for module in sorted(released - listed):
            fail("MS-10.10", name, f"no row for {module}; every released module is listed")


ADOPTION_COUNT = re.compile(r"not recorded|(at least )?\d+ \(\d{4}-\d{2}-\d{2}, (#\d+|ADR-\d{4})\)")


def check_adoption() -> None:
    """MS-10.11: docs/adoption.md has one row for each released module, and its counts are counts."""
    name = "docs/adoption.md"
    path = ROOT / name
    if not path.exists():
        fail("MS-10.11", name, "missing")
        return
    manifest = json.loads((ROOT / ".release-please-manifest.json").read_text(encoding="utf-8"))
    released = {key.removeprefix("modules/") for key in manifest}
    listed: set[str] = set()
    for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.startswith("|") or line.startswith(("| Module |", "|---")):
            continue
        cells = [c.strip() for c in line.strip("|").split("|")]
        module = re.fullmatch(r"\[`([\w-]+/[\w-]+)`\]\(\.\./modules/\1\)", cells[0])
        if not module or len(cells) != 4:
            fail("MS-10.11", name, f"line {n} is not a row of the form | [`<provider>/<name>`](link) | consumers | migrations | blocker |")
            continue
        if module.group(1) not in released:
            fail("MS-10.11", name, f"line {n} names {module.group(1)}, which is not a released module")
        if module.group(1) in listed:
            fail("MS-10.11", name, f"line {n} is a second row for {module.group(1)}")
        listed.add(module.group(1))
        for column, cell in (("consumers", cells[1]), ("migrations", cells[2])):
            if not ADOPTION_COUNT.fullmatch(cell):
                fail("MS-10.11", name, f'line {n}: {column} must be "not recorded" or a count such as "2 (2026-12-27, #12)", with no names')
        if not cells[3]:
            fail("MS-10.11", name, f"line {n} does not say what blocks 1.0.0")
    for module in sorted(released - listed):
        fail("MS-10.11", name, f"no row for {module}; every released module is listed")


def check_root_template() -> None:
    """MS-11.6: the template ships its agent guidance, and the guidance stays usable: it names the
    index, the source form, the script and where a gap is filed, every numbered rule names what
    enforces it, and no Markdown in the template names the organisation (MS-15.1)."""
    template = ROOT / TEMPLATE
    for name in TEMPLATE_FILES:
        if not (template / name).is_file():
            fail("MS-11.6", TEMPLATE, f"missing {name}; a root copied from the template would lack it")
    for f in sorted(template.rglob("*.md")):
        for n, line in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
            if ORG_STRINGS.search(line.replace(OWN_SOURCE, "")):
                fail("MS-15.1", f, f"line {n} names the organisation; use a neutral value (acme, example.com)")
    readme = template / "README.md"
    if readme.is_file() and "CLAUDE.md" not in readme.read_text(encoding="utf-8"):
        fail("MS-11.6", readme, "does not mention CLAUDE.md, so the copy steps would leave it behind")
    guidance = template / "CLAUDE.md"
    if not guidance.is_file():
        return
    text = guidance.read_text(encoding="utf-8")
    for needed in GUIDANCE_NAMES:
        if needed not in text:
            fail("MS-11.6", guidance, f"does not name {needed}")
    rules = re.split(r"(?m)^(?=\d+\. )", text)[1:]
    if not rules:
        fail("MS-11.6", guidance, "has no numbered rules")
    for rule in rules:
        # A rule ends at the first unindented line after it.
        body = re.split(r"(?m)^(?=\S)", rule, maxsplit=2)[1]
        if not ENFORCER.search(body):
            number = body.split(".", 1)[0]
            fail("MS-11.6", guidance, f"rule {number} does not name its enforcer: (review), (`scripts/tf.sh` ...) or (CI ...)")


def check_trivyignore() -> None:
    """MS-9.4: every suppression is path-scoped and carries a statement. Parsed without a YAML
    library: each `- id:` entry must be followed, before the next entry, by `paths:` and
    `statement:` keys."""
    path = ROOT / ".trivyignore.yaml"
    if (ROOT / ".trivyignore").exists():
        fail("MS-9.4", ROOT / ".trivyignore", "use .trivyignore.yaml so each suppression is path-scoped")
    if not path.exists():
        return
    entries = re.split(r"(?m)^\s*- id:", path.read_text(encoding="utf-8"))[1:]
    for entry in entries:
        rule = entry.split("\n", 1)[0].strip()
        if not re.search(r"(?m)^\s+paths:\s*$\n\s+- \S", entry):
            fail("MS-9.4", path, f"{rule} is not scoped to paths")
        if not re.search(r"(?m)^\s+statement:\s*\S", entry):
            fail("MS-9.4", path, f"{rule} has no statement")


def check_adr_index() -> None:
    adr_dir = ROOT / "docs/adr"
    index = (adr_dir / "README.md").read_text(encoding="utf-8")
    records = sorted(adr_dir.glob("[0-9][0-9][0-9][0-9]-*.md"))
    if not records:
        fail("ADR", adr_dir, "no decision record found")
    for f in records:
        text = f.read_text(encoding="utf-8")
        status = re.search(r"(?m)^Status: (.+)$", text)
        decided = re.search(r"(?m)^Decided by: *(\S.*)$", text)
        pending = bool(decided) and decided.group(1).startswith("pending")
        if not decided:
            fail("ADR", f, 'has no "Decided by:" line naming who signed it off')
        elif status and pending != (status.group(1).strip() == "Proposed"):
            fail("ADR", f, '"Decided by: pending" goes with "Status: Proposed", and only with it')
        row = re.search(rf"(?m)^\| \[{f.name[:4]}\]\({re.escape(f.name)}\) \| .* \| (.+) \|$", index)
        if not row:
            fail("ADR", f, "has no row in docs/adr/README.md")
        elif not status or status.group(1).strip() != row.group(1).strip():
            fail("ADR", f, "status line differs from its index row")


def main() -> int:
    if "--write-digests" in sys.argv[1:]:
        write_digests()
        return 0

    check_module_paths()
    for module in internal_modules():
        check_structure(module, public=False)
        check_module_code(module, public=False)
    for module in public_modules():
        check_structure(module, public=True)
        check_module_code(module, public=True)
    check_nullable()
    check_validation_tests()
    check_versions()
    check_lock_files()
    check_rule_marks()
    check_readme_sections()
    check_contracts()
    check_public_ready()
    check_no_internal_identifiers()
    check_prevent_destroy()
    check_twin_resources()
    check_release_config()
    check_module_index()
    check_adoption()
    check_root_template()
    check_trivyignore()
    check_adr_index()

    if failures:
        print("\n".join(failures))
        print(f"\ninvariants: {len(failures)} failed")
        return 1
    print(f"invariants: ok ({len(public_modules())} public module(s), contracts, release config, module index, adoption, root template, ADR index)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
