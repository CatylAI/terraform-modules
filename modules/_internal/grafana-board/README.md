# _internal/grafana-board

Writes one Grafana dashboard and its alert rules. `grafana/service` and `grafana/platform` decide what to
measure, and this module decides how it is written for Grafana, so both look and behave the same. It is
not released on its own.

Four things here are not obvious, and each was found by running it against a real Grafana
(`scripts/live`):

- Grafana's Cloud Monitoring data source does not know `$__range` and fails the query. Totals use
  `$window`, a picker on the dashboard.
- The same data source ignores legend formats, so a series is named by a field override.
- It answers a PromQL query with a series, never one number, so a rule reduces it before comparing.
- It reports a refused query as an error, but a dropped connection as no data. A rule that treats no
  data as healthy cannot see that, which is why `grafana/platform` has a heartbeat.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |
| grafana | >= 5.0, < 6.0 |

## Providers

| Name | Version |
| ---- | ------- |
| grafana | >= 5.0, < 6.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| layout | ../board-layout | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [grafana_dashboard.this](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/dashboard) | resource |
| [grafana_folder.this](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/folder) | resource |
| [grafana_rule_group.this](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/rule_group) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| datasource | Metrics data source, the project its queries run in, and an optional Cloud Logging data source. | ```object({ uid = string type = string project_id = optional(string) logs_uid = optional(string) })``` | n/a | yes |
| enabled | Set false to create nothing. | `bool` | n/a | yes |
| evaluation_delay_seconds | How far behind now the rules read. | `number` | n/a | yes |
| folder | Existing folder by uid, or null to create one. | `object({ uid = string })` | n/a | yes |
| labels | Labels of every alert. component, environment and tenant also tag the dashboard. | `map(string)` | n/a | yes |
| panel_order | Every panel key the caller may ever use. A panel's id is its place here, so only append: alerts and bookmarks link by id. | `list(string)` | n/a | yes |
| panels | Panels by key. type is one of:   alertlist           this title's alerts that are not normal   stat, top           one number, or a ranked list, over $window   timeseries, bars    a chart; use $__interval as the window   matrix              one query whose series carry a measure label, one row per value of row   logs                Cloud Logging lines matching filter, in project_id   text                Markdown, height rows tall In a legend, {{label}} names a label. warn and crit draw lines, and floor turns a stat red below it. | ```map(object({ type = string title = string description = optional(string, "") unit = optional(string, "short") queries = optional(list(object({ expr = string, legend = optional(string, ""), floor = optional(number) })), []) warn = optional(number) crit = optional(number) text = optional(string, "") height = optional(number, 4) row = optional(string, "") filter = optional(string, "") project_id = optional(string) }))``` | n/a | yes |
| priorities | Priority, as a string, to severity, pages and notifies (from _internal/observability). | `map(object({ severity = string, pages = bool, notifies = bool }))` | n/a | yes |
| rules | Alert rules by key: a PromQL query, the comparison that fires, its priority, and what silence means (no_data: ok, or alert when the series is gone). errors_alert marks the one rule that also fires when the data source does not answer. slow evaluates every 5 minutes instead of every minute. | ```map(object({ title = string summary = string action = string query = string op = string threshold = number priority = number for_minutes = number no_data = string slow = bool panel = string errors_alert = optional(bool, false) }))``` | n/a | yes |
| runbook_url | Runbook every alert and the dashboard link to. | `string` | n/a | yes |
| sections | Dashboard sections in order, each a title and its panels' keys. A key with no panel is skipped, and so is a section left with none. | `list(object({ title = string, blocks = list(string) }))` | n/a | yes |
| title | Title of the dashboard, the folder and every rule. Alerts carry it as their service label. | `string` | n/a | yes |

## Outputs

| Name | Description |
| ---- | ----------- |
| dashboard | The dashboard as JSON, for the caller's tests. |
| dashboard_uid | Dashboard uid, or null when enabled is false. |
| dashboard_url | Address of the dashboard, or null when enabled is false. |
| folder_uid | Folder that holds everything, or null when enabled is false. |
| rules | Labels, no-data state and query model of each rule, for the caller's tests. |
<!-- END_TF_DOCS -->
