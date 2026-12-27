# The same groups and panels as grafana/platform, showing only what is being watched.

locals {
  google = local.canary != null

  # Per service or instance, the ten highest.
  google_panels = {
    run_requests  = { title = "Requests by service", query = "sum:gcp.run.request_count{*} by {service_name}.as_rate()", scale = "" }
    run_latency   = { title = "95th percentile by service", query = "max:gcp.run.request_latencies.p95{*} by {service_name}", scale = "" }
    run_instances = { title = "Instances by service", query = "sum:gcp.run.container.instance_count{*} by {service_name}", scale = "" }
    run_cpu       = { title = "CPU by service", query = "max:gcp.run.container.cpu.utilizations.p99{*} by {service_name}", scale = "100 * " }
    run_memory    = { title = "Memory by service", query = "max:gcp.run.container.memory.utilizations.p99{*} by {service_name}", scale = "100 * " }
    db_cpu        = { title = "Database CPU", query = "max:gcp.cloudsql.database.cpu.utilization{*} by {database_id}", scale = "100 * " }
    db_disk       = { title = "Database disk", query = "max:gcp.cloudsql.database.disk.utilization{*} by {database_id}", scale = "100 * " }
  }

  nat_filter = join(" OR ", [for g in values(var.nat_gateways) : "gateway_name:${g}"])

  # A panel: title, queries by name, formulas over them, and limit, a red line.
  panels = merge(
    { for q in local.canary[*] : "canary" => {
      title    = "Can we see?"
      queries  = { canary = q }
      formulas = [{ formula = "canary", alias = "Metrics arriving from Google" }]
    } },
    { for k, p in local.google_panels : k => {
      title    = p.title
      queries  = { value = p.query }
      formulas = [{ formula = "top(${p.scale}value, 10, 'mean', 'desc')", alias = "" }]
    } if local.google },
    { for k in local.google ? ["run_errors"] : [] : k => {
      title = "Failed requests by service"
      queries = {
        all    = "sum:gcp.run.request_count{*} by {service_name}.as_count()"
        failed = "sum:gcp.run.request_count{response_code_class:5xx} by {service_name}.as_count()"
      }
      formulas = [{ formula = "top(100 * failed / all, 10, 'mean', 'desc')", alias = "" }]
    } },
    { for c in var.collector[*] : "collector_flow" => {
      title = "Collector: received"
      queries = merge([for s, word in local.signals : {
        "accepted_${word}" = "sum:otelcol_receiver_accepted_${s}{${c.filter}}.as_count()"
        "refused_${word}"  = "sum:otelcol_receiver_refused_${s}{${c.filter}}.as_count()"
      }]...)
      formulas = flatten([for s, word in local.signals : [
        { formula = "accepted_${word}", alias = "${word} accepted" },
        { formula = "refused_${word}", alias = "${word} refused" },
      ]])
    } },
    { for c in var.collector[*] : "collector_send" => {
      title = "Collector: sent"
      queries = merge([for s, word in local.signals : {
        "sent_${word}"   = "sum:otelcol_exporter_sent_${s}{${c.filter}}.as_count()"
        "failed_${word}" = "sum:otelcol_exporter_send_failed_${s}{${c.filter}}.as_count()"
      }]...)
      formulas = flatten([for s, word in local.signals : [
        { formula = "sent_${word}", alias = "${word} sent" },
        { formula = "failed_${word}", alias = "${word} failed" },
      ]])
    } },
    { for c in var.collector[*] : "collector_queue" => {
      title = "Collector: queue"
      queries = {
        size     = "max:otelcol_exporter_queue_size{${c.filter}} by {exporter}"
        capacity = "max:otelcol_exporter_queue_capacity{${c.filter}} by {exporter}"
      }
      formulas = [{ formula = "100 * size / capacity", alias = "" }]
      limit    = c.queue_pct
    } },
    { for k in length(var.log_indexes) > 0 ? ["log_volume"] : [] : k => {
      title    = "Log events by index"
      queries  = { events = "sum:datadog.estimated_usage.logs.ingested_events{*} by {datadog_index,datadog_is_excluded}.as_count()" }
      formulas = [{ formula = "events", alias = "" }]
    } },
    { for k in length(var.log_sinks) > 0 ? ["sinks"] : [] : k => {
      title = "Log delivery"
      queries = merge([for i, name in keys(var.log_sinks) : {
        "sent${i}"   = "sum:gcp.logging.exports.log_entry_count{name:${lower(var.log_sinks[name])}}.as_count()"
        "failed${i}" = "sum:gcp.logging.exports.error_count{name:${lower(var.log_sinks[name])}}.as_count()"
      }]...)
      formulas = flatten([for i, name in keys(var.log_sinks) : [
        { formula = "sent${i}", alias = "${name} sent" },
        { formula = "failed${i}", alias = "${name} failed" },
      ]])
    } },
    { for k, p in {
      nat_drops       = { title = "NAT: dropped packets", query = "sum:gcp.router.nat.dropped_sent_packets_count{${local.nat_filter}} by {gateway_name,reason}.as_count()" }
      nat_connections = { title = "NAT: open connections", query = "sum:gcp.router.nat.open_connections{${local.nat_filter}} by {gateway_name}" }
      nat_bytes       = { title = "NAT: data sent", query = "sum:gcp.router.nat.sent_bytes_count{${local.nat_filter}} by {gateway_name}.as_rate()" }
      } : k => {
      title    = p.title
      queries  = { value = p.query }
      formulas = [{ formula = "value", alias = "" }]
    } if length(var.nat_gateways) > 0 },
  )

  sections = [
    { title = "Monitoring itself", blocks = ["canary"] },
    { title = "Cloud Run", blocks = ["run_requests", "run_errors", "run_latency", "run_instances", "run_cpu", "run_memory"] },
    { title = "Databases", blocks = ["db_cpu", "db_disk"] },
    { title = "Telemetry collector", blocks = ["collector_flow", "collector_send", "collector_queue"] },
    { title = "Logs", blocks = ["log_volume", "sinks"] },
    { title = "Network", blocks = ["nat_drops", "nat_connections", "nat_bytes"] },
  ]

  widgets = { for k, p in local.panels : k => { definition = merge(
    {
      type        = "timeseries"
      title       = p.title
      show_legend = true
      yaxis       = { include_zero = true }
      requests = [{
        response_format = "timeseries"
        display_type    = "line"
        queries         = [for name, q in p.queries : { data_source = "metrics", name = name, query = q }]
        formulas        = [for f in p.formulas : merge({ formula = f.formula }, { for k, v in { alias = f.alias } : k => v if v != "" })]
      }]
    },
    { for k, v in { markers = [{ display_type = "error dashed", value = "y = ${try(p.limit, 0)}" }] } : k => v if try(p.limit, null) != null },
  ) } }

  alert_widget = { definition = {
    type             = "manage_status"
    title            = "Platform alerts"
    summary_type     = "monitors"
    display_format   = "countsAndList"
    color_preference = "text"
    hide_zero_counts = true
    show_priority    = true
    sort             = "status,asc"
    query            = "tag:\"monitor_set:${local.title}\""
  } }

  groups = [for s in local.sections : {
    title   = s.title
    widgets = concat(s.title == "Monitoring itself" ? [local.alert_widget] : [], [for b in s.blocks : local.widgets[b] if contains(keys(local.widgets), b)])
  }]
}

resource "datadog_dashboard_json" "this" {
  count = length(local.alerts) > 0 ? 1 : 0

  dashboard = jsonencode({
    title       = local.title
    description = "Managed by Terraform. An edit made here is overwritten by the next apply. [Runbook](${var.runbook_url})"
    layout_type = "ordered"
    reflow_type = "auto"
    # Datadog accepts only team tags on a dashboard.
    tags = [for t in [try(var.context.labels["team"], null)] : "team:${t}" if t != null]
    widgets = [for g in local.groups : { definition = {
      type        = "group"
      layout_type = "ordered"
      title       = g.title
      widgets     = g.widgets
    } } if length(g.widgets) > 0]
  })
}
