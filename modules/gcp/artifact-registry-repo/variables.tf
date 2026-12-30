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
  description = "Logical name of this repository, unique within the component. Kebab-case. The repository id is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>; it must come to at most 63 characters."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim repository id, only for adopting a repository that predates the naming convention (ADR-0013). Leave null for new repositories."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project that owns the repository."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "location" {
  description = "Region (e.g. us-east1) or multi-region (us, europe, asia) of the repository. Images are pulled from <location>-docker.pkg.dev."
  type        = string

  validation {
    condition     = can(regex("^([a-z]+-[a-z]+[0-9]+|us|europe|asia)$", var.location))
    error_message = "location must be a region (e.g. us-east1) or one of the multi-regions us, europe, asia."
  }
}

variable "description" {
  description = "What the repository holds. Null leaves it unset."
  type        = string
  default     = null
}

variable "immutable_tags" {
  description = "When true, a pushed tag cannot be moved to a different image, so a deployed tag always means the same bytes. Ignored when remote.enabled: a cache's tags follow its upstream."
  type        = bool
  default     = true
  nullable    = false
}

variable "remote" {
  description = "Makes this repository a pull-through cache of one upstream registry instead of a repository you push to. The first pull of an image fetches it from the upstream and keeps a copy; later pulls use the copy. preset names a public registry (docker-hub); uri points at any other registry, e.g. https://ghcr.io. Set exactly one. credentials authenticate to the upstream: password_secret_version is a Secret Manager reference (projects/<p>/secrets/<s>/versions/<v>), and the project's Artifact Registry service agent needs roles/secretmanager.secretAccessor on it. A repository cannot change between standard and remote after creation: Terraform replaces it. immutable_tags does not apply to a cache."
  type = object({
    enabled = optional(bool, false)
    preset  = optional(string)
    uri     = optional(string)
    credentials = optional(object({
      username                = string
      password_secret_version = string
    }))
  })
  default  = {}
  nullable = false

  validation {
    condition     = !var.remote.enabled || (var.remote.preset == null) != (var.remote.uri == null)
    error_message = "remote.enabled = true needs exactly one of remote.preset and remote.uri."
  }

  validation {
    condition     = var.remote.enabled || (var.remote.preset == null && var.remote.uri == null && var.remote.credentials == null)
    error_message = "remote.preset, remote.uri and remote.credentials have no effect with enabled = false; remove them or enable remote."
  }

  validation {
    condition     = var.remote.preset == null || contains(["docker-hub"], coalesce(var.remote.preset, "x"))
    error_message = "remote.preset must be docker-hub; use remote.uri for any other registry."
  }

  validation {
    condition     = var.remote.uri == null || can(regex("^https://[a-z0-9.-]+(:[0-9]+)?(/[^\\s?#]*)?$", var.remote.uri))
    error_message = "remote.uri must be an https:// registry URL, e.g. https://ghcr.io."
  }

  validation {
    condition     = var.remote.credentials == null || can(regex("^projects/[^/]+/secrets/[^/]+/versions/([0-9]+|latest)$", var.remote.credentials.password_secret_version))
    error_message = "remote.credentials.password_secret_version must be a Secret Manager reference: projects/<p>/secrets/<s>/versions/<v>."
  }
}

