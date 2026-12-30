# gcp/monitoring

Alerts, uptime checks and dashboards for one component in Cloud Monitoring, with the channels that
hear about them. Alerts are PromQL, so rules written for Prometheus carry over once their metric
names are adjusted. It follows [the module standard](../../../docs/spec/module-standard.md).

```hcl
module "alerts" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/monitoring?ref=gcp-monitoring-v0.1.1" # x-release-please-version

  context    = local.context # tenant, environment, component, repo from the root
  name       = "alerts"
  project_id = var.project_id

  notify_emails = { oncall = "oncall@example.com" }

  alerts = {
    failed-jobs = {
      title         = "A Cloud Run job failed"
      query         = "sum by (job_name) (increase(run_googleapis_com:job_completed_execution_count{monitored_resource=\"cloud_run_job\",result=\"failed\"}[10m])) > 0"
      documentation = "Read the failed execution's logs, then run the job again."
      for_seconds   = 0
    }
  }
  uptime_checks = { site = { host = "www.example.com" } }
  dashboards    = { overview = file("dashboards/overview.json") }
}
```

## Prerequisites

Enable `monitoring.googleapis.com` in the project, in its root (for example through
`gcp/project-services`). To alert on several projects from one place, add them to `project_id`'s
metrics scope, also in the root.

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Who hears about it | nobody, and the plan fails if there is anything to hear about | `notify_emails`, `notify_channels` |
| Alerts | none | `alerts = { <name> = { title, query, documentation } }` |
| Alert timing | true for 5 minutes, evaluated every minute, closed after 30 minutes without data | `for_seconds`, `evaluation_interval_seconds`, `auto_close_seconds` |
| Severity | `ERROR` | `severity` |
| Uptime checks | none | `uptime_checks = { <name> = { host, path } }`, HTTPS only, with a valid certificate |
| Down alert | two or more regions failing | none |
| Certificate alert | 14 days before expiry | `certificate_days`, 0 to turn it off |
| Dashboards | none | `dashboards = { <name> = file("...") }` |

## Slack and other channels

Slack needs an authorization that only the console can do. Create the channel there once and pass its
id in `notify_channels`. Its token then never reaches Terraform or its state.

## Writing alerts

- **Metric names.** Google Cloud metrics are available in PromQL under a changed name:
  `run.googleapis.com/request_count` is `run_googleapis_com:request_count`. Metrics sent over OTLP or
  by Managed Service for Prometheus keep their own names.
- **Comparisons.** The query fires for each series it returns, so end it with a comparison. A missing
  metric returns nothing and never fires. Use `absent_over_time(...)` to alert on silence.
- **New metrics.** Google rejects a query whose metric it has never seen. Set
  `validate_metric = false` until the application sends it.

## Grafana dashboards

