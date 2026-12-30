locals {
  # Rules over long windows read far more data and change slowly, so they run less often.
  groups = { for g, every in { fast = 60, slow = 300 } : g => {
    interval = every
    rules    = { for k, r in var.rules : k => r if r.slow == (g == "slow") }
  } if length([for r in var.rules : r if r.slow == (g == "slow")]) > 0 }

  # A heartbeat must tell "the series is gone" from "the data source did not answer". When an answer has
  # no series, the query itself supplies a value that fires. No answer at all is then a fault of the
  # data source, which would page for every service at once, so the rule keeps its state and leaves it
  # to the one rule with errors_alert. on() makes any series that does exist win over the stand-in.
  queries = { for k, r in var.rules : k => r.no_data == "alert" && !r.errors_alert ? (
    "(${r.query}) or on() vector(${r.op == "lt" ? r.threshold - 1 : r.threshold + 1})"
  ) : r.query }

  prometheus_model = { editorMode = "code", instant = false, range = true, intervalMs = 60000, maxDataPoints = 100 }
  rule_models = { for k, r in var.rules : k => var.datasource.type == "stackdriver" ? jsonencode({
    refId       = "A"
    queryType   = "promQL"
    promQLQuery = { projectName = var.datasource.project_id, expr = local.queries[k], step = "60s" }
  }) : jsonencode(merge(local.prometheus_model, { refId = "A", expr = local.queries[k] })) }
}

resource "grafana_rule_group" "this" {
  for_each = var.enabled ? local.groups : {}

  name             = "${var.title}-${each.key}"
  folder_uid       = local.folder_uid
  interval_seconds = each.value.interval

  dynamic "rule" {
    for_each = each.value.rules

    content {
      name      = "${var.title}: ${rule.value.title}"
      condition = "C"
      for       = "${rule.value.for_minutes}m"

      # A resolved alert that comes straight back is one incident, not two.
      keep_firing_for = "5m"
      no_data_state   = rule.value.errors_alert ? "Alerting" : rule.value.no_data == "alert" ? "KeepLast" : "OK"
      # Never OK: a query that errors is a monitor that has stopped watching.
      exec_err_state = rule.value.errors_alert ? "Alerting" : "Error"

      labels = merge(var.labels, {
        service  = var.title
        alert    = rule.key
        priority = tostring(rule.value.priority)
        severity = var.priorities[tostring(rule.value.priority)].severity
        page     = tostring(var.priorities[tostring(rule.value.priority)].pages)
        notify   = tostring(var.priorities[tostring(rule.value.priority)].notifies)
      })

      annotations = {
        summary          = rule.value.summary
        description      = rule.value.action
        runbook_url      = var.runbook_url
        __dashboardUid__ = local.dashboard_uid
        __panelId__      = tostring(local.panel_ids[contains(keys(module.layout.shown), rule.value.panel) ? rule.value.panel : "alerts"])
      }

      data {
        ref_id         = "A"
        datasource_uid = var.datasource.uid
        query_type     = var.datasource.type == "stackdriver" ? "promQL" : ""
        model          = local.rule_models[rule.key]
        # Only the last point is used, so the range is as short as two steps.
        relative_time_range {
          from = var.evaluation_delay_seconds + 120
          to   = var.evaluation_delay_seconds
        }
      }

      data {
        ref_id         = "B"
        datasource_uid = "__expr__"
        model          = jsonencode({ refId = "B", type = "reduce", expression = "A", reducer = "last" })
        relative_time_range {
          from = 0
          to   = 0
        }
      }

      data {
        ref_id         = "C"
        datasource_uid = "__expr__"
        model = jsonencode({
          refId      = "C"
          type       = "threshold"
          expression = "B"
          conditions = [{ evaluator = { type = rule.value.op, params = [rule.value.threshold] } }]
        })
        relative_time_range {
          from = 0
          to   = 0
        }
      }
    }
  }
}
