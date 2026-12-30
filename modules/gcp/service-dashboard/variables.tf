variable "context" {
  description = "Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3)."
  type = object({
    tenant               = string
    environment          = string
    component            = string
    repo                 = string
    labels               = optional(map(string), {})
    allowed_environments = optional(list(string))
    name_prefix          = optional(string)
  })
  nullable = false
}

variable "name" {
  description = "Logical name of the service, unique within the component. Kebab-case. The dashboard is titled <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim title, only for adopting a dashboard that predates the naming convention (ADR-0013). Leave null for new ones."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project that holds the dashboard. Its metrics scope must cover every project the dashboard shows."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "service_kind" {
  description = "What the service is: api, tool-server, agent, gateway or frontend. Sets the order of the dashboard; it hides nothing."
  type        = string
  default     = "api"
  nullable    = false

  validation {
    condition     = contains(["api", "tool-server", "agent", "gateway", "frontend"], var.service_kind)
    error_message = "service_kind must be api, tool-server, agent, gateway or frontend."
  }
}

variable "runbook_url" {
  description = "HTTPS link to the service's runbook, shown with failure_scenarios."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^https://[^\\s]+$", var.runbook_url))
    error_message = "runbook_url must be an https:// URL."
  }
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

  validation {
    condition     = contains(["cloud-run", "load-balancer", "otel"], var.requests.source)
    error_message = "requests.source must be cloud-run, load-balancer or otel."
  }

  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9._/-]*$", var.requests.resource)) && (var.requests.source == "otel" || !strcontains(var.requests.resource, "/"))
    error_message = "requests.resource must be a plain name of letters, digits, dots, hyphens and underscores (and slashes for otel). For Google's resources, use the short name, not the path that a resource's id returns: a query on a path finds nothing, which looks healthy."
  }

  validation {
    condition     = can(regex("^[a-zA-Z_:][a-zA-Z0-9_:]*$", var.requests.metric))
    error_message = "requests.metric must be a PromQL metric name without a selector."
  }
}

variable "thresholds" {
  description = "Where the charts turn yellow (half) and red: error_pct is the failed share of requests, latency_p95_ms the 95th percentile in milliseconds; null for no line. Use the numbers its alerts use."
  type = object({
    error_pct      = optional(number, 5)
    latency_p95_ms = optional(number)
  })
  default  = {}
  nullable = false

  validation {
    condition     = var.thresholds.error_pct > 0 && var.thresholds.error_pct < 100
    error_message = "thresholds.error_pct must be between 0 and 100."
  }

  validation {
    condition     = var.thresholds.latency_p95_ms == null || try(var.thresholds.latency_p95_ms > 0, false)
    error_message = "thresholds.latency_p95_ms must be above 0."
  }
}

variable "slo" {
  description = "Availability objective, shown with what is left of its error budget; null for none. target_pct is the share of requests that must succeed over window_days. policy_url links the error budget policy."
  type = object({
    target_pct  = number
    window_days = optional(number, 30)
    policy_url  = optional(string)
  })
  default = null

  validation {
    condition     = var.slo == null || try(var.slo.target_pct >= 93.1 && var.slo.target_pct <= 99.999, false)
    error_message = "slo.target_pct must be between 93.1 and 99.999."
  }

  validation {
    condition     = var.slo == null || try(contains([28, 30], var.slo.window_days), false)
    error_message = "slo.window_days must be 28 or 30: the burn rates are made for about a month, and Google keeps Cloud Run metrics for six weeks."
  }

  validation {
    condition     = try(var.slo.policy_url, null) == null || can(regex("^https://[^\\s]+$", var.slo.policy_url))
    error_message = "slo.policy_url must be an https:// URL."
  }
}

variable "cloud_run" {
  description = "Cloud Run service behind this one, for the platform and log panels; null for none. memory_pct is where its memory chart draws the limit."
  type = object({
    service    = string
    project_id = optional(string)
    memory_pct = optional(number, 90)
  })
  default = null

  validation {
    condition     = var.cloud_run == null || try(var.cloud_run.memory_pct > 0 && var.cloud_run.memory_pct <= 100, false)
    error_message = "cloud_run.memory_pct must be above 0 and at most 100."
  }

  validation {
    condition     = var.cloud_run == null || can(regex("^[A-Za-z0-9][A-Za-z0-9._-]*$", var.cloud_run.service))
    error_message = "cloud_run.service must be the short name, not the path that a resource's id returns: a query on a path finds nothing, which looks healthy."
  }
}

variable "load_balancer" {
  description = "Global external load balancer in front of the service, for the panels that tell its own failures from the service's; null for none."
  type = object({
    url_map    = string
    project_id = optional(string)
  })
  default = null

  validation {
    condition     = var.load_balancer == null || can(regex("^[A-Za-z0-9][A-Za-z0-9._-]*$", var.load_balancer.url_map))
    error_message = "load_balancer.url_map must be the short name, not the path that a resource's id returns: a query on a path finds nothing, which looks healthy."
  }
}

variable "databases" {
  description = "Cloud SQL instances the service depends on, keyed by a stable name. id is <project>:<instance>."
  type        = map(object({ id = string }))
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for d in values(var.databases) : can(regex("^([a-z0-9.-]+:)?[a-z0-9-]+:[a-z][a-z0-9-]*$", d.id))])
    error_message = "databases id must be <project>:<instance>."
  }
}

variable "subscriptions" {
  description = "Pub/Sub subscriptions the service consumes, keyed by a stable name. id is the subscription's short name."
  type = map(object({
    id         = string
    project_id = optional(string)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for s in values(var.subscriptions) : can(regex("^[A-Za-z0-9][A-Za-z0-9._-]*$", s.id))])
    error_message = "subscriptions id must be the short name, not the path that a resource's id returns: a query on a path finds nothing, which looks healthy."
  }
}

variable "jobs" {
  description = "Cloud Run jobs that belong to the service, keyed by a stable name. job is the job's short name."
  type = map(object({
    job        = string
    project_id = optional(string)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for j in values(var.jobs) : can(regex("^[A-Za-z0-9][A-Za-z0-9._-]*$", j.job))])
    error_message = "jobs job must be the short name, not the path that a resource's id returns: a query on a path finds nothing, which looks healthy."
  }
}

variable "log_events" {
  description = "Named log events to chart, keyed by the title shown: metric is the PromQL name of a log-based metric, such as an entry of gcp/logging's metric_promql_names, and resource_type the kind of resource that writes the line. Google refuses the query without it."
  type = map(object({
    metric        = string
    resource_type = optional(string, "cloud_run_revision")
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for e in values(var.log_events) : can(regex("^[a-zA-Z_:][a-zA-Z0-9_:]*$", e.metric)) && try(length(e.resource_type) > 0, false)])
    error_message = "log_events metric must be a PromQL metric name, and resource_type must not be empty."
  }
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

  validation {
    condition     = alltrue(flatten([for g in var.panels : [for p in g.panels : contains(["timeseries", "bars", "stat", "top"], p.type) && length(p.queries) > 0 && length(p.queries) <= 6]]))
    error_message = "panels type must be timeseries, bars, stat or top, with one to six queries."
  }
}
