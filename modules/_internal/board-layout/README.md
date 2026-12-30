# _internal/board-layout

Where each panel goes on a dashboard: text above, charts in rows of two or three, tables and logs below,
and a section with nothing to show left out. `_internal/grafana-board` and `_internal/gcp-board` both
place their panels with it, so the two dashboards read the same from top to bottom (ADR-0037). It creates
nothing and needs no provider.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| terraform | >= 1.14, < 2.0 |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| panels | Type of each panel by key, and the height of a text panel in rows. | `map(object({ type = string, height = number }))` | n/a | yes |
| sections | Sections in order, each a title and its panels' keys. A key with no panel is skipped, and so is a section left with none. | `list(object({ title = string, blocks = list(string) }))` | n/a | yes |
| heading_height | Rows a section's heading takes. | `number` | `1` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| sections | The sections that have panels: title, the row its heading takes, and its panels in reading order. |
| shown | Position of each panel that is shown: x, y, w and h in a grid 24 columns wide. |
<!-- END_TF_DOCS -->
