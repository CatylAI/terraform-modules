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
  description = "Logical name of this cluster, unique within the component. Kebab-case. The cluster is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim cluster name, only for adopting a cluster that predates the naming convention (ADR-0013). Leave null for new clusters."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project that owns the cluster."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "region" {
  description = "Region of the Autopilot cluster (Autopilot clusters are regional)."
  type        = string

  validation {
    condition     = can(regex("^[a-z]+-[a-z]+[0-9]+$", var.region))
    error_message = "region must be a region name, e.g. us-east1."
  }
}

variable "network" {
  description = "Where the nodes and pods live: the network and subnet ids, and the subnet's secondary range names for pods and services (gcp/vpc-network outputs network_id, subnet_ids and secondary_range_names)."
  type = object({
    id                  = string
    subnet_id           = string
    pods_range_name     = string
    services_range_name = string
  })
  nullable = false

  validation {
    condition     = can(regex("^projects/[^/]+/global/networks/[^/]+$", var.network.id)) && can(regex("^projects/[^/]+/regions/[^/]+/subnetworks/[^/]+$", var.network.subnet_id))
    error_message = "network.id must be projects/<p>/global/networks/<n> and network.subnet_id projects/<p>/regions/<r>/subnetworks/<s>."
  }

  validation {
    condition     = alltrue([for n in [var.network.pods_range_name, var.network.services_range_name] : can(regex("^[a-z][a-z0-9-]{0,61}[a-z0-9]$", n))]) && var.network.pods_range_name != var.network.services_range_name
    error_message = "network.pods_range_name and network.services_range_name must be two different secondary range names."
  }
}

variable "node_service_account" {
  description = "Email of the service account Autopilot nodes run as. Use a dedicated account with only roles/container.defaultNodeServiceAccount; without it, nodes run as the Compute Engine default account, which usually holds Editor."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]@[a-z][a-z0-9-]{4,28}[a-z0-9]\\.iam\\.gserviceaccount\\.com$", var.node_service_account))
    error_message = "node_service_account must be a user-managed service account email, <name>@<project>.iam.gserviceaccount.com."
  }
}

variable "release_channel" {
  description = "GKE release channel: STABLE (default, the most tested versions), REGULAR or RAPID."
  type        = string
  default     = "STABLE"
  nullable    = false

  validation {
    condition     = contains(["STABLE", "REGULAR", "RAPID"], var.release_channel)
    error_message = "release_channel must be STABLE, REGULAR or RAPID."
  }
}

variable "maintenance_window" {
  description = "When GKE may upgrade the cluster: a recurring window as RFC 3339 UTC start and end times (the date is the first occurrence, the difference the length) and an RFC 5545 recurrence. Default: Saturday and Sunday, 04:00 to 12:00 UTC (16 hours a week, above Autopilot's minimum)."
  type = object({
    start_time = optional(string, "2026-01-03T04:00:00Z")
    end_time   = optional(string, "2026-01-03T12:00:00Z")
    recurrence = optional(string, "FREQ=WEEKLY;BYDAY=SA,SU")
  })
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for t in [var.maintenance_window.start_time, var.maintenance_window.end_time] : can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", t))]) && try(timecmp(var.maintenance_window.end_time, var.maintenance_window.start_time) > 0, false)
    error_message = "maintenance_window start_time and end_time must be RFC 3339 UTC times (2026-01-03T04:00:00Z), with end after start."
  }

  validation {
    condition     = startswith(var.maintenance_window.recurrence, "FREQ=")
    error_message = "maintenance_window.recurrence must be an RFC 5545 RRULE, e.g. FREQ=WEEKLY;BYDAY=SA,SU."
  }
}

variable "control_plane" {
  description = "How people and pipelines reach the control plane (ADR-0024). The IP endpoints are always off; the DNS-based endpoint is the only way in. dns_access.enabled (default true) lets user traffic through the DNS-based endpoint (the provider's allow_external_traffic, gcloud --enable-dns-access). The endpoint resolves from any network that can reach Google Cloud APIs, and every request must carry IAM credentials with container.clusters.connect (roles/container.developer or roles/container.viewer); Kubernetes tokens and client certificates are refused on it. Fence it further with VPC Service Controls around container.googleapis.com. Setting dns_access.enabled = false leaves no user-reachable control plane at all, only Google-managed services: a deliberate lockdown, not a hardening step."
  type = object({
    dns_access = optional(object({
      enabled = optional(bool, true)
    }), {})
  })
  default  = {}
  nullable = false
}

variable "binary_authorization" {
  description = "Binary Authorization (module-standard MS-5.6, ADR-0022). When enabled (the default), the cluster enforces the project's singleton Binary Authorization policy on every pod (evaluation mode PROJECT_SINGLETON_POLICY_ENFORCE). The policy belongs to the project and is managed in its root; a new project's default policy allows every image, so enabling this changes nothing until the root tightens the policy. Needs the binaryauthorization.googleapis.com API enabled in the project."
  type = object({
    enabled = optional(bool, true)
  })
  default  = {}
  nullable = false
}

variable "encryption" {
  description = "Application-layer secrets encryption: the Cloud KMS key that encrypts Kubernetes Secrets in etcd, in the cluster's region. Null leaves Google's default encryption at rest. The GKE service agent needs encrypter/decrypter on the key first."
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
  description = "When enabled, Terraform refuses to destroy the cluster."
  type = object({
    enabled = optional(bool, true)
  })
  default  = {}
  nullable = false
}
