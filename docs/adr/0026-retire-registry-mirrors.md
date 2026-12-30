# ADR-0026: Registry mirrors are retired; git tags are the only published form

Status: Accepted
Decided by: Shawn LoPresto, 2026-12-26. Supersedes ADR-0018; amends ADR-0014

## Context

- ADR-0018 published each released module to its own read-only repository,
  `terraform-<registry-provider>-<name>`, so consumers could write a registry source with a
  `version` constraint.
- That is one more repository per module, for as long as modules are added. Eighteen existed on
  the day of this decision, six of them still empty.
- No consumer root used a registry source. Every one pins the git source on this repository
  (ADR-0001).
- The owner is consolidating to one module repository.

## Decision

- **No mirrors.** The `targets` and `mirror` jobs leave `release.yaml`. The splitter, the
  publisher, the target lister and their tests leave `scripts/` and the gate.
- **One address.** A module is consumed as
  `git::https://github.com/<owner>/terraform-modules.git//modules/<provider>/<name>?ref=<provider>-<name>-vX.Y.Z`.
- **Existing mirrors are archived, not deleted.** Their tags stay readable, so anything that did
  pin one keeps resolving. They receive no further releases.
- **ADR-0014's "later, on demand" option is closed.** Reopening it is a new decision.

## Consequences

- A git source takes no `version` constraint. Each consumer pins an exact tag, and a dependency
  bot or a person moves it.
- A module that calls another module does so by relative path inside this repository. There is no
  registry address for it.
- The repository variable `MIRRORS_ENABLED`, the variable `MIRROR_APP_ID` and the secret
  `MIRROR_APP_PRIVATE_KEY` were unused, and so was the GitHub App behind them. The secret and both
  variables were deleted on 2026-12-30; uninstalling the App is a manual step.
- A module released after this change has a higher version here than in its archived mirror.

## Alternatives

- **Keep the mirrors.** Rejected: the repository count grows with every module, for a source form
  nobody used.
- **Move the mirrors to a separate owner.** Rejected: it changes the registry namespace and keeps
  the release job, the App and the per-module setup.
