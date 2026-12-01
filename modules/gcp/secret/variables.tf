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
  description = "Logical name of this Secret Manager container, unique within the component. Kebab-case. The id is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim id, only for adopting a container that predates the naming convention (ADR-0013). Leave null for new containers."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project that owns the container."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "replication" {
  description = "Where the payload is stored. An empty locations map (the default) replicates automatically. A non-empty map pins the payload to those regions, keyed by region (e.g. us-east1), each with an optional customer-managed key in that region. Replication cannot change after creation."
  type = object({
    locations = optional(map(object({
      kms_key_name = optional(string)
    })), {})
  })
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for location in keys(var.replication.locations) : can(regex("^[a-z]+-[a-z]+[0-9]+$", location))])
    error_message = "replication.locations keys must be region names, e.g. us-east1."
  }

  validation {
    condition     = alltrue([for replica in values(var.replication.locations) : replica.kms_key_name == null || can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", replica.kms_key_name))])
    error_message = "replication.locations kms_key_name must be a full key name: projects/<p>/locations/<l>/keyRings/<r>/cryptoKeys/<k>."
  }
}

variable "encryption" {
  description = "Customer-managed encryption for automatic replication. Null kms_key_name uses Google-managed keys. With pinned locations, set each location's kms_key_name in replication instead."
  type = object({
    kms_key_name = optional(string)
  })
  default  = {}
  nullable = false

  validation {
    condition     = var.encryption.kms_key_name == null || can(regex("^projects/[^/]+/locations/[^/]+/keyRings/[^/]+/cryptoKeys/[^/]+$", var.encryption.kms_key_name))
    error_message = "encryption.kms_key_name must be a full key name: projects/<p>/locations/<l>/keyRings/<r>/cryptoKeys/<k>."
  }

  validation {
    condition     = var.encryption.kms_key_name == null || length(var.replication.locations) == 0
    error_message = "encryption.kms_key_name applies to automatic replication only. With replication.locations set, give each location its own kms_key_name."
  }
}

variable "access" {
  description = "Principals granted a Secret Manager role on this container, keyed by a stable binding name. role is one of roles/secretmanager.secretAccessor (read the payload), roles/secretmanager.viewer (metadata only), roles/secretmanager.secretVersionAdder (add versions) or roles/secretmanager.secretVersionManager (add and manage versions). Members are a map keyed by a stable member name, so a principal created in the same apply can be granted; each is an additive binding. Nobody is granted anything by default. Public principals are rejected."
  type = map(object({
    role    = string
    members = map(string)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for b in values(var.access) : !contains(["roles/owner", "roles/editor", "roles/viewer"], b.role)])
    error_message = "access must not grant basic roles (roles/owner, roles/editor, roles/viewer) (module-standard MS-6.3)."
  }

  validation {
    condition     = alltrue([for b in values(var.access) : contains(["roles/secretmanager.secretAccessor", "roles/secretmanager.viewer", "roles/secretmanager.secretVersionAdder", "roles/secretmanager.secretVersionManager"], b.role)])
    error_message = "access role must be one of: roles/secretmanager.secretAccessor, roles/secretmanager.viewer, roles/secretmanager.secretVersionAdder, roles/secretmanager.secretVersionManager."
  }

  validation {
    condition     = alltrue([for b in values(var.access) : length(setintersection(values(b.members), ["allUsers", "allAuthenticatedUsers"])) == 0])
    error_message = "access must not name allUsers or allAuthenticatedUsers (module-standard MS-6.4)."
  }

  validation {
    condition     = alltrue([for b in values(var.access) : length(b.members) > 0])
    error_message = "access entries must name at least one member."
  }
}

variable "version_destroy_ttl" {
  description = "Delay between a request to destroy a version and its destruction, as seconds with an 's' suffix. During the delay the version is disabled and can be restored. Default one day. Null destroys versions at once."
  type        = string
  default     = "86400s"

  validation {
    condition     = var.version_destroy_ttl == null || can(regex("^[0-9]+s$", coalesce(var.version_destroy_ttl, "0s")))
    error_message = "version_destroy_ttl must be a whole number of seconds with an 's' suffix, e.g. 86400s."
  }
}

variable "deletion_protection" {
  description = "When enabled, Terraform refuses to destroy the container (deletion_policy PREVENT). Destroying a container destroys every version in it."
  type = object({
    enabled = optional(bool, true)
  })
  default  = {}
  nullable = false
}
