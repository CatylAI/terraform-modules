mock_provider "datadog" {
  mock_resource "datadog_monitor" {
    override_during = plan
    defaults        = { id = "101" }
  }
  mock_resource "datadog_dashboard_json" {
    override_during = plan
    defaults        = { id = "dash-1" }
  }
  mock_resource "datadog_integration_gcp_sts" {
    override_during = plan
    defaults        = { delegate_account_email = "ddgci-1@example.iam.gserviceaccount.com" }
  }
  mock_resource "datadog_sensitive_data_scanner_group" {
    override_during = plan
    defaults        = { id = "group-1" }
  }
}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "monitoring"
    repo        = "infrastructure"
  }
  name        = "platform"
  runbook_url = "https://docs.example.com/runbook"
  handles     = { page = "@oncall-platform", notify = "@slack-platform" }
}

run "nothing_by_default" {
  command = plan

  assert {
    condition     = length(datadog_integration_gcp_sts.this) + length(datadog_logs_index.this) + length(datadog_logs_index_order.this) + length(datadog_logs_custom_pipeline.this) + length(datadog_logs_metric.this) + length(datadog_sensitive_data_scanner_group.this) + length(datadog_sensitive_data_scanner_rule.this) + length(datadog_monitor.this) + length(datadog_dashboard_json.this) == 0
    error_message = "every part must be off by default."
  }
  assert {
    condition     = output.google_principal == null && output.dashboard_id == null && length(output.log_metric_names) + length(output.alert_names) == 0
    error_message = "outputs must be null or empty when nothing is on."
  }
}

run "google_integration" {
  command = plan
  variables {
    google_integration = { service_account_email = "datadog@acme-uat.iam.gserviceaccount.com", projects = ["acme-uat"], regions = ["us-east1"], disabled_namespaces = ["compute"] }
  }

  assert {
    condition     = one(datadog_integration_gcp_sts.this[0].project_filter_configs).type == "project_id" && one(one(datadog_integration_gcp_sts.this[0].project_filter_configs).filters) == "acme-uat" && one(datadog_integration_gcp_sts.this[0].region_filter_configs) == "us-east1"
    error_message = "only the named projects and regions may be read."
  }
  assert {
    condition     = one(datadog_integration_gcp_sts.this[0].metric_namespace_configs).id == "compute" && one(datadog_integration_gcp_sts.this[0].metric_namespace_configs).disabled == true
    error_message = "a disabled namespace must be left out."
  }
  assert {
    condition     = datadog_integration_gcp_sts.this[0].is_cspm_enabled == false && datadog_integration_gcp_sts.this[0].is_security_command_center_enabled == false && datadog_integration_gcp_sts.this[0].resource_collection_enabled == false
    error_message = "separately priced products and resource collection are off."
  }
  assert {
    condition     = output.google_principal == "ddgci-1@example.iam.gserviceaccount.com" && contains(datadog_integration_gcp_sts.this[0].account_tags, "tenant:acme")
    error_message = "the principal to grant must be an output, and metrics carry the labels."
  }
  assert {
    condition     = join(",", keys(output.alert_names)) == "canary" && datadog_monitor.this["canary"].query == "sum(last_30m):sum:gcp.logging.log_entry_count{*}.as_count() < 1" && datadog_monitor.this["canary"].on_missing_data == "show_and_notify_no_data" && datadog_monitor.this["canary"].priority == "1" && tonumber(datadog_monitor.this["canary"].evaluation_delay) == 900
    error_message = "the integration must come with a priority 1 heartbeat."
  }
  assert {
    condition     = [for w in jsondecode(datadog_dashboard_json.this[0].dashboard).widgets : w.definition.title] == ["Monitoring itself", "Cloud Run", "Databases"]
    error_message = "the dashboard must show Google's groups and no empty ones."
  }
}

run "canary_without_integration" {
  command = plan
  variables {
    canary_query = "sum:gcp.run.request_count{*}.as_count()"
  }

  assert {
    condition     = length(datadog_integration_gcp_sts.this) == 0 && datadog_monitor.this["canary"].query == "sum(last_30m):sum:gcp.run.request_count{*}.as_count() < 1"
    error_message = "a canary can watch an integration that another root owns."
  }
}

