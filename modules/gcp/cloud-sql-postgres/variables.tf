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
  description = "Logical name of this instance, unique within the component. Kebab-case. The instance is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. Cloud SQL keeps a deleted instance's name reserved for about a week."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim instance name, only for adopting an instance that predates the naming convention (ADR-0013). Leave null for new instances."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project that owns the instance."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "region" {
  description = "Region of the instance, e.g. us-east1."
  type        = string

  validation {
    condition     = can(regex("^[a-z]+-[a-z]+[0-9]+$", var.region))
    error_message = "region must be a region name, e.g. us-east1."
  }
}

variable "network" {
  description = "The VPC the instance gets its private address in. id is the network id (gcp/vpc-network's network_id). private_services_connection_id (its output of the same name) orders creation after the peering exists; leave it null only when the peering is managed elsewhere. allocated_ip_range pins the instance to one reserved range by name. The instance has no public address."
  type = object({
    id                             = string
    private_services_connection_id = optional(string)
    allocated_ip_range             = optional(string)
  })
  nullable = false

  validation {
    condition     = can(regex("^projects/[a-z][a-z0-9-]{4,28}[a-z0-9]/global/networks/[a-z]([-a-z0-9]*[a-z0-9])?$", var.network.id))
    error_message = "network.id must be a network id: projects/<project>/global/networks/<name>."
  }
}

variable "database_version" {
  description = "PostgreSQL major version, POSTGRES_14 to POSTGRES_18."
  type        = string
  default     = "POSTGRES_17"
  nullable    = false

  validation {
    condition     = can(regex("^POSTGRES_1[4-8]$", var.database_version))
    error_message = "database_version must be POSTGRES_14 to POSTGRES_18."
  }
}

variable "edition" {
  description = "ENTERPRISE, or ENTERPRISE_PLUS (perf-optimized tiers only, higher SLA and cost). Set explicitly because the API defaults POSTGRES_16 and later to ENTERPRISE_PLUS."
  type        = string
  default     = "ENTERPRISE"
  nullable    = false

  validation {
    condition     = contains(["ENTERPRISE", "ENTERPRISE_PLUS"], var.edition)
    error_message = "edition must be ENTERPRISE or ENTERPRISE_PLUS."
  }
}

variable "tier" {
  description = "Machine type. The default, db-custom-1-3840 (1 dedicated vCPU, 3.75 GB), is the smallest dedicated-core tier. The Cloud SQL SLA covers only instances with high availability (availability_type REGIONAL) on dedicated cores; shared-core tiers (db-f1-micro, db-g1-small) and single-zone instances are excluded, so a ZONAL instance has no SLA whatever its tier. ENTERPRISE_PLUS takes db-perf-optimized-N-* tiers only."
  type        = string
  default     = "db-custom-1-3840"
  nullable    = false

  validation {
    condition     = can(regex("^db-(custom-[0-9]+-[0-9]+|perf-optimized-N-[0-9]+|g1-small|f1-micro)$", var.tier))
    error_message = "tier must be a Cloud SQL tier: db-custom-<cpus>-<memory MB>, db-perf-optimized-N-<cpus>, db-g1-small or db-f1-micro."
  }

  validation {
    condition     = (var.edition == "ENTERPRISE_PLUS") == startswith(var.tier, "db-perf-optimized-N-")
    error_message = "ENTERPRISE_PLUS takes db-perf-optimized-N-* tiers only, and ENTERPRISE takes every other tier."
  }
}

variable "availability_type" {
  description = "REGIONAL (the default: a standby in a second zone of the region with automatic failover, about double the compute and disk cost) or ZONAL (one zone, no standby). Two zones are the production default (module-standard MS-5.5, ADR-0021); a non-production root sets ZONAL. REGIONAL needs backup.enabled and backup.point_in_time_recovery."
  type        = string
  default     = "REGIONAL"
  nullable    = false

  validation {
    condition     = contains(["ZONAL", "REGIONAL"], var.availability_type)
    error_message = "availability_type must be ZONAL or REGIONAL."
  }

  validation {
    condition     = var.availability_type != "REGIONAL" || (var.backup.enabled && var.backup.point_in_time_recovery)
    error_message = "availability_type REGIONAL needs backup.enabled and backup.point_in_time_recovery; set both, or set availability_type ZONAL."
  }
}

variable "running" {
  description = "Set false to stop the instance (activation policy NEVER), for a non-production database that is idle. Storage, backups and any reserved address are still billed, and nothing can connect until it is true again."
  type        = bool
  default     = true
  nullable    = false
}

