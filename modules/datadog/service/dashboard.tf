# The same groups and panels as grafana/service, from the same layout. Totals follow the dashboard's
# own time range, which Datadog's widgets can do and Grafana's Google data source cannot.

locals {
  has_endpoint = local.endpoint_tag != null
  has_version  = local.version_tag != null
  endpoint     = coalesce(local.endpoint_tag, "none")
  version      = coalesce(local.version_tag, "none")

  latency_scale = local.latency.per_ms

  # A panel: type, title, description, queries by name, formulas over them, and markers: lines at the
  # alert's threshold (red) and half of it (yellow).
  panels = merge(
    {
      alerts = {
        type  = "monitors"
        title = "Alerts"
      }
      stat_requests = {
        type     = "stat"
        title    = "Requests"
        queries  = { all = { query = "${local.all}.as_count()", aggregator = "sum" } }
        formulas = [{ formula = "all", alias = "Requests" }]
      }
      stat_error_ratio = {
        type  = "stat"
        title = "Failed requests"
        queries = {
          all    = { query = "${local.all}.as_count()", aggregator = "sum" }
          failed = { query = "${local.failed}.as_count()", aggregator = "sum" }
        }
        formulas = [{ formula = "100 * default_zero(failed) / all", alias = "Failed (%)" }]
        unit     = "%"
        limit    = var.thresholds.error_pct
      }
      stat_latency = {
        type     = "stat"
        title    = "95th percentile latency"
        queries  = { p95 = { query = local.latency.p95.query, aggregator = local.latency.aggregator } }
        formulas = [{ formula = "p95", alias = "p95" }]
        limit    = try(var.thresholds.latency_p95_ms * local.latency_scale, null)
      }
      requests = {
        type     = "line"
        title    = "Requests"
        queries  = { all = { query = "${local.all}.as_rate()", aggregator = "avg" } }
        formulas = [{ formula = "all", alias = "Requests per second" }]
      }
      error_ratio = {
        type  = "line"
        title = "Failed requests"
        queries = {
          all    = { query = "${local.all}.as_count()", aggregator = "sum" }
          failed = { query = "${local.failed}.as_count()", aggregator = "sum" }
        }
        formulas = [{ formula = "100 * default_zero(failed) / all", alias = "Failed (%)" }]
        limit    = var.thresholds.error_pct
      }
      latency = {
        type  = "line"
        title = "Latency"
        queries = {
          low = { query = local.latency.low.query, aggregator = "avg" }
          p95 = { query = local.latency.p95.query, aggregator = "avg" }
          p99 = { query = local.latency.p99.query, aggregator = "avg" }
        }
        formulas = [for q in ["low", "p95", "p99"] : { formula = q, alias = local.latency[q].label }]
        limit    = try(var.thresholds.latency_p95_ms * local.latency_scale, null)
      }
      status_codes = {
        type     = "bars"
        title    = "Requests by status"
        queries  = { all = { query = "${local.all} by {${local.source.class}}.as_count()", aggregator = "sum" } }
        formulas = [{ formula = "all", alias = "" }]
      }
      failed_responses = {
        type     = "bars"
        title    = "4xx and 5xx responses"
        queries  = { rejected = { query = "${local.rejected} by {${local.source.status}}.as_count()", aggregator = "sum" } }
        formulas = [{ formula = "rejected", alias = "" }]
      }
    },
    { for s in var.slo[*] : "slo" => {
      type  = "slo"
      title = "Availability, ${local.window_days} days (objective ${s.target_pct}%)"
    } },
    { for t in local.has_endpoint ? [local.endpoint] : [] : "endpoint_requests" => {
      type     = "line"
      title    = "Requests by endpoint"
      queries  = { all = { query = "${local.all} by {${t}}.as_rate()", aggregator = "avg" } }
      formulas = [{ formula = "top(all, 10, 'mean', 'desc')", alias = "" }]
    } },
    { for t in local.has_endpoint ? [local.endpoint] : [] : "top_endpoints" => {
      type     = "top"
      title    = "Busiest endpoints"
      queries  = { all = { query = "${local.all} by {${t}}.as_count()", aggregator = "sum" } }
      formulas = [{ formula = "all", alias = "" }]
    } },
    { for t in local.has_endpoint ? [local.endpoint] : [] : "error_endpoints" => {
      type     = "top"
      title    = "Endpoints with the most failures"
      queries  = { failed = { query = "${local.failed} by {${t}}.as_count()", aggregator = "sum" } }
      formulas = [{ formula = "failed", alias = "" }]
    } },
    { for t in local.has_endpoint ? [local.endpoint] : [] : "slow_endpoints" => {
      type     = "top"
      title    = "Slowest endpoints"
      queries  = { p95 = { query = "${local.latency.p95.query} by {${t}}", aggregator = local.latency.aggregator } }
      formulas = [{ formula = "p95", alias = "" }]
    } },
    { for t in local.has_version ? [local.version] : [] : "version_note" => {
      type = "note"
      text = "**Did a release do it?**\n\n${var.release == null ? "" : "Deployed now: `${var.release}`\n\n"}A change that starts where a new version starts is that version's doing: roll it back. A change on the old and the new version alike is not: look at the dependencies."
    } },
    { for t in local.has_version ? [local.version] : [] : "version_requests" => {
      type     = "line"
      title    = "Requests by version"
      queries  = { all = { query = "${local.all} by {${t}}.as_rate()", aggregator = "avg" } }
      formulas = [{ formula = "all", alias = "" }]
    } },
    { for t in local.has_version ? [local.version] : [] : "version_errors" => {
      type  = "line"
      title = "Failed requests by version"
      queries = {
        all    = { query = "${local.all} by {${t}}.as_count()", aggregator = "sum" }
        failed = { query = "${local.failed} by {${t}}.as_count()", aggregator = "sum" }
      }
      formulas = [{ formula = "100 * default_zero(failed) / all", alias = "" }]
    } },
    { for t in local.has_version ? [local.version] : [] : "version_latency" => {
      type     = "line"
      title    = "95th percentile by version"
      queries  = { p95 = { query = "${local.latency.p95.query} by {${t}}", aggregator = "avg" } }
      formulas = [{ formula = "p95", alias = "" }]
    } },
    { for t in local.has_version ? [local.version] : [] : "version_table" => {
      type  = "table"
      title = "Versions compared"
      queries = {
        all    = { query = "${local.all} by {${t}}.as_count()", aggregator = "sum" }
        failed = { query = "${local.failed} by {${t}}.as_count()", aggregator = "sum" }
        p95    = { query = "${local.latency.p95.query} by {${t}}", aggregator = local.latency.aggregator }
      }
      formulas = [
        { formula = "all", alias = "Requests" },
        { formula = "default_zero(failed)", alias = "Failed" },
        { formula = "100 * default_zero(failed) / all", alias = "Failed (%)" },
        { formula = "p95", alias = "p95" },
      ]
    } },
    { for t in var.tool_calls[*] : "tool_calls" => {
      type  = "bars"
      title = "Tool calls"
      queries = {
        calls  = { query = "sum:${t.metric}{*} by {${t.tool_tag}}.as_count()", aggregator = "sum" }
        failed = { query = "sum:${t.metric}{${t.error_filter}}.as_count()", aggregator = "sum" }
      }
      formulas = [{ formula = "top(calls, 10, 'sum', 'desc')", alias = "" }, { formula = "failed", alias = "Failed, all tools" }]
    } },
    { for k in length(var.log_events) > 0 ? ["log_events"] : [] : k => {
      type     = "bars"
      title    = "Named events"
      queries  = { for i, title in keys(var.log_events) : "event${i}" => { query = "sum:${var.log_events[title]}{*}.as_count()", aggregator = "sum" } }
      formulas = [for i, title in keys(var.log_events) : { formula = "event${i}", alias = title }]
    } },
    { for q in var.browser_errors_query[*] : "browser_errors" => {
      type     = "bars"
      title    = "Errors in browsers"
      queries  = { errors = { query = q, aggregator = "sum" } }
      formulas = [{ formula = "errors", alias = "Errors" }]
    } },
    { for k in length(var.failure_scenarios) > 0 ? ["failure_guide"] : [] : k => {
      type = "note"
      text = join("\n", concat(
        ["**How this service fails**", "", "| What happens | Where it shows | What alerts |", "|---|---|---|"],
        [for s in var.failure_scenarios : "| ${replace(s.scenario, "|", "\\|")} | ${replace(s.shown_by, "|", "\\|")} | ${replace(s.alerts, "|", "\\|")} |"],
        ["", "[Runbook](${var.runbook_url})"],
      ))
    } },
    { for r in var.cloud_run[*] : "error_logs" => {
      type     = "bars"
      title    = "Error log lines"
      queries  = { lines = { query = "sum:gcp.logging.log_entry_count{${replace(local.run_filter, ",", " AND ")} AND (severity:error OR severity:critical OR severity:alert OR severity:emergency)} by {severity}.as_count()", aggregator = "sum" } }
      formulas = [{ formula = "lines", alias = "" }]
    } },
    { for q in var.logs_query[*] : "error_log_lines" => {
      type  = "logs"
      title = "Latest errors"
      query = "${q} status:(error OR critical OR alert OR emergency)"
    } },
    { for b in var.load_balancer[*] : "lb_errors" => {
      type  = "line"
      title = "5xx: load balancer and service"
      queries = {
        total   = { query = "sum:gcp.loadbalancing.https.request_count{${local.lb_filter},response_code_class:500}.as_count()", aggregator = "sum" }
        service = { query = "sum:gcp.loadbalancing.https.backend_request_count{${local.lb_filter},response_code_class:500}.as_count()", aggregator = "sum" }
      }
      formulas = [{ formula = "total", alias = "Sent to callers" }, { formula = "service", alias = "Sent by the service" }]
    } },
    { for b in var.load_balancer[*] : "lb_latency" => {
      type  = "line"
      title = "95th percentile: load balancer and service"
      queries = {
        total   = { query = "max:gcp.loadbalancing.https.total_latencies.p95{${local.lb_filter}}", aggregator = "avg" }
        service = { query = "max:gcp.loadbalancing.https.backend_latencies.p95{${local.lb_filter}}", aggregator = "avg" }
      }
      formulas = [{ formula = "total", alias = "Total" }, { formula = "service", alias = "Service" }]
    } },
    { for d in var.dependencies[*] : "dependency_calls" => {
      type     = "line"
      title    = "Calls to dependencies"
      queries  = { calls = { query = "sum:${d.metric}.hits{${d.filter}} by {${d.tag}}.as_rate()", aggregator = "avg" } }
      formulas = [{ formula = "top(calls, 10, 'mean', 'desc')", alias = "" }]
    } },
    { for d in var.dependencies[*] : "dependency_latency" => {
      type     = "line"
      title    = "95th percentile of dependencies"
      queries  = { p95 = { query = "p95:${d.metric}{${d.filter}} by {${d.tag}}", aggregator = "avg" } }
      formulas = [{ formula = "top(p95, 10, 'mean', 'desc')", alias = "" }]
    } },
    { for k in length(var.databases) > 0 ? ["database"] : [] : k => {
      type  = "line"
      title = "Databases"
      queries = merge([for i, name in keys(var.databases) : { for m in ["cpu", "memory", "disk"] :
        "${m}${i}" => { query = "max:gcp.cloudsql.database.${m}.utilization{database_id:${var.databases[name].id}}", aggregator = "avg" }
      }]...)
      formulas = flatten([for i, name in keys(var.databases) : [
        { formula = "100 * cpu${i}", alias = "${name} CPU (%)" },
        { formula = "100 * memory${i}", alias = "${name} memory (%)" },
        { formula = "100 * disk${i}", alias = "${name} disk (%)" },
      ]])
    } },
    { for k in length(var.subscriptions) > 0 ? ["queue"] : [] : k => {
      type     = "line"
      title    = "Queues: oldest message"
      queries  = { for i, name in keys(var.subscriptions) : "age${i}" => { query = "max:gcp.pubsub.subscription.oldest_unacked_message_age{${local.queue_filters[name]}}", aggregator = "max" } }
      formulas = [for i, name in keys(var.subscriptions) : { formula = "age${i}", alias = name }]
    } },
    { for k in length(var.jobs) > 0 ? ["jobs"] : [] : k => {
      type  = "bars"
      title = "Jobs"
      queries = merge([for i, name in keys(var.jobs) : { for result in ["succeeded", "failed"] :
        "${result}${i}" => { query = "sum:gcp.run.job.completed_execution_count{${local.job_filters[name]},result:${result}}.as_count()", aggregator = "sum" }
      }]...)
      formulas = flatten([for i, name in keys(var.jobs) : [for result in ["succeeded", "failed"] : { formula = "${result}${i}", alias = "${name} ${result}" }]])
    } },
    { for r in var.cloud_run[*] : "instances" => {
      type     = "line"
      title    = "Instances"
      queries  = { instances = { query = "sum:gcp.run.container.instance_count{${local.run_filter}} by {state}", aggregator = "avg" } }
      formulas = [{ formula = "instances", alias = "" }]
    } },
    { for r in var.cloud_run[*] : "resources" => {
      type  = "line"
      title = "CPU and memory of the fullest instances"
      queries = {
        cpu    = { query = "max:gcp.run.container.cpu.utilizations.p99{${local.run_filter}}", aggregator = "avg" }
        memory = { query = "max:gcp.run.container.memory.utilizations.p99{${local.run_filter}}", aggregator = "avg" }
      }
      formulas = [{ formula = "100 * cpu", alias = "CPU (%)" }, { formula = "100 * memory", alias = "Memory (%)" }]
      limit    = r.memory_pct
    } },
    # Datadog has no percentile of start-up time from Google, only the average.
    { for r in var.cloud_run[*] : "cold_starts" => {
      type     = "line"
      title    = "Start-up time"
      queries  = { start = { query = "avg:gcp.run.container.startup_latencies.avg{${local.run_filter}}", aggregator = "avg" } }
      formulas = [{ formula = "start", alias = "average" }]
    } },
    { for item in local.extra_panels : item.key => {
      type     = lookup({ timeseries = "line" }, item.panel.type, item.panel.type)
      title    = item.panel.title
      queries  = { for i, q in item.panel.queries : "q${i}" => { query = q.expr, aggregator = q.aggregator } }
      formulas = [for i, q in item.panel.queries : { formula = "q${i}", alias = q.legend }]
    } },
  )

  extra_panels = flatten([for gi, g in var.panels : [for pi, p in g.panels : { key = "extra-${gi}-${pi}", panel = p }]])

  layout = concat(
    module.core.layout,
    [for gi, g in var.panels : { title = g.title, blocks = [for pi, p in g.panels : "extra-${gi}-${pi}"] }],
  )
  groups = [for g in local.layout : { title = g.title, blocks = [for b in g.blocks : b if contains(keys(local.panels), b)] }]

  # One request holds every query of a panel; a formula left without an alias is named by its tags.
  requests = { for b, p in local.panels : b => {
    response_format = contains(["line", "bars"], p.type) ? "timeseries" : "scalar"
    queries = [for name, q in p.queries : merge(
      { data_source = "metrics", name = name, query = q.query },
      { for k, v in { aggregator = q.aggregator } : k => v if !contains(["line", "bars"], p.type) },
    )]
    formulas = [for f in p.formulas : merge(
      { formula = f.formula },
      { for k, v in { alias = f.alias } : k => v if f.alias != "" },
      { for k, v in { limit = { count = 10, order = "desc" } } : k => v if p.type == "top" },
    )]
  } if contains(["line", "bars", "stat", "top", "table"], p.type) }

  widgets = { for b, p in local.panels : b => merge(
    { for k, v in { title = try(p.title, "") } : k => v if p.type != "note" },
    { for k, v in {
      type        = "timeseries"
      show_legend = true
      requests = [merge(try(local.requests[b], {}), {
        display_type = p.type
        style        = { palette = "semantic" }
      })]
      markers = [for m in [{ color = "error", at = 1 }, { color = "warning", at = 0.5 }] : {
        display_type = "${m.color} dashed"
        value        = "y = ${p.limit * m.at}"
      } if try(p.limit, null) != null]
      yaxis = { include_zero = true }
    } : k => v if contains(["line", "bars"], p.type) },
    { for k, v in {
      type      = "query_value"
      autoscale = true
      precision = 2
      requests = [merge(try(local.requests[b], {}), {
        conditional_formats = [for c in [
          { comparator = ">", at = 1, palette = "white_on_red" },
          { comparator = ">", at = 0.5, palette = "white_on_yellow" },
          { comparator = "<=", at = 0.5, palette = "white_on_green" },
        ] : { comparator = c.comparator, value = p.limit * c.at, palette = c.palette } if try(p.limit, null) != null]
      })]
    } : k => v if p.type == "stat" },
    { for k, v in { type = "toplist", requests = [try(local.requests[b], {})] } : k => v if p.type == "top" },
    { for k, v in { type = "query_table", requests = [try(local.requests[b], {})], has_search_bar = "never" } : k => v if p.type == "table" },
    { for k, v in {
      type             = "note"
      content          = try(p.text, "")
      background_color = "white"
      font_size        = "14"
      text_align       = "left"
      vertical_align   = "top"
      show_tick        = false
      has_padding      = true
    } : k => v if p.type == "note" },
    { for k, v in {
      type             = "manage_status"
      summary_type     = "monitors"
      display_format   = "countsAndList"
      color_preference = "text"
      hide_zero_counts = true
      show_priority    = true
      sort             = "status,asc"
      query            = "tag:\"monitor_set:${local.title}\" -tag:part_of*"
    } : k => v if p.type == "monitors" },
    { for k, v in {
      type              = "slo"
      view_type         = "detail"
      view_mode         = "overall"
      slo_id            = one(datadog_service_level_objective.this[*].id)
      time_windows      = ["${local.window_days}d"]
      show_error_budget = true
    } : k => v if p.type == "slo" },
    { for k, v in {
      type = "list_stream"
      requests = [{
        response_format = "event_list"
        query           = { data_source = "logs_stream", query_string = try(p.query, ""), indexes = [] }
        columns         = [{ field = "status_line", width = "auto" }, { field = "timestamp", width = "auto" }, { field = "content", width = "full" }]
      }]
    } : k => v if p.type == "logs" },
  ) }
}

resource "datadog_dashboard_json" "this" {
  count = var.enabled ? 1 : 0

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
      widgets     = [for b in g.blocks : { definition = local.widgets[b] }]
    } } if length(g.blocks) > 0]
  })
}
