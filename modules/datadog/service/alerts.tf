# Four kinds of alert, by what Datadog needs to evaluate them:
#   single     one metric monitor
#   composite  several quiet monitors that must all hold; only the composite notifies
#   burn       Datadog's own SLO burn-rate monitor
#   uptime     a synthetic test
# Every map holds the same words as grafana/service, so a responder reads the same alert in either.

locals {
  single = merge(
    { for k in var.thresholds.expect_traffic ? ["no-traffic"] : [] : k => {
      title     = "No requests are arriving"
      summary   = "Not one request was counted for 30 minutes on a service that always has some."
      action    = "Call the service yourself. If it answers, look at what is in front of it: DNS, the load balancer, or the client that stopped calling."
      query     = "sum(last_30m):${local.all}.as_count()"
      op        = "lt"
      threshold = 1
      priority  = 2
      heartbeat = true
      delay     = local.request_delay
    } },
    { for r in var.cloud_run[*] : "memory" => {
      title     = "Instances are close to their memory limit"
      summary   = "The fullest instances used more than ${r.memory_pct}% of their memory for 10 minutes. Cloud Run kills an instance that reaches the limit, and its requests with it."
      action    = "Raise the memory limit, then look for a leak: memory that climbs with every request and never falls."
      query     = "min(last_10m):100 * max:gcp.run.container.memory.utilizations.p99{${local.run_filter}}"
      op        = "gt"
      threshold = r.memory_pct
      priority  = 2
      heartbeat = false
      delay     = var.evaluation_delay_seconds
    } },
    { for r in var.cloud_run[*] : "instances" => {
      title     = "Nothing is running"
      summary   = "No instance of ${r.service} has run for 10 minutes, although at least one should."
      action    = "Read the latest revision's status and startup logs. If it is new, route traffic back to the one before."
      query     = "max(last_10m):sum:gcp.run.container.instance_count{${local.run_filter}}"
      op        = "lt"
      threshold = 1
      priority  = 1
      heartbeat = true
      delay     = var.evaluation_delay_seconds
    } if r.expect_instances },
    { for k, d in var.databases : "database-${k}-down" => {
      title     = "Database ${k} is down"
      summary   = "Cloud SQL reports ${d.id} as not running."
      action    = "Open the instance in the console. During a failover or maintenance it returns within minutes; otherwise restart it."
      query     = "max(last_5m):min:gcp.cloudsql.database.up{database_id:${d.id}}"
      op        = "lt"
      threshold = 1
      priority  = 1
      heartbeat = true
      delay     = var.evaluation_delay_seconds
    } if d.alerts },
    { for k, d in var.databases : "database-${k}-disk" => {
      title     = "Database ${k} is running out of disk"
      summary   = "More than ${d.disk_pct}% of the disk of ${d.id} is used. A full disk stops every write."
      action    = "Raise the disk size, or turn on automatic increase, then find what is growing."
      query     = "min(last_15m):100 * max:gcp.cloudsql.database.disk.utilization{database_id:${d.id}}"
      op        = "gt"
      threshold = d.disk_pct
      priority  = 2
      heartbeat = false
      delay     = var.evaluation_delay_seconds
    } if d.alerts },
    { for k, s in var.subscriptions : "queue-${k}-age" => {
      title     = "Queue ${k} is not keeping up"
      summary   = "The oldest message has waited more than ${s.max_age_seconds} seconds."
      action    = "Read the consumer's error logs. If it is healthy, it is too slow: raise its instances or concurrency."
      query     = "min(last_5m):max:gcp.pubsub.subscription.oldest_unacked_message_age{${local.queue_filters[k]}}"
      op        = "gt"
      threshold = s.max_age_seconds
      priority  = 2
      heartbeat = false
      delay     = var.evaluation_delay_seconds
    } },
    { for k, s in var.subscriptions : "queue-${k}-dead" => {
      title     = "Queue ${k} gave up on a message"
      summary   = "A message ran out of delivery attempts and went to the dead-letter topic. Its work has not been done."
      action    = "Read the message and the consumer's error for it, fix the cause, then publish the message again."
      query     = "sum(last_15m):sum:gcp.pubsub.subscription.dead_letter_message_count{${local.queue_filters[k]}}.as_count()"
      op        = "gt"
      threshold = 0
      priority  = 2
      heartbeat = false
      delay     = var.evaluation_delay_seconds
    } },
    { for k, j in var.jobs : "job-${k}-failed" => {
      title     = "Job ${k} failed"
      summary   = "An execution of ${j.job} failed in the last 15 minutes."
      action    = "Read the failed execution's logs, then run the job again."
      query     = "sum(last_15m):sum:gcp.run.job.completed_execution_count{${local.job_filters[k]},result:failed}.as_count()"
      op        = "gt"
      threshold = 0
      priority  = 2
      heartbeat = false
      delay     = var.evaluation_delay_seconds
    } },
    { for k, j in var.jobs : "job-${k}-missing" => {
      title     = "Job ${k} has stopped running"
      summary   = "${j.job} should succeed every ${j.every_minutes == null ? 0 : j.every_minutes} minutes and has not for twice that long."
      action    = "Check that its schedule is on and allowed to start it, then run the job by hand."
      query     = "sum(last_${j.every_minutes == null ? 1 : j.every_minutes * 2}m):sum:gcp.run.job.completed_execution_count{${local.job_filters[k]},result:succeeded}.as_count()"
      op        = "lt"
      threshold = 1
      priority  = 2
      heartbeat = true
      delay     = var.evaluation_delay_seconds
    } if j.every_minutes != null },
    { for k, a in var.alerts : "custom-${k}" => {
      title     = a.title
      summary   = a.summary
      action    = a.action
      query     = trimspace(a.query)
      op        = a.op
      threshold = a.threshold
      priority  = a.priority
      heartbeat = a.no_data == "alert"
      delay     = a.delay_seconds
    } },
  )

  # A share and the count it stands on. Two monitors, because one query can compare only one number.
  request_alerts = merge({
    error-ratio = {
      title    = "Requests are failing"
      summary  = "More than ${var.thresholds.error_pct}% of requests failed over the last 5 minutes."
      action   = "Compare the release panels: if a new version is failing and the old one was not, roll back. If not, read the error logs, then the dependencies."
      priority = 2
      delay    = local.request_delay
      parts = {
        share = { query = "sum(last_5m):100 * ${local.failed}.as_count() / ${local.all}.as_count()", op = "gt", threshold = var.thresholds.error_pct }
        count = { query = "sum(last_5m):${local.failed}.as_count()", op = "gte", threshold = var.thresholds.error_min_failures }
      }
    }
    }, { for ms in var.thresholds.latency_p95_ms[*] : "latency-p95" => {
      title    = "Requests are slow"
      summary  = "The 95th percentile was above ${ms} ms over the last hour, on ${var.thresholds.latency_min_requests} requests or more."
      action   = "Check the slowest endpoints and the dependencies' latency, then the instances' CPU and memory."
      priority = 3
      delay    = local.request_delay
      parts = {
        p95   = { query = local.latency.monitor, op = "gt", threshold = ms * local.latency.per_ms }
        count = { query = "sum(last_1h):${local.all}.as_count()", op = "gte", threshold = var.thresholds.latency_min_requests }
      }
  } })

  # Datadog's burn-rate monitor cannot wait for late metrics, cannot look back more than 48 hours and
  # has no failure floor. So it serves traces under the standard tiers, and metric monitors the rest.
  native_burn = local.is_apm && !try(var.slo.low_traffic, false) && try(var.slo.min_failures, 1) == 1
  tiers       = var.slo == null ? {} : module.core.tiers

  burn_words = { for k, t in local.tiers : "slo-${k}" => {
    title    = t.priority == 1 ? "Error budget is burning fast" : "Error budget is burning"
    summary  = "Failures are using the ${local.window_days}-day error budget at ${t.burn_rate} times the sustainable rate or more, over both ${t.long_minutes / 60} hours and ${t.short_minutes < 60 ? "${t.short_minutes} minutes" : "${t.short_minutes / 60} hours"}. By now ${t.budget_pct}% of it is gone."
    action   = t.priority == 1 ? "Stop the failures first: roll back a recent release or shed the failing dependency. Find the cause after." : "Find what is failing in the error panels and fix it this week, before it uses up the budget."
    priority = t.priority
  } }

  burn = { for k, t in local.tiers : "slo-${k}" => {
    burn_rate = t.burn_rate
    long      = "${t.long_minutes / 60}h"
    short     = "${t.short_minutes}m"
  } if local.native_burn }

  composite = merge(local.request_alerts, { for k, t in local.tiers : "slo-${k}" => merge(local.burn_words["slo-${k}"], {
    delay = local.request_delay
    parts = {
      long  = { query = "sum(last_${t.long_minutes}m):100 * ${local.failed}.as_count() / ${local.all}.as_count()", op = "gt", threshold = t.threshold_pct }
      short = { query = "sum(last_${t.short_minutes}m):100 * ${local.failed}.as_count() / ${local.all}.as_count()", op = "gt", threshold = t.threshold_pct }
      count = { query = "sum(last_${t.long_minutes}m):${local.failed}.as_count()", op = "gte", threshold = t.min_failures }
    }
  }) if !local.native_burn })

  parts = merge([for k, c in local.composite : { for name, p in c.parts : "${k}/${name}" => merge(p, {
    alert = k
    title = "${c.title} (part: ${name})"
    delay = c.delay
  }) }]...)

  uptime = { for k, u in var.uptime_checks : "uptime-${k}" => merge(u, {
    title    = "Unreachable from outside (${k})"
    summary  = "The uptime check failed from two or more regions."
    action   = "Open the address yourself. If it fails, check the last release, then DNS and the certificate."
    priority = 1
  }) }

  # --- what every alert says and whom it tells ---------------------------------------------------
  words = merge(
    { for k, r in local.single : k => { title = r.title, summary = r.summary, action = r.action, priority = r.priority, heartbeat = r.heartbeat } },
    { for k, r in local.composite : k => { title = r.title, summary = r.summary, action = r.action, priority = r.priority, heartbeat = false } },
    { for k, r in local.burn : k => merge(local.burn_words[k], { heartbeat = false }) },
    { for k, r in local.uptime : k => { title = r.title, summary = r.summary, action = r.action, priority = r.priority, heartbeat = false } },
  )

  routes = { for k, w in local.words : k => module.core.priorities[tostring(w.priority)] }

  # The page handle sits inside the alert block, so a recovery never wakes anyone. A heartbeat pages
  # on silence too: that is the fault it watches for.
  messages = { for k, w in local.words : k => join("\n", concat(
    ["{{#is_alert}}", "**${w.summary}**", "", w.action],
    [for h in var.handles.page[*] : h if local.routes[k].pages],
    ["{{/is_alert}}"],
    w.heartbeat ? concat(
      ["{{#is_no_data}}", "**No data at all.** ${w.summary}", "", w.action],
      [for h in var.handles.page[*] : h if local.routes[k].pages],
      ["{{/is_no_data}}"],
    ) : [],
    ["{{#is_recovery}}", "Recovered.", "{{/is_recovery}}", "[Runbook](${var.runbook_url})"],
    [for h in var.handles.notify[*] : h if local.routes[k].notifies],
  )) }

  alert_tags = { for k, w in local.words : k => concat(local.tags, [
    "alert:${k}",
    "severity:${local.routes[k].severity}",
    "page:${local.routes[k].pages}",
    "notify:${local.routes[k].notifies}",
  ]) }

  # An alert that should reach someone and has no handle looks like coverage and is none.
  reachable       = { for k, r in local.routes : k => (!r.pages || var.handles.page != null) && (!r.notifies || var.handles.notify != null) }
  reachable_error = "This alert should page or post, and handles.page or handles.notify is not set. Set the handle, or cap routing.reach."

  # Minutes until an open alert notifies again; only 1 and 2 do. A recovered one is never repeated.
  repeat = { "1" = 60, "2" = 1440, "3" = null, "4" = null }
  symbol = { gt = ">", gte = ">=", lt = "<" }
}

