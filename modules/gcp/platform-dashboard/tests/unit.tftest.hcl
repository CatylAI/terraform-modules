mock_provider "google" {}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "monitoring"
    repo        = "infrastructure"
  }
  name       = "overview"
  project_id = "acme-monitoring"
}

run "defaults" {
  command = plan

  assert {
    condition     = google_monitoring_dashboard.this[0].project == "acme-monitoring" && google_monitoring_dashboard.this[0].dashboard_json == output.dashboard_json
    error_message = "one dashboard, in project_id."
  }

  assert {
    condition     = jsondecode(output.dashboard_json).displayName == "acme-uat-monitoring-overview"
    error_message = "the dashboard is named by the convention."
  }

  assert {
    condition     = length([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : t if can(t.widget.incidentList)]) == 1
    error_message = "the open incidents are listed."
  }

  assert {
    condition     = !strcontains(output.dashboard_json, "$window") && !strcontains(output.dashboard_json, "$__interval") && !strcontains(output.dashboard_json, "project_id=~")
    error_message = "no placeholder of Grafana's may be left, and every project in the scope is shown."
  }
}

run "everything_on" {
  command = plan
  variables {
    projects     = ["acme-uat", "acme-prod"]
    log_sinks    = { audit = "acme-org-audit" }
    nat_gateways = { main = "acme-uat-nat" }
    collector    = { selector = "job=\"otel-collector\"", queue_pct = 70 }
  }

  assert {
    condition     = alltrue([for s in ["acme-uat|acme-prod", "acme-org-audit", "acme-uat-nat", "otel-collector"] : strcontains(output.dashboard_json, s)])
    error_message = "each input must reach a query."
  }

  assert {
    condition     = contains(flatten([for t in jsondecode(output.dashboard_json).mosaicLayout.tiles : [for l in try(t.widget.xyChart.thresholds, []) : l.value]]), 70)
    error_message = "the queue limit is drawn."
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
    name_override = "Overview"
  }

  assert {
    condition     = jsondecode(output.dashboard_json).displayName == "Overview"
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

run "rejects_empty_canary" {
  command = plan
  variables {
    canary_query = " "
  }
  expect_failures = [var.canary_query]
}

run "rejects_a_bad_project_id" {
  command = plan
  variables {
    projects = ["a|b"]
  }
  expect_failures = [var.projects]
}

run "rejects_sink_path" {
  command = plan
  variables {
    log_sinks = { a = "projects/x/sinks/y" }
  }
  expect_failures = [var.log_sinks]
}

run "rejects_nat_name" {
  command = plan
  variables {
    nat_gateways = { a = "a|b" }
  }
  expect_failures = [var.nat_gateways]
}

run "rejects_collector_without_selector" {
  command = plan
  variables {
    collector = { selector = "" }
  }
  expect_failures = [var.collector]
}

run "rejects_collector_limits" {
  command = plan
  variables {
    collector = { selector = "job=\"c\"", queue_pct = 100 }
  }
  expect_failures = [var.collector]
}
