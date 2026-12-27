# Every panel this module knows, each present only when the service has data for it, and the order its
# kind asks for. _internal/grafana-board leaves out the missing ones and lays out the rest.

locals {
  has_endpoint = local.endpoint_label != null
  has_version  = local.version_label != null
  endpoint     = coalesce(local.endpoint_label, "none")
  version      = coalesce(local.version_label, "none")

  error_ratio_window = "100 * (sum(increase(${local.failed}[$__interval])) or vector(0)) / sum(increase(${local.all}[$__interval]))"
  attained           = try("100 * (1 - (sum(increase(${local.failed}[${var.slo.window_days}d])) or vector(0)) / sum(increase(${local.all}[${var.slo.window_days}d])))", "")
  dependency_select  = try(var.dependencies.selector, "")

  # A panel: type, title, description, unit, queries, and optionally green-to-red thresholds.
  # {{label}} in a legend names each series after a label. Chart windows are $__interval, at least 5 minutes, so a chart
  # over 30 days still counts every request. Totals cover $window, a picker at the top: only Grafana's
  # Prometheus data source knows $__range, and the other fails on it.
  panels = merge(
    { for k in var.publish ? ["alerts"] : [] : k => {
      type        = "alertlist"
      title       = "Alerts"
      description = "Every alert of this service that is firing or about to."
    } },
    {
      stat_requests = {
        type        = "stat"
        title       = "Requests, last $window"
        description = "Requests over the last $window."
        unit        = "short"
        queries     = [{ expr = "sum(increase(${local.all}[$window]))", legend = "Requests" }]
      }
      stat_error_ratio = {
        type        = "stat"
        title       = "Failed requests, last $window"
        description = "Failed share of requests over the last $window."
        unit        = "percent"
        queries     = [{ expr = "100 * (sum(increase(${local.failed}[$window])) or vector(0)) / sum(increase(${local.all}[$window]))", legend = "Failed" }]
        warn        = var.thresholds.error_pct / 2
        crit        = var.thresholds.error_pct
      }
      stat_latency = {
        type        = "stat"
        title       = "95th percentile latency, last $window"
        description = "95% of requests over the last $window were faster than this."
        unit        = "ms"
        queries     = [{ expr = "${local.source.to_ms} * histogram_quantile(0.95, sum by (le) (increase(${local.latency}[$window])))", legend = "p95" }]
        warn        = try(var.thresholds.latency_p95_ms / 2, null)
        crit        = var.thresholds.latency_p95_ms
      }
      requests = {
        type        = "timeseries"
        title       = "Requests"
        description = "Requests per second."
        unit        = "reqps"
        queries     = [{ expr = "sum(rate(${local.all}[$__interval]))", legend = "Requests" }]
      }
      error_ratio = {
        type        = "timeseries"
        title       = "Failed requests"
        description = "Failed share of requests. The red line is the most the service should have."
        unit        = "percent"
        queries     = [{ expr = local.error_ratio_window, legend = "Failed" }]
        warn        = var.thresholds.error_pct / 2
        crit        = var.thresholds.error_pct
      }
      latency = {
        type        = "timeseries"
        title       = "Latency"
        description = "Half, 95% and 99% of requests were faster than these."
        unit        = "ms"
        queries     = [for q in ["0.50", "0.95", "0.99"] : { expr = "${local.source.to_ms} * histogram_quantile(${q}, sum by (le) (increase(${local.latency}[$__interval])))", legend = "p${substr(q, 2, 2)}" }]
        warn        = try(var.thresholds.latency_p95_ms / 2, null)
        crit        = var.thresholds.latency_p95_ms
      }
      status_codes = {
        type        = "bars"
        title       = "Requests by status"
        description = "Every response, by status."
        unit        = "short"
        queries     = [{ expr = "sum by (${local.source.class}) (increase(${local.all}[$__interval]))", legend = "{{${local.source.class}}}" }]
      }
      failed_responses = {
        type        = "bars"
        title       = "4xx and 5xx responses"
        description = "4xx is the caller's mistake, unless a release changed what callers may send. 429 is throttling."
        unit        = "short"
        queries     = [{ expr = "sum by (${local.source.status}) (increase(${local.rejected}[$__interval]))", legend = "{{${local.source.status}}}" }]
      }
    },
    { for s in var.slo[*] : "slo" => {
      type        = "stat"
      title       = "Availability, ${s.window_days} days (objective ${s.target_pct}%)"
      description = "Successful share of requests over the objective's window, and how much of the error budget is left. Below 0 the objective is missed.${s.policy_url == null ? "" : " [Error budget policy](${s.policy_url})."}"
      unit        = "percent"
      queries = [
        { expr = local.attained, legend = "Availability", floor = s.target_pct },
        { expr = "100 * (1 - (100 - (${local.attained})) / ${format("%.6g", 100 - s.target_pct)})", legend = "Budget left", floor = 0 },
      ]
    } },
    { for l in local.has_endpoint ? [local.endpoint] : [] : "endpoint_requests" => {
      type        = "timeseries"
      title       = "Requests by endpoint"
      description = "The ten busiest endpoints."
      unit        = "reqps"
      queries     = [{ expr = "topk(10, sum by (${l}) (rate(${local.all}[$__interval])))", legend = "{{${l}}}" }]
    } },
    { for l in local.has_endpoint ? [local.endpoint] : [] : "top_endpoints" => {
      type        = "top"
      title       = "Busiest endpoints, last $window"
      description = "Requests over the last $window."
      unit        = "short"
      queries     = [{ expr = "topk(10, sum by (${l}) (increase(${local.all}[$window])))", legend = "{{${l}}}" }]
    } },
    { for l in local.has_endpoint ? [local.endpoint] : [] : "error_endpoints" => {
      type        = "top"
      title       = "Endpoints with the most failures, last $window"
      description = "Failed requests over the last $window."
      unit        = "short"
      queries     = [{ expr = "topk(10, sum by (${l}) (increase(${local.failed}[$window])))", legend = "{{${l}}}" }]
    } },
    { for l in local.has_endpoint ? [local.endpoint] : [] : "slow_endpoints" => {
      type        = "top"
      title       = "Slowest endpoints, last $window"
      description = "95th percentile over the last $window."
      unit        = "ms"
      queries     = [{ expr = "topk(10, ${local.source.to_ms} * histogram_quantile(0.95, sum by (le, ${l}) (increase(${local.latency}[$window]))))", legend = "{{${l}}}" }]
    } },
    { for l in local.has_version ? [local.version] : [] : "version_note" => {
      type        = "text"
      title       = "Did a release do it?"
      height      = 4
      description = ""
      text        = "${var.release == null ? "" : "**Deployed now: `${var.release}`**\n\n"}A change that starts where a new version starts is that version's doing: roll it back. A change on the old and the new version alike is not: look at the dependencies."
    } },
    { for l in local.has_version ? [local.version] : [] : "version_requests" => {
      type        = "timeseries"
      title       = "Requests by version"
      description = "Where a release takes over from the one before."
      unit        = "reqps"
      queries     = [{ expr = "sum by (${l}) (rate(${local.all}[$__interval]))", legend = "{{${l}}}" }]
    } },
    { for l in local.has_version ? [local.version] : [] : "version_errors" => {
      type        = "timeseries"
      title       = "Failed requests by version"
      description = "Failed share of each version's own requests."
      unit        = "percent"
      queries     = [{ expr = "100 * (sum by (${l}) (increase(${local.failed}[$__interval])) or 0 * sum by (${l}) (increase(${local.all}[$__interval]))) / sum by (${l}) (increase(${local.all}[$__interval]))", legend = "{{${l}}}" }]
    } },
    { for l in local.has_version ? [local.version] : [] : "version_latency" => {
      type        = "timeseries"
      title       = "95th percentile by version"
      description = "95% of each version's requests were faster than this."
      unit        = "ms"
      queries     = [{ expr = "${local.source.to_ms} * histogram_quantile(0.95, sum by (le, ${l}) (increase(${local.latency}[$__interval])))", legend = "{{${l}}}" }]
    } },
    # One query, not four: each measure carries its column as a label, and the panel pivots on it.
    { for l in local.has_version ? [local.version] : [] : "version_table" => {
      type        = "matrix"
      title       = "Versions compared, last $window"
      description = "Every version that served a request over the last $window."
      unit        = "short"
      row         = l
      queries = [{
        legend = ""
        expr = join(" or ", [for column, expr in {
          "Requests"   = "sum by (${l}) (increase(${local.all}[$window]))"
          "Failed"     = "sum by (${l}) (increase(${local.failed}[$window])) or 0 * sum by (${l}) (increase(${local.all}[$window]))"
          "Failed (%)" = "100 * (sum by (${l}) (increase(${local.failed}[$window])) or 0 * sum by (${l}) (increase(${local.all}[$window]))) / sum by (${l}) (increase(${local.all}[$window]))"
          "p95 (ms)"   = "${local.source.to_ms} * histogram_quantile(0.95, sum by (le, ${l}) (increase(${local.latency}[$window])))"
        } : "label_replace(${expr}, \"measure\", \"${column}\", \"\", \"\")"])
      }]
    } },
    { for t in var.tool_calls[*] : "tool_calls" => {
      type        = "bars"
      title       = "Tool calls"
      description = "Calls by tool, and the failed ones."
      unit        = "short"
      queries = [
        { expr = "topk(10, sum by (${t.tool_label}) (increase(${t.metric}[$__interval])))", legend = "{{${t.tool_label}}}" },
        { expr = "sum(increase(${t.metric}{${t.error_selector}}[$__interval]))", legend = "Failed, all tools" },
      ]
    } },
    { for k in length(var.log_events) > 0 ? ["log_events"] : [] : k => {
      type        = "bars"
      title       = "Named events"
      description = "Log lines that mean something in particular, counted by log-based metrics."
      unit        = "short"
      queries     = [for title, e in var.log_events : { expr = "sum(increase(${e.metric}{monitored_resource=\"${e.resource_type}\"}[$__interval]))", legend = title }]
    } },
    { for q in var.browser_errors_query[*] : "browser_errors" => {
      type        = "bars"
      title       = "Errors in browsers"
      description = "Errors the page's own scripts reported."
      unit        = "short"
      queries     = [{ expr = q, legend = "Errors" }]
    } },
    { for k in length(var.failure_scenarios) > 0 ? ["failure_guide"] : [] : k => {
      type        = "text"
      title       = "How this service fails"
      height      = 4 + length(var.failure_scenarios)
      description = ""
      text = join("\n", concat(
        ["| What happens | Where it shows | What alerts |", "|---|---|---|"],
        [for s in var.failure_scenarios : "| ${replace(s.scenario, "|", "\\|")} | ${replace(s.shown_by, "|", "\\|")} | ${replace(s.alerts, "|", "\\|")} |"],
        ["", "[Runbook](${var.runbook_url})"],
      ))
    } },
    { for r in var.cloud_run[*] : "error_logs" => {
      type        = "bars"
      title       = "Error log lines"
      description = "Log lines of severity ERROR and above. A line without a severity field is not counted."
      unit        = "short"
      queries     = [{ expr = "sum by (severity) (increase(${local.severe_logs}[$__interval]))", legend = "{{severity}}" }]
    } },
    { for r in var.cloud_run[*] : "error_log_lines" => {
      type        = "logs"
      title       = "Latest errors"
      description = "From Cloud Logging."
      filter = join(" ", concat(
        ["resource.type=\"cloud_run_revision\"", "resource.labels.service_name=\"${r.service}\"", "severity>=ERROR"],
      ))
      project_id = r.project_id != null ? r.project_id : var.datasource.project_id
    } if var.datasource.logs_uid != null },
    { for b in var.load_balancer[*] : "lb_errors" => {
      type        = "timeseries"
      title       = "5xx: load balancer and service"
      description = "Total above service means the load balancer answered for a service that did not."
      unit        = "short"
      queries = [
        { expr = "sum(increase(loadbalancing_googleapis_com:https_request_count{${local.lb_labels},response_code_class=\"500\"}[$__interval]))", legend = "Sent to callers" },
        { expr = "sum(increase(loadbalancing_googleapis_com:https_backend_request_count{${local.lb_labels},response_code_class=\"500\"}[$__interval]))", legend = "Sent by the service" },
      ]
    } },
    { for b in var.load_balancer[*] : "lb_latency" => {
      type        = "timeseries"
      title       = "95th percentile: load balancer and service"
      description = "The gap is time spent outside the service, mostly slow clients."
      unit        = "ms"
      queries = [
        { expr = "histogram_quantile(0.95, sum by (le) (increase(loadbalancing_googleapis_com:https_total_latencies_bucket{${local.lb_labels}}[$__interval])))", legend = "Total" },
        { expr = "histogram_quantile(0.95, sum by (le) (increase(loadbalancing_googleapis_com:https_backend_latencies_bucket{${local.lb_labels}}[$__interval])))", legend = "Service" },
      ]
    } },
    { for d in var.dependencies[*] : "dependency_calls" => {
      type        = "timeseries"
      title       = "Calls to dependencies"
      description = "The ten most called."
      unit        = "reqps"
      queries     = [{ expr = "topk(10, sum by (${d.label}) (rate(${d.metric}_count{${local.dependency_select}}[$__interval])))", legend = "{{${d.label}}}" }]
    } },
    { for d in var.dependencies[*] : "dependency_latency" => {
      type        = "timeseries"
      title       = "95th percentile of dependencies"
      description = "The ten slowest."
      unit        = "ms"
      queries     = [{ expr = "topk(10, 1000 * histogram_quantile(0.95, sum by (le, ${d.label}) (increase(${d.metric}_bucket{${local.dependency_select}}[$__interval]))))", legend = "{{${d.label}}}" }]
    } },
    { for k in length(var.databases) > 0 ? ["database"] : [] : k => {
      type        = "timeseries"
      title       = "Databases"
      description = "Used share of CPU, memory and disk."
      unit        = "percent"
      queries = flatten([for name, d in var.databases : [
        { expr = "100 * max(cloudsql_googleapis_com:database_cpu_utilization{database_id=\"${d.id}\"})", legend = "${name} CPU" },
        { expr = "100 * max(cloudsql_googleapis_com:database_memory_utilization{database_id=\"${d.id}\"})", legend = "${name} memory" },
        { expr = "100 * max(cloudsql_googleapis_com:database_disk_utilization{database_id=\"${d.id}\"})", legend = "${name} disk" },
      ]])
    } },
    { for k in length(var.subscriptions) > 0 ? ["queue"] : [] : k => {
      type        = "timeseries"
      title       = "Queues: oldest message"
      description = "How long the oldest unprocessed message has waited."
      unit        = "s"
      queries     = [for name, s in var.subscriptions : { expr = "max(pubsub_googleapis_com:subscription_oldest_unacked_message_age{subscription_id=\"${s.id}\"${s.project_id == null ? "" : ",project_id=\"${s.project_id}\""}})", legend = name }]
    } },
    { for k in length(var.jobs) > 0 ? ["jobs"] : [] : k => {
      type        = "bars"
      title       = "Jobs"
      description = "Finished executions, by result."
      unit        = "short"
      queries = flatten([for name, j in var.jobs : [for result in ["succeeded", "failed"] : {
        expr   = "sum(increase(run_googleapis_com:job_completed_execution_count{monitored_resource=\"cloud_run_job\",job_name=\"${j.job}\",result=\"${result}\"${j.project_id == null ? "" : ",project_id=\"${j.project_id}\""}}[$__interval]))"
        legend = "${name} ${result}"
      }]])
    } },
    { for r in var.cloud_run[*] : "instances" => {
      type        = "timeseries"
      title       = "Instances"
      description = "Active instances are serving a request; idle ones are kept warm."
      unit        = "short"
      queries     = [{ expr = "sum by (state) (max_over_time(run_googleapis_com:container_instance_count{${local.run_labels}}[$__interval]))", legend = "{{state}}" }]
    } },
    { for r in var.cloud_run[*] : "resources" => {
      type        = "timeseries"
      title       = "CPU and memory of the fullest instances"
      description = "99th percentile of the used share."
      unit        = "percent"
      queries = [
        { expr = "100 * histogram_quantile(0.99, sum by (le) (increase(run_googleapis_com:container_cpu_utilizations_bucket{${local.run_labels}}[$__interval])))", legend = "CPU" },
        { expr = "100 * histogram_quantile(0.99, sum by (le) (increase(run_googleapis_com:container_memory_utilizations_bucket{${local.run_labels}}[$__interval])))", legend = "Memory" },
      ]
      crit = r.memory_pct
    } },
    { for r in var.cloud_run[*] : "cold_starts" => {
      type        = "timeseries"
      title       = "Start-up time"
      description = "95th percentile of the time an instance takes to start. Callers wait for it when no instance is warm."
      unit        = "ms"
      queries     = [{ expr = "histogram_quantile(0.95, sum by (le) (increase(run_googleapis_com:container_startup_latencies_bucket{${local.run_labels}}[$__interval])))", legend = "p95" }]
    } },
    { for item in local.extra_panels : item.key => {
      type        = item.panel.type
      title       = item.panel.title
      description = item.panel.description
      unit        = item.panel.unit
      queries     = item.panel.queries
    } },
  )

  extra_panels = flatten([for gi, g in var.panels : [for pi, p in g.panels : { key = "extra-${gi}-${pi}", panel = p }]])

  layout = concat(
    module.core.layout,
    [for gi, g in var.panels : { title = g.title, blocks = [for pi, p in g.panels : "extra-${gi}-${pi}"] }],
  )

  # Ids come from a fixed list, not a panel's position, so an alert's link and a bookmark survive a
  # panel being added. Append
  # here; never reorder.
  known_panels = [
    "alerts", "slo", "stat_requests", "stat_error_ratio", "stat_latency", "version_note", "version_requests",
    "version_errors", "version_latency", "version_table", "requests", "error_ratio", "latency", "status_codes",
    "failed_responses", "endpoint_requests", "top_endpoints", "error_endpoints", "slow_endpoints", "tool_calls",
    "log_events", "browser_errors", "failure_guide", "error_logs", "error_log_lines", "lb_errors", "lb_latency",
    "dependency_calls", "dependency_latency", "database", "queue", "jobs", "instances", "resources", "cold_starts",
  ]
}

module "board" {
  source = "../../_internal/grafana-board"

  enabled                  = var.enabled && var.publish
  title                    = local.title
  folder                   = var.folder
  datasource               = var.datasource
  labels                   = local.labels
  runbook_url              = var.runbook_url
  priorities               = module.core.priorities
  evaluation_delay_seconds = var.evaluation_delay_seconds
  sections                 = local.layout
  panels                   = local.panels
  panel_order              = concat(local.known_panels, [for i in range(200 - length(local.known_panels)) : "reserved-${i}"], [for e in local.extra_panels : e.key])
  rules                    = local.rules
}
