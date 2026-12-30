# grafana/platform

What one root sets up once for a whole Grafana: the Google Cloud data sources, who is told about an
alert, an alarm for when monitoring itself fails, and a dashboard across all services.
[`grafana/service`](../service/README.md) builds on it. It follows
[the module standard](../../../docs/spec/module-standard.md).

```hcl
module "platform" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/grafana/platform?ref=grafana-platform-v0.2.0" # x-release-please-version

  context            = local.context # tenant, environment, component, repo from the root
  name               = "platform"
  metrics_project_id = "acme-monitoring"
  runbook_url        = "https://docs.example.com/monitoring/runbook"

  delivery = {
    post                   = { contact_point = "team-chat" }
    page                   = { emails = ["oncall@example.com"] }
    watchdog_contact_point = "dead-mans-switch"
  }
}
```

## Prerequisites

- **Grafana 13 on Google Cloud**, running as a service account of its own with
  `roles/monitoring.viewer` on `metrics_project_id`, and `roles/logging.viewer` for logs. The data
  source uses that identity, so there is no key to leak or rotate. Grafana Cloud cannot do this: there
  it needs a service account key to alert on Google's metrics.
- **At least one Grafana instance with its CPU always on.** Rules are evaluated in the background. On
  Cloud Run, an instance that sleeps between requests evaluates nothing. For dashboards alone, set
  `publish = false`: the module then creates nothing and outputs `dashboard_json` for a file.
- The projects to watch, in `metrics_project_id`'s metrics scope.
- The provider's own credential, in the root: a Grafana service account token, never in Terraform's
  state or files.

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Google data source | Cloud Monitoring as `google-metrics`, without a key | `metrics_datasource_uid` |
| Created in Grafana | yes | `publish = false` only outputs `dashboard_json` |
| Kind of data source | Cloud Monitoring | `metrics_datasource_type = "prometheus"`, with `publish = false`, for one that answers PromQL |
| Logs data source | none | `logs_datasource_uid` |
| Delivery | Grafana's policy is left alone, so nothing here notifies anyone | `delivery` |
| Canary | Cloud Run's log entries, over 30 minutes | `canary_query` |
| Watchdog | none | `delivery.watchdog_contact_point` |
| Repeats | every 24 hours, pages every 4 | `delivery.repeat_hours`, `delivery.page_repeat_hours` |
| Collector, log sink and NAT alerts | none | `collector`, `log_sinks`, `nat_gateways` |

The same overview is available in Google's own console, with nothing to host:
[`gcp/platform-dashboard`](../../gcp/platform-dashboard/README.md). Both draw the panels defined in one place
(ADR-0037), so a Grafana on your own machine shows what the console shows.

## Who is told

Rules carry the labels `page` and `notify`. The policy sends `page = "true"` to `page` and to `post`,
other alerts to `post`, and mutes `notify = "false"`: those show on the dashboard only. An alert without
the labels, such as one made by hand, is posted.

**This is Grafana's whole notification policy.** Setting `delivery` replaces what is there, so only one
root may set it. Copy routes made by hand into code first.

Slack and pagers need a secret. Add their contact point once in Grafana and give its name here, and the
secret never reaches Terraform's state.

## When monitoring itself fails

Two faults silence every alert, and neither shows on a dashboard nobody is looking at:

- **Google cannot be read.** Grafana's data source reports some failures, such as a dropped connection,
  as "no data", which most rules rightly take as healthy. The canary reads a metric that is always
  there, and pages when it is gone for 10 minutes. The default needs a Cloud Run service that logs at
  least every 30 minutes. Set `canary_query` if yours all scale to zero.
- **Grafana is down.** Nothing inside it can say so. The watchdog is an alert that always fires, sent
  every 5 minutes to an outside service that raises the alarm when it stops. Set
  `watchdog_contact_point`: without it, nobody learns that Grafana has stopped.

