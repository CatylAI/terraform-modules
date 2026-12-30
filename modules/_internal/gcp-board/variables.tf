variable "title" {
  description = "Name of the dashboard in Cloud Monitoring's list."
  type        = string
  nullable    = false
}

variable "labels" {
  description = "Labels of the dashboard, to filter the list by."
  type        = map(string)
  nullable    = false
}

variable "window" {
  description = "Period that totals cover. Cloud Monitoring has no picker for it, so it is fixed and named in each title."
  type        = string
  default     = "24h"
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
}
