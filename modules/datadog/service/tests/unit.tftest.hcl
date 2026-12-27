mock_provider "datadog" {
  mock_resource "datadog_monitor" {
    override_during = plan
    defaults        = { id = "101" }
  }
  mock_resource "datadog_service_level_objective" {
    override_during = plan
    defaults        = { id = "slo-1" }
  }
  mock_resource "datadog_dashboard_json" {
    override_during = plan
    defaults        = { id = "dash-1" }
  }
  mock_resource "datadog_synthetics_test" {
    override_during = plan
    defaults        = { id = "syn-1", monitor_id = 202 }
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
  runbook_url = "https://docs.example.com/runbook"
  handles     = { page = "@oncall-orders", notify = "@slack-orders" }
  requests    = { source = "cloud-run", resource = "orders-api", project_id = "acme-uat" }
}

run "defaults" {
  command = plan

  assert {
    condition     = join(",", keys(output.alert_names)) == "error-ratio" && length(datadog_service_level_objective.this) + length(datadog_synthetics_test.uptime) + length(datadog_software_catalog.this) == 0
    error_message = "only the error ratio alert exists by default."
  }
  assert {
    condition     = datadog_monitor.part["error-ratio/share"].query == "sum(last_5m):100 * sum:gcp.run.request_count{service_name:orders-api,project_id:acme-uat,response_code_class:5xx}.as_count() / sum:gcp.run.request_count{service_name:orders-api,project_id:acme-uat}.as_count() > 5"
    error_message = "the share must be 5xx over all requests."
  }
  assert {
    condition     = datadog_monitor.part["error-ratio/count"].query == "sum(last_5m):sum:gcp.run.request_count{service_name:orders-api,project_id:acme-uat,response_code_class:5xx}.as_count() >= 2"
    error_message = "5% of the 20-request floor is one failure, so more than one must be needed."
  }
  assert {
    condition     = datadog_monitor.composite["error-ratio"].type == "composite" && datadog_monitor.composite["error-ratio"].query == "101 && 101" && datadog_monitor.composite["error-ratio"].priority == "2" && datadog_monitor.composite["error-ratio"].name == "acme-uat-orders-api: Requests are failing"
    error_message = "both parts must hold, and the composite carries the title and the priority."
  }
  assert {
    condition     = alltrue([for m in datadog_monitor.part : tonumber(m.evaluation_delay) == 900 && m.on_missing_data == "resolve" && !strcontains(m.message, "@")])
    error_message = "parts wait for Google's late metrics, treat silence as healthy and notify nobody."
  }
  assert {
    condition     = jsondecode(datadog_dashboard_json.this[0].dashboard).title == "acme-uat-orders-api" && output.dashboard_id == "dash-1" && output.slo_id == null
    error_message = "the dashboard is titled by the convention."
  }
}

run "tags" {
  command = plan

  assert {
    condition = alltrue([for t in ["environment:uat", "managed-by:terraform", "env:uat", "service:orders-api", "monitor_set:acme-uat-orders-api", "alert:error-ratio", "severity:error", "page:false", "notify:true"] :
    contains(datadog_monitor.composite["error-ratio"].tags, t)])
    error_message = "tags must be key:value and carry ownership, severity and routing."
  }
}

run "handles_follow_routing" {
  command = plan
  variables {
    cloud_run = { service = "orders-api", expect_instances = true }
  }

  assert {
    condition     = strcontains(split("{{/is_alert}}", datadog_monitor.single["instances"].message)[0], "@oncall-orders") && strcontains(one(regex("(?s){{#is_no_data}}(.*){{/is_no_data}}", datadog_monitor.single["instances"].message)), "@oncall-orders") && !strcontains(split("{{#is_recovery}}", datadog_monitor.single["instances"].message)[1], "@oncall-orders")
    error_message = "a heartbeat pages on alert and on silence, and never on recovery."
  }
  assert {
    condition     = strcontains(split("{{/is_recovery}}", datadog_monitor.single["instances"].message)[1], "@slack-orders")
    error_message = "the notify handle hears about every transition."
  }
  assert {
    condition     = !strcontains(datadog_monitor.single["memory"].message, "@oncall-orders") && !strcontains(datadog_monitor.single["memory"].message, "is_no_data") && strcontains(datadog_monitor.single["memory"].message, "@slack-orders")
    error_message = "priority 2 posts and does not page, and only heartbeats mention silence."
  }
  assert {
    condition     = datadog_monitor.single["instances"].on_missing_data == "show_and_notify_no_data" && datadog_monitor.single["memory"].on_missing_data == "resolve"
    error_message = "silence must alert for a heartbeat and resolve the rest."
  }
  assert {
    condition     = join(",", sort(datadog_monitor.single["instances"].renotify_statuses)) == "alert,no data" && join(",", datadog_monitor.single["memory"].renotify_statuses) == "alert" && tonumber(datadog_monitor.single["instances"].renotify_interval) == 60
    error_message = "only an open alert repeats."
  }
}

run "never_pages_when_capped" {
  command = plan
  variables {
    handles   = { notify = "@slack-orders" }
    routing   = { reach = "post" }
    cloud_run = { service = "orders-api", expect_instances = true }
    slo       = { target_pct = 99.9, low_traffic = false }
  }

  assert {
    condition     = alltrue([for m in concat(values(datadog_monitor.single), values(datadog_monitor.composite)) : contains(m.tags, "page:false") && strcontains(m.message, "@slack-orders")])
    error_message = "reach = post must page nobody and need no page handle."
  }
}

run "reach_none_needs_no_handles" {
  command = plan
  variables {
    handles = {}
    routing = { reach = "none" }
  }

  assert {
    condition     = !strcontains(datadog_monitor.composite["error-ratio"].message, "@")
    error_message = "reach = none must notify nobody."
  }
}

run "traces" {
  command = plan
  variables {
    requests   = { source = "apm", resource = "orders-api", env = "uat" }
    thresholds = { latency_p95_ms = 800, expect_traffic = true }
    slo        = { target_pct = 99.9, low_traffic = false, policy_url = "https://docs.example.com/budget" }
  }

  assert {
    condition     = join(",", keys(output.alert_names)) == "error-ratio,latency-p95,no-traffic,slo-page-fast,slo-page-slow,slo-ticket"
    error_message = "an objective must add its three tiers."
  }
  assert {
    condition     = datadog_monitor.part["error-ratio/count"].query == "sum(last_5m):sum:trace.http.server.request.hits{service:orders-api,env:uat,http.status_code:5*}.as_count() >= 2"
    error_message = "failures must be hits filtered by status: .errors is empty for OpenTelemetry."
  }
  assert {
    condition     = datadog_monitor.part["latency-p95/p95"].query == "percentile(last_1h):p95:trace.http.server.request{service:orders-api,env:uat} > 0.8" && tonumber(datadog_monitor.part["latency-p95/p95"].evaluation_delay) == 60
    error_message = "trace latency is a true percentile, in seconds, and needs no long delay."
  }
  assert {
    condition     = datadog_monitor.burn["slo-page-fast"].type == "slo alert" && datadog_monitor.burn["slo-page-fast"].query == "burn_rate(\"slo-1\").over(\"30d\").long_window(\"1h\").short_window(\"5m\") > 14.4" && datadog_monitor.burn["slo-page-fast"].priority == "1"
    error_message = "traces under the standard tiers use Datadog's own burn-rate monitor."
  }
  assert {
    condition     = alltrue([for m in datadog_monitor.burn : tonumber(regex("long_window\\(\"([0-9]+)h", m.query)[0]) <= 48])
    error_message = "Datadog takes no burn-rate window above 48 hours."
  }
  assert {
    condition     = datadog_service_level_objective.this[0].type == "metric" && datadog_service_level_objective.this[0].query[0].numerator == "sum:trace.http.server.request.hits{service:orders-api,env:uat,!http.status_code:5*}.as_count()" && strcontains(datadog_service_level_objective.this[0].description, "https://docs.example.com/budget") && output.slo_id == "slo-1"
    error_message = "the SLO counts every request that did not fail."
  }
  assert {
    condition     = strcontains(datadog_dashboard_json.this[0].dashboard, "Slowest endpoints") && strcontains(datadog_dashboard_json.this[0].dashboard, "Versions compared")
    error_message = "traces name the route and the version, so their panels must appear."
  }
}

run "slo_on_google_metrics" {
  command = plan
  variables {
    slo = { target_pct = 99.9, low_traffic = false }
  }

  assert {
    condition     = length(datadog_monitor.burn) == 0 && length(datadog_monitor.composite) == 4 && tonumber(datadog_monitor.part["slo-page-fast/long"].evaluation_delay) == 900
    error_message = "Datadog's burn-rate monitor cannot wait for late metrics, so metric monitors must replace it."
  }
  assert {
    condition     = strcontains(datadog_monitor.part["slo-page-fast/long"].query, "sum(last_60m)") && strcontains(datadog_monitor.part["slo-page-fast/short"].query, "sum(last_5m)") && endswith(datadog_monitor.part["slo-page-fast/long"].query, "> 1.44")
    error_message = "the fast tier reads one hour and five minutes against 14.4 times the budget."
  }
}

run "slo_low_traffic" {
  command = plan
  variables {
    requests = { source = "apm", resource = "orders-api", env = "uat" }
    slo      = { target_pct = 99.5, low_traffic = true, min_failures = 3 }
  }

  assert {
    condition     = join(",", keys(output.alert_names)) == "error-ratio,slo-page,slo-ticket" && length(datadog_monitor.burn) == 0
    error_message = "low traffic swaps the tiers."
  }
  assert {
    condition     = endswith(datadog_monitor.part["slo-page/count"].query, "5*}.as_count() >= 5") && endswith(datadog_monitor.part["slo-ticket/count"].query, "5*}.as_count() >= 3") && datadog_monitor.composite["slo-page"].query == "101 && 101 && 101"
    error_message = "low traffic adds a request floor to both tiers."
  }
}

run "load_balancer_source" {
  command = plan
  variables {
    requests      = { source = "load-balancer", resource = "orders", project_id = "acme-uat" }
    load_balancer = { url_map = "orders", project_id = "acme-uat" }
    service_kind  = "frontend"
    thresholds    = { latency_p95_ms = 800 }
  }

  assert {
    condition     = strcontains(datadog_monitor.part["error-ratio/count"].query, "gcp.loadbalancing.https.request_count{url_map_name:orders,project_id:acme-uat,response_code_class:500}")
    error_message = "a load balancer writes its class as 500, not 5xx."
  }
  assert {
    condition     = datadog_monitor.part["latency-p95/p95"].query == "avg(last_1h):max:gcp.loadbalancing.https.total_latencies.p95{url_map_name:orders,project_id:acme-uat} > 800"
    error_message = "Google's percentiles are gauges in milliseconds."
  }
  assert {
    condition     = strcontains(datadog_dashboard_json.this[0].dashboard, "5xx: load balancer and service") && !strcontains(datadog_dashboard_json.this[0].dashboard, "Versions compared")
    error_message = "the load balancer panels must appear, and the version panels need a version."
  }
}

run "everything_on" {
  command = plan
  variables {
    service_kind  = "tool-server"
    release       = "1.0.0"
    requests      = { source = "apm", resource = "orders-api", env = "uat" }
    thresholds    = { latency_p95_ms = 800, expect_traffic = true }
    slo           = { target_pct = 99.9, low_traffic = false }
    cloud_run     = { service = "orders-api", project_id = "acme-uat", expect_instances = true }
    load_balancer = { url_map = "orders" }
    uptime_checks = { site = { url = "https://www.example.com/health", content = "ok" } }
    databases     = { main = { id = "acme-uat:db" }, shared = { id = "acme-uat:shared", alerts = false } }
    subscriptions = { outbox = { id = "outbox", project_id = "acme-uat" } }
    jobs          = { import = { job = "import", project_id = "acme-uat", every_minutes = 60 }, cleanup = { job = "cleanup" } }
    dependencies  = { filter = "service:orders-api" }
    tool_calls    = { metric = "tool.calls", tool_tag = "tool" }
    log_events    = { "Payment refused" = "logs.orders.payment_refused" }
    logs_query    = "service:orders-api"

    browser_errors_query = "sum:browser.errors{*}.as_count()"
    failure_scenarios    = [{ scenario = "a | b", shown_by = "Databases", alerts = "Database main is down" }]
    alerts = {
      refunds = { title = "Refunds fail", summary = "They do.", action = "Retry.", query = "sum(last_1h):sum:refunds{!outcome:ok}.as_count()", threshold = 0 }
      feed    = { title = "Feed silent", summary = "Old prices.", action = "Restart.", query = "sum(last_30m):sum:feed{*}.as_count()", threshold = 1, op = "lt", no_data = "alert", priority = 1, delay_seconds = 900 }
    }
    panels  = [{ title = "Orders", panels = [{ title = "Placed", type = "bars", queries = [{ expr = "sum:orders{*}", legend = "Orders" }] }] }]
    catalog = { owner = "platform", description = "Takes orders.", tier = "1", repo_url = "https://github.com/example/orders" }
  }

  assert {
    condition     = join(",", keys(output.alert_names)) == "custom-feed,custom-refunds,database-main-disk,database-main-down,error-ratio,instances,job-cleanup-failed,job-import-failed,job-import-missing,latency-p95,memory,no-traffic,queue-outbox-age,queue-outbox-dead,slo-page-fast,slo-page-slow,slo-ticket,uptime-site"
    error_message = "every input must add its alerts, under the keys grafana/service uses, and alerts = false none."
  }
  assert {
    condition     = join(",", keys(output.monitor_ids)) == join(",", keys(output.alert_names)) && output.monitor_ids["uptime-site"] == "202"
    error_message = "every alert must have the monitor that notifies."
  }
  assert {
    condition     = join(",", [for k, m in datadog_monitor.single : k if m.on_missing_data == "show_and_notify_no_data"]) == "custom-feed,database-main-down,instances,job-import-missing,no-traffic"
    error_message = "silence must alert on every heartbeat and on nothing else."
  }
  assert {
    condition     = startswith(datadog_monitor.single["job-import-missing"].query, "sum(last_120m):") && datadog_monitor.single["custom-feed"].query == "sum(last_30m):sum:feed{*}.as_count() < 1"
    error_message = "a missing job is noticed after two intervals, and a custom query gets its comparison."
  }
  assert {
    condition     = alltrue([for m in concat(values(datadog_monitor.single), values(datadog_monitor.part), values(datadog_monitor.composite), values(datadog_monitor.burn)) : contains(["1", "2", "3", "4", "5"], m.priority) && m.validate != false])
    error_message = "every monitor has a priority and is validated by Datadog."
  }
  assert {
    condition     = datadog_synthetics_test.uptime["uptime-site"].options_list[0].min_location_failed == 2 && datadog_synthetics_test.uptime["uptime-site"].options_list[0].tick_every == 300 && length(datadog_synthetics_test.uptime["uptime-site"].locations) == 3 && strcontains(datadog_synthetics_test.uptime["uptime-site"].message, "@oncall-orders")
    error_message = "two of three locations must fail before anyone is paged."
  }
  assert {
    condition     = [for w in jsondecode(datadog_dashboard_json.this[0].dashboard).widgets : w.definition.title] == ["At a glance", "Releases", "Traffic and latency", "Tool calls", "Failures", "Dependencies", "Platform", "Browser and CDN", "Orders"]
    error_message = "groups must follow the shared layout, then the caller's."
  }
  assert {
    condition     = strcontains(datadog_dashboard_json.this[0].dashboard, "| a \\\\| b |")
    error_message = "a pipe in a scenario must not break the table."
  }
  # Every formula must name a query of its own widget, or the widget shows an error.
  assert {
    condition = alltrue(flatten([for g in jsondecode(datadog_dashboard_json.this[0].dashboard).widgets : [for w in g.definition.widgets : [for r in try(w.definition.requests, []) : [
      for f in try(r.formulas, []) : anytrue([for q in r.queries : strcontains(f.formula, q.name)])
    ]]]]))
    error_message = "every formula must read a query of its own widget."
  }
  assert {
    condition     = jsondecode(datadog_software_catalog.this[0].entity).metadata.name == "orders-api" && jsondecode(datadog_software_catalog.this[0].entity).spec.tier == "1" && length(jsondecode(datadog_software_catalog.this[0].entity).metadata.links) == 2
    error_message = "the catalog entry carries the owner's facts and leaves out what is not set."
  }
}

run "team_tag_on_dashboard" {
  command = plan
  variables {
    context = { tenant = "acme", environment = "uat", component = "orders", repo = "orders-service", labels = { team = "platform" } }
  }

  assert {
    condition     = jsondecode(datadog_dashboard_json.this[0].dashboard).tags == ["team:platform"]
    error_message = "a dashboard takes team tags only."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled       = false
    slo           = { target_pct = 99.9, low_traffic = true }
    uptime_checks = { site = { url = "https://www.example.com" } }
    catalog       = { owner = "platform", description = "Takes orders." }
  }

  assert {
    condition     = length(datadog_monitor.single) + length(datadog_monitor.part) + length(datadog_monitor.composite) + length(datadog_monitor.burn) + length(datadog_synthetics_test.uptime) + length(datadog_service_level_objective.this) + length(datadog_dashboard_json.this) + length(datadog_software_catalog.this) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = output.dashboard_id == null && output.slo_id == null && length(output.alert_names) + length(output.alert_queries) + length(output.monitor_ids) == 0
    error_message = "enabled = false must return nothing."
  }
}

run "name_override" {
  command = plan
  variables { name_override = "Orders" }

  assert {
    condition     = jsondecode(datadog_dashboard_json.this[0].dashboard).title == "Orders" && datadog_monitor.composite["error-ratio"].name == "Orders: Requests are failing"
    error_message = "name_override must be used verbatim."
  }
}

run "rejects_single_alert_without_page_handle" {
  command = plan
  variables {
    handles   = { notify = "@slack-orders" }
    cloud_run = { service = "orders-api", expect_instances = true }
  }
  expect_failures = [datadog_monitor.single]
}

run "rejects_composite_without_notify_handle" {
  command = plan
  variables {
    handles = { page = "@oncall-orders" }
  }
  expect_failures = [datadog_monitor.composite]
}

run "rejects_burn_alert_without_page_handle" {
  command = plan
  variables {
    handles  = { notify = "@slack-orders" }
    requests = { source = "apm", resource = "orders-api", env = "uat" }
    slo      = { target_pct = 99.9, low_traffic = false }
  }
  expect_failures = [datadog_monitor.burn]
}

run "rejects_uptime_without_page_handle" {
  command = plan
  variables {
    handles       = { notify = "@slack-orders" }
    uptime_checks = { site = { url = "https://www.example.com" } }
  }
  expect_failures = [datadog_synthetics_test.uptime]
}

run "rejects_handle_without_at" {
  command = plan
  variables {
    handles = { notify = "slack-orders" }
  }
  expect_failures = [var.handles]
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

run "rejects_filter_in_resource" {
  command = plan
  variables {
    requests = { source = "cloud-run", resource = "x,y:z" }
  }
  expect_failures = [var.requests]
}

run "rejects_apm_without_env" {
  command = plan
  variables {
    requests = { source = "apm", resource = "x" }
  }
  expect_failures = [var.requests]
}

run "rejects_two_failed_filters" {
  command = plan
  variables {
    requests = { source = "apm", resource = "x", env = "uat", failed_filter = "a:1,b:2" }
  }
  expect_failures = [var.requests]
}

run "rejects_metric_with_suffix" {
  command = plan
  variables {
    requests = { source = "apm", resource = "x", env = "uat", metric = "trace.http.server.request.hits" }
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
    evaluation_delay_seconds = 3601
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

run "rejects_plain_http_uptime" {
  command = plan
  variables {
    uptime_checks = { site = { url = "http://www.example.com" } }
  }
  expect_failures = [var.uptime_checks]
}

run "rejects_one_uptime_location" {
  command = plan
  variables {
    uptime_checks = { site = { url = "https://www.example.com", locations = ["aws:us-east-1"] } }
  }
  expect_failures = [var.uptime_checks]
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

run "rejects_job_interval_too_short" {
  command = plan
  variables {
    jobs = { j = { job = "j", every_minutes = 1 } }
  }
  expect_failures = [var.jobs]
}

run "rejects_job_interval_beyond_window" {
  command = plan
  variables {
    jobs = { j = { job = "j", every_minutes = 5041 } }
  }
  expect_failures = [var.jobs]
}

run "rejects_log_event_name" {
  command = plan
  variables {
    log_events = { a = "logging.googleapis.com/user/x" }
  }
  expect_failures = [var.log_events]
}

run "rejects_alert_without_action" {
  command = plan
  variables {
    alerts = { a = { title = "A", summary = "B", action = " ", query = "sum(last_5m):sum:x{*}", threshold = 1 } }
  }
  expect_failures = [var.alerts]
}

run "rejects_alert_with_comparison" {
  command = plan
  variables {
    alerts = { a = { title = "A", summary = "B", action = "C", query = "sum(last_5m):sum:x{*} > 1", threshold = 1 } }
  }
  expect_failures = [var.alerts]
}

run "rejects_alert_without_window" {
  command = plan
  variables {
    alerts = { a = { title = "A", summary = "B", action = "C", query = "sum:x{*}", threshold = 1 } }
  }
  expect_failures = [var.alerts]
}

run "rejects_alert_priority" {
  command = plan
  variables {
    alerts = { a = { title = "A", summary = "B", action = "C", query = "sum(last_5m):sum:x{*}", threshold = 1, priority = 5 } }
  }
  expect_failures = [var.alerts]
}

run "rejects_heartbeat_that_ignores_silence" {
  command = plan
  variables {
    alerts = { a = { title = "A", summary = "B", action = "C", query = "sum(last_5m):sum:x{*}", threshold = 1, op = "lt" } }
  }
  expect_failures = [var.alerts]
}

run "rejects_panel_type" {
  command = plan
  variables {
    panels = [{ title = "A", panels = [{ title = "B", type = "pie", queries = [{ expr = "x" }] }] }]
  }
  expect_failures = [var.panels]
}

run "rejects_panel_aggregator" {
  command = plan
  variables {
    panels = [{ title = "A", panels = [{ title = "B", queries = [{ expr = "x", aggregator = "median" }] }] }]
  }
  expect_failures = [var.panels]
}

run "rejects_catalog_url" {
  command = plan
  variables {
    catalog = { owner = "o", description = "d", repo_url = "wiki" }
  }
  expect_failures = [var.catalog]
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
