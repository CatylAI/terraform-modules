# What the dashboard of a platform shows, whatever draws it: is the monitoring itself working, and what
# every service shares.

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

  panels = merge(
    { for k in var.alert_list ? ["alerts"] : [] : k => { type = "alertlist", title = "Platform alerts", description = "Alerts about the monitoring itself and what every service shares." } },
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
