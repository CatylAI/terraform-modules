# What the dashboard shows, shared with gcp/platform-dashboard so that both draw the same charts.
module "panels" {
  source = "../../_internal/platform-panels"

  alert_list   = var.publish
  canary_query = var.canary_query
  projects     = var.projects
  log_sinks    = var.log_sinks
  nat_gateways = var.nat_gateways
  collector    = var.collector
}

locals {
  rules = merge(
    {
      canary = {
        title        = "Monitoring is blind"
        summary      = "Grafana gets no metrics from Google, so no other alert can fire. A service may be down without anyone being told."
        action       = "Open the data source in Grafana and run its test. Check that Grafana's service account still has roles/monitoring.viewer, then Google Cloud's status page."
        query        = var.canary_query
        op           = "lt"
        threshold    = 1
        priority     = 1
        for_minutes  = 10
        no_data      = "alert"
        slow         = false
        panel        = "canary"
        errors_alert = true
      }
    },
    { for k, sink in var.log_sinks : "sink-${k}" => {
      title        = "Logs are not being delivered (${k})"
      summary      = "The log sink ${sink} could not deliver entries in the last 15 minutes. They are not sent again."
      action       = "Check that the destination exists and that the sink's writer identity may write to it."
      query        = "sum(increase(logging_googleapis_com:exports_error_count{name=\"${sink}\"}[15m]))"
      op           = "gt"
      threshold    = 0
      priority     = 2
      for_minutes  = 0
      no_data      = "ok"
      slow         = false
      panel        = "sinks"
      errors_alert = false
    } },
    { for k, gateway in var.nat_gateways : "nat-${k}" => {
      title        = "Outgoing connections are being dropped (${k})"
      summary      = "Cloud NAT gateway ${gateway} ran out of ports in the last 10 minutes, so some new outgoing connections fail."
      action       = "Add an address to the gateway or raise its ports per instance, then find the service that opens so many connections."
      query        = "sum(increase(router_googleapis_com:nat_dropped_sent_packets_count{gateway_name=\"${gateway}\",reason=\"OUT_OF_RESOURCES\"}[10m]))"
      op           = "gt"
      threshold    = 0
      priority     = 2
      for_minutes  = 5
      no_data      = "ok"
      slow         = false
      panel        = "nat_drops"
      errors_alert = false
    } },
    { for c in var.collector[*] : "collector-down" => {
      title        = "Telemetry collector is down"
      summary      = "The collector has reported nothing for 10 minutes. Traces and application metrics are being lost, and alerts on them cannot fire."
      action       = "Check that the collector runs and read its log. If it runs, check that its own metrics are still exported."
      query        = "sum(count_over_time(${module.panels.collector.up}{${c.selector}}[10m]))"
      op           = "lt"
      threshold    = 1
      priority     = 1
      for_minutes  = 0
      no_data      = "alert"
      slow         = false
      panel        = "collector_flow"
      errors_alert = false
    } },
    { for c in var.collector[*] : "collector-failing" => {
      title        = "Telemetry is being lost"
      summary      = "The collector failed to send more than ${c.failed_pct}% of what it had over the last 10 minutes."
      action       = "Read the collector's log for the exporter that fails. The usual causes are a missing role and a quota."
      query        = "100 * (${module.panels.collector.collected.failed["10m"]}) / clamp_min((${module.panels.collector.collected.sent["10m"]}) + (${module.panels.collector.collected.failed["10m"]}), 1)"
      op           = "gt"
      threshold    = c.failed_pct
      priority     = 2
      for_minutes  = 5
      no_data      = "ok"
      slow         = false
      panel        = "collector_send"
      errors_alert = false
    } },
    { for c in var.collector[*] : "collector-queue" => {
      title        = "Telemetry collector is falling behind"
      summary      = "Its sending queue is more than ${c.queue_pct}% full. It drops data when the queue is full."
      action       = "Check how fast the backend accepts data, then give the collector more instances or a larger queue."
      query        = "100 * max(max_over_time(otelcol_exporter_queue_size{${c.selector}}[10m]) / max_over_time(otelcol_exporter_queue_capacity{${c.selector}}[10m]))"
      op           = "gt"
      threshold    = c.queue_pct
      priority     = 2
      for_minutes  = 5
      no_data      = "ok"
      slow         = false
      panel        = "collector_queue"
      errors_alert = false
    } },
    { for c in var.collector[*] : "collector-refusing" => {
      title        = "Telemetry collector is turning data away"
      summary      = "The collector refused data in the last 10 minutes, usually because it is short of memory."
      action       = "Raise its memory or add an instance. If one service sends far more than before, fix that service."
      query        = module.panels.collector.collected.refused["10m"]
      op           = "gt"
      threshold    = 0
      priority     = 2
      for_minutes  = 5
      no_data      = "ok"
      slow         = false
      panel        = "collector_flow"
      errors_alert = false
    } },
  )


}

module "board" {
  source = "../../_internal/grafana-board"

  enabled                  = var.enabled && var.publish
  title                    = module.context.name
  folder                   = null
  datasource               = { uid = try(grafana_data_source.metrics[0].uid, var.metrics_datasource_uid), type = var.metrics_datasource_type, project_id = var.metrics_project_id }
  labels                   = local.labels
  runbook_url              = var.runbook_url
  priorities               = module.core.priorities
  evaluation_delay_seconds = var.evaluation_delay_seconds
  sections                 = module.panels.sections
  panels                   = module.panels.panels
  panel_order              = module.panels.panel_order
  rules                    = local.rules
}
