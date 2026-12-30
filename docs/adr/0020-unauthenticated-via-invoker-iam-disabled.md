# ADR-0020: Unauthenticated Cloud Run turns the invoker check off instead of granting allUsers

Status: Accepted, amended by ADR-0025
Decided by: Shawn LoPresto, 2026-12-08 (approved fitting the module to its first consumer; the
agent session chose the mechanism because the allUsers grant cannot apply in this organization)

## Context

- `gcp/cloud-run-service` implemented `unauthenticated.enabled` as a `roles/run.invoker` grant
  to `allUsers`.
- The CatylAI organization enforces domain-restricted sharing, which rejects any IAM grant to
  `allUsers`. The grant fails at apply.
- The first consumer's site backends are called unauthenticated through Firebase Hosting. They set `invoker_iam_disabled = true` and authenticate every request themselves.

## Decision

- `unauthenticated.enabled = true` sets `invoker_iam_disabled = true` on the service. The module
  no longer creates an `allUsers` binding.
- It stays an MS-5.3 opening: it needs a justification of at least 20 characters and only works
  with `ingress.public`.
- IAM inputs still reject `allUsers` and `allAuthenticatedUsers` (MS-6.4).

## Consequences

- The opening works under domain-restricted sharing, and it is visible on the service itself
  rather than in a separate IAM binding.
- With the check off, Cloud Run ignores `invokers` grants for that service. Each request is
  authenticated only by the service itself, which the justification has to explain.
