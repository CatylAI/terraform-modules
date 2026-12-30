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
  description = "Logical name, unique within the component. Kebab-case. The dashboard, folder and rules are titled <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty."
  type        = bool
  default     = true
  nullable    = false
}

variable "publish" {
  description = "Create the data sources, dashboard, alerts and delivery in Grafana. Set false for a Grafana that reads its dashboards from files and evaluates no alerts, such as one that runs only while someone looks at it: the module then creates nothing and dashboard_json holds the dashboard, without its list of alerts."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim title, only for adopting a dashboard and rules that predate the naming convention (ADR-0013). Leave null for new ones."
  type        = string
  default     = null
}

variable "metrics_project_id" {
  description = "Project whose metrics scope covers everything to be watched. Grafana reads it as the service account it runs as, which needs roles/monitoring.viewer there; no key is involved."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.metrics_project_id))
    error_message = "metrics_project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "metrics_datasource_uid" {
  description = "Uid given to the Cloud Monitoring data source. Pass it to grafana/service as datasource.uid."
  type        = string
  default     = "google-metrics"
  nullable    = false

  validation {
    condition     = can(regex("^[a-zA-Z0-9_-]{1,40}$", var.metrics_datasource_uid))
    error_message = "metrics_datasource_uid must be 1 to 40 letters, digits, hyphens or underscores."
  }
}

variable "metrics_datasource_type" {
  description = "Kind of data source metrics_datasource_uid is: stackdriver, which the module creates, or prometheus for one of your own that answers PromQL, such as a relay to Google for a Grafana on your machine. The second needs publish = false."
  type        = string
  default     = "stackdriver"
  nullable    = false

  validation {
    condition     = contains(["stackdriver", "prometheus"], var.metrics_datasource_type)
    error_message = "metrics_datasource_type must be stackdriver or prometheus."
  }

  validation {
    condition     = var.metrics_datasource_type == "stackdriver" || !var.publish
    error_message = "metrics_datasource_type = \"prometheus\" needs publish = false: the module creates a Cloud Monitoring data source."
  }
}

variable "logs_datasource_uid" {
  description = "Uid to give a Cloud Logging data source; null for none. Grafana must have the googlecloud-logging-datasource plugin installed, and its service account roles/logging.viewer. It serves panels only: Grafana cannot alert on it."
  type        = string
  default     = null

  validation {
    condition     = var.logs_datasource_uid == null || can(regex("^[a-zA-Z0-9_-]{1,40}$", var.logs_datasource_uid))
    error_message = "logs_datasource_uid must be 1 to 40 letters, digits, hyphens or underscores."
  }
}