run "log_indexes" {
  command = plan
  variables {
    log_indexes = [
      { name = "audit", filter = "source:audit", retention_days = 30, flex_days = 360, daily_limit = 1000 },
      { name = "main", filter = "*", daily_limit = 5000, exclusions = [{ name = "debug", filter = "status:debug", share = 0.9 }, { name = "health", filter = "@path:/health" }] },
    ]
  }

  assert {
    condition     = join(",", datadog_logs_index_order.this[0].indexes) == "audit,main"
    error_message = "indexes must be ordered as listed, so the catch-all comes last."
  }
  assert {
    condition     = tonumber(datadog_logs_index.this["main"].retention_days) == 15 && tonumber(datadog_logs_index.this["main"].daily_limit) == 5000 && datadog_logs_index.this["main"].disable_daily_limit == false && tonumber(datadog_logs_index.this["main"].daily_limit_warning_threshold_percentage) == 80 && tonumber(datadog_logs_index.this["audit"].flex_retention_days) == 360
    error_message = "every index must have bounded retention and a daily limit."
  }
  assert {
    condition     = [for e in datadog_logs_index.this["main"].exclusion_filter : e.name] == ["debug", "health"] && tonumber(datadog_logs_index.this["main"].exclusion_filter[0].filter[0].sample_rate) == 0.9
    error_message = "exclusions must keep their order: only the first match applies."
  }
  assert {
    condition     = join(",", keys(output.alert_names)) == "index-audit-quota,index-main-quota,logs-silent" && datadog_monitor.this["index-main-quota"].query == "sum(last_1d):sum:datadog.estimated_usage.logs.ingested_events{datadog_index:main,datadog_is_excluded:false}.as_count() > 4000"
    error_message = "each index must alert before its limit, and silence must alert too."
  }
}

run "log_pipeline" {
  command = plan
  variables {
    log_pipelines = { "Cloud Run" = { filter = "source:run", status_from = ["data.severity"], trace_id_from = ["data.trace"], tags_from = { env = ["data.env"] } } }
  }

  assert {
    condition     = length(datadog_logs_custom_pipeline.this["Cloud Run"].processor) == 3 && one(datadog_logs_custom_pipeline.this["Cloud Run"].processor[0].status_remapper[0].sources) == "data.severity" && one(datadog_logs_custom_pipeline.this["Cloud Run"].processor[1].trace_id_remapper[0].sources) == "data.trace"
    error_message = "each filled-in input must become one processor."
  }
  assert {
    condition     = datadog_logs_custom_pipeline.this["Cloud Run"].processor[2].attribute_remapper[0].target == "env" && datadog_logs_custom_pipeline.this["Cloud Run"].processor[2].attribute_remapper[0].target_type == "tag" && datadog_logs_custom_pipeline.this["Cloud Run"].processor[2].attribute_remapper[0].override_on_conflict == false
    error_message = "tags_from must add a tag without replacing one."
  }
}

run "all_remappers" {
  command = plan
  variables {
    log_pipelines = { all = { filter = "*", date_from = ["a"], status_from = ["b"], service_from = ["c"], message_from = ["d"], trace_id_from = ["e"], span_id_from = ["f"] } }
  }

  assert {
    condition     = [for p in datadog_logs_custom_pipeline.this["all"].processor : one(flatten([for b in [p.date_remapper, p.status_remapper, p.service_remapper, p.message_remapper, p.trace_id_remapper, p.span_id_remapper] : [for r in b : r.sources]]))] == ["a", "b", "c", "d", "e", "f"]
    error_message = "each input must reach its own remapper."
  }
}

run "log_metrics" {
  command = plan
  variables {
    log_metrics = {
      "orders.refused" = { filter = "@event:refused" }
      seconds          = { filter = "@event:done", measure = "@seconds", group_by = { env = "env" }, name = "orders.import_seconds" }
    }
  }

  assert {
    condition     = output.log_metric_names["orders.refused"] == "logs.orders.refused" && datadog_logs_metric.this["orders.refused"].compute[0].aggregation_type == "count" && join(",", sort([for g in datadog_logs_metric.this["orders.refused"].group_by : g.tag_name])) == "env,service"
    error_message = "a log metric counts, split by env and service, by default."
  }
  assert {
    condition     = output.log_metric_names["seconds"] == "orders.import_seconds" && datadog_logs_metric.this["seconds"].compute[0].aggregation_type == "distribution" && datadog_logs_metric.this["seconds"].compute[0].path == "@seconds" && datadog_logs_metric.this["seconds"].compute[0].include_percentiles == true
    error_message = "measure must make a distribution with percentiles."
  }
}

