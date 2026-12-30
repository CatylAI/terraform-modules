# _internal/service-panels

What a service's dashboard shows: every panel's title, unit, limits and PromQL. `grafana/service` and
`gcp/service-dashboard` both read it from here, so a chart is changed once and both draw it (ADR-0037).
It also returns the selectors that `grafana/service` builds its alerts from, so a chart and its alert
count the same requests.

Queries use `$__interval` as the window of a graph and `$window` as the period of a total. Each renderer
puts in what its product understands. Inputs are validated by the public modules.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| alert_list | Include the panel that lists the service's alerts, for a backend that has them. | `bool` | n/a | yes |
| layout | Order of the built-in sections (from _internal/observability). | `list(object({ title = string, blocks = list(string) }))` | n/a | yes |
| logs | Include the latest error lines, read from project_id unless cloud_run names another; null for a backend that cannot show logs. | `object({ project_id = string })` | n/a | yes |
| requests | What counts as a request, and so what errors, latency and the SLO are measured on:   source          cloud-run or load-balancer (metrics Google already collects), or otel (the                   OpenTelemetry HTTP server metric, which the service must send)   resource        the Cloud Run service name, the URL map name of a global external load balancer, or                   the OpenTelemetry service.name   project_id      project the service runs in; needed when the metrics scope covers several   metric          otel only: the histogram's PromQL name, without _count or _bucket   endpoint_label  label naming the route, for the per-endpoint panels   version_label   label naming the release, for the release panels A service that sends OpenTelemetry metrics should use otel: a platform metric cannot tell one route from another. | ```object({ source = string resource = string project_id = optional(string) metric = optional(string, "http_server_request_duration_seconds") endpoint_label = optional(string) version_label = optional(string) })``` | n/a | yes |
| runbook_url | HTTPS link to the service's runbook, shown with failure_scenarios. | `string` | n/a | yes |
| browser_errors_query | PromQL for errors seen in browsers, for a frontend; null for none. Use $__interval as the window. | `string` | `null` | no |
| cloud_run | Cloud Run service behind this one, for the platform and log panels; null for none. memory_pct is where its memory chart draws the limit. | ```object({ service = string project_id = optional(string) memory_pct = optional(number, 90) })``` | `null` | no |
| databases | Cloud SQL instances the service depends on, keyed by a stable name. id is <project>:<instance>. | `map(object({ id = string }))` | `{}` | no |
| dependencies | Outgoing calls: a PromQL histogram name in seconds, without _count or _bucket, and the label naming the callee; null for none. selector adds label matchers. The defaults match the OpenTelemetry HTTP client metric. | ```object({ metric = optional(string, "http_client_request_duration_seconds") label = optional(string, "server_address") selector = optional(string, "") })``` | `null` | no |
| failure_scenarios | How this service fails, in the order a responder should check: what happens, which panel shows it, and what alerts. | ```list(object({ scenario = string shown_by = string alerts = string }))``` | `[]` | no |
| jobs | Cloud Run jobs that belong to the service, keyed by a stable name. job is the job's short name. | ```map(object({ job = string project_id = optional(string) }))``` | `{}` | no |
| load_balancer | Global external load balancer in front of the service, for the panels that tell its own failures from the service's; null for none. | ```object({ url_map = string project_id = optional(string) })``` | `null` | no |
| log_events | Named log events to chart, keyed by the title shown: metric is the PromQL name of a log-based metric, such as an entry of gcp/logging's metric_promql_names, and resource_type the kind of resource that writes the line. Google refuses the query without it. | ```map(object({ metric = string resource_type = optional(string, "cloud_run_revision") }))``` | `{}` | no |
| panels | Further dashboard groups, placed after the built-in ones. Each query has a PromQL expr and a legend, where {{label}} names a label. type is timeseries (default), bars, stat, or top for a ranked list. Use $__interval as the window, or $window (24 hours) for stat and top. unit is percent, ms, s, bytes, Bps, reqps or short. | ```list(object({ title = string panels = list(object({ title = string description = optional(string, "") type = optional(string, "timeseries") unit = optional(string, "short") queries = list(object({ expr = string legend = optional(string, "") })) })) }))``` | `[]` | no |
| release | Version now deployed, shown beside the release panels; null for none. | `string` | `null` | no |
| slo | Availability objective, shown with what is left of its error budget; null for none. target_pct is the share of requests that must succeed over window_days. policy_url links the error budget policy. | ```object({ target_pct = number window_days = optional(number, 30) policy_url = optional(string) })``` | `null` | no |
| subscriptions | Pub/Sub subscriptions the service consumes, keyed by a stable name. id is the subscription's short name. | ```map(object({ id = string project_id = optional(string) }))``` | `{}` | no |
| thresholds | Where the charts turn yellow (half) and red: error_pct is the failed share of requests, latency_p95_ms the 95th percentile in milliseconds; null for no line. Use the numbers its alerts use. | ```object({ error_pct = optional(number, 5) latency_p95_ms = optional(number) })``` | `{}` | no |
| tool_calls | Tool calls of an agent or tool server: a PromQL counter name, the label naming the tool and the matcher that selects failed calls; null for none. | ```object({ metric = string tool_label = string error_selector = optional(string, "outcome = \"error\"") })``` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| panel_order | Every panel key there may ever be, in an order that only grows, for a renderer that numbers panels. |
| panels | Panels by key, in the shape the renderers take. |
| queries | PromQL selectors for alerts on the same requests: all, failed, latency (buckets), to_ms (their factor to milliseconds) and run_labels. |
| sections | Sections in order, each a title and its panels' keys. A key without a panel is one the service has no data for. |
<!-- END_TF_DOCS -->
