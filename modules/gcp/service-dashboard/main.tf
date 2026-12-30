module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-service-dashboard"
  name_override = var.name_override
}

module "core" {
  source = "../../_internal/observability"

  service_kind = var.service_kind
  # Only its order of the sections is used. It computes alert tiers too, so any valid objective will do.
  slo = { target_pct = 99, window_days = 30, low_traffic = false }
}

# What the dashboard shows, shared with grafana/service so that both draw the same charts.
module "panels" {
  source = "../../_internal/service-panels"

  layout     = module.core.layout
  alert_list = false # Google lists incidents by policy, which this module does not know
  logs       = { project_id = var.project_id }

  runbook_url          = var.runbook_url
  requests             = var.requests
  thresholds           = var.thresholds
  slo                  = var.slo
  cloud_run            = var.cloud_run
  load_balancer        = var.load_balancer
  databases            = var.databases
  subscriptions        = var.subscriptions
  jobs                 = var.jobs
  log_events           = var.log_events
  dependencies         = var.dependencies
  tool_calls           = var.tool_calls
  browser_errors_query = var.browser_errors_query
  release              = var.release
  failure_scenarios    = var.failure_scenarios
  panels               = var.panels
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