Failed queries are posted together in one message, never paged, and whatever the rule's priority. The
canary does the paging, for all services at once.

## The collector

The Collector publishes its own metrics without the `_total` and `_seconds` endings that Prometheus users
expect. Set `collector.prometheus_suffixes = true` only if its configuration sets both
`without_type_suffix` and `without_units` to `false`. With the wrong setting `collector-down` fires at
once, and the others never do.

## Naming

The folder, dashboard, rules and contact points are titled `<prefix>-<name>`, where the prefix is
`context.name_prefix` or `<tenant>-<environment>-<component>`. Data sources are named by their uid.

## Cost shape

Everything here is configuration, which Grafana does not charge for. Google charges for reading metrics
through its API, by the points returned; its own metrics are free to store. The dashboard reads every
project in the scope, so limit `projects` when there are many. Current prices are in
[Cloud Observability pricing](https://cloud.google.com/products/observability/pricing).

## Adopting an existing Grafana

Import the data source and the notification policy, and require a plan you can explain line by line
(ADR-0013). An `import` block for the policy uses the id `policy`.

```hcl
import {
  to = module.platform.grafana_data_source.metrics[0]
  id = "google-metrics"
}
```

Nothing here holds data and an apply recreates it, so there is no deletion protection.

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | Grafana's own identity, read-only roles, no keys; tokens for chat and pagers stay out of Terraform | Grafana must run on Google Cloud; a chat contact point is made once by hand |
| Reliability | A canary for the data source, a dead man's switch for Grafana | The dead man's switch needs an outside service |
| Cost optimization | One data source and one policy for every service | None |
| Operational excellence | Priority decides who is told, in one place | One root owns the whole policy |
| Performance | Rules read four minutes behind now, after Google has published | An alert is that much later |
| Sustainability | Uses metrics Google already collects | None |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |
| grafana | >= 5.3, < 6.0 |

## Providers

| Name | Version |
| ---- | ------- |
| grafana | >= 5.3, < 6.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| board | ../../_internal/grafana-board | n/a |
| context | ../../_internal/context | n/a |
| core | ../../_internal/observability | n/a |
| panels | ../../_internal/platform-panels | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [grafana_apps_notifications_receiver_v1beta1.email](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/apps_notifications_receiver_v1beta1) | resource |
| [grafana_apps_notifications_timeinterval_v1beta1.always](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/apps_notifications_timeinterval_v1beta1) | resource |
| [grafana_data_source.logs](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/data_source) | resource |
| [grafana_data_source.metrics](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/data_source) | resource |
| [grafana_notification_policy.this](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/notification_policy) | resource |
| [grafana_rule_group.watchdog](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/rule_group) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| metrics_project_id | Project whose metrics scope covers everything to be watched. Grafana reads it as the service account it runs as, which needs roles/monitoring.viewer there; no key is involved. | `string` | n/a | yes |
| name | Logical name, unique within the component. Kebab-case. The dashboard, folder and rules are titled <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| runbook_url | HTTPS link to the runbook for the monitoring platform. Every alert carries it. | `string` | n/a | yes |
| canary_query | PromQL that always returns something while metrics can be read. When it returns nothing, or fails, every other alert is blind, so this one fires at priority 1. The default counts Cloud Run's log entries. Google refuses a query on a metric of several resource types that does not name one with monitored_resource. | `string` | `"sum(increase(logging_googleapis_com:log_entry_count{monitored_resource=\"cloud_run_revision\"}[30m]))"` | no |
| collector | OpenTelemetry Collector that forwards the services' telemetry; null for none:   selector          PromQL label matchers that find its own metrics, such as job="otel-collector"   prometheus_suffixes  true when it adds _total and _seconds to names, which it does only with                     without_type_suffix and without_units both set to false   failed_pct        share of data it may fail to send before the priority 2 alert   queue_pct         how full its sending queue may get before the priority 2 alert It also gets a priority 1 alert when its metrics stop. Turn on its internal metrics first. | ```object({ selector = string prometheus_suffixes = optional(bool, false) failed_pct = optional(number, 5) queue_pct = optional(number, 80) })``` | `null` | no |
| delivery | Where alerts go. post hears every alert labelled notify = "true", and page those labelled page = "true" as well. Each is either emails, for which the module creates a contact point, or contact_point, the name of one that exists. Use the second for Slack or a pager: add it once in Grafana, so its token never reaches Terraform. Without page, alerts that should page are only posted. watchdog_contact_point names a contact point for a dead man's switch: an alert that always fires, sent every 5 minutes to a service that raises the alarm when it stops. This is Grafana's whole notification policy, so one root owns it. Null leaves the policy alone. | ```object({ post = object({ emails = optional(list(string), []) contact_point = optional(string) }) page = optional(object({ emails = optional(list(string), []) contact_point = optional(string) })) watchdog_contact_point = optional(string) repeat_hours = optional(number, 24) page_repeat_hours = optional(number, 4) })``` | `null` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| evaluation_delay_seconds | How far behind now the alerts read. Google publishes its metrics up to about four minutes late, and an alert that reads the newest minutes sees a dip that is not there. Set 0 for metrics that arrive at once. | `number` | `240` | no |
| log_sinks | Log sinks whose export must not fail, keyed by a stable name. The value is the sink's name. Each gets a priority 2 alert when an entry cannot be delivered. | `map(string)` | `{}` | no |
| logs_datasource_uid | Uid to give a Cloud Logging data source; null for none. Grafana must have the googlecloud-logging-datasource plugin installed, and its service account roles/logging.viewer. It serves panels only: Grafana cannot alert on it. | `string` | `null` | no |
| metrics_datasource_type | Kind of data source metrics_datasource_uid is: stackdriver, which the module creates, or prometheus for one of your own that answers PromQL, such as a relay to Google for a Grafana on your machine. The second needs publish = false. | `string` | `"stackdriver"` | no |
| metrics_datasource_uid | Uid given to the Cloud Monitoring data source. Pass it to grafana/service as datasource.uid. | `string` | `"google-metrics"` | no |
| name_override | Verbatim title, only for adopting a dashboard and rules that predate the naming convention (ADR-0013). Leave null for new ones. | `string` | `null` | no |
| nat_gateways | Cloud NAT gateways, keyed by a stable name. The value is the gateway's name. Each gets a priority 2 alert when it drops traffic for want of ports: new outgoing connections then fail at random. | `map(string)` | `{}` | no |
| projects | Projects whose Cloud Run services and Cloud SQL databases are compared on the dashboard. Empty shows every project in the metrics scope. | `list(string)` | `[]` | no |
| publish | Create the data sources, dashboard, alerts and delivery in Grafana. Set false for a Grafana that reads its dashboards from files and evaluates no alerts, such as one that runs only while someone looks at it: the module then creates nothing and dashboard_json holds the dashboard, without its list of alerts. | `bool` | `true` | no |
| routing | Who hears about the platform's own alerts, as in grafana/service: page_up_to is the highest priority that pages, notify_up_to the highest that posts, and reach caps both (page, post or none). | ```object({ reach = optional(string, "page") page_up_to = optional(number, 1) notify_up_to = optional(number, 2) })``` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| alert_queries | Every alert's PromQL, by key, to run by hand against data with a known answer. |
| dashboard_json | The dashboard as JSON, for a Grafana that reads dashboards from files (publish = false). Null when enabled is false. |
| dashboard_url | Address of the platform dashboard, or null when enabled is false. |
| datasource | What grafana/service takes as its datasource input, or null when enabled is false. With publish = false the data source is yours to create, under this uid. |
| folder_uid | Folder of the platform dashboard and rules, or null when enabled is false. |
<!-- END_TF_DOCS -->
