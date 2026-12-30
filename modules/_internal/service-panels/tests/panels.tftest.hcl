variables {
  layout               = [{ title = "All", blocks = ["alerts", "stat_requests", "requests", "error_log_lines"] }]
  alert_list           = true
  logs                 = { project_id = "acme-monitoring" }
  requests             = { source = "cloud-run", resource = "orders-api", project_id = "acme-uat" }
  thresholds           = {}
  slo                  = null
  cloud_run            = null
  load_balancer        = null
  databases            = {}
  subscriptions        = {}
  jobs                 = {}
  log_events           = {}
  dependencies         = null
  tool_calls           = null
  browser_errors_query = null
  release              = null
  failure_scenarios    = []
  runbook_url          = "https://docs.example.com/runbook"
  panels               = []
}

run "one_source_for_charts_and_alerts" {
  command = plan

  assert {
    condition     = strcontains(output.panels["requests"].queries[0].expr, output.queries.all)
    error_message = "a chart and an alert must count the same requests."
  }

  assert {
    condition     = length(setsubtract(keys(output.panels), output.panel_order)) == 0
    error_message = "every panel needs its own place in panel_order."
  }
}

run "logs" {
  command = plan
  variables {
    cloud_run = { service = "orders-api" }
  }

  assert {
    condition     = output.panels["error_log_lines"].project_id == "acme-monitoring"
    error_message = "without a project of its own, a service's logs are read from the backend's."
  }
}

run "no_logs_and_no_alerts" {
  command = plan
  variables {
    cloud_run  = { service = "orders-api" }
    logs       = null
    alert_list = false
  }

  assert {
    condition     = !contains(keys(output.panels), "error_log_lines") && !contains(keys(output.panels), "alerts")
    error_message = "a backend that cannot show logs or alerts gets no panel for them."
  }
}

run "own_panels" {
  command = plan
  variables {
    panels = [{ title = "Orders", panels = [{ title = "Placed", queries = [{ expr = "x" }] }] }]
  }

  assert {
    condition     = output.sections[1].title == "Orders" && output.panels[output.sections[1].blocks[0]].title == "Placed" && contains(output.panel_order, output.sections[1].blocks[0])
    error_message = "a caller's own groups come after the built-in ones."
  }
}
