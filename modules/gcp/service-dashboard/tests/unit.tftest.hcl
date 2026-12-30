mock_provider "google" {}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name        = "api"
  project_id  = "acme-monitoring"
  runbook_url = "https://docs.example.com/runbook"
  requests    = { source = "cloud-run", resource = "orders-api", project_id = "acme-uat" }
}

run "defaults" {
  command = plan

  assert {
    condition     = google_monitoring_dashboard.this[0].project == "acme-monitoring" && google_monitoring_dashboard.this[0].dashboard_json == output.dashboard_json
    error_message = "one dashboard, in project_id."
  }

  assert {
    condition     = jsondecode(output.dashboard_json).displayName == "acme-uat-orders-api" && jsondecode(output.dashboard_json).labels["component"] == "orders"
    error_message = "the dashboard is named by the convention and carries the labels."
  }

  assert {
    condition     = [for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget.title] == ["At a glance", "Requests, last 24h", "Failed requests, last 24h", "95th percentile latency, last 24h", "Releases", "Did a release do it?", "Requests by version", "Failed requests by version", "95th percentile by version", "Versions compared, last 24h", "Traffic and latency", "Requests", "Failed requests", "Latency", "Requests by status", "4xx and 5xx responses"]
    error_message = "without optional inputs only the request panels show."
  }

  assert {
    condition     = !strcontains(output.dashboard_json, "$window") && !strcontains(output.dashboard_json, "$__interval")
    error_message = "no placeholder of Grafana's may be left."
  }

  assert {
    condition     = one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget.xyChart.thresholds[0].value if t.widget.title == "Failed requests"]) == 5
    error_message = "the red line for failed requests is 5% by default."
  }
}

run "everything_on" {
  command = plan
  variables {
    service_kind         = "agent"
    thresholds           = { latency_p95_ms = 800 }
    slo                  = { target_pct = 99.9, policy_url = "https://docs.example.com/budget" }
    release              = "1.42.0"
    cloud_run            = { service = "orders-api", project_id = "acme-uat" }
    load_balancer        = { url_map = "orders" }
    databases            = { main = { id = "acme-uat:orders-db" } }
    subscriptions        = { outbox = { id = "outbox" } }
    jobs                 = { import = { job = "import" } }
    dependencies         = {}
    tool_calls           = { metric = "agent_tool_calls_total", tool_label = "tool" }
    log_events           = { "Payment refused" = { metric = "logging_googleapis_com:user_payment_refused" } }
    browser_errors_query = "sum(increase(browser_errors_total[$__interval]))"
    failure_scenarios    = [{ scenario = "The database is full", shown_by = "Databases", alerts = "Disk" }]
    panels               = [{ title = "Orders", panels = [{ title = "Placed", type = "bars", queries = [{ expr = "sum(increase(orders_placed_total[$__interval]))" }] }] }]
  }

  assert {
    condition     = length(setsubtract(["Tool calls", "Browser and CDN", "Failures", "Dependencies", "Platform", "Orders", "Placed", "Latest errors"], [for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget.title])) == 0
    error_message = "every optional group must appear once its input is set."
  }

  assert {
    condition     = one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget.logsPanel.resourceNames[0] if t.widget.title == "Latest errors"]) == "projects/acme-uat"
    error_message = "the log panel reads the service's own project."
  }

  assert {
    condition     = one([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget.xyChart.thresholds[0].value if t.widget.title == "Latency"]) == 800
    error_message = "the latency limit is drawn."
  }

  assert {
    condition     = length([for t in [for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget.title] : t if endswith(t, ": Budget left")]) == 1 && length([for t in [for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t.widget.title] : t if endswith(t, ": Availability")]) == 1
    error_message = "an objective shows availability and what is left of its budget."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled = false
  }

  assert {
    condition     = length(google_monitoring_dashboard.this) == 0 && output.dashboard_id == null && output.dashboard_json == null
    error_message = "enabled = false must create nothing and return null."
  }
}