resource "datadog_monitor" "single" {
  for_each = var.enabled ? local.single : {}

  name     = "${local.title}: ${each.value.title}"
  type     = "query alert"
  query    = "${each.value.query} ${local.symbol[each.value.op]} ${each.value.threshold}"
  message  = local.messages[each.key]
  priority = tostring(each.value.priority)
  tags     = local.alert_tags[each.key]

  monitor_thresholds {
    critical = tostring(each.value.threshold)
  }

  # Silence is the fault for a heartbeat, and health for everything else: a counter of failures has no
  # points until something fails. The default would hold the last state, so one failure would stay open.
  on_missing_data     = each.value.heartbeat ? "show_and_notify_no_data" : "resolve"
  require_full_window = false
  evaluation_delay    = each.value.delay
  renotify_interval   = local.repeat[tostring(each.value.priority)]
  renotify_statuses   = local.repeat[tostring(each.value.priority)] == null ? null : each.value.heartbeat ? ["alert", "no data"] : ["alert"]

  lifecycle {
    precondition {
      condition     = local.reachable[each.key]
      error_message = local.reachable_error
    }
  }
}

resource "datadog_monitor" "part" {
  for_each = var.enabled ? local.parts : {}

  name     = "${local.title}: ${each.value.title}"
  type     = "query alert"
  query    = "${each.value.query} ${local.symbol[each.value.op]} ${each.value.threshold}"
  message  = "One condition of the alert ${each.value.alert}. It notifies nobody by itself."
  priority = "5"
  tags     = concat(local.tags, ["part_of:${each.value.alert}"])

  monitor_thresholds {
    critical = tostring(each.value.threshold)
  }

  # Resolve, never no-data: a composite with a part in no-data keeps its last state.
  on_missing_data     = "resolve"
  require_full_window = false
  evaluation_delay    = each.value.delay
}