run "sensitive_data" {
  command = plan
  variables {
    sensitive_data = { rules = {
      token = { pattern = "tok_[a-z]{20}", keywords = ["token"] }
      card  = { standard_pattern_id = "abc", action = "hash", priority = 2 }
      email = { pattern = "[a-z]+@[a-z]+", action = "none", exclude = ["owner"] }
    } }
  }

  assert {
    condition     = join(",", datadog_sensitive_data_scanner_group.this[0].product_list) == "logs" && datadog_sensitive_data_scanner_group.this[0].filter[0].query == "*"
    error_message = "the scanner reads all logs by default."
  }
  assert {
    condition     = datadog_sensitive_data_scanner_rule.this["token"].text_replacement[0].type == "replacement_string" && datadog_sensitive_data_scanner_rule.this["token"].text_replacement[0].replacement_string == "[redacted]" && datadog_sensitive_data_scanner_rule.this["token"].included_keyword_configuration[0].keywords[0] == "token"
    error_message = "a rule must redact by default and honor its keywords."
  }
  assert {
    condition     = datadog_sensitive_data_scanner_rule.this["card"].text_replacement[0].type == "hash" && datadog_sensitive_data_scanner_rule.this["card"].standard_pattern_id == "abc" && datadog_sensitive_data_scanner_rule.this["email"].text_replacement[0].type == "none"
    error_message = "action must be passed through."
  }
  assert {
    condition     = alltrue([for r in datadog_sensitive_data_scanner_rule.this : r.text_replacement[0].should_save_match == false])
    error_message = "the original value must never be kept."
  }
}

run "collector_sinks_and_nat" {
  command = plan
  variables {
    collector    = { filter = "service:otel-collector", signals = ["spans", "log_records"] }
    log_sinks    = { audit = "Org-Audit" }
    nat_gateways = { main = "acme-nat" }
  }

  assert {
    condition     = join(",", keys(output.alert_names)) == "collector-down,collector-failing-logs,collector-failing-traces,collector-queue,collector-refusing-logs,collector-refusing-traces,nat-main,sink-audit"
    error_message = "each watched part must add its alerts, and each signal its own."
  }
  assert {
    condition     = join(",", [for k, m in datadog_monitor.this : k if m.on_missing_data == "show_and_notify_no_data"]) == "collector-down"
    error_message = "silence must alert for the heartbeat and nothing else."
  }
  assert {
    condition     = datadog_monitor.this["collector-failing-traces"].query == "sum(last_10m):100 * sum:otelcol_exporter_send_failed_spans{service:otel-collector}.as_count() / sum:otelcol_receiver_accepted_spans{service:otel-collector}.as_count() > 5" && strcontains(datadog_monitor.this["collector-queue"].query, "by {exporter}")
    error_message = "loss is a share of what arrived, and the queue is read per exporter."
  }
  assert {
    condition     = strcontains(datadog_monitor.this["sink-audit"].query, "{name:org-audit}") && strcontains(datadog_monitor.this["nat-main"].query, "{gateway_name:acme-nat,reason:out_of_resources}")
    error_message = "Datadog stores tags in lowercase."
  }
  assert {
    condition     = [for w in jsondecode(datadog_dashboard_json.this[0].dashboard).widgets : w.definition.title] == ["Monitoring itself", "Telemetry collector", "Logs", "Network"]
    error_message = "the dashboard must show what is watched."
  }
  # Every formula must name a query of its own widget, or the widget shows an error.
  assert {
    condition = alltrue(flatten([for g in jsondecode(datadog_dashboard_json.this[0].dashboard).widgets : [for w in g.definition.widgets : [for r in try(w.definition.requests, []) : [
      for f in r.formulas : anytrue([for q in r.queries : strcontains(f.formula, q.name)])
    ]]]]))
    error_message = "every formula must read a query of its own widget."
  }
}

