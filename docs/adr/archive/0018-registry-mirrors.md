# ADR-0018: Released modules are published to read-only registry mirrors

Status: Superseded by ADR-0026
Decided by: Shawn LoPresto, 2026-11-30 (directed per-module publication for registry sources and
module-to-module reuse; the agent session that built it chose the mirror design ADR-0014 deferred)

## Context

- Consumers pin modules today as `git::https://github.com/CatylAI/terraform-modules.git//modules/<provider>/<name>?ref=<provider>-<name>-vX.Y.Z`
  (ADR-0001). The source is long, and Terraform cannot apply a version constraint to it.
- A module that calls another module needs a stable, versioned address. A relative path ties both
  to one checkout, and a git source repeats the long form.
- The Terraform Registry publishes a module only from a public GitHub repository named
  `terraform-<PROVIDER>-<NAME>` with plain `x.y.z` tags. This repository holds many modules
  and tags them `<provider>-<name>-vX.Y.Z`.
- ADR-0014 recorded the answer as a later option: a release job that splits each module into a
  read-only mirror.

## Decision

- **Mirrors.** Each released module is published to `terraform-<registry-provider>-<name>` in
  the same owner: `gcp` maps to `google`, `github` to `github`. Consumers write
  `source = "<owner>/<name>/<registry-provider>"` with a `version` constraint.
- **One place to change.** This repository stays the only place modules are changed, reviewed,
  tested and versioned. Mirrors take no issues or pull requests; each mirror's README says so.
- **Split.** `scripts/split_module.py` builds the mirror tree:
  - `_internal/context` is vendored as `modules/context`, and its relative source rewritten.
  - A relative source to another module becomes that module's registry source, pinned
    `~> <major>.<minor>` to its released version. An unreleased target fails the split, so a
    module can depend on another module only after that module is released.
  - Git-tag sources in READMEs and example comments become registry sources, with the module's
    own source set to the version being published.
  - `.context-digest` is dropped.
- **Publish.** After release-please tags a module, the `mirror` job in `release.yaml` runs
  `scripts/push_mirror.sh`. It replaces the mirror's `main` with the split tree and pushes
  `vX.Y.Z`. An existing tag is never moved, so a rerun is a no-op.
- **Off until set up.** The job runs only when the repository variable `MIRRORS_ENABLED` is
  `true`. It needs the mirror repositories, and a GitHub App with contents write on them
  (`MIRROR_APP_ID` variable, `MIRROR_APP_PRIVATE_KEY` secret).
- **Gate.** The splitter's and the publisher's test suites run in `scripts/gate.sh`.
- **Git sources stay valid.** The monorepo tags are unchanged, so existing git-source consumers
  keep working.

## Consequences

- Each new module needs a one-time setup: create its mirror repository and add it to the
  registry. Until then, its releases are not mirrored and the job fails for that module only.
- Context is vendored, not shared, in the mirrors. A change to `_internal/context` still releases
  every dependent module (ADR-0012), so each mirror gets the new copy in its next version.
- Module-to-module references now exist as a pattern: in the monorepo a module may call another
  by relative path, and the mirror carries the registry source.
- The mirror job has not run. Its first real run is the test of the App token, the push and the
  registry import.

## Alternatives

- **One repository per module as the place of change.** Rejected: it multiplies the gate, the
  spec, Dependabot and CI by the number of modules, and spreads one standard across many
  reviews.
- **A private registry (HCP Terraform).** Rejected for now: the modules are public (ADR-0014),
  and the public registry needs no account for consumers.
