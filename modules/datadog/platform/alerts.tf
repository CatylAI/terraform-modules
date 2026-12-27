locals {
  canary = var.canary_query != null ? var.canary_query : var.google_integration != null ? "sum:gcp.logging.log_entry_count{*}.as_count()" : null

  # Datadog has the collector's three signals as separate metrics. Adding them up fails when one is
  # missing, so each has its own monitor, which also says what is being lost.
  signal_words = { spans = "traces", metric_points = "metrics", log_records = "logs" }
  signals      = var.collector == null ? {} : { for s in var.collector.signals : s => local.signal_words[s] }
  col          = try(var.collector.filter, "")

  rules = merge(
    { for q in local.canary[*] : "canary" => {
      title     = "Monitoring is blind"
      summary   = "Datadog gets no metrics from Google, so no alert on them can fire. A service may be down without anyone being told."
      action    = "Open the Google Cloud integration in Datadog and read its status. Check that its service account still has roles/monitoring.viewer and that Datadog may impersonate it, then Google Cloud's status page."
      query     = "sum(last_30m):${q}"
      op        = "lt"
      threshold = 1
      priority  = 1
      heartbeat = true
      delay     = var.evaluation_delay_seconds
    } },
    { for k in length(var.log_indexes) > 0 ? ["logs-silent"] : [] : k => {
      title     = "No logs are arriving"
      summary   = "Datadog received no log at all for 30 minutes."
      action    = "Check what forwards the logs: the export from Google, or the collector. Then check that its Datadog key is still valid."
      query     = "sum(last_30m):sum:datadog.estimated_usage.logs.ingested_events{*}.as_count()"
      op        = "lt"
      threshold = 1
      priority  = 2
      heartbeat = true
      delay     = 60
    } },
    { for i in var.log_indexes : "index-${i.name}-quota" => {
      title     = "Log index ${i.name} is close to its daily limit"
      summary   = "It took more than ${i.warning_pct}% of its ${i.daily_limit} events in 24 hours. At the limit, new logs can no longer be searched until the limit resets."
      action    = "Find the service that logs more than usual and quiet it. Raise the limit only if the volume is meant to stay."
      query     = "sum(last_1d):sum:datadog.estimated_usage.logs.ingested_events{datadog_index:${i.name},datadog_is_excluded:false}.as_count()"
      op        = "gt"
      threshold = floor(i.daily_limit * i.warning_pct / 100)
      priority  = 2
      heartbeat = false
      delay     = 60
    } },
    { for k, sink in var.log_sinks : "sink-${k}" => {
      title     = "Logs are not being delivered (${k})"
      summary   = "The log sink ${sink} could not deliver entries in the last 15 minutes. They are not sent again."
      action    = "Check that the destination exists and that the sink's writer identity may write to it."
      query     = "sum(last_15m):sum:gcp.logging.exports.error_count{name:${lower(sink)}}.as_count()"
      op        = "gt"
      threshold = 0
      priority  = 2
      heartbeat = false
      delay     = var.evaluation_delay_seconds
    } },
    { for k, gateway in var.nat_gateways : "nat-${k}" => {
      title     = "Outgoing connections are being dropped (${k})"
      summary   = "Cloud NAT gateway ${gateway} ran out of ports in the last 10 minutes, so some new outgoing connections fail."
      action    = "Add an address to the gateway or raise its ports per instance, then find the service that opens so many connections."
      query     = "sum(last_10m):sum:gcp.router.nat.dropped_sent_packets_count{gateway_name:${gateway},reason:out_of_resources}.as_count()"
      op        = "gt"
      threshold = 0
      priority  = 2
      heartbeat = false
      delay     = var.evaluation_delay_seconds
    } },
    { for c in var.collector[*] : "collector-down" => {
      title     = "Telemetry collector is down"
      summary   = "The collector has reported nothing for 10 minutes. Traces and application metrics are being lost, and alerts on them cannot fire."
      action    = "Check that the collector runs and read its log. If it runs, check that its own metrics are still exported."
      query     = "max(last_10m):max:otelcol_process_uptime{${c.filter}}"
      op        = "lt"
      threshold = 1
      priority  = 1
      heartbeat = true
      delay     = 60
    } },
    # Measured against what arrived, not what was sent: when every send fails, nothing was sent, and a
    # missing denominator would silence the alert at the worst moment.
    { for s, word in local.signals : "collector-failing-${word}" => {
      title     = "Telemetry is being lost (${word})"
      summary   = "The collector failed to send more than ${var.collector.failed_pct}% of the ${word} it received over the last 10 minutes."
      action    = "Read the collector's log for the exporter that fails. The usual causes are a missing role and a quota."
      query     = "sum(last_10m):100 * sum:otelcol_exporter_send_failed_${s}{${local.col}}.as_count() / sum:otelcol_receiver_accepted_${s}{${local.col}}.as_count()"
      op        = "gt"
      threshold = var.collector.failed_pct
      priority  = 2
      heartbeat = false
      delay     = 60
    } },
    { for s, word in local.signals : "collector-refusing-${word}" => {
      title     = "Telemetry collector is turning data away (${word})"
      summary   = "The collector refused ${word} in the last 10 minutes, usually because it is short of memory."
      action    = "Raise its memory or add an instance. If one service sends far more than before, fix that service."
      query     = "sum(last_10m):sum:otelcol_receiver_refused_${s}{${local.col}}.as_count()"
      op        = "gt"
      threshold = 0
      priority  = 2
      heartbeat = false
      delay     = 60
    } },
    { for c in var.collector[*] : "collector-queue" => {
      title     = "Telemetry collector is falling behind"
      summary   = "Its sending queue is more than ${c.queue_pct}% full. It drops data when the queue is full."
      action    = "Check how fast the backend accepts data, then give the collector more instances or a larger queue."
      query     = "avg(last_10m):100 * max:otelcol_exporter_queue_size{${c.filter}} by {exporter} / max:otelcol_exporter_queue_capacity{${c.filter}} by {exporter}"
      op        = "gt"
      threshold = c.queue_pct
      priority  = 2
      heartbeat = false
      delay     = 60
    } },
  )

  alerts = var.enabled ? local.rules : {}
  routes = { for k, r in local.rules : k => module.core.priorities[tostring(r.priority)] }

  # The page handle sits inside the alert block, so a recovery never wakes anyone. A heartbeat pages
  # on silence too: that is the fault it watches for.
  messages = { for k, r in local.rules : k => join("\n", concat(
    ["{{#is_alert}}", "**${r.summary}**", "", r.action],
    [for h in var.handles.page[*] : h if local.routes[k].pages],
    ["{{/is_alert}}"],
    r.heartbeat ? concat(
      ["{{#is_no_data}}", "**No data at all.** ${r.summary}", "", r.action],
      [for h in var.handles.page[*] : h if local.routes[k].pages],
      ["{{/is_no_data}}"],
    ) : [],
    ["{{#is_recovery}}", "Recovered.", "{{/is_recovery}}", "[Runbook](${var.runbook_url})"],
    [for h in var.handles.notify[*] : h if local.routes[k].notifies],
  )) }

  # Minutes until an open alert notifies again.
  repeat = { "1" = 60, "2" = 1440 }
}

