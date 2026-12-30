module "board" {
  source = "../../_internal/grafana-board"

  enabled                  = var.enabled && var.publish
  title                    = local.title
  folder                   = var.folder
  datasource               = var.datasource
  labels                   = local.labels
  runbook_url              = var.runbook_url
  priorities               = module.core.priorities
  evaluation_delay_seconds = var.evaluation_delay_seconds
  sections                 = module.panels.sections
  panels                   = module.panels.panels
  panel_order              = module.panels.panel_order
  rules                    = local.rules
}
