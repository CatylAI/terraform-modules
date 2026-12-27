mock_provider "grafana" {
  mock_resource "grafana_folder" {
    override_during = plan
    defaults        = { uid = "folder-1" }
  }
  mock_resource "grafana_dashboard" {
    override_during = plan
    defaults        = { uid = "dash-1", url = "https://grafana.example.com/d/dash-1" }
  }
}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name        = "api"
  datasource  = { uid = "google-metrics", project_id = "acme-monitoring" }
  runbook_url = "https://docs.example.com/runbook"
  requests    = { source = "cloud-run", resource = "orders-api", project_id = "acme-uat" }
}

run "defaults" {
  command = plan

  assert {
    condition     = join(",", keys(output.alert_names)) == "error-ratio"
    error_message = "only the error ratio alert exists by default."
  }
  assert {
    condition     = output.alert_queries["error-ratio"] == "100 * (sum(increase(run_googleapis_com:request_count{monitored_resource=\"cloud_run_revision\",service_name=\"orders-api\",project_id=\"acme-uat\",response_code_class=\"5xx\"}[5m])) or vector(0)) / sum(increase(run_googleapis_com:request_count{monitored_resource=\"cloud_run_revision\",service_name=\"orders-api\",project_id=\"acme-uat\"}[5m])) * ((sum(increase(run_googleapis_com:request_count{monitored_resource=\"cloud_run_revision\",service_name=\"orders-api\",project_id=\"acme-uat\",response_code_class=\"5xx\"}[5m])) or vector(0)) > bool 1.5)"
    error_message = "the error ratio must count 5xx over all requests, with a floor."
  }
  assert {
    condition     = output.folder_uid == "folder-1"
    error_message = "the module creates its own folder by default."
  }
  assert {
    condition     = jsondecode(module.board.dashboard).title == "acme-uat-orders-api" && jsondecode(module.board.dashboard).editable == false
    error_message = "the dashboard is titled by the convention and cannot be edited by hand."
  }
}

run "routing_labels" {
  command = plan

  assert {
    condition     = module.board.rules["error-ratio"].labels["severity"] == "error" && module.board.rules["error-ratio"].labels["page"] == "false" && module.board.rules["error-ratio"].labels["notify"] == "true" && module.board.rules["error-ratio"].labels["service"] == "acme-uat-orders-api" && module.board.rules["error-ratio"].labels["managed_by"] == "terraform"
    error_message = "labels must carry routing, severity and ownership."
  }
  assert {
    condition     = jsondecode(module.board.rules["error-ratio"].model).promQLQuery.projectName == "acme-monitoring"
    error_message = "a stackdriver rule must name the project."
  }
}

run "prometheus_source" {
  command = plan
  variables {
    datasource               = { uid = "prom", type = "prometheus" }
    requests                 = { source = "otel", resource = "orders-api" }
    evaluation_delay_seconds = 0
  }

  assert {
    condition     = jsondecode(module.board.rules["error-ratio"].model).expr == output.alert_queries["error-ratio"]
    error_message = "a prometheus rule must carry the query in expr."
  }
  assert {
    condition     = strcontains(output.alert_queries["error-ratio"], "http_server_request_duration_seconds_count{job=\"orders-api\",http_response_status_code=~\"5..\"}")
    error_message = "otel must read the OpenTelemetry metric."
  }
  assert {
    condition     = contains([for p in jsondecode(module.board.dashboard).panels : p.title], "Slowest endpoints, last $window")
    error_message = "a source that names the route must get the endpoint panels."
  }
}

run "load_balancer_source" {
  command = plan
  variables {
    requests      = { source = "load-balancer", resource = "orders", project_id = "acme-uat" }
    load_balancer = { url_map = "orders", project_id = "acme-uat" }
    service_kind  = "frontend"
  }

  assert {
    condition     = strcontains(output.alert_queries["error-ratio"], "loadbalancing_googleapis_com:https_request_count{monitored_resource=\"https_lb_rule\",url_map_name=\"orders\",project_id=\"acme-uat\",response_code_class=\"500\"}")
    error_message = "a load balancer writes its class as 500, not 5xx."
  }
  assert {
    condition     = contains([for p in jsondecode(module.board.dashboard).panels : p.title], "5xx: load balancer and service")
    error_message = "the load balancer panels must appear."
  }
}

