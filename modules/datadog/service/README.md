# datadog/service

One service's dashboard, monitors and SLO in Datadog. It takes the same inputs as
[grafana/service](../../grafana/service), and gives the same alerts, words, priorities and dashboard
groups, so a team can move from one to the other. It follows
[the module standard](../../../docs/spec/module-standard.md).

```hcl
module "api_monitoring" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/datadog/service?ref=datadog-service-v0.1.0" # x-release-please-version

  context     = local.context # tenant, environment, component, repo from the root
  name        = "api"
  runbook_url = "https://docs.example.com/orders/runbook"
  handles     = { page = "@oncall-orders", notify = "@slack-orders" }

  requests   = { source = "apm", resource = "orders-api", env = "prod" }
  thresholds = { latency_p95_ms = 800, expect_traffic = true }
  slo        = { target_pct = 99.9, low_traffic = false }
  cloud_run  = { service = "acme-prod-orders-api", project_id = "acme-prod", expect_instances = true }
}
```

> **Tested against mocks only.** This module has never run against a live Datadog account. Its
> dashboard JSON was checked against Datadog's published API schema. Its queries were not checked
> against data. Read [Check a monitor before you trust it](#check-a-monitor-before-you-trust-it) first.

## Prerequisites

- The root configures the `datadog` provider. Its keys come from the environment (`DD_API_KEY`,
  `DD_APP_KEY`), never from a variable.
- For `cloud-run`, `load-balancer`, databases, queues and jobs: Datadog's Google Cloud integration
  covers the project. [datadog/platform](../platform) sets it up.
- For `apm`: the service sends traces, tagged with `service`, `env` and `version`.
- The handles exist in Datadog. A handle Datadog does not know notifies nobody, and no plan shows it.

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Dashboard | always | `enabled = false` turns everything off |
| Failed requests | over 5% for 5 minutes, and 2 failures or more | `thresholds.error_pct`, `error_min_failures` |
| Slow requests | no alert; it takes 20 requests in the hour | `thresholds.latency_p95_ms`, `latency_min_requests` |
| No traffic | no alert | `thresholds.expect_traffic = true` |
| SLO and burn-rate alerts | none | `slo = { target_pct, low_traffic }` |
| Who hears about it | priority 1 pages, 1 and 2 are posted | `routing`, or `routing.reach = "post"` outside production |
| Handles | none, and the plan fails if an alert needs one | `handles = { page, notify }` |
| Delay on Google's metrics | 15 minutes | `evaluation_delay_seconds` |
| Uptime checks | none; every 5 minutes from 3 locations once set | `uptime_checks = { <name> = { url } }` |
| Software catalog | no entry | `catalog = { owner, description }` |

## Where requests are counted

| `source` | Reads | Use it when |
|---|---|---|
| `apm` | trace metrics | the service sends traces; it is the fastest and most exact |
| `cloud-run` | Google's metrics for the service | there are no traces |
| `load-balancer` | Google's metrics for the URL map | callers only come through the load balancer |

- **Failures on traces are hits with a 5xx status.** Datadog's own `.errors` metric is empty for
  OpenTelemetry services, and an alert on an empty metric never fires. Change `requests.failed_filter`
  if your spans carry the status under another tag.
- **The trace metric's name depends on the setup.** `trace.http.server.request` is what OpenTelemetry
  HTTP servers get under Datadog's current operation names. Look yours up and set `requests.metric`.
- **Sampling.** Count traces before sampling them, or the numbers are too low.
- **Google's percentiles cannot be combined.** The latency panels and alert read the slowest revision.
- **Cloud Run does not count every failure.** Requests refused before they reach an instance are
  missing from its metric. A `load_balancer` or an uptime check sees those.

## How the alerts work

- **Pages.** `handles.page` is only inside the alert block of a message, so a recovery wakes nobody.
  `handles.notify` hears about every change. An alert that should reach someone and has no handle
  fails the plan.
- **Silence.** Heartbeats (no traffic, nothing running, database down, job missing) alert when data
  stops. All others resolve, because a counter of failures has no data until something fails.
- **Datadog cannot miss what it never saw.** A heartbeat on a metric that has not arrived once stays
  quiet. Check that data flows before you rely on it.
- **When the integration fails,** Datadog cannot tell a stopped service from metrics that no longer
  arrive, so every heartbeat on Google's metrics fires, along with the canary of datadog/platform.
- **Parts.** The failed-request, latency and some burn-rate alerts need several things to be true at once.
  Each condition is its own monitor, tagged `part_of`, with priority 5 and no handle. Only the
  composite notifies. To silence the alert, mute the composite.
- **Burn rate.** Traces with normal traffic use Datadog's own burn-rate monitor. It cannot wait for
  late data and has no failure floor, so Google's metrics and `low_traffic` use metric monitors with
  the same limits. No window of Datadog's own monitor is longer than 48 hours, so the slowest tier is
  1.5 times the budget over 2 days.
- **Jobs.** `every_minutes` is at most 5040 (3.5 days), because a monitor reads at most one week.
  Watch a weekly job another way.

## Check a monitor before you trust it

A query that matches nothing looks exactly like a healthy one. For each entry in `alert_queries`:

1. Paste the query into Datadog's Metrics Explorer, without the time window at the front.
2. Pick a time with a known answer, such as yesterday's peak or your last incident, and compare the
   number with the service's logs or Google's console.
3. If it is empty, remove filters one at a time until data appears. The last one removed is wrong.
4. In a test environment, set the threshold low enough to fire. Check that the page and the post
   arrive, then set it back.

## What was checked, and what was not

Checked in Datadog's documentation on 2026-12-27:

| Metrics | Source |
|---|---|
| `gcp.run.request_count`, `request_latencies.*`, `container.instance_count`, `container.cpu.utilizations.*`, `container.memory.utilizations.*`, `container.startup_latencies.avg`, `job.completed_execution_count` | [Cloud Run](https://docs.datadoghq.com/integrations/google_cloud_run/) |
| `gcp.loadbalancing.https.request_count`, `backend_request_count`, `total_latencies.*`, `backend_latencies.*` | [Load Balancing](https://docs.datadoghq.com/integrations/google_cloud_loadbalancing/) |
| `gcp.cloudsql.database.up`, `cpu.utilization`, `memory.utilization`, `disk.utilization` | [Cloud SQL](https://docs.datadoghq.com/integrations/google_cloudsql/) |
| `gcp.pubsub.subscription.oldest_unacked_message_age`, `dead_letter_message_count` | [Pub/Sub](https://docs.datadoghq.com/integrations/google_cloud_pubsub/) |
| `gcp.logging.log_entry_count` | [Cloud Logging](https://docs.datadoghq.com/integrations/google_stackdriver_logging/) |
| `trace.<span>.hits` and `trace.<span>`, with the tags `service`, `env`, `version`, `resource_name`, `http.status_code` | [Trace metrics](https://docs.datadoghq.com/tracing/metrics/metrics_namespace/) |

**Not confirmed by Datadog's documentation. Check these first:**

- **Tags on Google's metrics.** The pages list metrics, not tags. The module uses Google's own label
  names: `service_name`, `revision_name`, `response_code`, `response_code_class`, `state`, `job_name`,
  `result`, `url_map_name`, `matched_url_path_rule`, `database_id`, `subscription_id`, `severity`,
  `project_id`. Tag values are assumed to be Google's too: `5xx` on Cloud Run, `500` on the load
  balancer.
- **`trace.http.client.request`**, the default for `dependencies`. It follows the pattern of the
  server's name and is not listed.
- **Uptime checks.** The integration lists no metric for Google's uptime checks, so `uptime_checks`
  creates Datadog synthetic tests and takes a `url`, where grafana/service takes a `check_id`.

## Differences from grafana/service

- `handles` replaces the contact points of grafana/platform. There is no data source or folder.
- `requests` has `env`, `failed_filter`, `endpoint_tag` and `version_tag`, and `apm` replaces `otel`.
- Queries in `alerts`, `panels` and `tool_calls` are Datadog queries.
- `slo` always covers 30 days. The burn rates suit no shorter window, and Datadog has none of 28 days.
- Start-up time shows the average. Datadog gets no percentile for it.

## Naming

Everything is titled `<prefix>-<name>`, where the prefix is `context.name_prefix` or
`<tenant>-<environment>-<component>`. Datadog assigns the ids. Monitors, tests and the SLO carry the
context's labels as `key:value` tags, plus `env`, `service`, `alert`, `severity`, `page` and `notify`.
A dashboard takes only a `team` tag, from `context.labels.team`.

## Cost shape

Monitors, dashboards and SLOs on metrics have no price of their own. Synthetic tests are billed per
run, and each location is a run: one check every 5 minutes from 3 locations is about 26,000 runs a
month. Traces are billed by host and by volume. Metrics your application sends are custom metrics,
billed by the number of tag combinations. Google also bills Datadog's reads of its monitoring API.
Current prices are in [Datadog pricing](https://www.datadoghq.com/pricing/list/).

## Adopting existing monitors

Set `name_override` to the title in use, add an `import` block for each resource, and require a plan
that changes only what you expect (ADR-0013).

```hcl
import {
  to = module.api_monitoring.datadog_dashboard_json.this[0]
  id = "abc-def-ghi"
}
```

Nothing here holds data and an apply recreates it, so there is no deletion protection. The SLO's
history is calculated from its metrics and returns with it.

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | No key is an input; checks use HTTPS | The root must supply the keys through its environment |
| Reliability | An alert that would reach nobody fails the plan; silence alerts on heartbeats; two locations must agree before a page | A fault seen from one location only is not reported |
| Cost optimization | No synthetic tests until you ask for them | Without one, nothing sees a service that no request reaches |
| Operational excellence | Every alert says what to do and links the runbook; same words in Grafana and Datadog | Composite alerts add part monitors to the list |
| Performance | Queries read metrics, never traces or logs | A new breakdown needs a tag on the metric |
| Sustainability | Uses metrics that are already collected | None |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |
| datadog | >= 4.20, < 5.0 |

## Providers

| Name | Version |
| ---- | ------- |
| datadog | >= 4.20, < 5.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| context | ../../_internal/context | n/a |
| core | ../../_internal/observability | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [datadog_dashboard_json.this](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/dashboard_json) | resource |
| [datadog_monitor.burn](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/monitor) | resource |
| [datadog_monitor.composite](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/monitor) | resource |
| [datadog_monitor.part](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/monitor) | resource |
| [datadog_monitor.single](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/monitor) | resource |
| [datadog_service_level_objective.this](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/service_level_objective) | resource |
| [datadog_software_catalog.this](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/software_catalog) | resource |
| [datadog_synthetics_test.uptime](https://registry.terraform.io/providers/DataDog/datadog/latest/docs/resources/synthetics_test) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name of the service, unique within the component. Kebab-case. The dashboard, monitors and SLO are titled <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| requests | What counts as a request, and so what errors, latency and the SLO are measured on:   source         cloud-run or load-balancer (Google's metrics, through Datadog's Google Cloud                  integration), or apm (trace metrics)   resource       the Cloud Run service name, the URL map name, or the APM service name   project_id     project the service runs in; needed when several are integrated   env            apm only, and required there: the value of the env tag   metric         apm only: the entry span's trace metric, without a suffix. The default is what                  OpenTelemetry HTTP servers get under Datadog's current operation names   failed_filter  apm only: the tag filter that selects failed requests   endpoint_tag   tag naming the route, for the per-endpoint panels   version_tag    tag naming the release, for the release panels A traced service should use apm: Google's metrics arrive about eight minutes late and cannot tell one route from another. | ```object({ source = string resource = string project_id = optional(string) env = optional(string) metric = optional(string, "trace.http.server.request") failed_filter = optional(string, "http.status_code:5*") endpoint_tag = optional(string) version_tag = optional(string) })``` | n/a | yes |
| runbook_url | HTTPS link to the service's runbook. Every alert carries it. | `string` | n/a | yes |
| alerts | Further alerts, keyed by a stable name:   title, summary   what is wrong, and what it means for the people using the service   action           what to do first   query            Datadog monitor query up to the comparison, window included, such as                    sum(last_1h):sum:orders.refunds{!outcome:ok} by {outcome}.as_count()   op               gt (default) or lt   priority         1 outage, 2 needs work today, 3 worth a look, 4 informational; default 3   no_data          ok (default), or alert for a heartbeat, whose silence is the fault   delay_seconds    how far behind now it reads; use 900 for Google's metrics; default 60 Alert on everything but the good outcomes (!outcome:ok), so a new failure alerts without an edit. Never set a threshold the service crosses on a normal day. | ```map(object({ title = string summary = string action = string query = string threshold = number op = optional(string, "gt") priority = optional(number, 3) no_data = optional(string, "ok") delay_seconds = optional(number, 60) }))``` | `{}` | no |
| browser_errors_query | Datadog metric query for errors seen in browsers, for a frontend; null for none. | `string` | `null` | no |
| catalog | Entry in Datadog's software catalog; null for none. The catalog is one list for the whole organization, so set this in one environment's root only, normally production. owner is a Datadog team handle. tier says how much depends on the service, lifecycle where it stands. | ```object({ owner = string description = string tier = optional(string) lifecycle = optional(string, "production") repo_url = optional(string) docs_url = optional(string) depends_on = optional(list(string), []) })``` | `null` | no |
| cloud_run | Cloud Run service behind this one, for the platform and log panels and the memory alert; null for none. expect_instances = true alerts when no instance runs for 10 minutes: set it only with a minimum of one instance. | ```object({ service = string project_id = optional(string) expect_instances = optional(bool, false) memory_pct = optional(number, 90) })``` | `null` | no |
| databases | Cloud SQL instances the service depends on, keyed by a stable name. id is <project>:<instance>. Each gets a priority 1 alert when down and a priority 2 alert when its disk passes disk_pct. Set alerts = false when another service already alerts on it. | ```map(object({ id = string disk_pct = optional(number, 90) alerts = optional(bool, true) }))``` | `{}` | no |
| dependencies | Outgoing calls: the trace metric of client spans, without a suffix, the tag naming the callee and the tag filter that selects this service; null for none. Datadog keeps few span attributes as tags on trace metrics; resource_name is always there. | ```object({ metric = optional(string, "trace.http.client.request") tag = optional(string, "resource_name") filter = string })``` | `null` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| evaluation_delay_seconds | How far behind now the monitors on Google's metrics read. Datadog collects them seven to eight minutes late and recommends 15 minutes for any cloud provider. Trace metrics use one minute. | `number` | `900` | no |
| failure_scenarios | How this service fails, in the order a responder should check: what happens, which panel shows it, and what alerts. | ```list(object({ scenario = string shown_by = string alerts = string }))``` | `[]` | no |
| handles | Datadog notification handles: page for what must wake someone (an on-call or pager handle), notify for the team channel. The plan fails when an alert should page or post and has no handle. | ```object({ page = optional(string) notify = optional(string) })``` | `{}` | no |
| jobs | Cloud Run jobs that belong to the service, keyed by a stable name. A failed execution gets a priority 2 alert. every_minutes, when set, also alerts when no execution succeeds for twice that long: a job that never starts never fails. | ```map(object({ job = string project_id = optional(string) every_minutes = optional(number) }))``` | `{}` | no |
| load_balancer | Load balancer in front of the service, for the panels that tell its own failures from the service's; null for none. | ```object({ url_map = string project_id = optional(string) })``` | `null` | no |
| log_events | Named log events to chart, keyed by the title shown. The value is a Datadog count metric, such as an entry of datadog/platform's log_metric_names, or a Google log-based metric (gcp.logging.user.<name>). | `map(string)` | `{}` | no |
| logs_query | Datadog log search that selects this service's logs, such as service:orders-api, for the panel of latest errors; null for none. | `string` | `null` | no |
| name_override | Verbatim title, only for adopting a dashboard and monitors that predate the naming convention (ADR-0013). Leave null for new ones. | `string` | `null` | no |
| panels | Further dashboard groups, placed after the built-in ones. Each query has a Datadog metric query in expr and a legend; grouped series add their own tags to it. type is timeseries (default), bars, stat, or top for a ranked list. aggregator reduces a stat or top query to one number: sum (default), avg, max, min, last or percentile. | ```list(object({ title = string panels = list(object({ title = string description = optional(string, "") type = optional(string, "timeseries") queries = list(object({ expr = string legend = optional(string, "") aggregator = optional(string, "sum") })) })) }))``` | `[]` | no |
| release | Version now deployed, shown beside the release panels; null for none. | `string` | `null` | no |
| routing | Who hears about an alert, by its priority (1 outage to 4 informational). page_up_to is the highest priority that pages, notify_up_to the highest that posts. reach caps both: page, post (never page) or none. Set reach = "post" in a non-production root. The handles are left out of a message that should not reach them. | ```object({ reach = optional(string, "page") page_up_to = optional(number, 1) notify_up_to = optional(number, 2) })``` | `{}` | no |
| service_kind | What the service is: api, tool-server, agent, gateway or frontend. Sets the order of the dashboard; it hides nothing. | `string` | `"api"` | no |
| slo | Availability objective and its burn-rate alerts; null for none. target_pct is the share of requests that must succeed over 30 days, the one window that suits the burn rates and that Datadog has. low_traffic is required: true below a few hundred requests an hour, where the standard windows fire on one or two failures; its alerts then look back 3 and 7 days, and take 5 failures to page and 2 to post. min_failures raises that. policy_url links the error budget policy. Leave it null outside production. | ```object({ target_pct = number low_traffic = bool min_failures = optional(number, 1) policy_url = optional(string) })``` | `null` | no |
| subscriptions | Pub/Sub subscriptions the service consumes, keyed by a stable name. Each gets a priority 2 alert when its oldest message waits longer than max_age_seconds, and another when a message is given up on and sent to the dead-letter topic. | ```map(object({ id = string project_id = optional(string) max_age_seconds = optional(number, 900) }))``` | `{}` | no |
| thresholds | When the request alerts fire:   error_pct            failed share of requests over 5 minutes   error_min_failures   failures it takes in those 5 minutes, so one failure at night stays quiet   latency_p95_ms       95th percentile over one hour; null for no latency alert   latency_min_requests requests it takes in that hour, so one slow request at night stays quiet   expect_traffic       alert when no request arrives for 30 minutes; only for a service with constant traffic | ```object({ error_pct = optional(number, 5) error_min_failures = optional(number, 2) latency_p95_ms = optional(number) latency_min_requests = optional(number, 20) expect_traffic = optional(bool, false) })``` | `{}` | no |
| tool_calls | Tool calls of an agent or tool server: a count metric, the tag naming the tool and the tag filter that selects failed calls; null for none. | ```object({ metric = string tool_tag = string error_filter = optional(string, "outcome:error") })``` | `null` | no |
| uptime_checks | Public HTTPS addresses Datadog calls from several locations, keyed by a stable name. Each gets a priority 1 alert when two locations fail. This is the only alert that sees a service no request reaches. content, when set, must appear in the response. Each run is billed, once per location. | ```map(object({ url = string content = optional(string) period_seconds = optional(number, 300) locations = optional(list(string), ["aws:us-east-1", "aws:us-west-2", "aws:eu-west-1"]) }))``` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| alert_names | Every alert's title, by key. The key is also its alert tag. Empty when enabled is false. |
| alert_queries | Every metric query the alerts read, by key, to run by hand against data with a known answer. A composite's parts are <alert>/<part>. A query that matches nothing looks exactly like a healthy one. |
| dashboard_id | Dashboard id, or null when enabled is false. |
| monitor_ids | Id of the monitor that notifies, by alert key, for downtimes and for composites elsewhere. Uptime checks have their own. |
| slo_id | SLO id, or null without an slo or when enabled is false. |
<!-- END_TF_DOCS -->
