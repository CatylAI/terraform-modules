variables {
  alert_list   = true
  canary_query = "canary"
  projects     = []
  log_sinks    = {}
  nat_gateways = {}
  collector    = null
}

run "listed" {
  command = plan

  assert {
    condition     = length(setsubtract(keys(output.panels), output.panel_order)) == 0 && length(output.panel_order) == length(distinct(output.panel_order))
    error_message = "every panel needs its own place in panel_order."
  }

  assert {
    condition     = length(setsubtract(keys(output.panels), flatten(output.sections[*].blocks))) == 0
    error_message = "every panel must be in a section, or nobody sees it."
  }
}

run "everything_listed" {
  command = plan
  variables {
    projects     = ["acme-uat"]
    log_sinks    = { audit = "sink" }
    nat_gateways = { main = "nat" }
    collector    = { selector = "job=\"c\"" }
  }

  assert {
    condition     = length(setsubtract(keys(output.panels), output.panel_order)) == 0
    error_message = "every optional panel needs its own place in panel_order."
  }

  assert {
    condition     = length(setsubtract(keys(output.panels), flatten(output.sections[*].blocks))) == 0
    error_message = "every optional panel must be in a section."
  }

  assert {
    condition     = alltrue([for p in values(output.panels) : alltrue([for q in try(p.queries, []) : strcontains(q.expr, "job=\"c\"") if strcontains(q.expr, "otelcol_")])])
    error_message = "every query on the collector must name its own metrics."
  }
}

run "no_alert_list" {
  command = plan
  variables {
    alert_list = false
  }

  assert {
    condition     = !contains(keys(output.panels), "alerts")
    error_message = "a backend without alerts shows no list of them."
  }
}