run "slo_burn_alerts" {
  command = plan
  variables {
    slo = { target_pct = 99.9, low_traffic = false, policy_url = "https://docs.example.com/budget" }
  }

  assert {
    condition     = join(",", keys(output.alert_names)) == "error-ratio,slo-page-fast,slo-page-slow,slo-ticket"
    error_message = "an objective must add its three tiers."
  }
  assert {
    condition     = module.board.rules["slo-page-fast"].labels["page"] == "true" && module.board.rules["slo-ticket"].labels["page"] == "false"
    error_message = "the fast tier pages and the ticket tier does not."
  }
  assert {
    condition     = strcontains(output.alert_queries["slo-page-fast"], "[60m]") && strcontains(output.alert_queries["slo-page-fast"], "[5m]") && strcontains(output.alert_queries["slo-page-fast"], "/ 0.001 *") && strcontains(output.alert_queries["slo-page-fast"], "> bool 0.5)")
    error_message = "the fast tier reads one hour and five minutes, divided by the error budget."
  }
}

run "slo_low_traffic" {
  command = plan
  variables {
    slo = { target_pct = 99.5, low_traffic = true, window_days = 28, min_failures = 3 }
  }

  assert {
    condition     = join(",", keys(output.alert_names)) == "error-ratio,slo-page,slo-ticket" && strcontains(output.alert_queries["slo-page"], "> bool 4.5)") && strcontains(output.alert_queries["slo-ticket"], "> bool 2.5)")
    error_message = "low traffic swaps the tiers and adds a request floor."
  }
}

run "never_pages_when_capped" {
  command = plan
  variables {
    slo     = { target_pct = 99.9, low_traffic = false }
    routing = { reach = "post" }
  }

  assert {
    condition     = alltrue([for r in module.board.rules : r.labels["page"] == "false" && r.labels["notify"] == "true"])
    error_message = "reach = post must page nobody."
  }
}

