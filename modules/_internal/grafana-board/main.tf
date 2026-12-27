# Draws one Grafana dashboard and creates its alert rules, for the public modules that decide what goes
# on it (grafana/service, grafana/platform). How a panel or a rule is written for Grafana lives only here.

locals {
  folder_uid = var.folder != null ? var.folder.uid : one(grafana_folder.this[*].uid)

  # Fixed before the dashboard exists, so an alert can link to its panel in the same apply.
  dashboard_uid = "tf-${substr(sha1(var.title), 0, 24)}"
  panel_ids     = { for i, b in var.panel_order : b => i + 1 }
}

resource "grafana_folder" "this" {
  # An object, so that the plan knows whether there is one before it knows its uid (MS-2.6).
  count = var.enabled && var.folder == null ? 1 : 0

  title                        = var.title
  prevent_destroy_if_not_empty = true
}
