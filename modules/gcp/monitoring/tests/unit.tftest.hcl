mock_provider "google" {
  mock_resource "google_monitoring_notification_channel" {
    override_during = plan
    defaults        = { id = "projects/acme-uat/notificationChannels/1" }
  }
  mock_resource "google_monitoring_alert_policy" {
    override_during = plan
    defaults        = { id = "projects/acme-uat/alertPolicies/2" }
  }
  mock_resource "google_monitoring_uptime_check_config" {
    override_during = plan
    defaults        = { uptime_check_id = "site-abc123" }
  }
  mock_resource "google_monitoring_dashboard" {
    override_during = plan
    defaults        = { id = "projects/1/dashboards/3" }
  }
}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name          = "alerts"
  project_id    = "acme-uat"
  notify_emails = { oncall = "oncall@example.com" }
}

run "nothing_but_the_channel_by_default" {
  command = plan

  assert {
    condition     = google_monitoring_notification_channel.email["oncall"].type == "email" && google_monitoring_notification_channel.email["oncall"].labels["email_address"] == "oncall@example.com" && google_monitoring_notification_channel.email["oncall"].display_name == "acme-uat-orders-alerts: oncall" && google_monitoring_notification_channel.email["oncall"].project == "acme-uat"
    error_message = "each address must get an email channel in project_id."
  }
  assert {
    condition     = length(google_monitoring_alert_policy.alert) + length(google_monitoring_alert_policy.down) + length(google_monitoring_alert_policy.certificate) + length(google_monitoring_uptime_check_config.https) + length(google_monitoring_dashboard.this) == 0
    error_message = "no alerts, checks or dashboards by default."
  }
}

run "alert_defaults" {
  command = plan
  variables {
    alerts = { errors = { title = "Requests are failing", query = "up < 1", documentation = "Roll back." } }
  }

  assert {
    condition     = google_monitoring_alert_policy.alert["errors"].display_name == "acme-uat-orders-alerts: Requests are failing" && google_monitoring_alert_policy.alert["errors"].project == "acme-uat" && google_monitoring_alert_policy.alert["errors"].enabled == true && google_monitoring_alert_policy.alert["errors"].severity == "ERROR"
    error_message = "an alert is on, of severity ERROR and titled after the module by default."
  }
  assert {
    condition     = google_monitoring_alert_policy.alert["errors"].conditions[0].condition_prometheus_query_language[0].query == "up < 1" && google_monitoring_alert_policy.alert["errors"].conditions[0].condition_prometheus_query_language[0].duration == "300s" && google_monitoring_alert_policy.alert["errors"].conditions[0].condition_prometheus_query_language[0].evaluation_interval == "60s" && google_monitoring_alert_policy.alert["errors"].conditions[0].condition_prometheus_query_language[0].disable_metric_validation == false
    error_message = "the query is held for 5 minutes, evaluated every minute and checked against known metrics by default."
  }
  assert {
    condition     = google_monitoring_alert_policy.alert["errors"].alert_strategy[0].auto_close == "1800s" && google_monitoring_alert_policy.alert["errors"].documentation[0].content == "Roll back."
    error_message = "incidents close after 30 minutes without data and carry their documentation."
  }
  assert {
    condition     = length(google_monitoring_alert_policy.alert["errors"].notification_channels) == 1 && google_monitoring_alert_policy.alert["errors"].notification_channels[0] == "projects/acme-uat/notificationChannels/1"
    error_message = "an alert must notify the email channels."
  }
}

run "alert_overrides" {
  command = plan
  variables {
    alerts          = { errors = { title = "Requests are failing", query = "up < 1", documentation = "Roll back.", severity = "CRITICAL", for_seconds = 0, evaluation_interval_seconds = 30, auto_close_seconds = 7200, validate_metric = false, enabled = false } }
    notify_channels = { slack = "projects/acme-uat/notificationChannels/9" }
  }

  assert {
    condition     = google_monitoring_alert_policy.alert["errors"].severity == "CRITICAL" && google_monitoring_alert_policy.alert["errors"].enabled == false && google_monitoring_alert_policy.alert["errors"].alert_strategy[0].auto_close == "7200s" && google_monitoring_alert_policy.alert["errors"].conditions[0].condition_prometheus_query_language[0].duration == "0s" && google_monitoring_alert_policy.alert["errors"].conditions[0].condition_prometheus_query_language[0].evaluation_interval == "30s" && google_monitoring_alert_policy.alert["errors"].conditions[0].condition_prometheus_query_language[0].disable_metric_validation == true
    error_message = "alert settings must be passed through."
  }
  assert {
    condition     = contains(google_monitoring_alert_policy.alert["errors"].notification_channels, "projects/acme-uat/notificationChannels/9") && length(google_monitoring_alert_policy.alert["errors"].notification_channels) == 2
    error_message = "an alert must notify email and existing channels."
  }
}

