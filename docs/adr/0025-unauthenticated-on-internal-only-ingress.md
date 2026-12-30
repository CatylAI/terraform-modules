# ADR-0025: The invoker check can also be off behind internal-only ingress

Status: Accepted
Decided by: proposed by the agent session that extended the module; the maintainer accepts it by
merging this change. Amends ADR-0020

## Context

- ADR-0020 lets `gcp/cloud-run-service` turn the invoker check off only with `ingress.public`.
- Some services are reachable only from the VPC and check their own bearer token on every request:
  an LLM gateway with per-user virtual keys, or a small tool server with a service token. Their
  clients send that token in `Authorization`, the header Cloud Run reads the identity token from,
  so they cannot send both without changing the client.
- The module had no way to limit ingress to the project's own network. Its default also admits
  Google Cloud load balancers.

## Decision

- `ingress.internal_only = true` sets `INGRESS_TRAFFIC_INTERNAL_ONLY`. It narrows access, so it
  needs no justification, and it cannot be combined with `ingress.public`.
- `unauthenticated.enabled` is accepted with `ingress.public` or with `ingress.internal_only`. It
  keeps its justification (MS-5.3).
- With the default ingress it still fails the plan: a load balancer could expose the service to
  the internet with neither setting saying so.

## Consequences

- On such a service the network and the service's own token check are the only controls. Any
  workload that can reach it through the VPC can call it, and `invokers` has no effect.
- Prefer `invokers` wherever the client can send an identity token.
