mock_provider "grafana" {
  mock_resource "grafana_folder" {
    override_during = plan
    defaults        = { uid = "folder-1" }
  }
}

variables {
  enabled                  = true
  title                    = "acme-uat-orders-api"
  folder                   = null
  datasource               = { uid = "google-metrics", type = "stackdriver", project_id = "acme-monitoring", logs_uid = "google-logs" }
  labels                   = { component = "orders", environment = "uat", tenant = "acme" }
  runbook_url              = "https://docs.example.com/runbook"
  priorities               = { "1" = { severity = "critical", pages = true, notifies = true }, "2" = { severity = "error", pages = false, notifies = true } }
  evaluation_delay_seconds = 240
  panel_order              = ["alerts", "note", "a", "b", "c", "d", "table", "lines", "unused"]
  sections = [
    { title = "First", blocks = ["note", "alerts", "a", "b", "c", "table", "lines", "unused"] },
    { title = "Empty", blocks = ["unused"] },
    { title = "Second", blocks = ["d"] },
  ]
  panels = {
    note   = { type = "text", title = "Note", text = "hello", height = 3 }
    alerts = { type = "alertlist", title = "Alerts" }
    a      = { type = "stat", title = "A", unit = "percent", queries = [{ expr = "up", legend = "Up" }, { expr = "left", legend = "Left", floor = 0 }] }
    b      = { type = "bars", title = "B", queries = [{ expr = "sum by (code) (x)", legend = "{{code}}" }], warn = 1, crit = 2 }
    c      = { type = "top", title = "C", queries = [{ expr = "topk(10, x)" }] }
    d      = { type = "timeseries", title = "D", queries = [{ expr = "y" }] }
    table  = { type = "matrix", title = "Table", row = "version", queries = [{ expr = "z" }] }
    lines  = { type = "logs", title = "Lines", filter = "severity>=ERROR", project_id = "acme-uat" }
  }
  rules = {
    errors = { title = "Failing", summary = "It fails.", action = "Roll back.", query = "x > 0", op = "gt", threshold = 5, priority = 1, for_minutes = 0, no_data = "ok", slow = false, panel = "b" }
    beat   = { title = "Silent", summary = "Nothing.", action = "Look.", query = "y", op = "lt", threshold = 1, priority = 2, for_minutes = 5, no_data = "alert", slow = true, panel = "unused", errors_alert = true }
  }
}

run "layout" {
  command = plan

  assert {
    condition     = [for p in jsondecode(output.dashboard).panels : "${p.title}:${p.gridPos.x},${p.gridPos.y},${p.gridPos.w},${p.gridPos.h}"] == ["First:0,0,24,1", "Note:0,1,24,3", "Alerts:0,4,12,8", "A:12,4,12,8", "B:0,12,12,8", "C:12,12,12,8", "Table:0,20,24,8", "Lines:0,28,24,8", "Second:0,36,24,1", "D:0,37,24,8"]
    error_message = "text goes on top, tables and logs below, charts share rows and fill them, and an empty section is dropped."
  }
  assert {
    condition     = [for p in jsondecode(output.dashboard).panels : p.id if p.type != "row"] == [2, 1, 3, 4, 5, 7, 8, 6]
    error_message = "a panel's id is its place in panel_order, wherever it is shown."
  }
}

run "panel_queries" {
  command = plan

  assert {
    condition     = one([for p in jsondecode(output.dashboard).panels : p.targets[0].promQLQuery if p.title == "B"]) == { projectName = "acme-monitoring", expr = "sum by (code) (x)", step = "$__interval" }
    error_message = "a stackdriver panel must name the project and a step, or Grafana skips the query."
  }
  assert {
    condition     = one([for p in jsondecode(output.dashboard).panels : p.fieldConfig.overrides[0].properties[0].value if p.title == "B"]) == "$${__field.labels.code}"
    error_message = "a legend's label must become a field label: stackdriver ignores legend formats."
  }
  assert {
    condition     = one([for p in jsondecode(output.dashboard).panels : [for t in p.fieldConfig.defaults.thresholds.steps : t.color] if p.title == "B"]) == ["green", "yellow", "red"]
    error_message = "warn and crit must become steps."
  }
  assert {
    condition     = one([for p in jsondecode(output.dashboard).panels : [for o in p.fieldConfig.overrides : o.matcher.options] if p.title == "A"]) == ["A", "B", "B"]
    error_message = "a floor adds its own colours to its query."
  }
  assert {
    condition     = one([for p in jsondecode(output.dashboard).panels : p.targets[0].queryText if p.title == "Lines"]) == "severity>=ERROR"
    error_message = "a log panel carries its filter."
  }
}

