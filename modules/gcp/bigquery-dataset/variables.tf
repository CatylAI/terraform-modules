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
  description = "Logical name of this dataset, unique within the component. Kebab-case. The dataset ID is <prefix>_<name> with hyphens turned into underscores (BigQuery IDs allow letters, digits and underscores only), where prefix is context.name_prefix or <tenant>-<environment>-<component>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim dataset ID, only for adopting a dataset that predates the naming convention (ADR-0013). Leave null for new datasets."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project that owns the dataset."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "location" {
  description = "Where the data lives: a region such as us-east1, the normal choice, or a multi-region (US, EU). A multi-region is capacity, not a default (ADR-0021): use it only when something needs it, such as a billing export that must backfill history from before the dataset existed, which only US and EU receive. Fixed at creation; changing it replaces the dataset."
  type        = string

  validation {
    condition     = contains(["US", "EU"], var.location) || can(regex("^[a-z]+-[a-z]+[0-9]+$", var.location))
    error_message = "location must be US, EU or a region name such as us-east1."
  }
}

variable "description" {
  description = "Dataset description shown in the console."
  type        = string
  default     = null
}

variable "retention" {
  description = "How long data lives (MS-14.3). partition_expiration_days drops each partition of a partitioned table that many days after its partition date; it defaults to 400 days, a little over a year of history, and 0 turns it off as an explicit override. table_expiration_days drops each new table that many days after it is created; it defaults to 0 (off), because a table is live current-state data that MS-14.3 never expires by default. Set it above 0 for scratch or staging tables. BigQuery ignores it for a partitioned table while partition_expiration_days is above 0: only the partitions then expire, so for partitioned scratch tables set partition_expiration_days to the shorter time, or to 0 to have the whole table dropped. Set at the dataset, these apply to tables created afterwards."
  type = object({
    partition_expiration_days = optional(number, 400)
    table_expiration_days     = optional(number, 0)
  })
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for d in [var.retention.partition_expiration_days, var.retention.table_expiration_days] : try(d >= 0 && floor(d) == d, false)])
    error_message = "retention days must be whole numbers, 0 or more (0 turns that expiration off)."
  }
}

variable "time_travel_hours" {
  description = "How far back deleted or changed data can be recovered with time travel, 48 to 168 hours, in steps of 24. Default 168 (seven days), the most recovery."
  type        = number
  default     = 168
  nullable    = false

  validation {
    condition     = contains([48, 72, 96, 120, 144, 168], var.time_travel_hours)
    error_message = "time_travel_hours must be 48, 72, 96, 120, 144 or 168."
  }
}

variable "storage_billing_model" {
  description = "LOGICAL (billed on uncompressed bytes, time travel included) or PHYSICAL (billed on compressed bytes, time travel and fail-safe billed separately). Null keeps the project default."
  type        = string
  default     = null

  validation {
    condition     = var.storage_billing_model == null || contains(["LOGICAL", "PHYSICAL"], coalesce(var.storage_billing_model, "LOGICAL"))
    error_message = "storage_billing_model must be LOGICAL or PHYSICAL."
  }
}

variable "access" {
  description = "Principals granted a BigQuery role on this dataset, keyed by a stable binding name. role is one of roles/bigquery.dataViewer (read tables), roles/bigquery.dataEditor (read and write tables), roles/bigquery.dataOwner (manage tables and access) or roles/bigquery.metadataViewer (list tables and schemas). Members are a map keyed by a stable member name, so a principal created in the same apply can be granted; each is an additive IAM binding, so grants made outside the module (such as the billing export's writer) are kept. Nobody is granted anything by default. Public principals are rejected. Authorized views are not supported: IAM bindings replace them."
  type = map(object({
    role    = string
    members = map(string)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for b in values(var.access) : contains(["roles/bigquery.dataViewer", "roles/bigquery.dataEditor", "roles/bigquery.dataOwner", "roles/bigquery.metadataViewer"], b.role)])
    error_message = "access role must be one of: roles/bigquery.dataViewer, roles/bigquery.dataEditor, roles/bigquery.dataOwner, roles/bigquery.metadataViewer."
  }

  validation {
    # With or without a prefix: the provider drops "iamMember:" and grants what follows it.
    condition     = alltrue([for m in flatten([for b in values(var.access) : values(b.members)]) : !can(regex("(?i)(^|:)(allUsers|allAuthenticatedUsers)$", trimspace(m)))])
    error_message = "access must not name allUsers or allAuthenticatedUsers, with or without a prefix (module-standard MS-6.4)."
  }

  validation {
    condition     = alltrue([for b in values(var.access) : length(b.members) > 0])
    error_message = "access entries must name at least one member."
  }
}

variable "encryption" {
  description = "Customer-managed encryption: the Cloud KMS key new tables are encrypted with, in the dataset's location. Null uses Google-managed keys. The BigQuery service agent needs encrypter/decrypter on the key first."
  type = object({
    kms_key_name = optional(string)
  })
  default  = {}
  nullable = false

  validation {
    condition     = var.encryption.kms_key_name == null || can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.encryption.kms_key_name))
    error_message = "encryption.kms_key_name must be projects/<p>/locations/<l>/keyRings/<r>/cryptoKeys/<k>."
  }
}

variable "deletion_protection" {
  description = "When enabled, Terraform refuses to destroy the dataset (deletion_policy PREVENT). Either way, destroy fails while the dataset holds tables: the module never deletes contents."
  type = object({
    enabled = optional(bool, true)
  })
  default  = {}
  nullable = false
}
