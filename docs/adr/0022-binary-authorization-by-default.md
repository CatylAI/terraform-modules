# ADR-0022: Compute modules enforce the project's Binary Authorization policy by default

Status: Accepted
Decided by: Shawn LoPresto, 2026-12-09 (direction: "all modules enforce best practice security
defaults"); the mechanism was chosen in the implementing change

## Context

The module audit of 2026-12-09 found that neither `gcp/cloud-run-service` nor `gcp/gke-cluster`
configures Binary Authorization, so nothing stops an unvetted image from being deployed by
whoever holds the deploy role. Binary Authorization has two halves: a per-project policy (which
images are allowed, which attestations are required) and a per-service or per-cluster switch that
makes the platform enforce that policy.

## Decision

- Compute modules turn the switch on by default: Cloud Run sets `binary_authorization.use_default =
  true`, GKE sets `evaluation_mode = "PROJECT_SINGLETON_POLICY_ENFORCE"` (not the deprecated
  `enabled` flag).
- The policy belongs to the project and is managed in that project's root, not in the module.
  A new project's default policy allows every image, so turning the switch on changes nothing
  until the root tightens the policy. Tightening it is then one change in one place, and every
  service already obeys it.
- Each module exposes `binary_authorization = { enabled = optional(bool, true), policy =
  optional(string) }`. Turning it off is an explicit override.
- The prerequisite is the `binaryauthorization.googleapis.com` API, enabled in the project's root
  (through `gcp/project-services`). Each module's README lists it.

## Consequences

- Existing services gain the setting on their next plan; a consumer enables the API in the same
  change.
- Supply-chain enforcement becomes a project-policy change (require attestations from the build
  pipeline) rather than a change to every service.

## Alternatives

- **Default off until a real policy exists.** Rejected: the switch is free while the policy allows
  everything, and defaulting it off means every service must be touched again later.
- **Ship a policy from the module.** Rejected: the policy is project-wide, so two modules would
  fight over it.
