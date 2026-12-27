variable "enabled" {
  description = "Set false to create nothing."
  type        = bool
  nullable    = false
}

variable "title" {
  description = "Title of the dashboard, the folder and every rule. Alerts carry it as their service label."
  type        = string
  nullable    = false
}

variable "folder" {
  description = "Existing folder by uid, or null to create one."
  type        = object({ uid = string })
}

variable "datasource" {
  description = "Metrics data source, the project its queries run in, and an optional Cloud Logging data source."
  type = object({
    uid        = string
    type       = string
    project_id = optional(string)
    logs_uid   = optional(string)
  })
  nullable = false
}

variable "labels" {
  description = "Labels of every alert. component, environment and tenant also tag the dashboard."
  type        = map(string)
  nullable    = false
}

variable "runbook_url" {
  description = "Runbook every alert and the dashboard link to."
  type        = string
  nullable    = false
}

variable "priorities" {
  description = "Priority, as a string, to severity, pages and notifies (from _internal/observability)."
  type        = map(object({ severity = string, pages = bool, notifies = bool }))
  nullable    = false
}

variable "evaluation_delay_seconds" {
  description = "How far behind now the rules read."
  type        = number
  nullable    = false
}

variable "sections" {
  description = "Dashboard sections in order, each a title and its panels' keys. A key with no panel is skipped, and so is a section left with none."
  type        = list(object({ title = string, blocks = list(string) }))
  nullable    = false
}

variable "panels" {
  description = <<-EOT
    Panels by key. type is one of:
      alertlist           this title's alerts that are not normal
      stat, top           one number, or a ranked list, over $window
      timeseries, bars    a chart; use $__interval as the window
      matrix              one query whose series carry a measure label, one row per value of row
      logs                Cloud Logging lines matching filter, in project_id
      text                Markdown, height rows tall
    In a legend, {{label}} names a label. warn and crit draw lines, and floor turns a stat red below it.
  EOT
  type = map(object({
    type        = string
    title       = string
    description = optional(string, "")
    unit        = optional(string, "short")
    queries     = optional(list(object({ expr = string, legend = optional(string, ""), floor = optional(number) })), [])
    warn        = optional(number)
    crit        = optional(number)
    text        = optional(string, "")
    height      = optional(number, 4)
    row         = optional(string, "")
    filter      = optional(string, "")
    project_id  = optional(string)
  }))
  nullable = false

  validation {
    condition     = alltrue([for p in values(var.panels) : contains(["alertlist", "stat", "top", "timeseries", "bars", "matrix", "logs", "text"], p.type)])
    error_message = "panels type must be alertlist, stat, top, timeseries, bars, matrix, logs or text."
  }

  validation {
    condition     = alltrue([for p in values(var.panels) : length(p.queries) <= 26])
    error_message = "panels can hold 26 queries: Grafana names them by letter."
  }
}

variable "panel_order" {
  description = "Every panel key the caller may ever use. A panel's id is its place here, so only append: alerts and bookmarks link by id."
  type        = list(string)
  nullable    = false

  validation {
    condition     = length(var.panel_order) == length(distinct(var.panel_order)) && contains(var.panel_order, "alerts")
    error_message = "panel_order must hold each key once, and alerts, which a rule without a panel of its own links to."
  }
}

variable "rules" {
  description = "Alert rules by key: a PromQL query, the comparison that fires, its priority, and what silence means (no_data: ok, or alert when the series is gone). errors_alert marks the one rule that also fires when the data source does not answer. slow evaluates every 5 minutes instead of every minute."
  type = map(object({
    title        = string
    summary      = string
    action       = string
    query        = string
    op           = string
    threshold    = number
    priority     = number
    for_minutes  = number
    no_data      = string
    slow         = bool
    panel        = string
    errors_alert = optional(bool, false)
  }))
  nullable = false
}
