# _internal/gcp-board

Writes one dashboard in Cloud Monitoring's own JSON. `gcp/service-dashboard` and `gcp/platform-dashboard`
decide what to show, and this module decides how it is written for Google. It is not released on its own.

What differs from Grafana, because Cloud Monitoring works differently:

- The chart's resolution is `${__interval}`, with braces.
- There is no picker for the period of a total, so `window` fixes it and the title names it.
- A scorecard holds one query, so a stat with two becomes two tiles.
- A chart draws its limits in one color, so it shows only `crit`. A scorecard shows both.
- A panel has no description, and units are [UCUM](https://ucum.org/ucum). An unknown unit becomes a plain
  number.
- The grid is 48 columns wide, and a heading must be 3 or 4 rows tall.

`gcloud monitoring dashboards create --validate-only` checks the JSON without creating anything.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| layout | ../board-layout | n/a |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| labels | Labels of the dashboard, to filter the list by. | `map(string)` | n/a | yes |
| panels | Panels by key. type is one of:   alertlist           this title's alerts that are not normal   stat, top           one number, or a ranked list, over $window   timeseries, bars    a chart; use $__interval as the window   matrix              one query whose series carry a measure label, one row per value of row   logs                Cloud Logging lines matching filter, in project_id   text                Markdown, height rows tall In a legend, {{label}} names a label. warn and crit draw lines, and floor turns a stat red below it. | ```map(object({ type = string title = string description = optional(string, "") unit = optional(string, "short") queries = optional(list(object({ expr = string, legend = optional(string, ""), floor = optional(number) })), []) warn = optional(number) crit = optional(number) text = optional(string, "") height = optional(number, 4) row = optional(string, "") filter = optional(string, "") project_id = optional(string) }))``` | n/a | yes |
| sections | Dashboard sections in order, each a title and its panels' keys. A key with no panel is skipped, and so is a section left with none. | `list(object({ title = string, blocks = list(string) }))` | n/a | yes |
| title | Name of the dashboard in Cloud Monitoring's list. | `string` | n/a | yes |
| window | Period that totals cover. Cloud Monitoring has no picker for it, so it is fixed and named in each title. | `string` | `"24h"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| dashboard_json | The dashboard in Cloud Monitoring's own JSON. |
<!-- END_TF_DOCS -->