variable "disk" {
  description = "Data disk. size_gb is the initial size; with autoresize on (the default) Cloud SQL grows it and the module ignores later drift, so raising size_gb does not resize a running instance. autoresize_limit_gb 0 means no limit."
  type = object({
    type                = optional(string, "PD_SSD")
    size_gb             = optional(number, 10)
    autoresize          = optional(bool, true)
    autoresize_limit_gb = optional(number, 0)
  })
  default  = {}
  nullable = false

  validation {
    condition     = contains(["PD_SSD", "PD_HDD", "HYPERDISK_BALANCED"], var.disk.type)
    error_message = "disk.type must be PD_SSD, PD_HDD or HYPERDISK_BALANCED."
  }

  validation {
    condition     = try(var.disk.size_gb >= 10 && floor(var.disk.size_gb) == var.disk.size_gb && var.disk.autoresize_limit_gb >= 0 && floor(var.disk.autoresize_limit_gb) == var.disk.autoresize_limit_gb, false)
    error_message = "disk.size_gb must be a whole number of at least 10, and disk.autoresize_limit_gb a whole number of 0 or more."
  }
}

variable "backup" {
  description = "Automated daily backups and point-in-time recovery, on by default. start_time is HH:MM UTC. retained_backups counts daily backups (1-365). transaction_log_retention_days is 1-7 (1-35 on ENTERPRISE_PLUS). location stores backups in another region; null keeps the nearest multi-region. Backups are retained after the instance is deleted."
  type = object({
    enabled                        = optional(bool, true)
    start_time                     = optional(string, "03:00")
    retained_backups               = optional(number, 14)
    point_in_time_recovery         = optional(bool, true)
    transaction_log_retention_days = optional(number, 7)
    location                       = optional(string)
  })
  default  = {}
  nullable = false

  validation {
    condition     = can(regex("^([01][0-9]|2[0-3]):[0-5][0-9]$", var.backup.start_time))
    error_message = "backup.start_time must be HH:MM, 24-hour UTC."
  }

  validation {
    condition     = try(var.backup.retained_backups >= 1 && var.backup.retained_backups <= 365 && floor(var.backup.retained_backups) == var.backup.retained_backups, false)
    error_message = "backup.retained_backups must be a whole number from 1 to 365."
  }

  validation {
    condition     = try(var.backup.transaction_log_retention_days >= 1 && var.backup.transaction_log_retention_days <= 35 && floor(var.backup.transaction_log_retention_days) == var.backup.transaction_log_retention_days, false)
    error_message = "backup.transaction_log_retention_days must be a whole number from 1 to 35 (above 7 needs ENTERPRISE_PLUS)."
  }

  validation {
    condition     = try(var.backup.transaction_log_retention_days <= 7 || var.edition == "ENTERPRISE_PLUS", false)
    error_message = "backup.transaction_log_retention_days above 7 needs edition ENTERPRISE_PLUS."
  }

  validation {
    condition     = !var.backup.point_in_time_recovery || var.backup.enabled
    error_message = "backup.point_in_time_recovery needs backup.enabled."
  }

  validation {
    condition     = var.backup.location == null || can(regex("^[a-z]+(-[a-z]+[0-9]+)?$", var.backup.location))
    error_message = "backup.location must be a region (us-east1) or a multi-region (us, eu, asia)."
  }
}

variable "final_backup" {
  description = "A last backup Cloud SQL takes when the instance is deleted, kept for retention_days (1-365) after the deletion, so a mistaken delete is recoverable even if the daily backups are gone."
  type = object({
    enabled        = optional(bool, true)
    retention_days = optional(number, 30)
  })
  default  = {}
  nullable = false

  validation {
    condition     = try(var.final_backup.retention_days >= 1 && var.final_backup.retention_days <= 365 && floor(var.final_backup.retention_days) == var.final_backup.retention_days, false)
    error_message = "final_backup.retention_days must be a whole number from 1 to 365."
  }
}

variable "maintenance_window" {
  description = "When Google may restart the instance for updates: day 1-7 (Monday is 1), hour 0-23 UTC, and update_track canary, stable or week5."
  type = object({
    day          = optional(number, 7)
    hour         = optional(number, 4)
    update_track = optional(string, "stable")
  })
  default  = {}
  nullable = false

  validation {
    condition     = try(contains([1, 2, 3, 4, 5, 6, 7], var.maintenance_window.day) && var.maintenance_window.hour >= 0 && var.maintenance_window.hour <= 23 && floor(var.maintenance_window.hour) == var.maintenance_window.hour, false)
    error_message = "maintenance_window.day must be 1-7 and maintenance_window.hour a whole number from 0 to 23."
  }

  validation {
    condition     = contains(["canary", "stable", "week5"], var.maintenance_window.update_track)
    error_message = "maintenance_window.update_track must be canary, stable or week5."
  }
}

