# ADR-0039: Whether a service without an objective must say so

Status: Proposed
Decided by: pending: the repository owner. Proposed 2026-12-30, with both options open

## Context

The burn-rate tiers are fixed in `_internal/observability` and are not inputs, so every service with an
objective alerts the same way. Whether it has an objective is left to the caller, and nothing says that
this was meant:

| Module | `slo` today | Without it |
|---|---|---|
| `grafana/service` | default `null` | No burn-rate alerts and no error budget |
| `datadog/service` | default `null`; the description says to leave it null outside production | No burn-rate monitors and no SLO |
| `gcp/service-dashboard` | default `null` | No availability or error budget panels. It never alerts |
| `gcp/monitoring` | no such input | The caller writes the burn-rate alerts by hand |

A call with no `slo` passes every check. Forgetting it and deciding against it look the same in the root,
in the plan and in review.

- No live root used the Grafana and Datadog modules on 2026-12-27 (ADR-0027).
- `gcp/service-dashboard` draws live dashboards for a consumer (#129).
- In all three modules `requests` is required, so a caller always has the ratio an objective needs. A job
  or a queue has none, and is not what these modules are for
  ([Objectives and error budgets](../guides/slo-and-error-budgets.md)).

## Options

### A. Keep the objective opt-in, on the record

`slo` stays as it is. The absence is made visible: each README says that no objective means no burn-rate
alerts, and an output such as `has_objective` lets a root or an audit list the services without one.

- **Costs:** a forgotten objective still passes. Someone has to read the output, and nobody is made to.
  The new output is a minor release of the modules that get it.
- **Gains:** no caller changes. A root outside production needs no extra line.
- **Rule it would add:** "A service module's objective is optional. A module without one returns that
  fact as an output. **[test]**"

### B. Make the absence explicit

`slo` has no default. The caller passes an objective, or states that there is none and why, in the shape
of an MS-5.3 opening:

```hcl
slo = { target_pct = 99.5, low_traffic = true }
slo = { none = { justification = "Internal tool with one user; the uptime check is enough." } }
```

- **Costs:** a breaking change to each module it covers, with a `!` and a new required input. Every root
  outside production writes a justification, and a reason that is copied from root to root says little.
  The reason lives only in the root, as with other openings that have nowhere to write it.
- **Gains:** a forgotten objective fails the plan with a message that names what to supply. Review sees
  the reason.
- **Rule it would add:** "A module that alerts on a service's requests requires an objective, or a
  justification of at least 20 characters for having none. **[test]**"

## Recommendation

**B, for `grafana/service` and `datadog/service`. A, for `gcp/service-dashboard`.**

- The two alerting modules are where a missing objective is a missing alert.
- They had no live root when ADR-0027 was written, so the breaking change costs least now, and more with
  each root that adopts them.
- `gcp/service-dashboard` alerts on nothing. Making its consumer change would add a line and no
  protection.

The two service modules share their inputs (ADR-0027), so they change in one pull request.

## Decision

None yet. The owner picks A, B or the split above. The change that follows then:

1. records the choice here and sets the status to `Accepted`
2. adds the rule to the standard with its mark
3. for B, changes the modules, with a test that a call without `slo` fails and a migration note

## Consequences

- Until the decision, `slo` stays optional in every module and no interface changes.
- `templates/root-gcp` shows a commented service dashboard with an objective, and links the guide. It is
  correct under either option.

## Alternatives

- **A default objective**, such as 99%. Rejected: a target nobody chose pages people for a promise nobody
  made, and `low_traffic` cannot be guessed.
- **A gate or audit check on roots.** This repository cannot see the roots that use it, and
  `scripts/audit_root.py` is a report that fails nothing. It could list missing objectives under either
  option.