resource "datadog_monitor" "this" {
  for_each = local.alerts

  name     = "${local.title}: ${each.value.title}"
  type     = "query alert"
  query    = "${each.value.query} ${each.value.op == "gt" ? ">" : "<"} ${each.value.threshold}"
  message  = local.messages[each.key]
  priority = tostring(each.value.priority)
  tags = concat(local.tags, [
    "alert:${each.key}",
    "severity:${local.routes[each.key].severity}",
    "page:${local.routes[each.key].pages}",
    "notify:${local.routes[each.key].notifies}",
  ])

  monitor_thresholds {
    critical = tostring(each.value.threshold)
  }

  # Silence is the fault for a heartbeat, and health for a counter of failures.
  on_missing_data     = each.value.heartbeat ? "show_and_notify_no_data" : "resolve"
  require_full_window = false
  evaluation_delay    = each.value.delay
  renotify_interval   = local.repeat[tostring(each.value.priority)]
  renotify_statuses   = each.value.heartbeat ? ["alert", "no data"] : ["alert"]

  lifecycle {
    precondition {
      condition     = (!local.routes[each.key].pages || var.handles.page != null) && (!local.routes[each.key].notifies || var.handles.notify != null)
      error_message = "This alert should page or post, and handles.page or handles.notify is not set. Set the handle, or cap routing.reach."
    }
  }
}
