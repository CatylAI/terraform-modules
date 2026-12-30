mock_provider "grafana" {
  mock_resource "grafana_folder" {
    override_during = plan
    defaults        = { uid = "folder-1" }
  }
}

variables {
  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "monitoring"
    repo        = "infrastructure"
  }
  name               = "platform"
  metrics_project_id = "acme-monitoring"
  runbook_url        = "https://docs.example.com/runbook"
}

run "defaults" {
  command = plan

  assert {
    condition     = grafana_data_source.metrics[0].type == "stackdriver" && jsondecode(grafana_data_source.metrics[0].json_data_encoded) == { authenticationType = "gce", defaultProject = "acme-monitoring" } && grafana_data_source.metrics[0].secure_json_data_encoded == null
    error_message = "the data source must use Grafana's own identity, never a key."
  }
  assert {
    condition     = output.datasource.uid == "google-metrics" && output.datasource.type == "stackdriver" && output.datasource.project_id == "acme-monitoring" && output.datasource.logs_uid == null
    error_message = "the output must be ready to pass to grafana/service."
  }
  assert {
    condition     = length(grafana_notification_policy.this) + length(grafana_apps_notifications_receiver_v1beta1.email) + length(grafana_apps_notifications_timeinterval_v1beta1.always) + length(grafana_rule_group.watchdog) + length(grafana_data_source.logs) == 0
    error_message = "the notification policy is left alone unless delivery is given."
  }
  assert {
    condition     = join(",", keys(output.alert_queries)) == "canary" && module.board.rules["canary"].no_data == "Alerting" && module.board.rules["canary"].labels["page"] == "true"
    error_message = "the canary is always there, pages, and fires on silence."
  }
}

run "delivery_by_email" {
  command = plan
  variables {
    delivery = { post = { emails = ["team@example.com"] }, page = { emails = ["oncall@example.com"] } }
  }

  assert {
    condition     = join(",", keys(grafana_apps_notifications_receiver_v1beta1.email)) == "page,post" && grafana_apps_notifications_receiver_v1beta1.email["page"].spec.email_v1[0].addresses[0] == "oncall@example.com"
    error_message = "each audience given as addresses gets its contact point."
  }
  assert {
    condition     = grafana_notification_policy.this[0].contact_point == "acme-prod-monitoring-platform-post" && length(grafana_notification_policy.this[0].policy) == 4
    error_message = "an alert that matches no route must still be posted."
  }
  assert {
    condition     = one(grafana_notification_policy.this[0].policy[0].matcher).value == "DatasourceError|DatasourceNoData" && grafana_notification_policy.this[0].policy[0].contact_point == "acme-prod-monitoring-platform-post"
    error_message = "a failing data source must be posted once, before the paging route sees it."
  }
  assert {
    condition     = one(grafana_notification_policy.this[0].policy[1].matcher).label == "page" && grafana_notification_policy.this[0].policy[1].contact_point == "acme-prod-monitoring-platform-page" && grafana_notification_policy.this[0].policy[1].continue == true && grafana_notification_policy.this[0].policy[1].repeat_interval == "4h"
    error_message = "a page goes to page, repeats sooner, and goes on to be posted."
  }
  assert {
    condition     = one(grafana_notification_policy.this[0].policy[3].matcher).value == "false" && length(grafana_notification_policy.this[0].policy[3].mute_timings) == 1
    error_message = "notify = false must be muted."
  }
}

run "delivery_to_existing_contact_points" {
  command = plan
  variables {
    delivery = { post = { contact_point = "chat" }, page = { contact_point = "pager" }, watchdog_contact_point = "deadman", repeat_hours = 12 }
  }

  assert {
    condition     = length(grafana_apps_notifications_receiver_v1beta1.email) == 0 && grafana_notification_policy.this[0].contact_point == "chat" && grafana_notification_policy.this[0].repeat_interval == "12h" && grafana_notification_policy.this[0].policy[2].contact_point == "pager"
    error_message = "existing contact points are used by name."
  }
  assert {
    condition     = grafana_notification_policy.this[0].policy[0].contact_point == "deadman" && grafana_notification_policy.this[0].policy[0].repeat_interval == "5m" && grafana_rule_group.watchdog[0].rule[0].labels["watchdog"] == "true" && grafana_rule_group.watchdog[0].rule[0].no_data_state == "Alerting"
    error_message = "the watchdog always fires and is sent every 5 minutes."
  }
}

run "without_a_pager" {
  command = plan
  variables {
    delivery = { post = { contact_point = "chat" } }
  }

  assert {
    condition     = !anytrue([for p in grafana_notification_policy.this[0].policy : anytrue([for m in p.matcher : m.label == "page"])])
    error_message = "without page there is no paging route, and the alert is posted."
  }
}