variable "cleanup" {
  description = "Bounded retention (MS-14.3). Untagged images older than untagged_older_than_days are deleted. When delete_old_tagged is true, tagged images older than tagged_older_than_days are deleted, except the keep_most_recent newest versions of each image, which are always kept. delete_old_tagged = false keeps tagged images forever, and only then may keep_most_recent be 0, which leaves the keep policy out: old untagged images are then deleted however new they are. With immutable_tags = true, Artifact Registry never deletes a tagged image, so the tagged-image rule deletes nothing. dry_run = true reports what would be deleted and deletes nothing. enabled = false turns cleanup off."
  type = object({
    enabled                  = optional(bool, true)
    dry_run                  = optional(bool, false)
    untagged_older_than_days = optional(number, 7)
    delete_old_tagged        = optional(bool, true)
    tagged_older_than_days   = optional(number, 180)
    keep_most_recent         = optional(number, 10)
  })
  default  = {}
  nullable = false

  validation {
    condition     = try(var.cleanup.untagged_older_than_days >= 1 && floor(var.cleanup.untagged_older_than_days) == var.cleanup.untagged_older_than_days, false)
    error_message = "cleanup.untagged_older_than_days must be a whole number of days, at least 1. Turn cleanup off with enabled = false."
  }

  validation {
    condition     = try(var.cleanup.tagged_older_than_days >= 1 && floor(var.cleanup.tagged_older_than_days) == var.cleanup.tagged_older_than_days, false)
    error_message = "cleanup.tagged_older_than_days must be a whole number of days, at least 1. Keep tagged images forever with delete_old_tagged = false."
  }

  validation {
    condition     = try(var.cleanup.keep_most_recent >= (var.cleanup.delete_old_tagged ? 1 : 0) && floor(var.cleanup.keep_most_recent) == var.cleanup.keep_most_recent, false)
    error_message = "cleanup.keep_most_recent must be a whole number, at least 1, so the images in use survive cleanup. 0 is accepted only with delete_old_tagged = false, which never deletes a tagged image."
  }
}

variable "vulnerability_scanning" {
  description = "Automatic vulnerability scanning of images pushed to this repository. Enabled (INHERITED) by default: the repository follows the project's scanning setting, so images are scanned once the root enables containerscanning.googleapis.com. enabled = false opts this repository out (DISABLED) even when the project scans. managed = false leaves the live setting alone, for adopting a repository that never set one; such a repository follows the project too."
  type = object({
    enabled = optional(bool, true)
    managed = optional(bool, true)
  })
  default  = {}
  nullable = false

  validation {
    condition     = var.vulnerability_scanning.managed || var.vulnerability_scanning.enabled
    error_message = "vulnerability_scanning.enabled = false has no effect with managed = false; remove one of them."
  }
}

variable "encryption" {
  description = "Customer-managed encryption. Null kms_key_name uses Google-managed keys. The key must be in the repository's location. It cannot change after creation."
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

variable "access" {
  description = "Principals granted pull or push on this repository, keyed by a stable binding name. role is roles/artifactregistry.reader (pull) or roles/artifactregistry.writer (pull and push). Members are a map keyed by a stable member name, so a principal created in the same apply can be granted; each is an additive binding. Nobody is granted anything by default. Public principals are rejected."
  type = map(object({
    role    = string
    members = map(string)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for b in values(var.access) : !contains(["roles/owner", "roles/editor", "roles/viewer"], b.role)])
    error_message = "access must not grant basic roles (roles/owner, roles/editor, roles/viewer) (module-standard MS-6.3). Use roles/artifactregistry.reader or roles/artifactregistry.writer, which this grants on the repository only."
  }

  validation {
    condition     = alltrue([for b in values(var.access) : contains(["roles/artifactregistry.reader", "roles/artifactregistry.writer"], b.role)])
    error_message = "access role must be roles/artifactregistry.reader or roles/artifactregistry.writer."
  }

  validation {
    condition     = alltrue([for b in values(var.access) : length(setintersection(values(b.members), ["allUsers", "allAuthenticatedUsers"])) == 0])
    error_message = "access must not name allUsers or allAuthenticatedUsers (module-standard MS-6.4)."
  }

  validation {
    condition     = !var.remote.enabled || alltrue([for b in values(var.access) : b.role == "roles/artifactregistry.reader"])
    error_message = "access on a remote repository must be roles/artifactregistry.reader: nobody pushes to a pull-through cache."
  }

  validation {
    condition     = alltrue([for b in values(var.access) : length(b.members) > 0])
    error_message = "access entries must name at least one member."
  }
}

variable "deletion_protection" {
  description = "When enabled, Terraform refuses to destroy the repository (deletion_policy PREVENT). Destroying a repository deletes every image in it."
  type = object({
    enabled = optional(bool, true)
  })
  default  = {}
  nullable = false
}
