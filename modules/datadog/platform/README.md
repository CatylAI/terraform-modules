# datadog/platform

The parts of Datadog that a whole organization shares: Google's metrics without a key, log indexes,
pipelines and metrics, a scanner for sensitive data, and alerts and a dashboard for the monitoring
itself. Each part is optional, and with none set the module creates nothing. Services use
[datadog/service](../service). It follows [the module standard](../../../docs/spec/module-standard.md).

```hcl
module "platform" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/datadog/platform?ref=datadog-platform-v0.1.0" # x-release-please-version

  context     = local.context # tenant, environment, component, repo from the root
  name        = "platform"
  runbook_url = "https://docs.example.com/monitoring/runbook"
  handles     = { page = "@oncall-platform", notify = "@slack-platform" }

  google_integration = {
    service_account_email = google_service_account.datadog.email
    projects              = ["acme-prod", "acme-uat"]
  }
  log_indexes = [{ name = "main", filter = "*", daily_limit = 5000000 }]
  collector   = { filter = "service:otel-collector" }
}
```

> **Tested against mocks only.** This module has never run against a live Datadog account. Its
> dashboard JSON was checked against Datadog's published API schema. Its queries were not checked
> against data. Read [Check a monitor before you trust it](#check-a-monitor-before-you-trust-it) first.

## One owner

A Datadog organization has one list of indexes, one order of pipelines and one scanner. Two roots that
manage them undo each other's work on every apply. Give `log_indexes`, `log_pipelines`, `log_metrics`,
`sensitive_data` and `google_integration` to **one root for the whole organization**, not one for each
environment. `collector`, `log_sinks` and `nat_gateways` can be set in any root.

## Prerequisites

- The root configures the `datadog` provider. Its keys come from the environment (`DD_API_KEY`,
  `DD_APP_KEY`), never from a variable.
- For `google_integration`: a service account with `roles/monitoring.viewer` and
  `roles/cloudasset.viewer` on each project. See below for the last step.
- For `collector`: its internal metrics reach Datadog. They are off by default in most setups.

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Google integration | none | `google_integration = { service_account_email, projects }` |
| Projects read | only those named | `projects` |
| Resource collection | off; security products always off | `collect_resources = true` |
| Canary | on with the integration | `canary_query` |
| Log indexes | none; 15 days, a required daily limit, alert at 80%, protected from deletion | `log_indexes = [...]` |
| Log metrics | none; split by `env` and `service` | `log_metrics = { <name> = { filter } }` |
| Sensitive data | no scanner; a rule redacts its matches unless its action is `hash` or `none`, and `none` keeps the original | `sensitive_data = { rules }` |
| Collector, sinks, NAT | not watched | `collector`, `log_sinks`, `nat_gateways` |
| Who hears about it | priority 1 pages, 1 and 2 post | `routing`, `handles` |

## Google's metrics without a key

Datadog impersonates your service account, so no key exists. The grant needs an identity that only
Datadog knows, which it returns as `google_principal`:

```hcl
resource "google_service_account_iam_member" "datadog" {
  service_account_id = google_service_account.datadog.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = "serviceAccount:${module.platform.google_principal}"
}
```

No metric arrives until this is applied. If your organization restricts which domains may be granted
roles, allow Datadog's first.

## Logs

- **Indexes split all logs without overlap.** A log stops at the first index that matches, and the last
  one takes the rest. The plan fails without that last one, because unmatched logs could not be searched.
- **List every index.** The order covers the whole organization. Import the ones that exist, usually
  `main`, before the first apply.
- **A daily limit protects the budget, and hides logs once reached.** Each index alerts before that. The
  alert counts the last 24 hours, and Datadog's limit resets at a fixed hour, so the two differ a
  little.
- **An exclusion saves indexing only.** Excluded logs still cost ingestion, and still count in
  `log_metrics`. A log metric can therefore show an event that no search finds.
- **A log metric's price is its tags.** Each combination of values is a custom metric. The plan rejects
  ids, addresses and times as tags.
- **Attribute paths depend on how logs arrive.** Those in `examples/complete` are only examples. Open one
  of your logs in Datadog and copy the paths from there.
- **The scanner is a safety net.** Data has left your network when Datadog sees it. Stop it in the
  application first.

## Alerts

| Key | Priority | Fires when |
|---|---|---|
| `canary` | 1 | Google's metrics stop, which blinds every alert on them |
| `collector-down` | 1 | the collector reports nothing for 10 minutes |
| `collector-failing-<signal>` | 2 | it cannot send more than 5% of what it received |
| `collector-refusing-<signal>` | 2 | it turns data away |
| `collector-queue` | 2 | its fullest queue is over 80% |
| `logs-silent` | 2 | no log arrives for 30 minutes |
| `index-<name>-quota` | 2 | an index nears its daily limit |
| `sink-<key>` | 2 | a Google log sink cannot deliver |
| `nat-<key>` | 2 | Cloud NAT has no ports left |

`canary`, `collector-down` and `logs-silent` alert on silence. **Datadog cannot miss what it never
saw**: until a metric has arrived once, its silence raises nothing. All other alerts resolve when their
metric is missing, because a counter of failures has no data until something fails.

Nothing here notices when Datadog itself is down, or when its notifications fail. Watch
[Datadog's status page](https://status.datadoghq.com) from somewhere else.

## Check a monitor before you trust it

A query that matches nothing looks exactly like a healthy one. For each entry in `alert_queries`:

1. Paste the query into Datadog's Metrics Explorer, without the time window at the front.
2. For a counter of failures, remove the filters one at a time until data appears. The last one removed
   is wrong. For the collector, compare `otelcol_receiver_accepted_spans` with what a service sent.
3. In a test environment, stop the collector and wait 10 minutes. The page must arrive.

## What was checked, and what was not

Checked in Datadog's documentation on 2026-12-27:

| Metrics | Source |
|---|---|
| `otelcol_process_uptime`; `otelcol_exporter_queue_size`, `queue_capacity`; `otelcol_exporter_sent_*`, `otelcol_receiver_accepted_*`, `otelcol_receiver_refused_*` for all three signals; `otelcol_exporter_send_failed_spans`, `send_failed_metric_points` | [Collector health metrics](https://docs.datadoghq.com/opentelemetry/integrations/collector_health_metrics/) |
| `datadog.estimated_usage.logs.ingested_events`, with the tags `datadog_index` and `datadog_is_excluded` | [Logs to metrics](https://docs.datadoghq.com/logs/log_configuration/logs_to_metrics/) |
| `gcp.logging.log_entry_count`, `exports.error_count`, `exports.log_entry_count` | [Cloud Logging](https://docs.datadoghq.com/integrations/google_stackdriver_logging/) |
| `gcp.router.nat.dropped_sent_packets_count`, `open_connections`, `sent_bytes_count` | [Cloud Router](https://docs.datadoghq.com/integrations/google_cloud_router/) |
| `gcp.run.*` and `gcp.cloudsql.database.*` | see [datadog/service](../service/README.md#what-was-checked-and-what-was-not) |

**Not confirmed by Datadog's documentation. Check these first:**

- **`otelcol_exporter_send_failed_log_records`.** Datadog lists it for spans and metric points only.
  Leave `log_records` out of `collector.signals` if it has no data.
- **The tag `exporter`** on the queue metrics, which is the collector's own label.
- **A `_total` ending.** Datadog describes the names without it. A collector that exports through
  Prometheus may add it, and every collector counter here then finds nothing.
- **Tags on Google's metrics:** `name` on sinks, `gateway_name` and `reason` on NAT, `service_name`,
  `response_code_class` and `database_id`. They are Google's own label names. Datadog stores tags in
  lowercase, so the filters are lowercase too.

## Naming

Monitors, the dashboard and the scanner are titled `<prefix>-<name>`, where the prefix is
`context.name_prefix` or `<tenant>-<environment>-<component>`. Indexes, pipelines and log metrics keep
the names you give, because they belong to the whole organization. Log metrics start with `logs.` unless
`name` is set. Monitors, indexes and pipelines carry the context's labels as `key:value` tags.

## Cost shape

Everything here that costs money is off until set. What each part is billed by:

- **Google integration:** Google bills Datadog's reads of its monitoring API, and Datadog may bill by
  Google resource. Name few projects, and turn off namespaces nobody looks at.
- **Logs:** by volume received, then by events kept in an index and for how long. The daily limit caps
  the second part, not the first.
- **Log metrics:** as custom metrics, by the number of tag combinations.
- **Scanner:** by volume scanned. Narrow it with `filter`.

Monitors and dashboards have no price of their own. Current prices are in
[Datadog pricing](https://www.datadoghq.com/pricing/list/).

## Adopting an existing organization

Import what exists, and require a plan that changes only what you expect (ADR-0013).

```hcl
import {
  to = module.platform.datadog_logs_index.this["main"]
  id = "main"
}
```

## Removing a log index

A deleted index takes its logs with it, and Datadog never allows its name again. The plan therefore
refuses to destroy one, whether you drop it from the list, rename it or set `enabled = false`. To
retire an index on purpose, delete it in Datadog first, then remove it from `log_indexes`: the next
plan finds it gone and destroys nothing. To stop managing all of them and keep them, use a `removed`
block with `destroy = false` for `datadog_logs_index.this` and `datadog_logs_index_order.this`.

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | No key for Google; found secrets are redacted and never kept | The scanner acts after data has left your network |
| Reliability | Silence alerts for Google's metrics, logs and the collector; every log lands in one index; an index cannot be destroyed by a plan | A heartbeat is blind until its metric arrived once |
| Cost optimization | Only named projects; required daily limit; ids refused as metric tags | At the limit, new logs cannot be searched until it resets |
| Operational excellence | One owner for shared parts; same alerts as in Grafana | Teams ask that owner for an index or a pipeline |
| Performance | Log metrics answer without a search | A new breakdown counts from the day it is added |
| Sustainability | Exclusions and short retention store less | Older logs are gone |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |
| datadog | >= 4.34, < 5.0 |

## Providers

| Name | Version |
| ---- | ------- |
| datadog | >= 4.34, < 5.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| context | ../../_internal/context | n/a |
| core | ../../_internal/observability | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [datadog_dashboard_json.this](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/dashboard_json) | resource |
| [datadog_integration_gcp_sts.this](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/integration_gcp_sts) | resource |
| [datadog_logs_custom_pipeline.this](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/logs_custom_pipeline) | resource |
| [datadog_logs_index.this](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/logs_index) | resource |
| [datadog_logs_index_order.this](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/logs_index_order) | resource |
| [datadog_logs_metric.this](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/logs_metric) | resource |
| [datadog_monitor.this](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/monitor) | resource |
| [datadog_sensitive_data_scanner_group.this](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/sensitive_data_scanner_group) | resource |
| [datadog_sensitive_data_scanner_rule.this](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/sensitive_data_scanner_rule) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name of the service, unique within the component. Kebab-case. The dashboard and monitors are titled <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| runbook_url | HTTPS link to the runbook for the monitoring platform. Every alert carries it. | `string` | n/a | yes |
| canary_query | Datadog metric query that always returns something while Google's metrics arrive. When it stops, every other alert on them is blind, so this one fires at priority 1. Null uses the count of log entries if google_integration is set, and no canary otherwise. Set it when another root owns the integration. | `string` | `null` | no |
| collector | OpenTelemetry Collector that forwards the services' telemetry; null for none:   filter      tag filter that finds its own metrics, such as service:otel-collector   signals     what it carries: spans, metric_points and log_records; default all three   failed_pct  share of data it may fail to send before the priority 2 alert   queue_pct   how full its sending queue may get before the priority 2 alert It also gets a priority 1 alert when its metrics stop. Turn on its internal metrics first. | ```object({ filter = string signals = optional(set(string), ["spans", "metric_points", "log_records"]) failed_pct = optional(number, 5) queue_pct = optional(number, 80) })``` | `null` | no |
| enabled | Set false to create nothing. Every output is then null or empty. Once log_indexes exist, false is refused at plan by design: it would delete them and their logs (README). | `bool` | `true` | no |
| evaluation_delay_seconds | How far behind now the monitors on Google's metrics read. Datadog collects them seven to eight minutes late and recommends 15 minutes for any cloud provider. Everything else uses one minute. | `number` | `900` | no |
| google_integration | Datadog's Google Cloud integration, without a key; null for none:   service_account_email  the account Datadog acts as. Create it in the root, with                          roles/monitoring.viewer and roles/cloudasset.viewer on each project, then                          let the output google_principal impersonate it   projects               ids of the projects to read. Every project costs reads and metrics   regions                locations to read; empty for all   disabled_namespaces    metric namespaces to leave out, such as compute; each one costs reads   collect_resources      also collect the resources themselves, not only metrics One root owns it for each service account. | ```object({ service_account_email = string projects = list(string) regions = optional(list(string), []) disabled_namespaces = optional(list(string), []) collect_resources = optional(bool, false) })``` | `null` | no |
| handles | Datadog notification handles: page for what must wake someone (an on-call or pager handle), notify for the team channel. The plan fails when an alert should page or post and has no handle. | ```object({ page = optional(string) notify = optional(string) })``` | `{}` | no |
| log_indexes | Log indexes, in order. A log goes into the first index whose filter matches and no other, so the list splits all logs without overlap. The last filter must be *, or logs that match nothing are lost:   name            index name; it cannot be changed, or used again once deleted   filter          log search that selects its logs   retention_days  days kept for search; your contract sets which numbers are allowed; default 15   flex_days       total days kept, with the rest in the cheaper Flex tier; null for none   daily_limit     most events a day. Datadog drops the rest from the index until the next day   warning_pct     share of daily_limit that raises an alert; default 80   exclusions      logs not to index, in order: name, filter, and the share to leave out (0 to 1).                   They still count in log_metrics and still cost ingestion This is the whole organization's list, so one root owns it, and every index must be in it. | ```list(object({ name = string filter = string retention_days = optional(number, 15) flex_days = optional(number) daily_limit = number warning_pct = optional(number, 80) exclusions = optional(list(object({ name = string filter = string share = optional(number, 1) })), []) }))``` | `[]` | no |
| log_metrics | Metrics made from logs, keyed by a stable name. They count every log that arrives, also those no index keeps:   filter    log search that selects the logs   group_by  tag name => attribute or tag to split by; default env and service. Every combination of             values is billed as a custom metric, so never split by something without a limit   measure   attribute holding a number, for a distribution; null counts logs   name      metric name; default logs.<key> One root owns each. Chart them through datadog/service's log_events. | ```map(object({ filter = string group_by = optional(map(string), { env = "env", service = "service" }) measure = optional(string) name = optional(string) }))``` | `{}` | no |
| log_pipelines | Log pipelines, keyed by the name shown. Each reads the logs that match filter and copies attributes to where Datadog looks for them. Every value is a list of attribute paths, tried in order:   status_from, service_from, message_from, date_from, trace_id_from, span_id_from   tags_from   tag name => attribute paths, for tags that log_metrics or searches need Google's logs carry severity, for example, and a trace id links a log to its trace. Pipelines belong to the whole organization, so one root owns each. | ```map(object({ filter = string status_from = optional(list(string), []) service_from = optional(list(string), []) message_from = optional(list(string), []) date_from = optional(list(string), []) trace_id_from = optional(list(string), []) span_id_from = optional(list(string), []) tags_from = optional(map(list(string)), {}) }))``` | `{}` | no |
| log_sinks | Log sinks whose export must not fail, keyed by a stable name. The value is the sink's name. Each gets a priority 2 alert when an entry cannot be delivered. | `map(string)` | `{}` | no |
| name_override | Verbatim title, only for adopting a dashboard and monitors that predate the naming convention (ADR-0013). Leave null for new ones. | `string` | `null` | no |
| nat_gateways | Cloud NAT gateways, keyed by a stable name. The value is the gateway's name. Each gets a priority 2 alert when it drops traffic for want of ports: new outgoing connections then fail at random. | `map(string)` | `{}` | no |
| routing | Who hears about the platform's own alerts, as in datadog/service: page_up_to is the highest priority that pages, notify_up_to the highest that posts, and reach caps both (page, post or none). | ```object({ reach = optional(string, "page") page_up_to = optional(number, 1) notify_up_to = optional(number, 2) })``` | `{}` | no |
| sensitive_data | Scanner that finds sensitive data as it arrives and replaces it before it is stored; null for none. It is billed by the volume it reads:   filter    which data to scan; default everything   products  logs (default), apm, rum or events   rules     keyed by a stable name, each with pattern (a regular expression) or             standard_pattern_id (one of Datadog's own, from the data source             datadog_sensitive_data_scanner_standard_pattern); keywords that must come shortly             before a match; exclude, attribute paths to leave alone; and action, redact (default),             hash, or none, which only tags the match With redact or hash the original value is not kept; with none it stays in the log. One root owns the scanner. It is a safety net: the data has left your network by then, so stop it in the application first. | ```object({ filter = optional(string, "*") products = optional(list(string), ["logs"]) rules = map(object({ pattern = optional(string) standard_pattern_id = optional(string) keywords = optional(list(string), []) exclude = optional(list(string), []) action = optional(string, "redact") priority = optional(number, 1) })) })``` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| alert_names | Every alert's title, by key. The key is also its alert tag. Empty when enabled is false. |
| alert_queries | Every alert's metric query, by key, to run by hand against data with a known answer. A query that matches nothing looks exactly like a healthy one. |
| dashboard_id | Dashboard id, or null when nothing is watched or enabled is false. |
| google_principal | Datadog's own Google identity, or null without google_integration. Grant it roles/iam.serviceAccountTokenCreator on the service account; until then no metric arrives. |
| log_metric_names | Metric name by log_metrics key, for log_events in datadog/service. Empty when enabled is false. |
| monitor_ids | Monitor id by alert key, for downtimes and composites elsewhere. |
<!-- END_TF_DOCS -->
