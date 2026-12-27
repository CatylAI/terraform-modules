module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "grafana-service"
  name_override = var.name_override
}

module "core" {
  source = "../../_internal/observability"

  service_kind = var.service_kind
  routing      = var.routing
  # Without an SLO the tiers are unused, so any valid objective will do.
  slo = {
    target_pct   = try(var.slo.target_pct, 99)
    window_days  = try(var.slo.window_days, 30)
    low_traffic  = try(var.slo.low_traffic, false)
    min_failures = try(var.slo.min_failures, 1)
  }
}

locals {
  title  = module.context.name
  labels = { for k, v in module.context.labels : replace(k, "-", "_") => v }

  # --- requests ----------------------------------------------------------------------------------
  # One shape for every source, so no query below knows where a request was counted. In PromQL a
  # Google metric is its type with the first slash as a colon and every other symbol as an underscore.
  # monitored_resource is required: several of these metrics are written for more than one resource.
  sources = {
    cloud-run = {
      count    = "run_googleapis_com:request_count"
      bucket   = "run_googleapis_com:request_latencies_bucket"
      select   = "monitored_resource=\"cloud_run_revision\",service_name=\"${var.requests.resource}\""
      failed   = "response_code_class=\"5xx\""
      rejected = "response_code=~\"[45]..\""
      class    = "response_code_class"
      status   = "response_code"
      to_ms    = 1
      endpoint = null
      version  = "revision_name"
    }
    load-balancer = {
      count    = "loadbalancing_googleapis_com:https_request_count"
      bucket   = "loadbalancing_googleapis_com:https_total_latencies_bucket"
      select   = "monitored_resource=\"https_lb_rule\",url_map_name=\"${var.requests.resource}\""
      failed   = "response_code_class=\"500\""
      rejected = "response_code_class=~\"400|500\""
      class    = "response_code_class"
      status   = "response_code"
      to_ms    = 1
      endpoint = "matched_url_path_rule"
      version  = null
    }
    otel = {
      count    = "${var.requests.metric}_count"
      bucket   = "${var.requests.metric}_bucket"
      select   = "job=\"${var.requests.resource}\""
      failed   = "http_response_status_code=~\"5..\""
      rejected = "http_response_status_code=~\"[45]..\""
      class    = "http_response_status_code"
      status   = "http_response_status_code"
      to_ms    = 1000
      endpoint = "http_route"
      version  = null
    }
  }
  source         = local.sources[var.requests.source]
  endpoint_label = var.requests.endpoint_label != null ? var.requests.endpoint_label : local.source.endpoint
  version_label  = var.requests.version_label != null ? var.requests.version_label : local.source.version

  # project_id="..." for whichever resource names one; empty otherwise.
  in_project = { for k, p in {
    requests      = var.requests.project_id
    cloud_run     = try(var.cloud_run.project_id, null)
    load_balancer = try(var.load_balancer.project_id, null)
  } : k => p == null ? "" : ",project_id=\"${p}\"" }

  request_labels = "${local.source.select}${local.in_project.requests}"
  all            = "${local.source.count}{${local.request_labels}}"
  failed         = "${local.source.count}{${local.request_labels},${local.source.failed}}"
  rejected       = "${local.source.count}{${local.request_labels},${local.source.rejected}}"
  latency        = "${local.source.bucket}{${local.request_labels}}"

  run_labels  = var.cloud_run == null ? "" : "monitored_resource=\"cloud_run_revision\",service_name=\"${var.cloud_run.service}\"${local.in_project.cloud_run}"
  lb_labels   = var.load_balancer == null ? "" : "monitored_resource=\"https_lb_rule\",url_map_name=\"${var.load_balancer.url_map}\"${local.in_project.load_balancer}"
  severe_logs = "logging_googleapis_com:log_entry_count{${local.run_labels},severity=~\"ERROR|CRITICAL|ALERT|EMERGENCY\"}"
}