run "silence_is_not_a_broken_data_source" {
  command = plan
  variables {
    rules = {
      gone = { title = "Gone", summary = "S.", action = "A.", query = "x", op = "lt", threshold = 1, priority = 1, for_minutes = 0, no_data = "alert", slow = false, panel = null, errors_alert = false }
      high = { title = "High", summary = "S.", action = "A.", query = "x", op = "gt", threshold = 1, priority = 1, for_minutes = 0, no_data = "alert", slow = false, panel = null, errors_alert = false }
      sees = { title = "Sees", summary = "S.", action = "A.", query = "x", op = "lt", threshold = 1, priority = 1, for_minutes = 10, no_data = "alert", slow = false, panel = null, errors_alert = true }
    }
  }

  assert {
    condition     = jsondecode(output.rules["gone"].model).promQLQuery.expr == "(x) or on() vector(0)" && jsondecode(output.rules["high"].model).promQLQuery.expr == "(x) or on() vector(2)"
    error_message = "a missing series must become a value that fires, on either side of the threshold."
  }
  assert {
    condition     = output.rules["gone"].no_data == "KeepLast" && output.rules["sees"].no_data == "Alerting" && jsondecode(output.rules["sees"].model).promQLQuery.expr == "x"
    error_message = "only the errors_alert rule fires when the data source does not answer, or every service pages at once."
  }
}

run "rule_shape" {
  command = plan

  assert {
    condition     = join(",", keys(grafana_rule_group.this)) == "fast,slow" && grafana_rule_group.this["fast"].interval_seconds == 60 && grafana_rule_group.this["slow"].interval_seconds == 300
    error_message = "long windows are evaluated every 5 minutes, the rest every minute."
  }
  assert {
    condition     = grafana_rule_group.this["fast"].rule[0].condition == "C" && grafana_rule_group.this["fast"].rule[0].exec_err_state == "Error" && grafana_rule_group.this["fast"].rule[0].no_data_state == "OK" && grafana_rule_group.this["fast"].rule[0].keep_firing_for == "5m"
    error_message = "a failed query is an error, silence is fine, and an alert holds for 5 minutes."
  }
  assert {
    condition     = grafana_rule_group.this["slow"].rule[0].no_data_state == "Alerting" && grafana_rule_group.this["slow"].rule[0].exec_err_state == "Alerting" && grafana_rule_group.this["slow"].rule[0].for == "5m"
    error_message = "a heartbeat fires on silence, and errors_alert on a failed query."
  }
  assert {
    condition     = jsondecode(grafana_rule_group.this["fast"].rule[0].data[0].model).queryType == "promQL" && grafana_rule_group.this["fast"].rule[0].data[0].query_type == "promQL" && grafana_rule_group.this["fast"].rule[0].data[0].relative_time_range[0].to == 240 && grafana_rule_group.this["fast"].rule[0].data[0].relative_time_range[0].from == 360
    error_message = "a rule reads PromQL, four minutes behind now."
  }
  assert {
    condition     = jsondecode(grafana_rule_group.this["fast"].rule[0].data[2].model).conditions[0].evaluator == { type = "gt", params = [5] }
    error_message = "the comparison must be its own step, so the value reaches the notification."
  }
  assert {
    condition     = grafana_rule_group.this["fast"].rule[0].labels["page"] == "true" && grafana_rule_group.this["fast"].rule[0].labels["severity"] == "critical" && grafana_rule_group.this["fast"].rule[0].annotations["__panelId__"] == "4" && grafana_rule_group.this["fast"].rule[0].annotations["__dashboardUid__"] == jsondecode(output.dashboard).uid
    error_message = "a rule carries its routing and links its panel."
  }
  assert {
    condition     = grafana_rule_group.this["slow"].rule[0].annotations["__panelId__"] == "1"
    error_message = "a rule whose panel is absent links to the alert list."
  }
}

run "resources" {
  command = plan

  assert {
    condition     = grafana_folder.this[0].title == "acme-uat-orders-api" && grafana_folder.this[0].prevent_destroy_if_not_empty && grafana_dashboard.this[0].overwrite == false && grafana_dashboard.this[0].folder == "folder-1"
    error_message = "the folder refuses to go while it holds anything, and the dashboard never replaces another."
  }
}

run "prometheus" {
  command = plan
  variables {
    datasource = { uid = "prom", type = "prometheus" }
  }

  assert {
    condition     = jsondecode(grafana_rule_group.this["fast"].rule[0].data[0].model).expr == "x > 0" && !strcontains(grafana_rule_group.this["fast"].rule[0].data[0].model, "promQLQuery") && !strcontains(output.dashboard, "promQLQuery")
    error_message = "prometheus queries carry expr."
  }
}

run "existing_folder" {
  command = plan
  variables { folder = { uid = "orders" } }

  assert {
    condition     = length(grafana_folder.this) == 0 && output.folder_uid == "orders"
    error_message = "an existing folder must be used."
  }
}

run "disabled" {
  command = plan
  variables { enabled = false }

  assert {
    condition     = length(grafana_folder.this) + length(grafana_dashboard.this) + length(grafana_rule_group.this) == 0 && output.folder_uid == null && output.dashboard_uid == null && output.dashboard_url == null
    error_message = "enabled = false must create nothing."
  }
}

run "rejects_unknown_panel_type" {
  command = plan
  variables { panels = { a = { type = "pie", title = "A" } } }
  expect_failures = [var.panels]
}

run "rejects_too_many_queries" {
  command = plan
  variables { panels = { a = { type = "stat", title = "A", queries = [for i in range(27) : { expr = "x" }] } } }
  expect_failures = [var.panels]
}

run "rejects_repeated_panel" {
  command = plan
  variables { panel_order = ["alerts", "a", "a"] }
  expect_failures = [var.panel_order]
}
