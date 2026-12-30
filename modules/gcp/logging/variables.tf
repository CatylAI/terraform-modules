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
  description = "Logical name of this set, unique within the component. Kebab-case. Buckets, sinks and exclusions are named <prefix>-<name>-<key>, where prefix is context.name_prefix or <tenant>-<environment>-<component>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim name prefix, only for adopting resources that predate the naming convention (ADR-0013). Leave null for new ones."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project whose logs this configures. One root owns a project's logging: retention and exclusions apply to all of it."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "default_retention_days" {
  description = "How long the project's _Default bucket keeps logs, 1 to 3650 days. Null (the default) leaves the bucket as it is, which is 30 days unless someone changed it. Terraform takes the bucket over without showing its present retention, so look that up before setting a lower one: older logs are lost."
  type        = number
  default     = null

  validation {
    condition     = var.default_retention_days == null || try(var.default_retention_days >= 1 && var.default_retention_days <= 3650, false)
    error_message = "default_retention_days must be from 1 to 3650."
  }
}

variable "exclusions" {
  description = "Log entries not worth storing, keyed by a stable name (MS-2.6). filter is a Cloud Logging query, and percent the share to drop (default 100): 90 keeps one line in ten. Entries of severity WARNING and above are always kept. Log-based metrics still count what is dropped here. The key moved-<bucket> is taken for each exclusive bucket."
  type = map(object({
    filter      = string
    description = string
    percent     = optional(number, 100)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for k, x in var.exclusions : can(regex("^[a-z][a-z0-9-]{0,40}$", k)) && length(trimspace(x.filter)) > 0 && length(trimspace(x.description)) > 0])
    error_message = "exclusions need a kebab-case key, a filter and a description. An empty filter would drop everything."
  }

  validation {
    condition     = alltrue([for x in values(var.exclusions) : try(x.percent > 0 && x.percent <= 100, false)])
    error_message = "exclusions percent must be above 0 and at most 100."
  }

  # The module names its own exclusion for an exclusive bucket "moved-<bucket>". merge() would let it
  # replace the caller's without a word.
  validation {
    condition     = length(setintersection(keys(var.exclusions), [for k, b in var.buckets : "moved-${k}" if b.exclusive])) == 0
    error_message = "exclusions must not use the key moved-<bucket> of an exclusive bucket: the module's own exclusion has it. Rename yours."
  }
}

variable "buckets" {
  description = <<-EOT
    Log buckets for entries that need their own retention, keyed by a stable name (MS-2.6). Each gets a
    sink that copies the entries matching filter into it:
      retention_days   1 to 3650
      location         region, or global (default); it cannot be changed later
      exclusive        true (default) also keeps those entries out of _Default, so they are not stored
                       there too. An entry that matches two buckets is stored, and billed, in both
      analytics        true allows SQL queries on it; it cannot be turned off again
      kms_key_name     customer-managed key, only in a region
  EOT
  type = map(object({
    filter         = string
    description    = string
    retention_days = number
    location       = optional(string, "global")
    exclusive      = optional(bool, true)
    analytics      = optional(bool, false)
    kms_key_name   = optional(string)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for k, b in var.buckets : can(regex("^[a-z][a-z0-9-]{0,40}$", k)) && length(trimspace(b.filter)) > 0 && length(trimspace(b.description)) > 0])
    error_message = "buckets need a kebab-case key, a filter and a description."
  }

  validation {
    condition     = alltrue([for b in values(var.buckets) : try(b.retention_days >= 1 && b.retention_days <= 3650, false)])
    error_message = "buckets retention_days must be from 1 to 3650."
  }

  validation {
    condition     = alltrue([for b in values(var.buckets) : try(b.kms_key_name == null || b.location != "global", false)])
    error_message = "buckets with a kms_key_name need a region as location: a global bucket cannot use a customer-managed key."
  }
}

variable "deletion_protection" {
  description = "When enabled, Terraform refuses to destroy a bucket made by buckets, or to replace one to change its location (deletion_policy PREVENT). Destroying a bucket destroys its logs."
  type = object({
    enabled = optional(bool, true)
  })
  default  = {}
  nullable = false
}

variable "metrics" {
  description = <<-EOT
    Metrics counted from log lines, keyed by the metric's name: lowercase words joined by underscores.
      filter           Cloud Logging query for the lines to count. Match a field the service sets itself:
                       a word a caller can put in a URL lets anyone set off the alert
      labels           label name to extractor, such as EXTRACT(jsonPayload.outcome)
      value_extractor  measures a number in the line instead of counting lines; unit names it
    Every combination of label values is a series that is stored and billed. A label must have a
    small, known set of values, never an id.
  EOT
  type = map(object({
    filter          = string
    description     = string
    labels          = optional(map(string), {})
    value_extractor = optional(string)
    unit            = optional(string, "1")
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for k, m in var.metrics : can(regex("^[a-z][a-z0-9_]{0,99}$", k)) && length(trimspace(m.filter)) > 0 && length(trimspace(m.description)) > 0])
    error_message = "metrics need a lowercase name with underscores, a filter and a description."
  }

  validation {
    condition     = alltrue([for m in values(var.metrics) : try(length(m.labels) <= 10 && alltrue([for k, x in m.labels : can(regex("^[a-z][a-z0-9_]*$", k)) && can(regex("^(EXTRACT|REGEXP_EXTRACT)\\(.+\\)$", x))]), false)])
    error_message = "metrics labels must be at most 10, with lowercase names and EXTRACT(...) or REGEXP_EXTRACT(...) as the value."
  }

  validation {
    condition     = alltrue(flatten([for m in values(var.metrics) : [for k in keys(m.labels) : !can(regex("(^|_)(id|uuid|email|ip|url|token|user|session|trace|span)$", k))]]))
    error_message = "metrics labels must not name a person, a request or any other id: each value becomes a billed series, and personal data does not belong in a metric. Record the kind instead."
  }
}
