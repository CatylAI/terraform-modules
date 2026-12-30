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
  description = "Logical name, unique within the component. Kebab-case. The dashboard is titled <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>."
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

variable "projects" {
  description = "Projects whose Cloud Run services and Cloud SQL databases are compared on the dashboard. Empty shows every project in the metrics scope."
  type        = list(string)
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for p in var.projects : can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", p))])
    error_message = "projects must be GCP project ids."
  }
}

variable "canary_query" {
  description = "PromQL that always returns something while metrics arrive. The default counts Cloud Run's log entries."
  type        = string
  default     = "sum(increase(logging_googleapis_com:log_entry_count{monitored_resource=\"cloud_run_revision\"}[30m]))"
  nullable    = false

  validation {
    condition     = length(trimspace(var.canary_query)) > 0
    error_message = "canary_query must not be empty."
  }
}

variable "log_sinks" {
  description = "Log sinks to chart, keyed by a stable name. The value is the sink's name."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for s in values(var.log_sinks) : can(regex("^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$", s))])
    error_message = "log_sinks values must be sink names, without the project path."
  }
}

variable "nat_gateways" {
  description = "Cloud NAT gateways to chart, keyed by a stable name. The value is the gateway's name."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for g in values(var.nat_gateways) : can(regex("^[a-z]([-a-z0-9]*[a-z0-9])?$", g))])
    error_message = "nat_gateways values must be gateway names."
  }
}

variable "collector" {
  description = "OpenTelemetry Collector that forwards the services' telemetry; null for none. selector is the PromQL label matchers that find its own metrics, such as job=\"otel-collector\". prometheus_suffixes is true when it adds _total and _seconds to names. queue_pct is where the queue chart draws the limit. Turn on its internal metrics first."
  type = object({
    selector            = string
    prometheus_suffixes = optional(bool, false)
    queue_pct           = optional(number, 80)
  })
  default = null

  validation {
    condition     = var.collector == null || can(regex("^[a-zA-Z_][a-zA-Z0-9_]*\\s*=~?\\s*\"[^\"]+\"", var.collector.selector))
    error_message = "collector.selector must hold at least one label matcher, such as job=\"otel-collector\"."
  }

  validation {
    condition     = var.collector == null || try(var.collector.queue_pct > 0 && var.collector.queue_pct < 100, false)
    error_message = "collector.queue_pct must be between 0 and 100."
  }
}