run "name_override" {
  command = plan
  variables {
    name_override = "Orders"
  }

  assert {
    condition     = jsondecode(output.dashboard_json).displayName == "Orders"
    error_message = "name_override must be used verbatim."
  }
}

run "rejects_project" {
  command = plan
  variables {
    project_id = "Bad"
  }
  expect_failures = [var.project_id]
}

run "rejects_service_kind" {
  command = plan
  variables {
    service_kind = "cron"
  }
  expect_failures = [var.service_kind]
}

run "rejects_plain_http_runbook" {
  command = plan
  variables {
    runbook_url = "http://docs.example.com"
  }
  expect_failures = [var.runbook_url]
}

run "rejects_request_source" {
  command = plan
  variables {
    requests = { source = "nginx", resource = "x" }
  }
  expect_failures = [var.requests]
}

run "rejects_selector_in_resource" {
  command = plan
  variables {
    requests = { source = "otel", resource = "x\",y=\"z" }
  }
  expect_failures = [var.requests]
}

run "rejects_selector_in_metric" {
  command = plan
  variables {
    requests = { source = "otel", resource = "x", metric = "m{a=1}" }
  }
  expect_failures = [var.requests]
}

run "rejects_error_pct" {
  command = plan
  variables {
    thresholds = { error_pct = 0 }
  }
  expect_failures = [var.thresholds]
}

run "rejects_latency" {
  command = plan
  variables {
    thresholds = { latency_p95_ms = 0 }
  }
  expect_failures = [var.thresholds]
}

run "rejects_slo_without_budget" {
  command = plan
  variables {
    slo = { target_pct = 100 }
  }
  expect_failures = [var.slo]
}

run "rejects_slo_window" {
  command = plan
  variables {
    slo = { target_pct = 99.9, window_days = 14 }
  }
  expect_failures = [var.slo]
}

run "rejects_slo_policy_url" {
  command = plan
  variables {
    slo = { target_pct = 99.9, policy_url = "wiki" }
  }
  expect_failures = [var.slo]
}

run "rejects_memory_pct" {
  command = plan
  variables {
    cloud_run = { service = "x", memory_pct = 101 }
  }
  expect_failures = [var.cloud_run]
}

run "rejects_database_id" {
  command = plan
  variables {
    databases = { main = { id = "db" } }
  }
  expect_failures = [var.databases]
}

run "rejects_log_event_name" {
  command = plan
  variables {
    log_events = { a = { metric = "logging.googleapis.com/user/x" } }
  }
  expect_failures = [var.log_events]
}

run "rejects_panel_type" {
  command = plan
  variables {
    panels = [{ title = "g", panels = [{ title = "p", type = "pie", queries = [{ expr = "x" }] }] }]
  }
  expect_failures = [var.panels]
}

run "rejects_subscriptions_path" {
  command = plan
  variables {
    subscriptions = { a = { id = "projects/p/subscriptions/q" } }
  }
  expect_failures = [var.subscriptions]
}

run "rejects_jobs_path" {
  command = plan
  variables {
    jobs = { a = { job = "projects/p/locations/l/jobs/j" } }
  }
  expect_failures = [var.jobs]
}

run "rejects_cloud_run_path" {
  command = plan
  variables {
    cloud_run = { service = "projects/p/services/s" }
  }
  expect_failures = [var.cloud_run]
}

run "rejects_load_balancer_path" {
  command = plan
  variables {
    load_balancer = { url_map = "projects/p/global/urlMaps/m" }
  }
  expect_failures = [var.load_balancer]
}

run "rejects_request_resource_path" {
  command = plan
  variables {
    requests = { source = "cloud-run", resource = "projects/p/services/s" }
  }
  expect_failures = [var.requests]
}

run "rejects_database_path" {
  command = plan
  variables {
    databases = { a = { id = "p:i\"}#" } }
  }
  expect_failures = [var.databases]
}
