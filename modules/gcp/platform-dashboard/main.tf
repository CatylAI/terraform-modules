module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-platform-dashboard"
  name_override = var.name_override
}

# What the dashboard shows, shared with grafana/platform so that both draw the same charts.
module "panels" {
  source = "../../_internal/platform-panels"

  alert_list   = true # every open incident of the project
  canary_query = var.canary_query
  projects     = var.projects
  log_sinks    = var.log_sinks
  nat_gateways = var.nat_gateways
  collector    = var.collector
}

module "board" {
  source = "../../_internal/gcp-board"

  title    = module.context.name
  labels   = module.context.labels
  sections = module.panels.sections
  panels   = module.panels.panels
}

resource "google_monitoring_dashboard" "this" {
  count = var.enabled ? 1 : 0

  project        = var.project_id
  dashboard_json = module.board.dashboard_json
}
