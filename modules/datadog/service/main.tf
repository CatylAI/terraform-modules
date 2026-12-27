module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "datadog-service"
  name_override = var.name_override
}

module "core" {
  source = "../../_internal/observability"

  service_kind = var.service_kind
  routing      = var.routing
  # Without an SLO the tiers are unused, so any valid objective will do. 48 hours is the longest window
  # Datadog's own burn-rate alert takes; the metric monitors use the same tiers, so both read alike.
  slo = {
    target_pct           = try(var.slo.target_pct, 99)
    window_days          = local.window_days
    low_traffic          = try(var.slo.low_traffic, false)
    min_failures         = try(var.slo.min_failures, 1)
    longest_window_hours = 48
  }
}

locals {
  title  = module.context.name
  is_apm = var.requests.source == "apm"

  window_days = 30

  # env and service are the tags Datadog joins its products on.
  tags = concat(
    [for k, v in module.context.labels : "${k}:${v}"],
    ["env:${module.context.labels["environment"]}", "service:${var.requests.resource}", "monitor_set:${local.title}"],
  )

  # --- requests ----------------------------------------------------------------------------------
  # One shape for every source, so nothing below knows where a request was counted. .errors is not
  # used for traces: it stays empty for OpenTelemetry services, and an empty metric never alerts.
  sources = {
    cloud-run = {
      count    = "gcp.run.request_count"
      select   = "service_name:${var.requests.resource}"
      failed   = "response_code_class:5xx"
      rejected = "(response_code:4* OR response_code:5*)"
      class    = "response_code_class"
      status   = "response_code"
      endpoint = null
      version  = "revision_name"
    }
    load-balancer = {
      count    = "gcp.loadbalancing.https.request_count"
      select   = "url_map_name:${var.requests.resource}"
      failed   = "response_code_class:500"
      rejected = "(response_code_class:400 OR response_code_class:500)"
      class    = "response_code_class"
      status   = "response_code"
      endpoint = "matched_url_path_rule"
      version  = null
    }
    apm = {
      count    = "${var.requests.metric}.hits"
      select   = "service:${var.requests.resource},env:${coalesce(var.requests.env, "none")}"
      failed   = var.requests.failed_filter
      rejected = "(http.status_code:4* OR http.status_code:5*)"
      class    = "http.status_code"
      status   = "http.status_code"
      endpoint = "resource_name"
      version  = "version"
    }
  }
  source       = local.sources[var.requests.source]
  endpoint_tag = var.requests.endpoint_tag != null ? var.requests.endpoint_tag : local.source.endpoint
  version_tag  = var.requests.version_tag != null ? var.requests.version_tag : local.source.version

  in_project = { for k, p in {
    requests      = var.requests.project_id
    cloud_run     = try(var.cloud_run.project_id, null)
    load_balancer = try(var.load_balancer.project_id, null)
  } : k => p == null ? "" : ",project_id:${p}" }

  request_filter = "${local.source.select}${local.in_project.requests}"
  all            = "sum:${local.source.count}{${local.request_filter}}"
  failed         = "sum:${local.source.count}{${local.request_filter},${local.source.failed}}"
  succeeded      = "sum:${local.source.count}{${local.request_filter},!${local.source.failed}}"
  # A filter with OR must spell out every AND.
  rejected = "sum:${local.source.count}{${replace(local.request_filter, ",", " AND ")} AND ${local.source.rejected}}"

  # Google's percentiles are finished numbers, one per revision or path, and cannot be combined. The
  # slowest one is read, which errs towards alerting. Traces keep the distribution, so theirs are exact.
  google_latency = var.requests.source == "load-balancer" ? "gcp.loadbalancing.https.total_latencies" : "gcp.run.request_latencies"
  latency = local.is_apm ? {
    low        = { label = "p50", query = "p50:${var.requests.metric}{${local.request_filter}}" }
    p95        = { label = "p95", query = "p95:${var.requests.metric}{${local.request_filter}}" }
    p99        = { label = "p99", query = "p99:${var.requests.metric}{${local.request_filter}}" }
    monitor    = "percentile(last_1h):p95:${var.requests.metric}{${local.request_filter}}"
    per_ms     = 0.001
    aggregator = "percentile"
    } : {
    low        = { label = "average", query = "avg:${local.google_latency}.avg{${local.request_filter}}" }
    p95        = { label = "p95", query = "max:${local.google_latency}.p95{${local.request_filter}}" }
    p99        = { label = "p99", query = "max:${local.google_latency}.p99{${local.request_filter}}" }
    monitor    = "avg(last_1h):max:${local.google_latency}.p95{${local.request_filter}}"
    per_ms     = 1
    aggregator = "avg"
  }

  request_delay = local.is_apm ? 60 : var.evaluation_delay_seconds

  run_filter = var.cloud_run == null ? "" : "service_name:${var.cloud_run.service}${local.in_project.cloud_run}"
  lb_filter  = var.load_balancer == null ? "" : "url_map_name:${var.load_balancer.url_map}${local.in_project.load_balancer}"

  queue_filters = { for k, s in var.subscriptions : k => "subscription_id:${s.id}${s.project_id == null ? "" : ",project_id:${s.project_id}"}" }
  job_filters   = { for k, j in var.jobs : k => "job_name:${j.job}${j.project_id == null ? "" : ",project_id:${j.project_id}"}" }
}

resource "datadog_service_level_objective" "this" {
  count = var.enabled && var.slo != null ? 1 : 0

  name        = "${local.title}: availability"
  type        = "metric"
  description = "Share of requests that succeeded.${try(var.slo.policy_url, null) == null ? "" : " Error budget policy: ${var.slo.policy_url}"}"
  tags        = local.tags

  query {
    numerator   = "${local.succeeded}.as_count()"
    denominator = "${local.all}.as_count()"
  }

  thresholds {
    timeframe = "${local.window_days}d"
    target    = var.slo.target_pct
  }
}

resource "datadog_software_catalog" "this" {
  count = var.enabled && var.catalog != null ? 1 : 0

  entity = jsonencode({
    apiVersion = "v3"
    kind       = "service"
    metadata = {
      name        = var.requests.resource
      displayName = local.title
      description = var.catalog.description
      owner       = var.catalog.owner
      tags        = [for k, v in module.context.labels : "${k}:${v}"]
      links = concat(
        [{ name = "Runbook", type = "runbook", url = var.runbook_url }],
        [for u in var.catalog.repo_url[*] : { name = "Source", type = "repo", url = u }],
        [for u in var.catalog.docs_url[*] : { name = "Documentation", type = "doc", url = u }],
      )
    }
    spec = merge(
      { lifecycle = var.catalog.lifecycle, dependsOn = var.catalog.depends_on },
      { for k in ["tier"] : k => var.catalog.tier if var.catalog.tier != null },
    )
  })
}