run "everything_watched" {
  command = plan
  variables {
    logs_datasource_uid = "google-logs"
    projects            = ["acme-prod", "acme-uat"]
    log_sinks           = { audit = "org-audit" }
    nat_gateways        = { main = "acme-nat" }
    collector           = { selector = "job=\"collector\"" }
    routing             = { reach = "post" }
  }

  assert {
    condition     = join(",", keys(output.alert_queries)) == "canary,collector-down,collector-failing,collector-queue,collector-refusing,nat-main,sink-audit" && !anytrue([for r in module.board.rules : r.labels["page"] == "true"])
    error_message = "each input adds its alerts, and reach = post pages nobody."
  }
  assert {
    condition     = strcontains(output.alert_queries["collector-failing"], "otelcol_exporter_send_failed_spans{job=\"collector\"}") && strcontains(output.alert_queries["collector-failing"], "otelcol_exporter_send_failed_log_records")
    error_message = "every signal is counted, under the name this collector uses."
  }
  assert {
    condition     = [for p in jsondecode(module.board.dashboard).panels : p.title if p.type == "row"] == ["Monitoring itself", "Cloud Run", "Databases", "Telemetry collector", "Logs", "Network"] && strcontains(module.board.dashboard, "acme-prod|acme-uat")
    error_message = "every section appears, limited to the given projects."
  }
  assert {
    condition     = output.datasource.logs_uid == "google-logs" && grafana_data_source.logs[0].type == "googlecloud-logging-datasource"
    error_message = "the log data source is created on request."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled  = false
    delivery = { post = { emails = ["team@example.com"] }, watchdog_contact_point = "deadman" }
  }

  assert {
    condition     = length(grafana_data_source.metrics) + length(grafana_notification_policy.this) + length(grafana_apps_notifications_receiver_v1beta1.email) + length(grafana_apps_notifications_timeinterval_v1beta1.always) + length(grafana_rule_group.watchdog) + length(module.board.rules) == 0 && output.datasource == null && output.dashboard_url == null && output.folder_uid == null && length(output.alert_queries) == 0
    error_message = "enabled = false must create nothing and return nothing."
  }
}

run "rejects_project" {
  command = plan
  variables {
    metrics_project_id = "Bad"
  }
  expect_failures = [var.metrics_project_id]
}

run "rejects_metrics_uid" {
  command = plan
  variables {
    metrics_datasource_uid = "a b"
  }
  expect_failures = [var.metrics_datasource_uid]
}

run "rejects_logs_uid" {
  command = plan
  variables {
    logs_datasource_uid = "a b"
  }
  expect_failures = [var.logs_datasource_uid]
}

run "rejects_audience_with_nobody" {
  command = plan
  variables {
    delivery = { post = {} }
  }
  expect_failures = [var.delivery]
}

run "rejects_audience_given_twice" {
  command = plan
  variables {
    delivery = { post = { emails = ["a@example.com"], contact_point = "chat" } }
  }
  expect_failures = [var.delivery]
}

run "rejects_bad_email" {
  command = plan
  variables {
    delivery = { post = { emails = ["nobody"] } }
  }
  expect_failures = [var.delivery]
}

run "rejects_repeat_hours" {
  command = plan
  variables {
    delivery = { post = { contact_point = "chat" }, repeat_hours = 0 }
  }
  expect_failures = [var.delivery]
}

run "rejects_plain_http_runbook" {
  command = plan
  variables {
    runbook_url = "http://docs.example.com"
  }
  expect_failures = [var.runbook_url]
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

run "collector_with_prometheus_suffixes" {
  command = plan
  variables {
    collector = { selector = "job=\"c\"", prometheus_suffixes = true }
  }

  assert {
    condition     = strcontains(output.alert_queries["collector-down"], "otelcol_process_uptime_seconds_total{") && strcontains(output.alert_queries["collector-failing"], "otelcol_exporter_send_failed_spans_total{")
    error_message = "a counter with a unit names it before _total."
  }
}

run "rejects_collector_limits" {
  command = plan
  variables {
    collector = { selector = "job=\"c\"", queue_pct = 100 }
  }
  expect_failures = [var.collector]
}


run "dashboard_for_a_file" {
  command = plan
  variables {
    publish      = false
    nat_gateways = { main = "nat" }
  }

  assert {
    condition     = length(grafana_data_source.metrics) == 0 && length(grafana_rule_group.watchdog) == 0 && length(grafana_notification_policy.this) == 0 && output.dashboard_url == null && length(module.board.rules) == 0 && length(output.alert_queries) == 0
    error_message = "publish = false must create nothing in Grafana."
  }
  assert {
    condition     = output.datasource.uid == "google-metrics" && strcontains(output.dashboard_json, "nat_dropped") && !strcontains(output.dashboard_json, "alertlist")
    error_message = "the dashboard must be complete and name the data source the caller creates."
  }
}

run "rejects_delivery_without_publish" {
  command = plan
  variables {
    publish  = false
    delivery = { post = { contact_point = "chat" } }
  }
  expect_failures = [var.delivery]
}

run "databases_are_limited_to_the_projects" {
  command = plan
  variables {
    projects = ["acme-prod"]
  }
  assert {
    condition = alltrue([
      for p in jsondecode(output.dashboard_json).panels : alltrue([
        for q in try(p.targets, []) : strcontains(q.promQLQuery.expr, "project_id=~\"acme-prod\"")
      ]) if startswith(p.title, "Database")
    ])
    error_message = "another environment's databases must not appear on this one's dashboard."
  }
}

run "dashboard_for_a_prometheus_relay" {
  command = plan
  variables {
    publish                 = false
    metrics_datasource_type = "prometheus"
  }

  assert {
    condition     = alltrue([for p in jsondecode(output.dashboard_json).panels : p.datasource.type == "prometheus" && can(p.targets[0].expr) if can(p.targets)])
    error_message = "every panel must query the prometheus data source."
  }
}

run "rejects_metrics_datasource_type" {
  command = plan
  variables {
    metrics_datasource_type = "loki"
  }
  expect_failures = [var.metrics_datasource_type]
}

run "rejects_publishing_on_prometheus" {
  command = plan
  variables {
    metrics_datasource_type = "prometheus"
  }
  expect_failures = [var.metrics_datasource_type]
}
