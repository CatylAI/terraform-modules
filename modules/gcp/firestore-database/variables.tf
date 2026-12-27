variable "context" {
  description = "Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). Firestore databases take no labels, so only the name uses it."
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
  description = "Logical name of this database, unique within the component. Kebab-case. The database id is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim database id, only for adopting a database that predates the naming convention (ADR-0013), including the project's \"(default)\" one. Leave null for new databases."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project that owns the database. Its Firestore API must be enabled."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "location" {
  description = "Firestore location in lower case. Use a region, e.g. us-east1: Firestore replicates across its zones (MS-5.5). A multi-region (nam5, eur3) costs more and is only for a residency requirement or surviving the loss of a region (ADR-0021). Required, and permanent: a database cannot be moved."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]+$", var.location))
    error_message = "location must be a lower-case Firestore location (e.g. us-east1)."
  }
}

variable "backup_schedules" {
  description = "Scheduled backups: at most one daily and one weekly schedule, each kept retention_days (1 to 98). Required, because a backup keeps documents your application has since deleted: decide it together with what you promise people about deleting their data. {} takes no backups."
  type = object({
    daily = optional(object({
      retention_days = number
    }))
    weekly = optional(object({
      day            = string
      retention_days = number
    }))
  })
  nullable = false

  validation {
    condition = alltrue([
      for s in [var.backup_schedules.daily, var.backup_schedules.weekly] : s == null || try(s.retention_days >= 1 && s.retention_days <= 98 && floor(s.retention_days) == s.retention_days, false)
    ])
    error_message = "backup_schedules retention_days must be a whole number of days from 1 to 98 (14 weeks, the Firestore maximum)."
  }

  validation {
    condition     = var.backup_schedules.weekly == null || contains(["MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY", "SUNDAY"], try(var.backup_schedules.weekly.day, ""))
    error_message = "backup_schedules.weekly.day must be a day of the week in upper case, e.g. SUNDAY."
  }
}

variable "point_in_time_recovery" {
  description = "Point-in-time recovery: reads and restores from any minute of the last 7 days. Off, only the last hour is readable. It keeps deleted documents readable for those 7 days."
  type = object({
    enabled = optional(bool, true)
  })
  default  = {}
  nullable = false
}

variable "deletion_protection" {
  description = "When enabled, the API refuses to delete the database (delete_protection_state) and Terraform refuses to destroy it (deletion_policy PREVENT). abandon_on_destroy = true makes Terraform forget the database instead of refusing, leaving it in place: the provider's own default, so an adopted database can keep it. Disabled, a destroy deletes the database and its data."
  type = object({
    enabled            = optional(bool, true)
    abandon_on_destroy = optional(bool, false)
  })
  default  = {}
  nullable = false

  validation {
    condition     = var.deletion_protection.enabled || !var.deletion_protection.abandon_on_destroy
    error_message = "deletion_protection.abandon_on_destroy requires deletion_protection.enabled = true; with protection off, a destroy deletes the database."
  }
}

variable "encryption" {
  description = "Customer-managed encryption. Null kms_key_name uses Google-managed keys. Set at creation only: changing it replaces the database."
  type = object({
    kms_key_name = optional(string)
  })
  default  = {}
  nullable = false

  validation {
    condition     = var.encryption.kms_key_name == null || can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.encryption.kms_key_name))
    error_message = "encryption.kms_key_name must be a full key name: projects/<p>/locations/<l>/keyRings/<r>/cryptoKeys/<k>."
  }
}