run "everything_on" {
  command = plan
  variables {
    context            = { tenant = "acme", environment = "uat", component = "monitoring", repo = "infrastructure", labels = { team = "platform" } }
    google_integration = { service_account_email = "datadog@acme-uat.iam.gserviceaccount.com", projects = ["acme-uat"] }
    log_indexes        = [{ name = "main", filter = "*", daily_limit = 1000 }]
    collector          = { filter = "service:otel-collector" }
    log_sinks          = { audit = "org-audit" }
    nat_gateways       = { main = "acme-nat", spare = "acme-nat-2" }
  }

  assert {
    condition     = jsondecode(datadog_dashboard_json.this[0].dashboard).title == "acme-uat-monitoring-platform" && jsondecode(datadog_dashboard_json.this[0].dashboard).tags == ["team:platform"] && length(jsondecode(datadog_dashboard_json.this[0].dashboard).widgets) == 6
    error_message = "the dashboard is titled by the convention and has every group."
  }
  assert {
    condition     = alltrue([for m in datadog_monitor.this : contains(["1", "2"], m.priority) && m.validate != false && contains(m.tags, "managed-by:terraform") && contains(m.tags, "env:uat")])
    error_message = "every monitor has a priority and tags, and is validated by Datadog."
  }
}

run "handles_follow_routing" {
  command = plan
  variables {
    collector = { filter = "service:otel-collector" }
  }

  assert {
    condition     = strcontains(split("{{/is_alert}}", datadog_monitor.this["collector-down"].message)[0], "@oncall-platform") && strcontains(one(regex("(?s){{#is_no_data}}(.*){{/is_no_data}}", datadog_monitor.this["collector-down"].message)), "@oncall-platform") && !strcontains(split("{{#is_recovery}}", datadog_monitor.this["collector-down"].message)[1], "@oncall-platform")
    error_message = "a heartbeat pages on alert and on silence, and never on recovery."
  }
  assert {
    condition     = !strcontains(datadog_monitor.this["collector-queue"].message, "@oncall-platform") && strcontains(datadog_monitor.this["collector-queue"].message, "@slack-platform") && join(",", datadog_monitor.this["collector-queue"].renotify_statuses) == "alert"
    error_message = "priority 2 posts, does not page, and repeats only while it is open."
  }
}

run "reach_none_needs_no_handles" {
  command = plan
  variables {
    handles   = {}
    routing   = { reach = "none" }
    collector = { filter = "service:otel-collector" }
  }

  assert {
    condition     = alltrue([for m in datadog_monitor.this : !strcontains(m.message, "@")])
    error_message = "reach = none must notify nobody."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled            = false
    google_integration = { service_account_email = "datadog@acme-uat.iam.gserviceaccount.com", projects = ["acme-uat"] }
    log_indexes        = [{ name = "main", filter = "*", daily_limit = 1000 }]
    log_pipelines      = { a = { filter = "*", status_from = ["severity"] } }
    log_metrics        = { a = { filter = "*" } }
    sensitive_data     = { rules = { a = { pattern = "a" } } }
    collector          = { filter = "service:otel-collector" }
  }

  assert {
    condition     = length(datadog_integration_gcp_sts.this) + length(datadog_logs_index.this) + length(datadog_logs_index_order.this) + length(datadog_logs_custom_pipeline.this) + length(datadog_logs_metric.this) + length(datadog_sensitive_data_scanner_group.this) + length(datadog_sensitive_data_scanner_rule.this) + length(datadog_monitor.this) + length(datadog_dashboard_json.this) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = output.google_principal == null && output.dashboard_id == null && length(output.log_metric_names) + length(output.alert_names) + length(output.alert_queries) + length(output.monitor_ids) == 0
    error_message = "enabled = false must return nothing."
  }
}

run "name_override" {
  command = plan
  variables {
    name_override = "Platform"
    canary_query  = "sum:gcp.run.request_count{*}.as_count()"
  }

  assert {
    condition     = datadog_monitor.this["canary"].name == "Platform: Monitoring is blind"
    error_message = "name_override must be used verbatim."
  }
}

run "rejects_alert_without_handle" {
  command = plan
  variables {
    handles   = { notify = "@slack-platform" }
    collector = { filter = "service:otel-collector" }
  }
  expect_failures = [datadog_monitor.this]
}

run "rejects_handle_without_at" {
  command = plan
  variables {
    handles = { page = "oncall" }
  }
  expect_failures = [var.handles]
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
    evaluation_delay_seconds = 3601
  }
  expect_failures = [var.evaluation_delay_seconds]
}

