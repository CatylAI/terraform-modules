locals {
  in_projects = length(var.projects) == 0 ? "" : "project_id=~\"${join("|", var.projects)}\""
  run_scope   = join(",", compact(["monitored_resource=\"cloud_run_revision\"", local.in_projects]))

  col = try(var.collector.selector, "")
  # With Prometheus suffixes on, a counter ends in _total, and one with a unit names it first.
  sfx = try(var.collector.prometheus_suffixes, false) ? "_total" : ""
  up  = "otelcol_process_uptime${try(var.collector.prometheus_suffixes, false) ? "_seconds_total" : ""}"
  # The collector counts each signal apart; a signal it does not carry has no series, hence the zeros.
  collected = { for what, prefix in {
    sent     = "otelcol_exporter_sent"
    failed   = "otelcol_exporter_send_failed"
    accepted = "otelcol_receiver_accepted"
    refused  = "otelcol_receiver_refused"
    } : what => { for window in ["10m", "$__interval"] : window => join(" + ", [for signal in ["spans", "metric_points", "log_records"] :
      "(sum(increase(${prefix}_${signal}${local.sfx}{${local.col}}[${window}])) or vector(0))"
  ]) } }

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
      query        = "sum(count_over_time(${local.up}{${c.selector}}[10m]))"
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
      query        = "100 * (${local.collected.failed["10m"]}) / clamp_min((${local.collected.sent["10m"]}) + (${local.collected.failed["10m"]}), 1)"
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
      query        = local.collected.refused["10m"]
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

  panels = merge(
    { for k in var.publish ? ["alerts"] : [] : k => { type = "alertlist", title = "Platform alerts", description = "Alerts about the monitoring itself and what every service shares." } },
    {
      canary = {
        type        = "timeseries"
        title       = "Can we see?"
        description = "The canary: metrics arriving from Google. When this stops, no alert can fire."
        queries     = [{ expr = var.canary_query, legend = "Log entries in 30 minutes" }]
      }
      log_volume = {
        type        = "timeseries"
        title       = "Log volume per hour, by source"
        description = "What Cloud Logging bills for, by the kind of resource that wrote it. Averaged over two hours, because Google reports it in hourly batches."
        unit        = "bytes"
        queries     = [{ expr = "topk(8, sum by (resource_type) (increase(logging_googleapis_com:billing_bytes_ingested[2h]) / 2))", legend = "{{resource_type}}" }]
      }
      run_requests = {
        type        = "timeseries"
        title       = "Requests by service"
        description = "The ten busiest Cloud Run services."
        unit        = "reqps"
        queries     = [{ expr = "topk(10, sum by (service_name) (rate(run_googleapis_com:request_count{${local.run_scope}}[$__interval])))", legend = "{{service_name}}" }]
      }
      run_errors = {
        type        = "timeseries"
        title       = "Failed requests by service"
        description = "Failed share of each service's requests."
        unit        = "percent"
        queries     = [{ expr = "topk(10, 100 * sum by (service_name) (increase(run_googleapis_com:request_count{${local.run_scope},response_code_class=\"5xx\"}[$__interval])) / sum by (service_name) (increase(run_googleapis_com:request_count{${local.run_scope}}[$__interval])))", legend = "{{service_name}}" }]
      }
      run_latency = {
        type        = "timeseries"
        title       = "95th percentile by service"
        description = "The ten slowest Cloud Run services."
        unit        = "ms"
        queries     = [{ expr = "topk(10, histogram_quantile(0.95, sum by (le, service_name) (increase(run_googleapis_com:request_latencies_bucket{${local.run_scope}}[$__interval]))))", legend = "{{service_name}}" }]
      }
      run_instances = {
        type        = "timeseries"
        title       = "Instances by service"
        description = "Active and idle. Idle instances of a service with a minimum are what it costs at rest."
        queries     = [{ expr = "topk(10, sum by (service_name) (max_over_time(run_googleapis_com:container_instance_count{${local.run_scope}}[$__interval])))", legend = "{{service_name}}" }]
      }
      run_cpu = {
        type        = "timeseries"
        title       = "CPU by service"
        description = "99th percentile of the used share."
        unit        = "percent"
        queries     = [{ expr = "topk(10, 100 * histogram_quantile(0.99, sum by (le, service_name) (increase(run_googleapis_com:container_cpu_utilizations_bucket{${local.run_scope}}[$__interval]))))", legend = "{{service_name}}" }]
      }
      run_memory = {
        type        = "timeseries"
        title       = "Memory by service"
        description = "99th percentile of the used share."
        unit        = "percent"
        queries     = [{ expr = "topk(10, 100 * histogram_quantile(0.99, sum by (le, service_name) (increase(run_googleapis_com:container_memory_utilizations_bucket{${local.run_scope}}[$__interval]))))", legend = "{{service_name}}" }]
      }
      db_cpu = {
        type        = "timeseries"
        title       = "Database CPU"
        description = "Used share, by Cloud SQL instance."
        unit        = "percent"
        queries     = [{ expr = "100 * max by (database_id) (cloudsql_googleapis_com:database_cpu_utilization{${local.in_projects}})", legend = "{{database_id}}" }]
      }
      db_disk = {
        type        = "timeseries"
        title       = "Database disk"
        description = "Used share, by Cloud SQL instance."
        unit        = "percent"
        queries     = [{ expr = "100 * max by (database_id) (cloudsql_googleapis_com:database_disk_utilization{${local.in_projects}})", legend = "{{database_id}}" }]
      }
    },
    { for k in length(var.log_sinks) > 0 ? ["sinks"] : [] : k => {
      type        = "timeseries"
      title       = "Log delivery"
      description = "Entries sent by each sink, and entries it could not deliver."
      queries = flatten([for name, sink in var.log_sinks : [
        { expr = "sum(increase(logging_googleapis_com:exports_log_entry_count{name=\"${sink}\"}[$__interval]))", legend = "${name} sent" },
        { expr = "sum(increase(logging_googleapis_com:exports_error_count{name=\"${sink}\"}[$__interval]))", legend = "${name} failed" },
      ]])
    } },
    { for k in length(var.nat_gateways) > 0 ? ["nat_drops"] : [] : k => {
      type        = "bars"
      title       = "NAT: dropped packets"
      description = "By reason. OUT_OF_RESOURCES means the gateway has no port left."
      queries     = [{ expr = "sum by (gateway_name, reason) (increase(router_googleapis_com:nat_dropped_sent_packets_count{gateway_name=~\"${join("|", values(var.nat_gateways))}\"}[$__interval]))", legend = "{{gateway_name}} {{reason}}" }]
    } },
    { for k in length(var.nat_gateways) > 0 ? ["nat_connections"] : [] : k => {
      type        = "timeseries"
      title       = "NAT: open connections"
      description = "By gateway."
      queries     = [{ expr = "sum by (gateway_name) (router_googleapis_com:nat_open_connections{gateway_name=~\"${join("|", values(var.nat_gateways))}\"})", legend = "{{gateway_name}}" }]
    } },
    { for k in length(var.nat_gateways) > 0 ? ["nat_bytes"] : [] : k => {
      type        = "timeseries"
      title       = "NAT: data sent"
      description = "Google bills for every byte through the gateway."
      unit        = "Bps"
      queries     = [{ expr = "sum by (gateway_name) (rate(router_googleapis_com:nat_sent_bytes_count{gateway_name=~\"${join("|", values(var.nat_gateways))}\"}[$__interval]))", legend = "{{gateway_name}}" }]
    } },
    { for c in var.collector[*] : "collector_flow" => {
      type        = "timeseries"
      title       = "Collector: received"
      description = "Spans, metric points and log records accepted, and turned away."
      queries     = [{ expr = local.collected.accepted["$__interval"], legend = "Accepted" }, { expr = local.collected.refused["$__interval"], legend = "Refused (failed)" }]
    } },
    { for c in var.collector[*] : "collector_send" => {
      type        = "timeseries"
      title       = "Collector: sent"
      description = "Spans, metric points and log records passed on, and lost."
      queries     = [{ expr = local.collected.sent["$__interval"], legend = "Sent" }, { expr = local.collected.failed["$__interval"], legend = "Failed" }]
    } },
    { for c in var.collector[*] : "collector_queue" => {
      type        = "timeseries"
      title       = "Collector: queue"
      description = "How full its fullest sending queue is."
      unit        = "percent"
      queries     = [{ expr = "100 * max(max_over_time(otelcol_exporter_queue_size{${c.selector}}[$__interval]) / max_over_time(otelcol_exporter_queue_capacity{${c.selector}}[$__interval]))", legend = "Queue" }]
      crit        = c.queue_pct
    } },
  )

  sections = [
    { title = "Monitoring itself", blocks = ["alerts", "canary"] },
    { title = "Cloud Run", blocks = ["run_requests", "run_errors", "run_latency", "run_instances", "run_cpu", "run_memory"] },
    { title = "Databases", blocks = ["db_cpu", "db_disk"] },
    { title = "Telemetry collector", blocks = ["collector_flow", "collector_send", "collector_queue"] },
    { title = "Logs", blocks = ["log_volume", "sinks"] },
    { title = "Network", blocks = ["nat_drops", "nat_connections", "nat_bytes"] },
  ]
}

module "board" {
  source = "../../_internal/grafana-board"

  enabled                  = var.enabled && var.publish
  title                    = module.context.name
  folder                   = null
  datasource               = { uid = try(grafana_data_source.metrics[0].uid, var.metrics_datasource_uid), type = "stackdriver", project_id = var.metrics_project_id }
  labels                   = local.labels
  runbook_url              = var.runbook_url
  priorities               = module.core.priorities
  evaluation_delay_seconds = var.evaluation_delay_seconds
  sections                 = local.sections
  panels                   = local.panels
  # Ids follow this order. Append here; never reorder.
  panel_order = [
    "alerts", "canary", "run_requests", "run_errors", "run_latency", "run_instances", "run_cpu", "run_memory", "db_cpu",
    "db_disk", "collector_flow", "collector_send", "collector_queue", "log_volume", "sinks", "nat_drops", "nat_connections", "nat_bytes",
  ]
  rules = local.rules
}
