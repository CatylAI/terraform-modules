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
  description = "Logical name of this set of alerts, unique within the component. Kebab-case. Everything the module creates is titled <prefix>-<name>: <title>, where prefix is context.name_prefix or <tenant>-<environment>-<component>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim title prefix, only for adopting alerts that predate the naming convention (ADR-0013). Leave null for new ones."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project that holds the alerts and dashboards. Its metrics scope decides which projects' metrics they can read."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "notify_emails" {
  description = "Email addresses told about every alert, keyed by a stable name (MS-2.6). The module creates one notification channel for each."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for e in values(var.notify_emails) : can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", e))])
    error_message = "notify_emails values must be email addresses."
  }
}

variable "notify_channels" {
  description = "Existing notification channels told about every alert, keyed by a stable name: projects/<p>/notificationChannels/<id>. Use this for Slack, whose channel is authorized in the console, so its token never reaches Terraform."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for c in values(var.notify_channels) : can(regex("^projects/[^/]+/notificationChannels/[^/]+$", c))])
    error_message = "notify_channels values must be projects/<p>/notificationChannels/<id>."
  }
}

variable "alerts" {
  description = "Alert policies, keyed by a stable name. query is PromQL and fires for every series it returns, so end it with a comparison. The alert opens once the query has been true for for_seconds. documentation is Markdown sent with the notification: say what to do. severity is CRITICAL, ERROR or WARNING. An open incident closes after auto_close_seconds without data. Set validate_metric = false for a metric that does not exist yet, such as one an application has not sent. enabled = false keeps the policy but mutes it."
  type = map(object({
    title                       = string
    query                       = string
    documentation               = string
    severity                    = optional(string, "ERROR")
    for_seconds                 = optional(number, 300)
    evaluation_interval_seconds = optional(number, 60)
    auto_close_seconds          = optional(number, 1800)
    validate_metric             = optional(bool, true)
    enabled                     = optional(bool, true)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for a in values(var.alerts) : length(trimspace(a.title)) > 0 && length(trimspace(a.query)) > 0 && length(trimspace(a.documentation)) > 0])
    error_message = "alerts need a title, a query and documentation that says what to do."
  }

  validation {
    condition     = alltrue([for a in values(var.alerts) : try(contains(["CRITICAL", "ERROR", "WARNING"], a.severity), false)])
    error_message = "alerts severity must be CRITICAL, ERROR or WARNING."
  }

  validation {
    condition     = alltrue([for a in values(var.alerts) : try(a.for_seconds >= 0 && a.evaluation_interval_seconds >= 30 && a.evaluation_interval_seconds % 30 == 0 && a.auto_close_seconds >= 1800 && a.auto_close_seconds <= 604800, false)])
    error_message = "alerts for_seconds must be 0 or more, evaluation_interval_seconds a multiple of 30, and auto_close_seconds from 1800 (30 minutes) to 604800 (7 days)."
  }
}

variable "uptime_checks" {
  description = "Public HTTPS endpoints polled from several regions, keyed by a stable name. Each one gets an alert when two or more regions fail, and another when its certificate has fewer than certificate_days left (0: no certificate alert). content, when set, must appear in the response. Endpoints with internal ingress cannot be checked this way."
  type = map(object({
    host             = string
    path             = optional(string, "/")
    period_seconds   = optional(number, 300)
    timeout_seconds  = optional(number, 10)
    content          = optional(string)
    certificate_days = optional(number, 14)
    documentation    = optional(string)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for u in values(var.uptime_checks) : can(regex("^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$", u.host)) && startswith(u.path, "/")])
    error_message = "uptime_checks host must be a host name without a scheme or path, and path must start with /."
  }

  validation {
    condition     = alltrue([for u in values(var.uptime_checks) : try(contains([60, 300, 600, 900], u.period_seconds) && u.timeout_seconds >= 1 && u.timeout_seconds <= 60 && u.certificate_days >= 0, false)])
    error_message = "uptime_checks period_seconds must be 60, 300, 600 or 900, timeout_seconds from 1 to 60, and certificate_days 0 or more."
  }
}

variable "dashboards" {
  description = "Cloud Monitoring dashboards as JSON, keyed by a stable name, e.g. { overview = file(\"dashboards/overview.json\") }. The JSON is Cloud Monitoring's own format, not Grafana's: convert a Grafana dashboard first (see the README)."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for j in values(var.dashboards) : can(jsondecode(j).displayName)])
    error_message = "dashboards must be Cloud Monitoring dashboard JSON with a displayName. A Grafana export has a title instead and must be converted first."
  }
}