run "rejects_integration_email" {
  command = plan
  variables {
    google_integration = { service_account_email = "someone@example.com", projects = ["acme-uat"] }
  }
  expect_failures = [var.google_integration]
}

run "rejects_integration_without_projects" {
  command = plan
  variables {
    google_integration = { service_account_email = "datadog@acme-uat.iam.gserviceaccount.com", projects = [] }
  }
  expect_failures = [var.google_integration]
}

run "rejects_canary_with_comparison" {
  command = plan
  variables {
    canary_query = "sum:x{*} > 1"
  }
  expect_failures = [var.canary_query]
}

run "rejects_repeated_index" {
  command = plan
  variables {
    log_indexes = [{ name = "a", filter = "x", daily_limit = 1 }, { name = "a", filter = "*", daily_limit = 1 }]
  }
  expect_failures = [var.log_indexes]
}

run "rejects_indexes_without_catch_all" {
  command = plan
  variables {
    log_indexes = [{ name = "a", filter = "x", daily_limit = 1 }]
  }
  expect_failures = [var.log_indexes]
}

run "rejects_catch_all_before_the_end" {
  command = plan
  variables {
    log_indexes = [{ name = "a", filter = "*", daily_limit = 1 }, { name = "b", filter = "*", daily_limit = 1 }]
  }
  expect_failures = [var.log_indexes]
}

run "rejects_flex_shorter_than_retention" {
  command = plan
  variables {
    log_indexes = [{ name = "a", filter = "*", daily_limit = 1, flex_days = 7 }]
  }
  expect_failures = [var.log_indexes]
}

run "rejects_index_without_limit" {
  command = plan
  variables {
    log_indexes = [{ name = "a", filter = "*", daily_limit = 0 }]
  }
  expect_failures = [var.log_indexes]
}

run "rejects_exclusion_share" {
  command = plan
  variables {
    log_indexes = [{ name = "a", filter = "*", daily_limit = 1, exclusions = [{ name = "x", filter = "x", share = 90 }] }]
  }
  expect_failures = [var.log_indexes]
}

run "rejects_empty_pipeline" {
  command = plan
  variables {
    log_pipelines = { a = { filter = "*" } }
  }
  expect_failures = [var.log_pipelines]
}

run "rejects_log_metric_name" {
  command = plan
  variables {
    log_metrics = { "Orders-Refused" = { filter = "*" } }
  }
  expect_failures = [var.log_metrics]
}

run "rejects_six_log_metric_tags" {
  command = plan
  variables {
    log_metrics = { a = { filter = "*", group_by = { a = "a", b = "b", c = "c", d = "d", e = "e", f = "f" } } }
  }
  expect_failures = [var.log_metrics]
}

run "rejects_unlimited_log_metric_tag" {
  command = plan
  variables {
    log_metrics = { a = { filter = "*", group_by = { user = "@usr.user_id" } } }
  }
  expect_failures = [var.log_metrics]
}

run "rejects_scanner_product" {
  command = plan
  variables {
    sensitive_data = { products = ["metrics"], rules = { a = { pattern = "a" } } }
  }
  expect_failures = [var.sensitive_data]
}

run "rejects_scanner_rule_without_pattern" {
  command = plan
  variables {
    sensitive_data = { rules = { a = {} } }
  }
  expect_failures = [var.sensitive_data]
}

run "rejects_scanner_action" {
  command = plan
  variables {
    sensitive_data = { rules = { a = { pattern = "a", action = "mask" } } }
  }
  expect_failures = [var.sensitive_data]
}

run "rejects_sink_path" {
  command = plan
  variables {
    log_sinks = { a = "projects/p/sinks/a" }
  }
  expect_failures = [var.log_sinks]
}

run "rejects_nat_name" {
  command = plan
  variables {
    nat_gateways = { a = "Main NAT" }
  }
  expect_failures = [var.nat_gateways]
}

run "rejects_collector_filter" {
  command = plan
  variables {
    collector = { filter = "otel-collector" }
  }
  expect_failures = [var.collector]
}

run "rejects_collector_signal" {
  command = plan
  variables {
    collector = { filter = "service:x", signals = ["profiles"] }
  }
  expect_failures = [var.collector]
}

run "rejects_collector_pct" {
  command = plan
  variables {
    collector = { filter = "service:x", queue_pct = 100 }
  }
  expect_failures = [var.collector]
}
