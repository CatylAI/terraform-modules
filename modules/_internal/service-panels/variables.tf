variable "layout" {
  description = "Order of the built-in sections (from _internal/observability)."
  type        = list(object({ title = string, blocks = list(string) }))
  nullable    = false
}

variable "alert_list" {
  description = "Include the panel that lists the service's alerts, for a backend that has them."
  type        = bool
  nullable    = false
}

variable "logs" {
  description = "Include the latest error lines, read from project_id unless cloud_run names another; null for a backend that cannot show logs."
  type        = object({ project_id = string })
}

variable "requests" {
  description = <<-EOT
    What counts as a request, and so what errors, latency and the SLO are measured on:
      source          cloud-run or load-balancer (metrics Google already collects), or otel (the
                      OpenTelemetry HTTP server metric, which the service must send)
      resource        the Cloud Run service name, the URL map name of a global external load balancer, or
                      the OpenTelemetry service.name
      project_id      project the service runs in; needed when the metrics scope covers several
      metric          otel only: the histogram's PromQL name, without _count or _bucket
      endpoint_label  label naming the route, for the per-endpoint panels
      version_label   label naming the release, for the release panels
    A service that sends OpenTelemetry metrics should use otel: a platform metric cannot tell one route
    from another.
  EOT
  type = object({
    source         = string
    resource       = string
    project_id     = optional(string)
    metric         = optional(string, "http_server_request_duration_seconds")
    endpoint_label = optional(string)
    version_label  = optional(string)
  })
  nullable = false
}

variable "thresholds" {
  description = "Where the charts turn yellow (half) and red: error_pct is the failed share of requests, latency_p95_ms the 95th percentile in milliseconds; null for no line. Use the numbers its alerts use."
  type = object({
    error_pct      = optional(number, 5)
    latency_p95_ms = optional(number)
  })
  default  = {}
  nullable = false
}

variable "slo" {
  description = "Availability objective, shown with what is left of its error budget; null for none. target_pct is the share of requests that must succeed over window_days. policy_url links the error budget policy."
  type = object({
    target_pct  = number
    window_days = optional(number, 30)
    policy_url  = optional(string)
  })
  default = null
}

variable "cloud_run" {
  description = "Cloud Run service behind this one, for the platform and log panels; null for none. memory_pct is where its memory chart draws the limit."
  type = object({
    service    = string
    project_id = optional(string)
    memory_pct = optional(number, 90)
  })
  default = null
}

variable "load_balancer" {
  description = "Global external load balancer in front of the service, for the panels that tell its own failures from the service's; null for none."
  type = object({
    url_map    = string
    project_id = optional(string)
  })
  default = null
}

variable "databases" {
  description = "Cloud SQL instances the service depends on, keyed by a stable name. id is <project>:<instance>."
  type        = map(object({ id = string }))
  default     = {}
  nullable    = false
}

variable "subscriptions" {
  description = "Pub/Sub subscriptions the service consumes, keyed by a stable name. id is the subscription's short name."
  type = map(object({
    id         = string
    project_id = optional(string)
  }))
  default  = {}
  nullable = false
}

variable "jobs" {
  description = "Cloud Run jobs that belong to the service, keyed by a stable name. job is the job's short name."
  type = map(object({
    job        = string
    project_id = optional(string)
  }))
  default  = {}
  nullable = false
}

variable "log_events" {
  description = "Named log events to chart, keyed by the title shown: metric is the PromQL name of a log-based metric, such as an entry of gcp/logging's metric_promql_names, and resource_type the kind of resource that writes the line. Google refuses the query without it."
  type = map(object({
    metric        = string
    resource_type = optional(string, "cloud_run_revision")
  }))
  default  = {}
  nullable = false
}

variable "dependencies" {
  description = "Outgoing calls: a PromQL histogram name in seconds, without _count or _bucket, and the label naming the callee; null for none. selector adds label matchers. The defaults match the OpenTelemetry HTTP client metric."
  type = object({
    metric   = optional(string, "http_client_request_duration_seconds")
    label    = optional(string, "server_address")
    selector = optional(string, "")
  })
  default = null
}

variable "tool_calls" {
  description = "Tool calls of an agent or tool server: a PromQL counter name, the label naming the tool and the matcher that selects failed calls; null for none."
  type = object({
    metric         = string
    tool_label     = string
    error_selector = optional(string, "outcome=\"error\"")
  })
  default = null
}

variable "browser_errors_query" {
  description = "PromQL for errors seen in browsers, for a frontend; null for none. Use $__interval as the window."
  type        = string
  default     = null
}

variable "release" {
  description = "Version now deployed, shown beside the release panels; null for none."
  type        = string
  default     = null
}

variable "failure_scenarios" {
  description = "How this service fails, in the order a responder should check: what happens, which panel shows it, and what alerts."
  type = list(object({
    scenario = string
    shown_by = string
    alerts   = string
  }))
  default  = []
  nullable = false
}

variable "runbook_url" {
  description = "HTTPS link to the service's runbook, shown with failure_scenarios."
  type        = string
  nullable    = false
}

variable "panels" {
  description = "Further dashboard groups, placed after the built-in ones. Each query has a PromQL expr and a legend, where {{label}} names a label. type is timeseries (default), bars, stat, or top for a ranked list. Use $__interval as the window, or $window (24 hours) for stat and top. unit is percent, ms, s, bytes, Bps, reqps or short."
  type = list(object({
    title = string
    panels = list(object({
      title       = string
      description = optional(string, "")
      type        = optional(string, "timeseries")
      unit        = optional(string, "short")
      queries = list(object({
        expr   = string
        legend = optional(string, "")
      }))
    }))
  }))
  default  = []
  nullable = false
}