run "everything_on" {
  command = plan
  variables {
    folder        = { uid = "orders" }
    service_kind  = "tool-server"
    release       = "1.0.0"
    datasource    = { uid = "google-metrics", project_id = "acme-monitoring", logs_uid = "google-logs" }
    requests      = { source = "otel", resource = "orders-api", version_label = "service_version" }
    thresholds    = { latency_p95_ms = 800, expect_traffic = true }
    slo           = { target_pct = 99.9, low_traffic = false }
    cloud_run     = { service = "orders-api", project_id = "acme-uat", expect_instances = true }
    load_balancer = { url_map = "orders" }
    uptime_checks = { site = { check_id = "abc", project_id = "acme-monitoring" } }
    databases     = { main = { id = "acme-uat:db" }, shared = { id = "acme-uat:shared", alerts = false } }
    subscriptions = { outbox = { id = "outbox", project_id = "acme-uat" } }
    jobs          = { import = { job = "import", project_id = "acme-uat", every_minutes = 60 }, cleanup = { job = "cleanup" } }
    dependencies  = {}
    tool_calls    = { metric = "tool_calls_total", tool_label = "tool" }
    log_events    = { "Payment refused" = { metric = "logging_googleapis_com:user_payment_refused" } }

    browser_errors_query = "sum(increase(browser_errors_total[$__interval]))"
    failure_scenarios    = [{ scenario = "a | b", shown_by = "Databases", alerts = "Database main is down" }]
    alerts = {
      refunds = { title = "Refunds fail", summary = "They do.", action = "Retry.", query = "x", threshold = 0, slow = true }
      feed    = { title = "Feed silent", summary = "Old prices.", action = "Restart.", query = "y", threshold = 1, op = "lt", no_data = "alert", priority = 1, for_minutes = 5 }
    }
    panels = [{ title = "Orders", panels = [{ title = "Placed", type = "bars", queries = [{ expr = "z", legend = "{{channel}}" }] }] }]
  }

  assert {
    condition     = join(",", keys(output.alert_names)) == "custom-feed,custom-refunds,database-main-disk,database-main-down,error-ratio,instances,job-cleanup-failed,job-import-failed,job-import-missing,latency-p95,memory,no-traffic,queue-outbox-age,queue-outbox-dead,slo-page-fast,slo-page-slow,slo-ticket,uptime-site"
    error_message = "every input must add its alerts, and alerts = false none."
  }
  assert {
    condition     = join(",", [for k, r in module.board.rules : k if r.no_data == "KeepLast"]) == "custom-feed,database-main-down,instances,job-import-missing,no-traffic,uptime-site"
    error_message = "silence must alert on every heartbeat and on nothing else."
  }
  assert {
    condition     = strcontains(output.alert_queries["job-import-missing"], "[120m]") && output.folder_uid == "orders"
    error_message = "a missing job is noticed after two intervals, and an existing folder is used."
  }
  assert {
    condition     = [for p in jsondecode(module.board.dashboard).panels : p.title if p.type == "row"] == ["At a glance", "Releases", "Traffic and latency", "Tool calls", "Failures", "Dependencies", "Platform", "Browser and CDN", "Orders"]
    error_message = "groups must follow the shared layout, then the caller's."
  }
  assert {
    condition     = length(distinct([for p in jsondecode(module.board.dashboard).panels : p.id])) == length(jsondecode(module.board.dashboard).panels)
    error_message = "panel ids must be unique, or an alert links to the wrong panel."
  }
  assert {
    condition     = alltrue([for p in jsondecode(module.board.dashboard).panels : p.gridPos.x + p.gridPos.w <= 24]) && length(distinct([for p in jsondecode(module.board.dashboard).panels : "${p.gridPos.x},${p.gridPos.y}"])) == length(jsondecode(module.board.dashboard).panels)
    error_message = "no panel may leave the grid or sit on another."
  }
  assert {
    condition     = strcontains(one([for p in jsondecode(module.board.dashboard).panels : p.options.content if p.title == "How this service fails"]), "| a \\| b |")
    error_message = "a pipe in a scenario must not break the table."
  }
  # Grafana's Cloud Monitoring data source does not know $__range and fails the query.
  assert {
    condition     = !strcontains(module.board.dashboard, "$__range")
    error_message = "no query may use $__range."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables { enabled = false }

  assert {
    condition     = length(module.board.rules) == 0 && output.dashboard_uid == null && output.dashboard_url == null && output.folder_uid == null && length(output.alert_names) + length(output.alert_queries) == 0
    error_message = "enabled = false must create nothing and return nothing."
  }
}

run "name_override" {
  command = plan
  variables { name_override = "Orders" }

  assert {
    condition     = jsondecode(module.board.dashboard).title == "Orders"
    error_message = "name_override must be used verbatim."
  }
}

run "rejects_datasource_type" {
  command = plan
  variables {
    datasource = { uid = "x", type = "loki" }
  }
  expect_failures = [var.datasource]
}

run "rejects_stackdriver_without_project" {
  command = plan
  variables {
    datasource = { uid = "x" }
  }
  expect_failures = [var.datasource]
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

run "rejects_floor_one_failure_crosses" {
  command = plan
  variables {
    thresholds = { error_min_failures = 0 }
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
    slo = { target_pct = 100, low_traffic = false }
  }
  expect_failures = [var.slo]
}

run "rejects_slo_window" {
  command = plan
  variables {
    slo = { target_pct = 99.9, low_traffic = false, window_days = 14 }
  }
  expect_failures = [var.slo]
}

run "rejects_slo_policy_url" {
  command = plan
  variables {
    slo = { target_pct = 99.9, low_traffic = false, policy_url = "wiki" }
  }
  expect_failures = [var.slo]
}

run "rejects_reach" {
  command = plan
  variables {
    routing = { reach = "slack" }
  }
  expect_failures = [var.routing]
}

run "rejects_page_without_post" {
  command = plan
  variables {
    routing = { page_up_to = 2, notify_up_to = 1 }
  }
  expect_failures = [var.routing]
}

run "rejects_evaluation_delay" {
  command = plan
  variables {
    evaluation_delay_seconds = 901
  }
  expect_failures = [var.evaluation_delay_seconds]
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

run "rejects_database_disk_pct" {
  command = plan
  variables {
    databases = { main = { id = "p:db", disk_pct = 100 } }
  }
  expect_failures = [var.databases]
}

run "rejects_subscription_age" {
  command = plan
  variables {
    subscriptions = { s = { id = "s", max_age_seconds = 1 } }
  }
  expect_failures = [var.subscriptions]
}

run "rejects_job_interval" {
  command = plan
  variables {
    jobs = { j = { job = "j", every_minutes = 1 } }
  }
  expect_failures = [var.jobs]
}

run "rejects_log_event_name" {
  command = plan
  variables {
    log_events = { a = { metric = "logging.googleapis.com/user/x" } }
  }
  expect_failures = [var.log_events]
}

run "rejects_alert_without_action" {
  command = plan
  variables {
    alerts = { a = { title = "t", summary = "s", action = " ", query = "q", threshold = 1 } }
  }
  expect_failures = [var.alerts]
}

run "rejects_alert_op" {
  command = plan
  variables {
    alerts = { a = { title = "t", summary = "s", action = "a", query = "q", threshold = 1, op = "eq" } }
  }
  expect_failures = [var.alerts]
}

run "rejects_heartbeat_that_ignores_silence" {
  command = plan
  variables {
    alerts = { a = { title = "t", summary = "s", action = "a", query = "q", threshold = 1, op = "lt" } }
  }
  expect_failures = [var.alerts]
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

run "rejects_uptime_path" {
  command = plan
  variables {
    uptime_checks = { a = { check_id = "projects/p/uptimeCheckConfigs/c" } }
  }
  expect_failures = [var.uptime_checks]
}

run "rejects_database_path" {
  command = plan
  variables {
    databases = { a = { id = "p:i\"}#" } }
  }
  expect_failures = [var.databases]
}

run "rejects_uptime_period" {
  command = plan
  variables {
    uptime_checks = { a = { check_id = "c", period_seconds = 120 } }
  }
  expect_failures = [var.uptime_checks]
}

run "slow_uptime_check_gets_two_rounds" {
  command = plan
  variables {
    uptime_checks = { fast = { check_id = "f" }, slow = { check_id = "s", period_seconds = 900 } }
  }

  assert {
    condition     = strcontains(output.alert_queries["uptime-fast"], "[10m]") && strcontains(output.alert_queries["uptime-slow"], "[30m]")
    error_message = "one failed probe of a slow check must not page."
  }
}

run "dashboard_for_a_file" {
  command = plan
  variables {
    publish = false
    slo     = { target_pct = 99.9, low_traffic = true }
  }

  assert {
    condition     = output.dashboard_uid == null && output.folder_uid == null && length(output.alert_names) == 0 && length(output.alert_queries) == 0 && length(module.board.rules) == 0
    error_message = "publish = false must create nothing in Grafana."
  }
  assert {
    condition     = length(jsondecode(output.dashboard_json).panels) > 5 && !strcontains(output.dashboard_json, "alertlist")
    error_message = "the dashboard must be complete, without a list of alerts that would always be empty."
  }
}

run "dashboard_json_is_also_there_when_published" {
  command = plan

  assert {
    condition     = output.dashboard_uid == "dash-1" && strcontains(output.dashboard_json, "alertlist")
    error_message = "a published dashboard lists its alerts."
  }
}
