# gcp/service-dashboard

A service's dashboard in Cloud Monitoring: is it healthy, did a release do it, what are callers seeing, and
what is it running on. It shows the same charts as [`grafana/service`](../../grafana/service/README.md),
from the same definitions, with nothing to host. It follows
[the module standard](../../../docs/spec/module-standard.md).

```hcl
module "api_dashboard" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/service-dashboard?ref=gcp-service-dashboard-v0.1.2" # x-release-please-version

  context     = local.context # tenant, environment, component, repo from the root
  name        = "api"
  project_id  = "acme-monitoring"
  runbook_url = "https://docs.example.com/orders/runbook"

  requests   = { source = "cloud-run", resource = "acme-prod-orders-api", project_id = "acme-prod" }
  thresholds = { latency_p95_ms = 800 }
  slo        = { target_pct = 99.9 }
  cloud_run  = { service = "acme-prod-orders-api", project_id = "acme-prod" }
}
```

## Prerequisites

- `project_id`'s metrics scope must cover every project named in the inputs.
- For `source = "otel"`, the service must send the OpenTelemetry HTTP server metric.

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Red line for failed requests | 5% | `thresholds.error_pct` |
| Red line for latency | none | `thresholds.latency_p95_ms` |
| Availability and error budget | none | `slo` |
| Order of the sections | an API's | `service_kind` |
| Platform, log, database, queue and job panels | none | `cloud_run`, `databases`, `subscriptions`, `jobs` |
| Business panels | none | `log_events`, `panels` |

## Alerts

This module draws, and does not alert: put alerts in Cloud Monitoring with
[`gcp/monitoring`](../monitoring/README.md), using the same numbers as `thresholds`.

## Trying a change in Grafana first

`grafana/service` takes the same inputs. With `publish = false` it creates nothing and returns
`dashboard_json`, which a Grafana on your own machine can load from a file. The charts, queries and
layout are the same, because both modules read them from one place (ADR-0037).

What Cloud Monitoring cannot show the same way:

- Totals cover the last 24 hours. Grafana has a picker for the period.
- A chart draws the red limit only, not the yellow one at half of it.
- Panels have no description, and the list of the service's own alerts is missing.

## Naming

The dashboard is named `<prefix>-<name>`, where the prefix is `context.name_prefix` or
`<tenant>-<environment>-<component>`. It carries the context's labels, to filter the list by.

## Cost shape