`dashboards` takes Cloud Monitoring's own JSON. Google provides a converter for Grafana exports:
[Import Grafana dashboards](https://docs.cloud.google.com/monitoring/dashboards/import-grafana-dashboards).
Panels that query Prometheus convert. Panels that query Loki or Tempo do not, and must be rebuilt on
Cloud Logging and Cloud Trace. Import once, check the result in the console, then export its JSON
into the root.

## Naming

Alerts, checks and channels are titled `<prefix>-<name>: <title>`, where the prefix is
`context.name_prefix` or `<tenant>-<environment>-<component>`. Google assigns their ids. Dashboards
keep the `displayName` in their JSON, and are not labeled.

## Cost shape

Dashboards are free, and Google's own metrics are free to store. Metrics you send yourself are billed
by volume. Uptime checks have a free monthly allowance that counts each region separately, so a check
every 5 minutes uses little of it. Google plans to charge for alerts by the metric and by the points
their queries read, from September 2027 at the earliest. Current prices are in
[Cloud Observability pricing](https://cloud.google.com/products/observability/pricing).

## Adopting existing alerts

Set `name_override` to the title prefix in use, add an `import` block for each resource, and require a
plan that changes nothing but titles and labels (ADR-0013).

```hcl
import {
  to = module.alerts.google_monitoring_alert_policy.alert["errors"]
  id = "projects/acme-prod/alertPolicies/1234567890"
}
```

Nothing here holds data and an apply recreates it, so there is no deletion protection.

## Architecture Framework

| Pillar | Default | Trade-off |
|---|---|---|
| Security | HTTPS checks with certificate validation; channel tokens stay out of Terraform | A Slack channel is created once by hand |
| Reliability | An alert that would notify nobody fails the plan; two regions must agree before a down alert | A fault seen from one region only is not reported |
| Cost optimization | Nothing by default; checks every 5 minutes | A one-minute check notices sooner and costs more |
| Operational excellence | Every alert must say what to do | A little more to write per alert |
| Performance | One-minute evaluation | None |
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
| context | ../../_internal/context | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [google_monitoring_alert_policy.alert](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/monitoring_alert_policy) | resource |
| [google_monitoring_alert_policy.certificate](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/monitoring_alert_policy) | resource |
| [google_monitoring_alert_policy.down](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/monitoring_alert_policy) | resource |
| [google_monitoring_dashboard.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/monitoring_dashboard) | resource |
| [google_monitoring_notification_channel.email](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/monitoring_notification_channel) | resource |
| [google_monitoring_uptime_check_config.https](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/monitoring_uptime_check_config) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name of this set of alerts, unique within the component. Kebab-case. Everything the module creates is titled <prefix>-<name>: <title>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| project_id | Project that holds the alerts and dashboards. Its metrics scope decides which projects' metrics they can read. | `string` | n/a | yes |
| alerts | Alert policies, keyed by a stable name. query is PromQL and fires for every series it returns, so end it with a comparison. The alert opens once the query has been true for for_seconds. documentation is Markdown sent with the notification: say what to do. severity is CRITICAL, ERROR or WARNING. An open incident closes after auto_close_seconds without data. Set validate_metric = false for a metric that does not exist yet, such as one an application has not sent. enabled = false keeps the policy but mutes it. | ```map(object({ title = string query = string documentation = string severity = optional(string, "ERROR") for_seconds = optional(number, 300) evaluation_interval_seconds = optional(number, 60) auto_close_seconds = optional(number, 1800) validate_metric = optional(bool, true) enabled = optional(bool, true) }))``` | `{}` | no |
| dashboards | Cloud Monitoring dashboards as JSON, keyed by a stable name, e.g. { overview = file("dashboards/overview.json") }. The JSON is Cloud Monitoring's own format, not Grafana's: convert a Grafana dashboard first (see the README). | `map(string)` | `{}` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| name_override | Verbatim title prefix, only for adopting alerts that predate the naming convention (ADR-0013). Leave null for new ones. | `string` | `null` | no |
| notify_channels | Existing notification channels told about every alert, keyed by a stable name: projects/<p>/notificationChannels/<id>. Use this for Slack, whose channel is authorized in the console, so its token never reaches Terraform. | `map(string)` | `{}` | no |
| notify_emails | Email addresses told about every alert, keyed by a stable name (MS-2.6). The module creates one notification channel for each. | `map(string)` | `{}` | no |
| uptime_checks | Public HTTPS endpoints polled from several regions, keyed by a stable name. Each one gets an alert when two or more regions fail, and another when its certificate has fewer than certificate_days left (0: no certificate alert). content, when set, must appear in the response. Endpoints with internal ingress cannot be checked this way. | ```map(object({ host = string path = optional(string, "/") period_seconds = optional(number, 300) timeout_seconds = optional(number, 10) content = optional(string) certificate_days = optional(number, 14) documentation = optional(string) }))``` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| alert_policy_ids | Alert policy ids, by alerts key. |
| dashboard_ids | Dashboard ids, by dashboards key. |
| notification_channel_ids | Ids of the email channels the module created, by notify_emails key, for alerts defined elsewhere. |
| uptime_check_ids | Uptime check ids (the check_id metric label), by uptime_checks key. |
<!-- END_TF_DOCS -->