resource "datadog_monitor" "composite" {
  for_each = var.enabled ? local.composite : {}

  name     = "${local.title}: ${each.value.title}"
  type     = "composite"
  query    = join(" && ", [for name in sort(keys(each.value.parts)) : datadog_monitor.part["${each.key}/${name}"].id])
  message  = local.messages[each.key]
  priority = tostring(each.value.priority)
  tags     = local.alert_tags[each.key]

  notify_no_data    = false
  renotify_interval = local.repeat[tostring(each.value.priority)]
  renotify_statuses = ["alert"]

  lifecycle {
    precondition {
      condition     = local.reachable[each.key]
      error_message = local.reachable_error
    }
  }
}

resource "datadog_monitor" "burn" {
  for_each = var.enabled ? local.burn : {}

  name     = "${local.title}: ${local.words[each.key].title}"
  type     = "slo alert"
  query    = "burn_rate(\"${datadog_service_level_objective.this[0].id}\").over(\"${local.window_days}d\").long_window(\"${each.value.long}\").short_window(\"${each.value.short}\") > ${each.value.burn_rate}"
  message  = local.messages[each.key]
  priority = tostring(local.words[each.key].priority)
  tags     = local.alert_tags[each.key]

  monitor_thresholds {
    critical = tostring(each.value.burn_rate)
  }

  renotify_interval = local.repeat[tostring(local.words[each.key].priority)]
  renotify_statuses = ["alert"]

  lifecycle {
    precondition {
      condition     = local.reachable[each.key]
      error_message = local.reachable_error
    }
  }
}

resource "datadog_synthetics_test" "uptime" {
  for_each = var.enabled ? local.uptime : {}

  name      = "${local.title}: ${each.value.title}"
  type      = "api"
  subtype   = "http"
  status    = "live"
  message   = local.messages[each.key]
  tags      = local.alert_tags[each.key]
  locations = each.value.locations

  request_definition {
    method  = "GET"
    url     = each.value.url
    timeout = 10
  }

  assertion {
    type     = "statusCode"
    operator = "matches"
    target   = "2\\d\\d"
  }

  dynamic "assertion" {
    for_each = each.value.content[*]
    content {
      type     = "body"
      operator = "contains"
      target   = assertion.value
    }
  }

  options_list {
    tick_every = each.value.period_seconds
    # One failing location is usually the network in between; two is the endpoint.
    min_location_failed = 2
    monitor_name        = "${local.title}: ${each.value.title}"
    monitor_priority    = each.value.priority

    retry {
      count    = 1
      interval = 1000
    }

    monitor_options {
      renotify_interval = local.repeat[tostring(each.value.priority)]
    }
  }

  lifecycle {
    precondition {
      condition     = local.reachable[each.key]
      error_message = local.reachable_error
    }
  }
}
