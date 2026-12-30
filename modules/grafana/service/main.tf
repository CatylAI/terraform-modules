module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "grafana-service"
  name_override = var.name_override
}

module "core" {
  source = "../../_internal/observability"

  service_kind = var.service_kind
  routing      = var.routing
  # Without an SLO the tiers are unused, so any valid objective will do.
  slo = {
    target_pct   = try(var.slo.target_pct, 99)
    window_days  = try(var.slo.window_days, 30)
    low_traffic  = try(var.slo.low_traffic, false)
    min_failures = try(var.slo.min_failures, 1)
  }
}

# What the dashboard shows, shared with gcp/service-dashboard so that both draw the same charts.
module "panels" {
  source = "../../_internal/service-panels"

  layout     = module.core.layout
  alert_list = var.publish
  logs       = var.datasource.logs_uid == null ? null : { project_id = var.datasource.project_id }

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
  runbook_url          = var.runbook_url
  panels               = var.panels
}

locals {
  title  = module.context.name
  labels = { for k, v in module.context.labels : replace(k, "-", "_") => v }

  all        = module.panels.queries.all
  failed     = module.panels.queries.failed
  latency    = module.panels.queries.latency
  run_labels = module.panels.queries.run_labels
}
