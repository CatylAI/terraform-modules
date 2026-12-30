# ADR-0027: Datadog and Grafana modules share one interface and one provider-neutral core

Status: Accepted
Decided by: Shawn LoPresto, 2026-12-27 (direction: support Datadog as a monitoring provider, and the
same dashboards and alerts in Grafana on Google Cloud, with best practices); the design was chosen in
the implementing change

## Context

A service's dashboard and alerts should mean the same in Datadog and in Grafana. The two products share
no format: Datadog has its own query language, a native SLO and one monitor with a warning level;
Grafana reads PromQL, has no SLO outside its cloud product, and gives each rule one threshold. Written
apart, the two drift: one gets a fix to a burn-rate window that the other never sees.

## Decision

- `datadog` and `grafana` become module providers (MS-1.2). Each has a `service` module, one per
  service, and a `platform` module, one per organization or Grafana.
- What must not differ lives in `_internal/observability`, which creates nothing: the burn-rate tiers
  for an objective, what each priority does (page, post or neither), and the order of the dashboard for
  each kind of service. The vendor modules only translate.
- The two `service` modules take the same inputs wherever the products allow it. An input that exists in
  one only says why in its README.
- Drawing dashboards and rules for Grafana lives in `_internal/grafana-board`, which both Grafana
  modules use.
- `.context-digest` covers every `_internal` module that a module calls, not only `context` (amends
  ADR-0012), so a change to the core releases the monitoring modules and nothing else.
- `gcp/monitoring` stays. It is the choice where Cloud Monitoring alone is enough and there is no
  Grafana to run. `gcp/logging` feeds all three.

The rules every alert follows, in both products:

- **An alert that can never fire is worse than none.** Each module returns its queries, so they can be
  run against live data. Heartbeats fire when their series is gone.
- A ratio has a floor, counted in failures. A floor on requests would hide a small service that fails
  every time. An objective states whether the service has low traffic.
- Only priority 1 pages by default. A root outside production sets `reach = "post"`.
- Every alert says what is wrong, what to do first, and links the runbook.

## Consequences

- Moving a service between the two products changes the module's source and its data source, not its
  thresholds.
- Grafana has no warning level: an early warning is a second alert of a lower priority.
- Grafana has no error budget resource. The dashboard computes the budget from the same query as the
  alerts.
- In Datadog, a failure of the Google integration fires every heartbeat on Google's metrics, because a
  monitor cannot tell a missing series from a missing source. Grafana can (ADR-0028).
- Objectives cover 28 or 30 days. The burn rates are made for about a month.
- A change to a burn-rate window releases both products at once.
- Neither provider is used by a live root yet. The repository owner asked for both on 2026-12-27, so
  they are released as a recorded exception to MS-1.5, at 0.x, and each README states what has not
  been checked against a live account.

## Amendment: when the exception to MS-1.5 ends

Status of this amendment: Proposed, 2026-12-30. The repository owner decides; until then the record above
stands alone.

The exception above has no end. It would end for each of `datadog/service`, `datadog/platform`,
`grafana/service` and `grafana/platform` on its own, in one of two ways:

- **Adopted.** A live root applies the module from a release tag, and each query the module returns has
  been run there against live data. Its row in [adoption](../adoption.md) changes from 0. From then on
  MS-10.3 applies as it does to any module.
- **Withdrawn.** On the review date the module has no live root and no root being built for it. It is
  then removed in the order of [renaming and removing](../guides/renaming-and-removal.md), or the owner
  extends the exception here with a new date and the reason.

**Review date: 2027-03-31**, about three months after the exception was made. Owner: the repository owner.
Until a module is adopted it stays at 0.x.

## Alternatives

- **One module with a `provider` input.** Rejected: Terraform would require both providers to be
  installed and configured in every root, and half the inputs would be ignored in either case.
- **Keep dashboards as exported JSON files.** Rejected: every service would hold a copy, and a fix would
  have to be made in each.
- **Convert Datadog dashboards to Grafana by script.** Rejected: queries do not translate one to one,
  and a query that returns nothing looks like a healthy service.