variable "query_insights" {
  description = "Query Insights: query plans and latency by query. Client addresses are not recorded by default."
  type = object({
    enabled                 = optional(bool, true)
    query_string_length     = optional(number, 1024)
    record_application_tags = optional(bool, true)
    record_client_address   = optional(bool, false)
  })
  default  = {}
  nullable = false

  validation {
    condition     = try(var.query_insights.query_string_length >= 256 && var.query_insights.query_string_length <= 4500, false)
    error_message = "query_insights.query_string_length must be from 256 to 4500."
  }
}

variable "require_connector" {
  description = "When true, the instance accepts connections only through the Cloud SQL Auth Proxy or a Cloud SQL connector, which carry IAM authentication. Direct connections are rejected."
  type        = bool
  default     = true
  nullable    = false
}

variable "database_flags" {
  description = "PostgreSQL flags, by flag name, merged over the defaults: log_checkpoints, log_connections, log_disconnections and log_lock_waits on, log_temp_files 0 (log every temporary file), and pgAudit on (cloudsql.enable_pgaudit on, pgaudit.log ddl,role: schema and role changes are audited, ordinary reads and writes are not). Set cloudsql.enable_pgaudit to off to turn pgAudit off; pgaudit.log can then not be set. Changing cloudsql.enable_pgaudit restarts the instance. cloudsql.iam_authentication is always on and cannot be set here."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = !contains(keys(var.database_flags), "cloudsql.iam_authentication")
    error_message = "database_flags cannot set cloudsql.iam_authentication; the module keeps it on."
  }

  validation {
    condition     = contains(["on", "off"], lookup(var.database_flags, "cloudsql.enable_pgaudit", "on"))
    error_message = "database_flags cloudsql.enable_pgaudit must be on or off."
  }

  validation {
    condition     = lookup(var.database_flags, "cloudsql.enable_pgaudit", "on") == "on" || !contains(keys(var.database_flags), "pgaudit.log")
    error_message = "database_flags pgaudit.log needs cloudsql.enable_pgaudit on."
  }
}

variable "databases" {
  description = "Databases to create, keyed by database name."
  type = map(object({
    charset   = optional(string, "UTF8")
    collation = optional(string, "en_US.UTF8")
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for key in keys(var.databases) : can(regex("^[a-z][a-z0-9_]{0,62}$", key))])
    error_message = "databases keys must be lowercase identifiers: letters, digits and underscores, starting with a letter, at most 63 characters."
  }
}

variable "iam_users" {
  description = "IAM database users, keyed by a stable name (MS-2.6). member is serviceAccount:, user: or group:<email>. database_roles grants Cloud SQL or custom roles, e.g. cloudsqlsuperuser for a migration identity; roles not listed are revoked. The module creates no built-in (password) users and sets no postgres password. Members also need roles/cloudsql.client and roles/cloudsql.instanceUser on the project, granted by the root (iam_members output)."
  type = map(object({
    member         = string
    database_roles = optional(list(string), [])
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for u in values(var.iam_users) : can(regex("^(serviceAccount|user|group):[^@\\s]+@[^@\\s]+\\.[a-z]+$", u.member))])
    error_message = "iam_users member must be serviceAccount:, user: or group: followed by an email address."
  }

  validation {
    condition     = alltrue([for key in keys(var.iam_users) : can(regex("^[a-z][a-z0-9-]{0,62}$", key))])
    error_message = "iam_users keys must be kebab-case stable names, not member strings (MS-2.6)."
  }
}

variable "break_glass_root_password" {
  description = "Break-glass only (ADR-0006): a password for the built-in postgres user, passed to the write-only root_password_wo argument (google provider 7.13.0 and later), so it never enters plan or state. Leave null in normal operation: logins are IAM users. Set it from an ephemeral source (an ephemeral Secret Manager read) for an outage where IAM authentication is unavailable, apply, then set it back to null and rotate. Changing the value takes effect only when break_glass_version changes."
  type        = string
  default     = null
  sensitive   = true
  ephemeral   = true
}

variable "break_glass_version" {
  description = "Version of break_glass_root_password. Increase it to make Cloud SQL apply a new value; the provider cannot see the write-only value change. Null when no break-glass password is set."
  type        = number
  default     = null

  validation {
    condition     = var.break_glass_version == null || try(var.break_glass_version >= 1 && floor(var.break_glass_version) == var.break_glass_version, false)
    error_message = "break_glass_version must be a whole number of 1 or more."
  }
}

variable "encryption" {
  description = "Customer-managed encryption: the Cloud KMS key the instance is encrypted with, in the instance's region. Null uses Google-managed keys. The Cloud SQL service agent needs encrypter/decrypter on the key first."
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
  description = "When enabled, the instance is protected in Google Cloud (every surface, not only Terraform) and in Terraform state (deletion_policy PREVENT), and databases are deletion-protected too."
  type = object({
    enabled = optional(bool, true)
  })
  default  = {}
  nullable = false
}
