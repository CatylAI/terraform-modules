locals {
  budget_pct = try(100 - var.slo.target_pct, null)
  tiers      = var.slo == null ? {} : module.core.tiers

  request_rules = merge(
    {
      error-ratio = {
        title       = "Requests are failing"
        summary     = "More than ${var.thresholds.error_pct}% of requests failed over the last 5 minutes."
        action      = "Compare the release panels: if a new version is failing and the old one was not, roll back. If not, read the error logs, then the dependencies."
        query       = "100 * (sum(increase(${local.failed}[5m])) or vector(0)) / sum(increase(${local.all}[5m])) * ((sum(increase(${local.failed}[5m])) or vector(0)) > bool ${var.thresholds.error_min_failures - 0.5})"
        op          = "gt"
        threshold   = var.thresholds.error_pct
        priority    = 2
        for_minutes = 0
        no_data     = "ok"
        slow        = false
        panel       = "error_ratio"
      }
    },
    { for ms in var.thresholds.latency_p95_ms[*] : "latency-p95" => {
      title       = "Requests are slow"
      summary     = "The 95th percentile was above ${ms} ms over the last hour, on ${var.thresholds.latency_min_requests} requests or more."
      action      = "Check the slowest endpoints and the dependencies' latency, then the instances' CPU and memory."
      query       = "${module.panels.queries.to_ms} * histogram_quantile(0.95, sum by (le) (increase(${local.latency}[1h]))) and on() sum(increase(${local.all}[1h])) >= ${var.thresholds.latency_min_requests}"
      op          = "gt"
      threshold   = ms
      priority    = 3
      for_minutes = 5
      no_data     = "ok"
      slow        = false
      panel       = "latency"
    } },
    { for k in var.thresholds.expect_traffic ? ["no-traffic"] : [] : k => {
      title       = "No requests are arriving"
      summary     = "Not one request was counted for 30 minutes on a service that always has some."
      action      = "Call the service yourself. If it answers, look at what is in front of it: DNS, the load balancer, or the client that stopped calling."
      query       = "sum(increase(${local.all}[30m]))"
      op          = "lt"
      threshold   = 1
      priority    = 2
      for_minutes = 0
      no_data     = "alert"
      slow        = false
      panel       = "requests"
    } },
  )

  # The value is the slower-moving of the two windows, as a multiple of the budgeted rate, so the
  # notification says how fast the budget burns. The last factor makes it 0 below the failure floor.
  # Half a failure less than the floor, because increase() estimates and one failure can read as 1.2.
  burn_rules = { for k, t in local.tiers : "slo-${k}" => {
    title       = t.priority == 1 ? "Error budget is burning fast" : "Error budget is burning"
    summary     = "Failures are using the ${var.slo.window_days}-day error budget at ${t.burn_rate} times the sustainable rate or more, over both ${t.long_minutes / 60} hours and ${t.short_minutes < 60 ? "${t.short_minutes} minutes" : "${t.short_minutes / 60} hours"}. By now ${t.budget_pct}% of it is gone."
    action      = t.priority == 1 ? "Stop the failures first: roll back a recent release or shed the failing dependency. Find the cause after." : "Find what is failing in the error panels and fix it this week, before it uses up the budget."
    query       = "clamp_max((sum(increase(${local.failed}[${t.long_minutes}m])) or vector(0)) / sum(increase(${local.all}[${t.long_minutes}m])), scalar((sum(increase(${local.failed}[${t.short_minutes}m])) or vector(0)) / sum(increase(${local.all}[${t.short_minutes}m])))) / ${format("%.6g", local.budget_pct / 100)} * ((sum(increase(${local.failed}[${t.long_minutes}m])) or vector(0)) > bool ${t.min_failures - 0.5})"
    op          = "gt"
    threshold   = t.burn_rate
    priority    = t.priority
    for_minutes = 0
    no_data     = "ok"
    slow        = t.long_minutes >= 360
    panel       = "slo"
  } }

  platform_rules = merge(
    { for r in var.cloud_run[*] : "memory" => {
      title       = "Instances are close to their memory limit"
      summary     = "The fullest instances used more than ${r.memory_pct}% of their memory for 10 minutes. Cloud Run kills an instance that reaches the limit, and its requests with it."
      action      = "Raise the memory limit, then look for a leak: memory that climbs with every request and never falls."
      query       = "100 * histogram_quantile(0.99, sum by (le) (increase(run_googleapis_com:container_memory_utilizations_bucket{${local.run_labels}}[10m])))"
      op          = "gt"
      threshold   = r.memory_pct
      priority    = 2
      for_minutes = 5
      no_data     = "ok"
      slow        = false
      panel       = "resources"
    } },
    { for r in var.cloud_run[*] : "instances" => {
      title       = "Nothing is running"
      summary     = "No instance of ${r.service} has run for 10 minutes, although at least one should."
      action      = "Read the latest revision's status and startup logs. If it is new, route traffic back to the one before."
      query       = "sum(max_over_time(run_googleapis_com:container_instance_count{${local.run_labels}}[10m]))"
      op          = "lt"
      threshold   = 1
      priority    = 1
      for_minutes = 0
      no_data     = "alert"
      slow        = false
      panel       = "instances"
    } if r.expect_instances },
    { for k, u in var.uptime_checks : "uptime-${k}" => {
      title       = "Unreachable from outside (${k})"
      summary     = "The uptime check failed from two or more regions for ${max(10, 2 * u.period_seconds / 60)} minutes."
      action      = "Open the address yourself. If it fails, check the last release, then DNS and the certificate."
      query       = "sum(1 - max_over_time(monitoring_googleapis_com:uptime_check_check_passed{monitored_resource=\"uptime_url\",check_id=\"${u.check_id}\"${u.project_id == null ? "" : ",project_id=\"${u.project_id}\""}}[${max(10, 2 * u.period_seconds / 60)}m]))"
      op          = "gt"
      threshold   = 1
      priority    = 1
      for_minutes = 0
      no_data     = "alert"
      slow        = false
      panel       = "alerts"
    } },
    { for k, d in var.databases : "database-${k}-down" => {
      title       = "Database ${k} is down"
      summary     = "Cloud SQL reports ${d.id} as not running."
      action      = "Open the instance in the console. During a failover or maintenance it returns within minutes; otherwise restart it."
      query       = "min(cloudsql_googleapis_com:database_up{database_id=\"${d.id}\"})"
      op          = "lt"
      threshold   = 1
      priority    = 1
      for_minutes = 5
      no_data     = "alert"
      slow        = false
      panel       = "database"
    } if d.alerts },
    { for k, d in var.databases : "database-${k}-disk" => {
      title       = "Database ${k} is running out of disk"
      summary     = "More than ${d.disk_pct}% of the disk of ${d.id} is used. A full disk stops every write."
      action      = "Raise the disk size, or turn on automatic increase, then find what is growing."
      query       = "100 * max(cloudsql_googleapis_com:database_disk_utilization{database_id=\"${d.id}\"})"
      op          = "gt"
      threshold   = d.disk_pct
      priority    = 2
      for_minutes = 15
      no_data     = "ok"
      slow        = false
      panel       = "database"
    } if d.alerts },
    { for k, s in var.subscriptions : "queue-${k}-age" => {
      title       = "Queue ${k} is not keeping up"
      summary     = "The oldest message has waited more than ${s.max_age_seconds} seconds."
      action      = "Read the consumer's error logs. If it is healthy, it is too slow: raise its instances or concurrency."
      query       = "max(pubsub_googleapis_com:subscription_oldest_unacked_message_age{subscription_id=\"${s.id}\"${s.project_id == null ? "" : ",project_id=\"${s.project_id}\""}})"
      op          = "gt"
      threshold   = s.max_age_seconds
      priority    = 2
      for_minutes = 5
      no_data     = "ok"
      slow        = false
      panel       = "queue"
    } },
    { for k, s in var.subscriptions : "queue-${k}-dead" => {
      title       = "Queue ${k} gave up on a message"
      summary     = "A message ran out of delivery attempts and went to the dead-letter topic. Its work has not been done."
      action      = "Read the message and the consumer's error for it, fix the cause, then publish the message again."
      query       = "sum(increase(pubsub_googleapis_com:subscription_dead_letter_message_count{subscription_id=\"${s.id}\"${s.project_id == null ? "" : ",project_id=\"${s.project_id}\""}}[15m]))"
      op          = "gt"
      threshold   = 0
      priority    = 2
      for_minutes = 0
      no_data     = "ok"
      slow        = false
      panel       = "queue"
    } },
    { for k, j in var.jobs : "job-${k}-failed" => {
      title       = "Job ${k} failed"
      summary     = "An execution of ${j.job} failed in the last 15 minutes."
      action      = "Read the failed execution's logs, then run the job again."
      query       = "sum(increase(run_googleapis_com:job_completed_execution_count{monitored_resource=\"cloud_run_job\",job_name=\"${j.job}\",result=\"failed\"${j.project_id == null ? "" : ",project_id=\"${j.project_id}\""}}[15m]))"
      op          = "gt"
      threshold   = 0
      priority    = 2
      for_minutes = 0
      no_data     = "ok"
      slow        = false
      panel       = "jobs"
    } },
    { for k, j in var.jobs : "job-${k}-missing" => {
      title       = "Job ${k} has stopped running"
      summary     = "${j.job} should succeed every ${j.every_minutes == null ? 0 : j.every_minutes} minutes and has not for twice that long."
      action      = "Check that its schedule is on and allowed to start it, then run the job by hand."
      query       = "sum(increase(run_googleapis_com:job_completed_execution_count{monitored_resource=\"cloud_run_job\",job_name=\"${j.job}\",result=\"succeeded\"${j.project_id == null ? "" : ",project_id=\"${j.project_id}\""}}[${j.every_minutes == null ? 1 : j.every_minutes * 2}m]))"
      op          = "lt"
      threshold   = 0.5
      priority    = 2
      for_minutes = 0
      no_data     = "alert"
      slow        = true
      panel       = "jobs"
    } if j.every_minutes != null },
  )

  custom_rules = { for k, a in var.alerts : "custom-${k}" => {
    title       = a.title
    summary     = a.summary
    action      = a.action
    query       = a.query
    op          = a.op
    threshold   = a.threshold
    priority    = a.priority
    for_minutes = a.for_minutes
    no_data     = a.no_data
    slow        = a.slow
    panel       = "alerts"
  } }

  rules = merge(local.request_rules, local.burn_rules, local.platform_rules, local.custom_rules)
}
