# grafana/service

A service's dashboard and alerts in Grafana, read from Google Cloud Monitoring or any Prometheus. It
says what failed, for whom, and since which release, and its alerts say what to do. The same inputs
with [`datadog/service`](../../datadog/service/README.md) give the same view in Datadog. It follows
[the module standard](../../../docs/spec/module-standard.md).

```hcl
module "api_dashboard" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/grafana/service?ref=grafana-service-v0.2.0" # x-release-please-version

  context     = local.context # tenant, environment, component, repo from the root
  name        = "api"
  datasource  = { uid = "google-metrics", project_id = "acme-monitoring" }
  runbook_url = "https://docs.example.com/orders/runbook"

  requests   = { source = "cloud-run", resource = "acme-prod-orders-api", project_id = "acme-prod" }
  thresholds = { latency_p95_ms = 800 }
  slo        = { target_pct = 99.9, low_traffic = true }

  cloud_run     = { service = "acme-prod-orders-api", project_id = "acme-prod" }
  uptime_checks = { site = { check_id = "acme-prod-orders-api-abc123" } }
}
```

## Prerequisites

- Grafana 13 with a data source for the metrics. `grafana/platform` creates the one for Google Cloud
  Monitoring and delivers the alerts: this module only labels them.
- `project_id`'s metrics scope must cover every project named in the inputs.
- For `source = "otel"`, the service must send the OpenTelemetry HTTP server metric.

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Failed requests alert | above 5% over 5 minutes, and 2 failures or more | `thresholds.error_pct`, `thresholds.error_min_failures` |
| Latency alert | none; it takes 20 requests in the hour | `thresholds.latency_p95_ms`, `thresholds.latency_min_requests` |
| No-traffic alert | off | `thresholds.expect_traffic` |
| SLO and burn-rate alerts | none | `slo` |
| Created in Grafana | yes | `publish = false` only outputs `dashboard_json` |
| Who is paged | priority 1 pages, 1 and 2 are posted | `routing`; `reach = "post"` outside production |
| How far behind now alerts read | 4 minutes, as late as Google publishes | `evaluation_delay_seconds`, 0 for Prometheus |
| Platform, database, queue and job alerts | none | `cloud_run`, `databases`, `subscriptions`, `jobs` |
| Business alerts and panels | none | `alerts`, `panels`, `log_events` |

## Without a running Grafana

