# _internal/platform-panels

What the overview of a platform shows: whether metrics still arrive, and every Cloud Run service, Cloud SQL
database, log sink, NAT gateway and telemetry collector side by side. `grafana/platform` and
`gcp/platform-dashboard` both read it from here (ADR-0037). Inputs are validated by the public modules.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| alert_list | Include the panel that lists the platform's alerts, for a backend that has them. | `bool` | n/a | yes |
| canary_query | PromQL that always returns something while metrics can be read. When it returns nothing, or fails, every other alert is blind, so this one fires at priority 1. The default counts Cloud Run's log entries. Google refuses a query on a metric of several resource types that does not name one with monitored_resource. | `string` | `"sum(increase(logging_googleapis_com:log_entry_count{monitored_resource=\"cloud_run_revision\"}[30m]))"` | no |
| collector | OpenTelemetry Collector that forwards the services' telemetry; null for none:   selector          PromQL label matchers that find its own metrics, such as job="otel-collector"   prometheus_suffixes  true when it adds _total and _seconds to names, which it does only with                     without_type_suffix and without_units both set to false   failed_pct        share of data it may fail to send before the priority 2 alert   queue_pct         how full its sending queue may get before the priority 2 alert It also gets a priority 1 alert when its metrics stop. Turn on its internal metrics first. | ```object({ selector = string prometheus_suffixes = optional(bool, false) queue_pct = optional(number, 80) })``` | `null` | no |
| log_sinks | Log sinks whose export must not fail, keyed by a stable name. The value is the sink's name. Each gets a priority 2 alert when an entry cannot be delivered. | `map(string)` | `{}` | no |
| nat_gateways | Cloud NAT gateways, keyed by a stable name. The value is the gateway's name. Each gets a priority 2 alert when it drops traffic for want of ports: new outgoing connections then fail at random. | `map(string)` | `{}` | no |
| projects | Projects whose Cloud Run services and Cloud SQL databases are compared on the dashboard. Empty shows every project in the metrics scope. | `list(string)` | `[]` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| collector | PromQL for alerts on the telemetry collector: up, its uptime metric, and collected, its counts by outcome and window. |
| panel_order | Every panel key, in an order that only grows, for a renderer that numbers panels. |
| panels | Panels by key, in the shape the renderers take. |
| sections | Sections in order, each a title and its panels' keys. |
<!-- END_TF_DOCS -->
