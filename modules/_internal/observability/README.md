# _internal/observability

The parts of service monitoring that must not depend on the vendor (ADR-0027): burn-rate alert tiers,
who hears about each priority, and the order of a service dashboard. `datadog/service` and
`grafana/service` both read them from here, so the two backends page on the same condition and show
the same things in the same place. It declares no resources and needs no provider.

| Tier | Burn rate | Long window | Short window | Budget spent (30 days) | Priority |
|---|---|---|---|---|---|
| page-fast | 14.4 | 1 hour | 5 minutes | 2% | 1 |
| page-slow | 6 | 6 hours | 30 minutes | 5% | 1 |
| ticket | 1 | 3 days | 6 hours | 10% | 2 |

These are the [SRE Workbook](https://sre.google/workbook/alerting-on-slos/)'s values. A backend that
cannot look back 3 days (`longest_window_hours = 48`) gets 1.5 over 48 hours, which spends the same 10%.

A service with few requests uses `low_traffic` instead: 3 over 72 hours and 6 hours to page, 1 over
7 days and 24 hours for a ticket. Each has a request floor computed so one failure can never fire it.

A change here changes every module that calls it. Refresh their `.context-digest` in the same change
(`python3 scripts/check_invariants.py --write-digests`), as for `_internal/context` (ADR-0012).

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| service_kind | What the service is: api, tool-server, agent, gateway or frontend. Orders the dashboard, because the signals that matter differ by kind. | `string` | n/a | yes |
| slo | The availability objective and the shape of its burn-rate alerts:   target_pct              share of requests that must succeed, 93.1 to 99.999   window_days             rolling window: 28 or 30, which the burn rates are made for   low_traffic             true for a service with less than a few hundred requests an hour   min_failures            failures a tier needs before it fires; raises the built-in floor, never lowers it   longest_window_hours    longest window the backend can evaluate for a burn-rate alert | ```object({ target_pct = number window_days = number low_traffic = bool min_failures = optional(number, 1) longest_window_hours = optional(number, 72) })``` | n/a | yes |
| routing | Highest priority number that pages a person, and highest that posts to the team channel. Priorities run from 1 (outage) to 4 (informational). reach caps both: page (the default) allows everything, post never pages, none tells nobody. | ```object({ reach = optional(string, "page") page_up_to = optional(number, 1) notify_up_to = optional(number, 2) })``` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| layout | The dashboard for service_kind: an ordered list of { title, blocks }, where blocks are ordered block names. A backend leaves out a block it has no data for, and a group left with none. |
| priorities | Priority 1 to 4, as strings, to severity, pages and notifies. |
| tiers | Burn-rate alert tiers by name: burn_rate, long_minutes, short_minutes, priority, threshold_pct (failed share of requests that is this burn), budget_pct (share of the window's budget spent when it fires) and min_failures (failed requests the long window must hold before the tier may fire). |
<!-- END_TF_DOCS -->