`publish = false` creates nothing in Grafana. `dashboard_json` then holds the dashboard, to be written
where Grafana reads its dashboards from: a [provisioning](https://grafana.com/docs/grafana/latest/administration/provisioning/#dashboards)
directory. Use it for a Grafana that starts only when someone opens it. Such a Grafana evaluates no
alerts, so put them in Cloud Monitoring with [`gcp/monitoring`](../../gcp/monitoring/README.md). The root
still needs `provider "grafana" {}`, but no address or credential.

The same dashboard is available in Google's own console, with nothing to host:
[`gcp/service-dashboard`](../../gcp/service-dashboard/README.md). Both draw the panels defined in one place
(ADR-0037), so a Grafana on your own machine shows what the console shows.

## The alerts

| Key | Fires when | Priority |
|---|---|---|
| `error-ratio` | too many requests fail | 2 |
| `latency-p95` | the 95th percentile over an hour is above the limit | 3 |
| `no-traffic` | no request for 30 minutes | 2 |
| `slo-*` | the error budget burns too fast, over a long and a short window together | 1 or 2 |
| `uptime-<key>` | two or more regions could not reach the service for 10 minutes, or two rounds of a slower check | 1 |
| `instances` | no instance has run for 10 minutes | 1 |
| `memory` | the fullest instances are near their limit | 2 |
| `database-<key>-down`, `-disk` | the instance is down, or its disk nearly full | 1, 2 |
| `queue-<key>-age`, `-dead` | messages wait too long, or are given up on | 2 |
| `job-<key>-failed`, `-missing` | an execution failed, or none succeeded in time | 2 |
| `custom-<key>` | your own `alerts` entry | 3 unless set |

`alert_queries` returns the query of each. Run them against the data source before trusting them: an
alert whose metric does not exist looks exactly like a healthy one.

## Writing alerts

- **Silence.** A missing series reads as healthy. Give a heartbeat `op = "lt"` and `no_data = "alert"`,
  and it fires when no series is left. When Google does not answer at all, heartbeats keep their state:
  the canary of `grafana/platform` pages for that, once, instead of every service. Without that canary,
  nothing does.
- **Failures.** Match everything but the good outcomes (`outcome!="ok"`), so a new kind of failure
  alerts without an edit.
- **Volume.** A ratio needs a floor, and the floor should count failures. One failure among two requests is
  50%, but a floor on requests hides a small service that fails every time.
- **Several resource types.** Google refuses a query on a metric that more than one kind of resource
  writes, unless it names one: `{monitored_resource="cloud_run_revision"}`.
- **Windows.** On the dashboard use `$__interval`, and `$window` for totals. Google's data source does
  not understand `$__range` or `$__rate_interval`.
- **Labels.** Never use a user, request or client id as a label. Each value is a billed series.

## What the numbers leave out

- **Cloud Run** counts only requests that reach an instance. Those turned away at the maximum number of
  instances are missing, from the error alert and the SLO too. Measure at the load balancer, or add an
  uptime check.
- **Load balancer** means the global external one. A regional one writes other metrics, and every alert
  on it would stay silent.
- **Uptime.** The alert reads a true-or-false metric in PromQL, which Google does not document. Against a
  real project the query returned 0 for two healthy checks. It has not been tried on a failing check, so
  run `alert_queries["uptime-<key>"]` while one fails before relying on it.

The dashboard's queries were accepted by a real Google project, in a real Grafana. The alert rules were
tested there only against made-up metrics and a stand-in for Google's API (`scripts/live`), not against
real metrics.

## The dashboard

`service_kind` orders it. An API shows its endpoints first, an agent its tool calls. Groups with no
input behind them are left out. A panel that an alert watches shows the threshold and its state.
Totals cover the period picked at the top (24 hours at first), apart from the graphs' own range.

Edits in Grafana are overwritten by the next apply. Copy the dashboard to try something out.

## Naming

The folder, dashboard and rule groups are titled `<prefix>-<name>`, where the prefix is
`context.name_prefix` or `<tenant>-<environment>-<component>`. The dashboard's uid is derived from the
title, so its address survives a rebuild.

## Cost shape

Grafana does not charge for dashboards or rules. Google does not charge to store its own metrics, but
charges for reading metrics through its API, by the points returned. Every rule reads once a minute, or
once every 5 minutes for the long windows. Metrics you send yourself and log-based metrics are billed
by volume. Current prices are in
[Cloud Observability pricing](https://cloud.google.com/products/observability/pricing).

## Adopting an existing dashboard

Set `name_override` to the title in use, add `import` blocks for the folder, dashboard and rule groups,
and review the plan: the dashboard's content is replaced by the module's (ADR-0013). Nothing here holds
data and an apply recreates it, so there is no deletion protection. A folder that still holds something
else is not deleted.

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | Queries name one service and project; no credential is taken or stored | None |
| Reliability | Burn-rate windows, volume floors, and heartbeats that fire on silence | An alert comes about four minutes after the fact |
| Cost optimization | Long windows are read every 5 minutes, and nothing is on without an input | A slow alert is up to 5 minutes later |
| Operational excellence | Every alert says what is wrong, what to do first, and links the runbook | More to write for each custom alert |
| Performance | Percentiles come from the histograms already collected | They are as exact as the histogram's buckets |
| Sustainability | Uses metrics Google already collects | None |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |
| grafana | >= 5.0, < 6.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| board | ../../_internal/grafana-board | n/a |
| context | ../../_internal/context | n/a |
| core | ../../_internal/observability | n/a |
| panels | ../../_internal/service-panels | n/a |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| datasource | Where the metrics are read from. type is stackdriver (Google Cloud Monitoring, the default) or prometheus. project_id is the project whose metrics scope covers the service, and is required for stackdriver. logs_uid is a Google Cloud Logging data source for the log panel; leave it null for none. | ```object({ uid = string type = optional(string, "stackdriver") project_id = optional(string) logs_uid = optional(string) })``` | n/a | yes |
| name | Logical name of the service, unique within the component. Kebab-case. The dashboard and rule groups are titled <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| requests | What counts as a request, and so what errors, latency and the SLO are measured on:   source          cloud-run or load-balancer (metrics Google already collects), or otel (the                   OpenTelemetry HTTP server metric, which the service must send)   resource        the Cloud Run service name, the URL map name of a global external load balancer, or                   the OpenTelemetry service.name   project_id      project the service runs in; needed when the metrics scope covers several   metric          otel only: the histogram's PromQL name, without _count or _bucket   endpoint_label  label naming the route, for the per-endpoint panels   version_label   label naming the release, for the release panels A service that sends OpenTelemetry metrics should use otel: a platform metric cannot tell one route from another. | ```object({ source = string resource = string project_id = optional(string) metric = optional(string, "http_server_request_duration_seconds") endpoint_label = optional(string) version_label = optional(string) })``` | n/a | yes |
| runbook_url | HTTPS link to the service's runbook. Every alert carries it. | `string` | n/a | yes |
| alerts | Further alerts, keyed by a stable name:   title, summary   what is wrong, and what it means for the people using the service   action           what to do first   query            PromQL returning a number per series; the comparison goes in op and threshold   op               gt (default) or lt   priority         1 outage, 2 needs work today, 3 worth a look, 4 informational; default 3   for_minutes      how long it must stay true; default 0   no_data          ok (default), or alert for a heartbeat, whose silence is the fault   slow             true evaluates every 5 minutes instead of 1, for windows of 6 hours and more Alert on everything but the good outcomes (outcome!="ok"), so a new failure alerts without an edit. Never set a threshold the service crosses on a normal day. | ```map(object({ title = string summary = string action = string query = string threshold = number op = optional(string, "gt") priority = optional(number, 3) for_minutes = optional(number, 0) no_data = optional(string, "ok") slow = optional(bool, false) }))``` | `{}` | no |
| browser_errors_query | PromQL for errors seen in browsers, for a frontend; null for none. Use $__interval as the window. | `string` | `null` | no |
| cloud_run | Cloud Run service behind this one, for the platform and log panels and the memory alert; null for none. expect_instances = true alerts when no instance runs for 10 minutes: set it only with a minimum of one instance. | ```object({ service = string project_id = optional(string) expect_instances = optional(bool, false) memory_pct = optional(number, 90) })``` | `null` | no |
| databases | Cloud SQL instances the service depends on, keyed by a stable name. id is <project>:<instance>. Each gets a priority 1 alert when down and a priority 2 alert when its disk passes disk_pct. Set alerts = false when another service already alerts on it. | ```map(object({ id = string disk_pct = optional(number, 90) alerts = optional(bool, true) }))``` | `{}` | no |
| dependencies | Outgoing calls: a PromQL histogram name in seconds, without _count or _bucket, and the label naming the callee; null for none. selector adds label matchers. The defaults match the OpenTelemetry HTTP client metric. | ```object({ metric = optional(string, "http_client_request_duration_seconds") label = optional(string, "server_address") selector = optional(string, "") })``` | `null` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| evaluation_delay_seconds | How far behind now the alerts read. Google publishes its metrics up to about four minutes late, and an alert that reads the newest minutes sees a dip that is not there. Set 0 for metrics that arrive at once. | `number` | `240` | no |
| failure_scenarios | How this service fails, in the order a responder should check: what happens, which panel shows it, and what alerts. | ```list(object({ scenario = string shown_by = string alerts = string }))``` | `[]` | no |
| folder | Existing Grafana folder for the dashboard and rules, as { uid = "..." }. Leave null and the module creates one, titled like the dashboard. | `object({ uid = string })` | `null` | no |
| jobs | Cloud Run jobs that belong to the service, keyed by a stable name. A failed execution gets a priority 2 alert. every_minutes, when set, also alerts when no execution succeeds for twice that long: a job that never starts never fails. | ```map(object({ job = string project_id = optional(string) every_minutes = optional(number) }))``` | `{}` | no |
| load_balancer | Global external load balancer in front of the service, for the panels that tell its own failures from the service's; null for none. | ```object({ url_map = string project_id = optional(string) })``` | `null` | no |
| log_events | Named log events to chart, keyed by the title shown: metric is the PromQL name of a log-based metric, such as an entry of gcp/logging's metric_promql_names, and resource_type the kind of resource that writes the line. Google refuses the query without it. | ```map(object({ metric = string resource_type = optional(string, "cloud_run_revision") }))``` | `{}` | no |
| name_override | Verbatim title, only for adopting a dashboard and rules that predate the naming convention (ADR-0013). Leave null for new ones. | `string` | `null` | no |
| panels | Further dashboard groups, placed after the built-in ones. Each query has a PromQL expr and a legend, where {{label}} names a label. type is timeseries (default), bars, stat, or top for a ranked list. Use $__interval as the window, or $window (the period chosen at the top of the dashboard) for stat and top. unit is a Grafana unit id. | ```list(object({ title = string panels = list(object({ title = string description = optional(string, "") type = optional(string, "timeseries") unit = optional(string, "short") queries = list(object({ expr = string legend = optional(string, "") })) })) }))``` | `[]` | no |
| publish | Create the dashboard and alerts in Grafana. Set false for a Grafana that reads its dashboards from files and evaluates no alerts, such as one that runs only while someone looks at it: the module then creates nothing and dashboard_json holds the dashboard, without its list of alerts. | `bool` | `true` | no |
| release | Version now deployed, shown beside the release panels; null for none. | `string` | `null` | no |
| routing | Who hears about an alert, by its priority (1 outage to 4 informational). page_up_to is the highest priority that pages, notify_up_to the highest that posts. reach caps both: page, post (never page) or none. An alert whose query fails is posted whatever its priority. Set reach = "post" in a non-production root. The module only labels the alerts; grafana/platform delivers them. | ```object({ reach = optional(string, "page") page_up_to = optional(number, 1) notify_up_to = optional(number, 2) })``` | `{}` | no |
| service_kind | What the service is: api, tool-server, agent, gateway or frontend. Sets the order of the dashboard; it hides nothing. | `string` | `"api"` | no |
| slo | Availability objective and its burn-rate alerts; null for none. target_pct is the share of requests that must succeed over window_days. low_traffic is required: true below a few hundred requests an hour, where the standard windows fire on one or two failures; its alerts then look back 3 and 7 days, and take 5 failures to page and 2 to post. min_failures raises that. policy_url links the error budget policy. | ```object({ target_pct = number low_traffic = bool window_days = optional(number, 30) min_failures = optional(number, 1) policy_url = optional(string) })``` | `null` | no |
| subscriptions | Pub/Sub subscriptions the service consumes, keyed by a stable name. Each gets a priority 2 alert when its oldest message waits longer than max_age_seconds, and another when a message is given up on and sent to the dead-letter topic. | ```map(object({ id = string project_id = optional(string) max_age_seconds = optional(number, 900) }))``` | `{}` | no |
| thresholds | When the request alerts fire:   error_pct            failed share of requests over 5 minutes   error_min_failures   failures it takes in those 5 minutes, so one failure at night stays quiet   latency_p95_ms       95th percentile over one hour; null for no latency alert   latency_min_requests requests it takes in that hour, so one slow request at night stays quiet   expect_traffic       alert when no request arrives for 30 minutes; only for a service with constant traffic | ```object({ error_pct = optional(number, 5) error_min_failures = optional(number, 2) latency_p95_ms = optional(number) latency_min_requests = optional(number, 20) expect_traffic = optional(bool, false) })``` | `{}` | no |
| tool_calls | Tool calls of an agent or tool server: a PromQL counter name, the label naming the tool and the matcher that selects failed calls; null for none. | ```object({ metric = string tool_label = string error_selector = optional(string, "outcome = \"error\"") })``` | `null` | no |
| uptime_checks | Cloud Monitoring uptime checks on this service, keyed by a stable name, e.g. from gcp/monitoring's uptime_check_ids. Each gets a priority 1 alert when two or more regions fail for 10 minutes, or for two rounds of a check that runs less often than every 5 minutes (period_seconds, default 300). This is the only alert that sees a service no request reaches. | ```map(object({ check_id = string project_id = optional(string) period_seconds = optional(number, 300) }))``` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| alert_names | Every alert's title, by key. The key is also its alert label. Empty when enabled or publish is false. |
| alert_queries | Every alert's PromQL, by key, to run by hand against data with a known answer. A query that matches nothing looks exactly like a healthy one. |
| dashboard_json | The dashboard as JSON, for a Grafana that reads dashboards from files (publish = false). Null when enabled is false. |
| dashboard_uid | Dashboard uid, or null when enabled is false. |
| dashboard_url | Full address of the dashboard, or null when enabled is false. |
| folder_uid | Folder that holds the dashboard and rules, or null when enabled is false. |
<!-- END_TF_DOCS -->
