# ADR-0037: Dashboards are defined once and drawn for Cloud Monitoring and Grafana

Status: Accepted
Decided by: Shawn LoPresto, 2026-12-30 (direction: use Google's own dashboards instead of hosting Grafana,
and keep the two aligned so that Grafana serves for local testing); the design was chosen in the
implementing change

## Context

Hosting Grafana for a handful of services means a container, a sign-in and upgrades. Cloud Monitoring shows
the same metrics with nothing to run, and its charts read PromQL, as Grafana's do. Its dashboards have their
own JSON, though, and `gcp/monitoring` takes that JSON as a file. A second set of files, kept by hand, would
drift from the Grafana modules within weeks.

## Decision

- What a dashboard shows lives in `_internal/service-panels` and `_internal/platform-panels`: each panel's
  title, unit, limits and PromQL. Where a panel goes lives in `_internal/board-layout`. None of them
  creates anything or needs a provider.
- `_internal/grafana-board` and `_internal/gcp-board` only translate, each for one product.
- `gcp/service-dashboard` and `gcp/platform-dashboard` are the Cloud Monitoring counterparts of
  `grafana/service` and `grafana/platform`, and take the same inputs without the alerting ones.
- The Grafana modules with `publish = false` give the same dashboards to a Grafana on a developer's
  machine.
- `.context-digest` follows `_internal` modules that call each other (amends ADR-0012), so a change to the
  layout releases every dashboard module.

## Consequences

- A chart changes in one place, and both products get it in the same release.
- A root that only wants Cloud Monitoring needs no Grafana provider. That matters where the root runs with
  wide permissions: one third-party plugin fewer runs beside them.
- Cloud Monitoring has no period picker, no panel descriptions and one color for a chart's limits. The
  differences are listed in `_internal/gcp-board`.
- The modules create no alerts. Those stay in `gcp/monitoring`, whose thresholds a root must keep equal to
  the dashboard's.

## Alternatives

- **Convert Grafana's JSON with Google's importer.** Rejected: it is a manual step, it reads only dashboards
  on a Prometheus data source, and the result would be a copy.
- **Give the Grafana modules an output in Google's format.** Rejected: every root would then need the
  Grafana provider, even one that has no Grafana.
- **Keep the JSON files in each root.** Rejected for the reason in ADR-0027: every fix would be made once
  per service.
