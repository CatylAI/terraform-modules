# What every observability backend must agree on: the burn-rate arithmetic, who hears about a priority,
# and the order of a dashboard. It is pure computation, so the Datadog and Grafana modules cannot drift
# apart on any of them (ADR-0027).

locals {
  budget_pct   = 100 - var.slo.target_pct
  window_hours = var.slo.window_days * 24

  # SRE Workbook, "Alerting on SLOs", Table 5-8. Fixed, not inputs: a looser fast tier is how a
  # service burns its month's budget overnight without a page. The ticket tier spends 10% of a 30-day
  # budget at 1x over 72h; a backend capped at 48h keeps the same 10% share, which makes it 1.5x.
  # The short window is a twelfth of the long one, so an alert clears soon after the burn stops.
  standard_tiers = {
    page-fast = { burn_rate = 14.4, long_minutes = 60, short_minutes = 5, priority = 1, min_failures = 1 }
    page-slow = { burn_rate = 6, long_minutes = 360, short_minutes = 30, priority = 1, min_failures = 1 }
    ticket = {
      burn_rate     = 72 / var.slo.longest_window_hours
      long_minutes  = var.slo.longest_window_hours * 60
      short_minutes = var.slo.longest_window_hours * 5
      priority      = 2
      min_failures  = 1
    }
  }

  # The same chapter, "Low-Traffic Services": at 15 requests an hour, two errors are a 14.4x burn. The
  # remedy is a longer window. 72h reaches past an idle weekend, and 7 days past a long one.
  # The floor counts failures, not requests: a request floor hides a small service that fails every
  # time, and nobody should be woken by two failures in three days.
  low_traffic_tiers = {
    page   = { burn_rate = 3, long_minutes = 4320, short_minutes = 360, priority = 1, min_failures = 5 }
    ticket = { burn_rate = 1, long_minutes = 10080, short_minutes = 1440, priority = 2, min_failures = 2 }
  }

  # Both sides converted to one type: a conditional needs both branches to have the same keys.
  tiers_source = { for k, t in merge(
    { for k, t in local.standard_tiers : k => t if !var.slo.low_traffic },
    { for k, t in local.low_traffic_tiers : k => t if var.slo.low_traffic },
  ) : k => t }

  tiers = { for k, t in local.tiers_source : k => merge(t, {
    # Rounded once here, so a query and its threshold always print the same digits.
    threshold_pct = tonumber(format("%.4f", t.burn_rate * local.budget_pct))
    budget_pct    = tonumber(format("%.1f", t.burn_rate * t.long_minutes / 60 / local.window_hours * 100))
    min_failures  = max(t.min_failures, var.slo.min_failures)
  }) }

  severities = { "1" = "critical", "2" = "error", "3" = "warning", "4" = "info" }
  priorities = { for p, severity in local.severities : p => {
    severity = severity
    pages    = var.routing.reach == "page" && tonumber(p) <= var.routing.page_up_to
    notifies = var.routing.reach != "none" && tonumber(p) <= var.routing.notify_up_to
  } }

  # The dashboard, top to bottom: is it healthy, did a release do it, what are callers seeing, what is
  # broken, what does it depend on, what is it running on. Every kind opens with the same two groups, so
  # a reader finds the same answers in the same place on every service.
  group = {
    glance   = { title = "At a glance", blocks = ["alerts", "slo", "stat_requests", "stat_error_ratio", "stat_latency"] }
    release  = { title = "Releases", blocks = ["version_note", "version_requests", "version_errors", "version_latency", "version_table"] }
    traffic  = { title = "Traffic and latency", blocks = ["requests", "error_ratio", "latency", "status_codes", "failed_responses", "endpoint_requests", "top_endpoints", "error_endpoints", "slow_endpoints"] }
    tools    = { title = "Tool calls", blocks = ["tool_calls", "log_events"] }
    signals  = { title = "Service signals", blocks = ["log_events"] }
    browser  = { title = "Browser and CDN", blocks = ["browser_errors", "lb_errors", "lb_latency"] }
    failures = { title = "Failures", blocks = ["failure_guide", "error_logs", "error_log_lines", "lb_errors", "lb_latency"] }
    # A frontend's load balancer is its CDN, so its panels move up to the browser group.
    frontend_failures = { title = "Failures", blocks = ["failure_guide", "error_logs", "error_log_lines"] }
    dependencies      = { title = "Dependencies", blocks = ["dependency_calls", "dependency_latency", "database", "queue", "jobs"] }
    platform          = { title = "Platform", blocks = ["instances", "resources", "cold_starts"] }
  }

  kinds = {
    api         = ["glance", "release", "traffic", "signals", "failures", "dependencies", "platform"]
    tool-server = ["glance", "release", "traffic", "tools", "failures", "dependencies", "platform"]
    agent       = ["glance", "release", "traffic", "tools", "failures", "dependencies", "platform"]
    gateway     = ["glance", "release", "traffic", "signals", "failures", "platform"]
    frontend    = ["glance", "release", "browser", "traffic", "frontend_failures", "platform"]
  }

  # A kind orders the dashboard and never hides anything: a group it does not name comes last.
  named  = flatten([for g in local.kinds[var.service_kind] : local.group[g].blocks])
  others = [for g in ["tools", "browser", "dependencies"] : { title = local.group[g].title, blocks = [for b in local.group[g].blocks : b if !contains(local.named, b)] }]
}