Cloud Monitoring does not charge for dashboards, for storing Google's own metrics, or for reading them in
the console. Metrics you send yourself and log-based metrics are billed by volume, so `log_events` and `panels` cost what their metrics cost. Current prices are in
[Cloud Observability pricing](https://cloud.google.com/products/observability/pricing).

## Adopting an existing dashboard

Set `name_override` to the name in use, add an `import` block for `google_monitoring_dashboard.this[0]`,
and review the plan: the content is replaced by the module's (ADR-0013). A dashboard holds no data and an
apply recreates it, so there is no deletion protection.

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | Readers sign in with their own Google identity; no credential is taken or stored | Only people with `roles/monitoring.viewer` see it |
| Reliability | Google runs it, so it is up when the service is not | None |
| Cost optimization | Nothing runs, and a panel exists only for an input that needs it | None |
| Operational excellence | The same panels in the same order for every service, defined once | An edit in the console is overwritten by the next apply |
| Performance | Percentiles come from the histograms already collected | They are as exact as the histogram's buckets |
| Sustainability | Uses metrics Google already collects | None |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |
| google | >= 8.3, < 9.0 |

## Providers

| Name | Version |
| ---- | ------- |
| google | >= 8.3, < 9.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| board | ../../_internal/gcp-board | n/a |
| context | ../../_internal/context | n/a |
| core | ../../_internal/observability | n/a |
| panels | ../../_internal/service-panels | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [google_monitoring_dashboard.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/monitoring_dashboard) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name of the service, unique within the component. Kebab-case. The dashboard is titled <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| project_id | Project that holds the dashboard. Its metrics scope must cover every project the dashboard shows. | `string` | n/a | yes |
| requests | What counts as a request, and so what errors, latency and the SLO are measured on:   source          cloud-run or load-balancer (metrics Google already collects), or otel (the                   OpenTelemetry HTTP server metric, which the service must send)   resource        the Cloud Run service name, the URL map name of a global external load balancer, or                   the OpenTelemetry service.name   project_id      project the service runs in; needed when the metrics scope covers several   metric          otel only: the histogram's PromQL name, without _count or _bucket   endpoint_label  label naming the route, for the per-endpoint panels   version_label   label naming the release, for the release panels A service that sends OpenTelemetry metrics should use otel: a platform metric cannot tell one route from another. | ```object({ source = string resource = string project_id = optional(string) metric = optional(string, "http_server_request_duration_seconds") endpoint_label = optional(string) version_label = optional(string) })``` | n/a | yes |
| runbook_url | HTTPS link to the service's runbook, shown with failure_scenarios. | `string` | n/a | yes |
| browser_errors_query | PromQL for errors seen in browsers, for a frontend; null for none. Use $__interval as the window. | `string` | `null` | no |
| cloud_run | Cloud Run service behind this one, for the platform and log panels; null for none. memory_pct is where its memory chart draws the limit. | ```object({ service = string project_id = optional(string) memory_pct = optional(number, 90) })``` | `null` | no |
| databases | Cloud SQL instances the service depends on, keyed by a stable name. id is <project>:<instance>. | `map(object({ id = string }))` | `{}` | no |
| dependencies | Outgoing calls: a PromQL histogram name in seconds, without _count or _bucket, and the label naming the callee; null for none. selector adds label matchers. The defaults match the OpenTelemetry HTTP client metric. | ```object({ metric = optional(string, "http_client_request_duration_seconds") label = optional(string, "server_address") selector = optional(string, "") })``` | `null` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| failure_scenarios | How this service fails, in the order a responder should check: what happens, which panel shows it, and what alerts. | ```list(object({ scenario = string shown_by = string alerts = string }))``` | `[]` | no |
| jobs | Cloud Run jobs that belong to the service, keyed by a stable name. job is the job's short name. | ```map(object({ job = string project_id = optional(string) }))``` | `{}` | no |
| load_balancer | Global external load balancer in front of the service, for the panels that tell its own failures from the service's; null for none. | ```object({ url_map = string project_id = optional(string) })``` | `null` | no |
| log_events | Named log events to chart, keyed by the title shown: metric is the PromQL name of a log-based metric, such as an entry of gcp/logging's metric_promql_names, and resource_type the kind of resource that writes the line. Google refuses the query without it. | ```map(object({ metric = string resource_type = optional(string, "cloud_run_revision") }))``` | `{}` | no |
| name_override | Verbatim title, only for adopting a dashboard that predates the naming convention (ADR-0013). Leave null for new ones. | `string` | `null` | no |
| panels | Further dashboard groups, placed after the built-in ones. Each query has a PromQL expr and a legend, where {{label}} names a label. type is timeseries (default), bars, stat, or top for a ranked list. Use $__interval as the window, or $window (24 hours) for stat and top. unit is percent, ms, s, bytes, Bps, reqps or short. | ```list(object({ title = string panels = list(object({ title = string description = optional(string, "") type = optional(string, "timeseries") unit = optional(string, "short") queries = list(object({ expr = string legend = optional(string, "") })) })) }))``` | `[]` | no |
| release | Version now deployed, shown beside the release panels; null for none. | `string` | `null` | no |
| service_kind | What the service is: api, tool-server, agent, gateway or frontend. Sets the order of the dashboard; it hides nothing. | `string` | `"api"` | no |
| slo | Availability objective, shown with what is left of its error budget; null for none. target_pct is the share of requests that must succeed over window_days. policy_url links the error budget policy. | ```object({ target_pct = number window_days = optional(number, 30) policy_url = optional(string) })``` | `null` | no |
| subscriptions | Pub/Sub subscriptions the service consumes, keyed by a stable name. id is the subscription's short name. | ```map(object({ id = string project_id = optional(string) }))``` | `{}` | no |
| thresholds | Where the charts turn yellow (half) and red: error_pct is the failed share of requests, latency_p95_ms the 95th percentile in milliseconds; null for no line. Use the numbers its alerts use. | ```object({ error_pct = optional(number, 5) latency_p95_ms = optional(number) })``` | `{}` | no |
| tool_calls | Tool calls of an agent or tool server: a PromQL counter name, the label naming the tool and the matcher that selects failed calls; null for none. | ```object({ metric = string tool_label = string error_selector = optional(string, "outcome = \"error\"") })``` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| dashboard_id | Id of the dashboard, or null when enabled is false. |
| dashboard_json | The dashboard in Cloud Monitoring's JSON, or null when enabled is false. |
<!-- END_TF_DOCS -->