variable "delivery" {
  description = <<-EOT
    Where alerts go. post hears every alert labelled notify = "true", and page those labelled
    page = "true" as well. Each is either emails, for which the module creates a contact point, or
    contact_point, the name of one that exists. Use the second for Slack or a pager: add it once in
    Grafana, so its token never reaches Terraform. Without page, alerts that should page are only posted.
    watchdog_contact_point names a contact point for a dead man's switch: an alert that always fires,
    sent every 5 minutes to a service that raises the alarm when it stops.
    This is Grafana's whole notification policy, so one root owns it. Null leaves the policy alone.
  EOT
  type = object({
    post = object({
      emails        = optional(list(string), [])
      contact_point = optional(string)
    })
    page = optional(object({
      emails        = optional(list(string), [])
      contact_point = optional(string)
    }))
    watchdog_contact_point = optional(string)
    repeat_hours           = optional(number, 24)
    page_repeat_hours      = optional(number, 4)
  })
  default = null

  validation {
    condition     = var.delivery == null || var.publish
    error_message = "delivery needs publish = true: without it no alert exists to deliver."
  }

  validation {
    condition     = var.delivery == null || try(alltrue([for d in [for x in [var.delivery.post, var.delivery.page] : x if x != null] : (length(d.emails) > 0) != (d.contact_point != null)]), false)
    error_message = "delivery.post and delivery.page each need either emails or contact_point, and not both."
  }

  validation {
    condition     = try(alltrue([for e in concat(var.delivery.post.emails, try(var.delivery.page.emails, [])) : can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", e))]), var.delivery == null)
    error_message = "delivery emails must be email addresses."
  }

  validation {
    condition     = var.delivery == null || try(var.delivery.repeat_hours >= 1 && var.delivery.page_repeat_hours >= 1, false)
    error_message = "delivery repeat_hours and page_repeat_hours must be at least 1."
  }
}

variable "runbook_url" {
  description = "HTTPS link to the runbook for the monitoring platform. Every alert carries it."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^https://[^\\s]+$", var.runbook_url))
    error_message = "runbook_url must be an https:// URL."
  }
}

variable "routing" {
  description = "Who hears about the platform's own alerts, as in grafana/service: page_up_to is the highest priority that pages, notify_up_to the highest that posts, and reach caps both (page, post or none)."
  type = object({
    reach        = optional(string, "page")
    page_up_to   = optional(number, 1)
    notify_up_to = optional(number, 2)
  })
  default  = {}
  nullable = false

  validation {
    condition     = contains(["page", "post", "none"], var.routing.reach)
    error_message = "routing.reach must be page, post or none."
  }

  validation {
    condition     = contains([1, 2], var.routing.page_up_to) && contains([1, 2, 3, 4], var.routing.notify_up_to) && var.routing.notify_up_to >= var.routing.page_up_to
    error_message = "routing.page_up_to must be 1 or 2, and routing.notify_up_to 1 to 4 and at least page_up_to."
  }
}

variable "evaluation_delay_seconds" {
  description = "How far behind now the alerts read. Google publishes its metrics up to about four minutes late, and an alert that reads the newest minutes sees a dip that is not there. Set 0 for metrics that arrive at once."
  type        = number
  default     = 240
  nullable    = false

  validation {
    condition     = var.evaluation_delay_seconds >= 0 && var.evaluation_delay_seconds <= 900
    error_message = "evaluation_delay_seconds must be from 0 to 900."
  }
}

variable "canary_query" {
  description = "PromQL that always returns something while metrics can be read. When it returns nothing, or fails, every other alert is blind, so this one fires at priority 1. The default counts Cloud Run's log entries. Google refuses a query on a metric of several resource types that does not name one with monitored_resource."
  type        = string
  default     = "sum(increase(logging_googleapis_com:log_entry_count{monitored_resource=\"cloud_run_revision\"}[30m]))"
  nullable    = false

  validation {
    condition     = length(trimspace(var.canary_query)) > 0
    error_message = "canary_query must not be empty: it is the only alert that notices when the others cannot see."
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

variable "log_sinks" {
  description = "Log sinks whose export must not fail, keyed by a stable name. The value is the sink's name. Each gets a priority 2 alert when an entry cannot be delivered."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for s in values(var.log_sinks) : can(regex("^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$", s))])
    error_message = "log_sinks values must be sink names, without the project path."
  }
}

variable "nat_gateways" {
  description = "Cloud NAT gateways, keyed by a stable name. The value is the gateway's name. Each gets a priority 2 alert when it drops traffic for want of ports: new outgoing connections then fail at random."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for g in values(var.nat_gateways) : can(regex("^[a-z]([-a-z0-9]*[a-z0-9])?$", g))])
    error_message = "nat_gateways values must be gateway names."
  }
}

variable "collector" {
  description = <<-EOT
    OpenTelemetry Collector that forwards the services' telemetry; null for none:
      selector          PromQL label matchers that find its own metrics, such as job="otel-collector"
      prometheus_suffixes  true when it adds _total and _seconds to names, which it does only with
                        without_type_suffix and without_units both set to false
      failed_pct        share of data it may fail to send before the priority 2 alert
      queue_pct         how full its sending queue may get before the priority 2 alert
    It also gets a priority 1 alert when its metrics stop. Turn on its internal metrics first.
  EOT
  type = object({
    selector            = string
    prometheus_suffixes = optional(bool, false)
    failed_pct          = optional(number, 5)
    queue_pct           = optional(number, 80)
  })
  default = null

  validation {
    condition     = var.collector == null || can(regex("^[a-zA-Z_][a-zA-Z0-9_]*\\s*=~?\\s*\"[^\"]+\"", var.collector.selector))
    error_message = "collector.selector must hold at least one label matcher, such as job=\"otel-collector\"."
  }

  validation {
    condition     = var.collector == null || try(var.collector.failed_pct > 0 && var.collector.failed_pct < 100 && var.collector.queue_pct > 0 && var.collector.queue_pct < 100, false)
    error_message = "collector.failed_pct and queue_pct must be between 0 and 100."
  }
}