run "uptime_check_defaults" {
  command = plan
  variables {
    uptime_checks = { site = { host = "www.example.com" } }
  }

  assert {
    condition     = google_monitoring_uptime_check_config.https["site"].monitored_resource[0].labels["host"] == "www.example.com" && google_monitoring_uptime_check_config.https["site"].http_check[0].path == "/" && google_monitoring_uptime_check_config.https["site"].http_check[0].port == 443 && google_monitoring_uptime_check_config.https["site"].http_check[0].use_ssl == true && google_monitoring_uptime_check_config.https["site"].http_check[0].validate_ssl == true
    error_message = "a check uses HTTPS and validates the certificate."
  }
  assert {
    condition     = google_monitoring_uptime_check_config.https["site"].period == "300s" && google_monitoring_uptime_check_config.https["site"].timeout == "10s" && length(google_monitoring_uptime_check_config.https["site"].content_matchers) == 0
    error_message = "a check runs every 5 minutes with a 10 second timeout and matches no content by default."
  }
  assert {
    condition     = strcontains(google_monitoring_alert_policy.down["site"].conditions[0].condition_threshold[0].filter, "check_id=\"site-abc123\"") && google_monitoring_alert_policy.down["site"].conditions[0].condition_threshold[0].threshold_value == 1 && google_monitoring_alert_policy.down["site"].conditions[0].condition_threshold[0].comparison == "COMPARISON_GT" && google_monitoring_alert_policy.down["site"].severity == "CRITICAL" && length(google_monitoring_alert_policy.down["site"].notification_channels) == 1
    error_message = "each check must alert when more than one region fails."
  }
  assert {
    condition     = strcontains(google_monitoring_alert_policy.certificate["site"].conditions[0].condition_threshold[0].filter, "check_id=\"site-abc123\"") && google_monitoring_alert_policy.certificate["site"].conditions[0].condition_threshold[0].threshold_value == 14 && google_monitoring_alert_policy.certificate["site"].conditions[0].condition_threshold[0].comparison == "COMPARISON_LT" && google_monitoring_alert_policy.certificate["site"].severity == "WARNING" && length(google_monitoring_alert_policy.certificate["site"].notification_channels) == 1
    error_message = "each check must alert 14 days before its certificate expires."
  }
  assert {
    condition     = strcontains(google_monitoring_alert_policy.down["site"].documentation[0].content, "https://www.example.com/")
    error_message = "the default documentation must name the endpoint."
  }
}

run "uptime_check_overrides" {
  command = plan
  variables {
    uptime_checks = { site = { host = "www.example.com", path = "/health", period_seconds = 60, timeout_seconds = 5, content = "ok", certificate_days = 0, documentation = "Check the last deploy." } }
  }

  assert {
    condition     = google_monitoring_uptime_check_config.https["site"].http_check[0].path == "/health" && google_monitoring_uptime_check_config.https["site"].period == "60s" && google_monitoring_uptime_check_config.https["site"].timeout == "5s" && google_monitoring_uptime_check_config.https["site"].content_matchers[0].content == "ok" && google_monitoring_uptime_check_config.https["site"].content_matchers[0].matcher == "CONTAINS_STRING"
    error_message = "check settings must be passed through."
  }
  assert {
    condition     = length(google_monitoring_alert_policy.certificate) == 0 && google_monitoring_alert_policy.down["site"].documentation[0].content == "Check the last deploy."
    error_message = "certificate_days = 0 must create no certificate alert."
  }
}

run "dashboards" {
  command = plan
  variables {
    dashboards = { overview = "{\"displayName\":\"Overview\",\"mosaicLayout\":{\"columns\":48,\"tiles\":[]}}" }
  }

  assert {
    condition     = jsondecode(google_monitoring_dashboard.this["overview"].dashboard_json).displayName == "Overview" && google_monitoring_dashboard.this["overview"].project == "acme-uat"
    error_message = "dashboard JSON must be passed through."
  }
}

run "dashboards_need_no_channel" {
  command = plan
  variables {
    notify_emails = {}
    dashboards    = { overview = "{\"displayName\":\"Overview\"}" }
  }

  assert {
    condition     = length(google_monitoring_dashboard.this) == 1
    error_message = "dashboards alone need nobody to notify."
  }
}

run "labels" {
  command = plan
  variables {
    alerts        = { errors = { title = "Requests are failing", query = "up < 1", documentation = "Roll back." } }
    uptime_checks = { site = { host = "www.example.com" } }
  }

  assert {
    condition     = alltrue([for l in [google_monitoring_alert_policy.alert["errors"].user_labels, google_monitoring_alert_policy.down["site"].user_labels, google_monitoring_alert_policy.certificate["site"].user_labels, google_monitoring_uptime_check_config.https["site"].user_labels, google_monitoring_notification_channel.email["oncall"].user_labels] : l["managed-by"] == "terraform" && l["module"] == "gcp-monitoring" && l["component"] == "orders"])
    error_message = "every alert, check and channel must carry the standard labels."
  }
}

