# gcp/platform-dashboard

One page for a whole environment in Cloud Monitoring: whether metrics still arrive, the open incidents, and
every Cloud Run service and Cloud SQL database side by side. It shows the same charts as
[`grafana/platform`](../../grafana/platform/README.md), from the same definitions, with nothing to host. It
follows [the module standard](../../../docs/spec/module-standard.md).

```hcl
module "overview" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/platform-dashboard?ref=gcp-platform-dashboard-v0.1.1" # x-release-please-version

  context    = local.context # tenant, environment, component, repo from the root
  name       = "overview"
  project_id = "acme-monitoring"
  projects   = ["acme-prod"]
}
```

## Prerequisites

- `project_id`'s metrics scope must cover every project in `projects`.

## Defaults, and how to override them

| Setting | Default | Override (in the root's tfvars) |
|---|---|---|
| Projects shown | every one in the metrics scope | `projects` |
| Log sink, NAT and collector panels | none | `log_sinks`, `nat_gateways`, `collector` |
| Query that proves metrics arrive | Cloud Run's log entries | `canary_query` |

## Alerts

The incident list shows every open incident of `project_id`, whichever root made the alert. This module
creates none: use [`gcp/monitoring`](../monitoring/README.md).

`grafana/platform` with `publish = false` draws the same page for a Grafana on your own machine
(ADR-0037).

## Naming

The dashboard is named `<prefix>-<name>`, where the prefix is `context.name_prefix` or
`<tenant>-<environment>-<component>`. It carries the context's labels, to filter the list by.

## Cost shape

Cloud Monitoring does not charge for dashboards, for storing Google's own metrics, or for reading them in
the console. OpenTelemetry Collector metrics are billed by volume. Current prices are in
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
| panels | ../../_internal/platform-panels | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [google_monitoring_dashboard.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/monitoring_dashboard) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| context | Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). | ```object({ tenant = string environment = string component = string repo = string labels = optional(map(string), {}) allowed_environments = optional(list(string)) name_prefix = optional(string) })``` | n/a | yes |
| name | Logical name, unique within the component. Kebab-case. The dashboard is titled <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. | `string` | n/a | yes |
| project_id | Project that holds the dashboard. Its metrics scope must cover every project the dashboard shows. | `string` | n/a | yes |
| canary_query | PromQL that always returns something while metrics arrive. The default counts Cloud Run's log entries. | `string` | `"sum(increase(logging_googleapis_com:log_entry_count{monitored_resource=\"cloud_run_revision\"}[30m]))"` | no |
| collector | OpenTelemetry Collector that forwards the services' telemetry; null for none. selector is the PromQL label matchers that find its own metrics, such as job="otel-collector". prometheus_suffixes is true when it adds _total and _seconds to names. queue_pct is where the queue chart draws the limit. Turn on its internal metrics first. | ```object({ selector = string prometheus_suffixes = optional(bool, false) queue_pct = optional(number, 80) })``` | `null` | no |
| enabled | Set false to create nothing. Every output is then null or empty. | `bool` | `true` | no |
| log_sinks | Log sinks to chart, keyed by a stable name. The value is the sink's name. | `map(string)` | `{}` | no |
| name_override | Verbatim title, only for adopting a dashboard that predates the naming convention (ADR-0013). Leave null for new ones. | `string` | `null` | no |
| nat_gateways | Cloud NAT gateways to chart, keyed by a stable name. The value is the gateway's name. | `map(string)` | `{}` | no |
| projects | Projects whose Cloud Run services and Cloud SQL databases are compared on the dashboard. Empty shows every project in the metrics scope. | `list(string)` | `[]` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| dashboard_id | Id of the dashboard, or null when enabled is false. |
| dashboard_json | The dashboard in Cloud Monitoring's JSON, or null when enabled is false. |
<!-- END_TF_DOCS -->