run "outputs" {
  command = plan
  variables {
    alerts        = { errors = { title = "Requests are failing", query = "up < 1", documentation = "Roll back." } }
    uptime_checks = { site = { host = "www.example.com" } }
    dashboards    = { overview = "{\"displayName\":\"Overview\"}" }
  }

  assert {
    condition     = output.notification_channel_ids["oncall"] == "projects/acme-uat/notificationChannels/1" && output.alert_policy_ids["errors"] == "projects/acme-uat/alertPolicies/2" && output.uptime_check_ids["site"] == "site-abc123" && output.dashboard_ids["overview"] == "projects/1/dashboards/3"
    error_message = "outputs must be keyed like their inputs."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled       = false
    alerts        = { errors = { title = "Requests are failing", query = "up < 1", documentation = "Roll back." } }
    uptime_checks = { site = { host = "www.example.com" } }
    dashboards    = { overview = "{\"displayName\":\"Overview\"}" }
  }

  assert {
    condition     = length(google_monitoring_notification_channel.email) + length(google_monitoring_alert_policy.alert) + length(google_monitoring_alert_policy.down) + length(google_monitoring_alert_policy.certificate) + length(google_monitoring_uptime_check_config.https) + length(google_monitoring_dashboard.this) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = length(output.notification_channel_ids) + length(output.alert_policy_ids) + length(output.uptime_check_ids) + length(output.dashboard_ids) == 0
    error_message = "outputs must be empty when disabled."
  }
}

run "adopts_existing_name" {
  command = plan
  variables {
    alerts        = { errors = { title = "Requests are failing", query = "up < 1", documentation = "Roll back." } }
    name_override = "Orders"
  }

  assert {
    condition     = google_monitoring_alert_policy.alert["errors"].display_name == "Orders: Requests are failing"
    error_message = "name_override must replace the title prefix."
  }
}

run "rejects_invalid_project_id" {
  command = plan
  variables {
    project_id = "Acme"
  }
  expect_failures = [var.project_id]
}

run "rejects_invalid_email" {
  command = plan
  variables {
    notify_emails = { oncall = "oncall" }
  }
  expect_failures = [var.notify_emails]
}

run "rejects_channel_that_is_not_an_id" {
  command = plan
  variables {
    notify_channels = { slack = "#alerts" }
  }
  expect_failures = [var.notify_channels]
}

run "rejects_alert_without_documentation" {
  command = plan
  variables {
    alerts = { errors = { title = "t", query = "up < 1", documentation = " " } }
  }
  expect_failures = [var.alerts]
}

run "rejects_unknown_severity" {
  command = plan
  variables {
    alerts = { errors = { title = "Requests are failing", query = "up < 1", documentation = "Roll back.", severity = "PAGE" } }
  }
  expect_failures = [var.alerts]
}

run "rejects_odd_evaluation_interval" {
  command = plan
  variables {
    alerts = { errors = { title = "Requests are failing", query = "up < 1", documentation = "Roll back.", evaluation_interval_seconds = 45 } }
  }
  expect_failures = [var.alerts]
}

run "rejects_short_auto_close" {
  command = plan
  variables {
    alerts = { errors = { title = "Requests are failing", query = "up < 1", documentation = "Roll back.", auto_close_seconds = 600 } }
  }
  expect_failures = [var.alerts]
}

run "rejects_uptime_host_with_scheme" {
  command = plan
  variables {
    uptime_checks = { site = { host = "https://www.example.com" } }
  }
  expect_failures = [var.uptime_checks]
}

run "rejects_unsupported_uptime_period" {
  command = plan
  variables {
    uptime_checks = { site = { host = "www.example.com", period_seconds = 120 } }
  }
  expect_failures = [var.uptime_checks]
}

run "rejects_grafana_dashboard" {
  command = plan
  variables {
    dashboards = { overview = "{\"title\":\"Overview\",\"panels\":[]}" }
  }
  expect_failures = [var.dashboards]
}

run "rejects_dashboard_that_is_not_json" {
  command = plan
  variables {
    dashboards = { overview = "overview.json" }
  }
  expect_failures = [var.dashboards]
}

run "rejects_alert_that_tells_nobody" {
  command = plan
  variables {
    notify_emails = {}
    alerts        = { errors = { title = "Requests are failing", query = "up < 1", documentation = "Roll back." } }
  }
  expect_failures = [google_monitoring_alert_policy.alert["errors"]]
}

run "rejects_uptime_check_that_tells_nobody" {
  command = plan
  variables {
    notify_emails = {}
    uptime_checks = { site = { host = "www.example.com" } }
  }
  expect_failures = [google_monitoring_uptime_check_config.https["site"]]
}
