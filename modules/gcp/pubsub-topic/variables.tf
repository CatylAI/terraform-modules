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
  description = "Logical name of this topic, unique within the component. Kebab-case. The topic name is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>. Subscriptions are named <topic>-<key>; the dead-letter topic and its subscription are <topic>-dead-letter."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null or empty."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim topic name, only for adopting a topic that predates the naming convention (ADR-0013). Leave null for new topics."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project that owns the topic, its subscriptions and its dead-letter topic."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "subscriptions" {
  description = "Pull subscriptions on the topic, keyed by a short kebab-case name. Each retains unacknowledged messages for message_retention_days (1-31), never expires while idle unless expire_after_idle_days is set, retries with backoff between minimum_backoff_seconds and maximum_backoff_seconds, and sends a message to the dead-letter topic after max_delivery_attempts (5-100) when dead lettering is on. subscribers are principals granted roles/pubsub.subscriber on that subscription, keyed by a stable member name. push makes it a push subscription: Pub/Sub POSTs each message to endpoint (https) with an OIDC token for service_account_email, and audience if set (default: the endpoint URL). Unauthenticated push is not offered."
  type = map(object({
    ack_deadline_seconds         = optional(number, 60)
    message_retention_days       = optional(number, 7)
    retain_acked_messages        = optional(bool, false)
    expire_after_idle_days       = optional(number)
    max_delivery_attempts        = optional(number, 5)
    minimum_backoff_seconds      = optional(number, 10)
    maximum_backoff_seconds      = optional(number, 600)
    enable_message_ordering      = optional(bool, false)
    enable_exactly_once_delivery = optional(bool, false)
    filter                       = optional(string)
    subscribers                  = optional(map(string), {})
    push = optional(object({
      endpoint              = string
      service_account_email = string
      audience              = optional(string)
    }))
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for key in keys(var.subscriptions) : can(regex("^[a-z][a-z0-9-]{0,29}[a-z0-9]$", key)) && key != "dead-letter"])
    error_message = "subscriptions keys must be kebab-case, at most 31 characters, and not \"dead-letter\", which the module uses."
  }

  validation {
    condition     = alltrue([for s in values(var.subscriptions) : try(s.ack_deadline_seconds >= 10 && s.ack_deadline_seconds <= 600 && floor(s.ack_deadline_seconds) == s.ack_deadline_seconds, false)])
    error_message = "subscriptions ack_deadline_seconds must be a whole number from 10 to 600."
  }

  validation {
    condition     = alltrue([for s in values(var.subscriptions) : try(s.message_retention_days >= 1 && s.message_retention_days <= 31 && floor(s.message_retention_days) == s.message_retention_days, false)])
    error_message = "subscriptions message_retention_days must be a whole number from 1 to 31 (module-standard MS-14.3)."
  }

  validation {
    condition     = alltrue([for s in values(var.subscriptions) : s.expire_after_idle_days == null || try(s.expire_after_idle_days >= 1 && floor(s.expire_after_idle_days) == s.expire_after_idle_days, false)])
    error_message = "subscriptions expire_after_idle_days must be a whole number of days, at least 1, or null to never expire."
  }

  validation {
    condition     = alltrue([for s in values(var.subscriptions) : try(s.max_delivery_attempts >= 5 && s.max_delivery_attempts <= 100 && floor(s.max_delivery_attempts) == s.max_delivery_attempts, false)])
    error_message = "subscriptions max_delivery_attempts must be a whole number from 5 to 100."
  }

  validation {
    condition     = alltrue([for s in values(var.subscriptions) : try(s.minimum_backoff_seconds >= 0 && s.maximum_backoff_seconds <= 600 && s.minimum_backoff_seconds <= s.maximum_backoff_seconds, false)])
    error_message = "subscriptions backoff must satisfy 0 <= minimum_backoff_seconds <= maximum_backoff_seconds <= 600."
  }

  validation {
    condition     = alltrue([for s in values(var.subscriptions) : length(setintersection(values(s.subscribers), ["allUsers", "allAuthenticatedUsers"])) == 0])
    error_message = "subscriptions subscribers must not name allUsers or allAuthenticatedUsers (module-standard MS-6.4)."
  }

  validation {
    condition = alltrue([for s in values(var.subscriptions) : s.push == null || try(
      startswith(s.push.endpoint, "https://") && can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]@[a-z][a-z0-9-]{4,28}[a-z0-9]\\.iam\\.gserviceaccount\\.com$", s.push.service_account_email)),
    false)])
    error_message = "subscriptions push.endpoint must be an https URL and push.service_account_email a user-managed service account email."
  }
}

variable "message_retention_days" {
  description = "Keep messages on the topic itself for this many days (1-31), so a subscription can seek back or a new one replay them. Null: the topic keeps nothing; subscriptions hold their own backlog."
  type        = number
  default     = null

  validation {
    condition     = var.message_retention_days == null || try(var.message_retention_days >= 1 && var.message_retention_days <= 31 && floor(var.message_retention_days) == var.message_retention_days, false)
    error_message = "message_retention_days must be a whole number from 1 to 31, or null (module-standard MS-14.3)."
  }
}

variable "message_storage_policy" {
  description = "Data residency: the regions where messages published to the topic and the dead-letter topic may be stored, e.g. [\"us-east1\", \"us-central1\"]. Publishes from other regions are routed to an allowed one. enforce_in_transit = true also fails publish and subscribe calls made in regions outside the list. Null: no restriction beyond any organisation policy."
  type = object({
    allowed_persistence_regions = list(string)
    enforce_in_transit          = optional(bool, false)
  })
  default = null

  validation {
    condition     = var.message_storage_policy == null || try(length(var.message_storage_policy.allowed_persistence_regions) > 0 && alltrue([for r in var.message_storage_policy.allowed_persistence_regions : can(regex("^[a-z]+-[a-z]+[0-9]+$", r))]), false)
    error_message = "message_storage_policy.allowed_persistence_regions must list at least one region name, e.g. us-east1; an empty list allows nowhere."
  }
}

variable "publishers" {
  description = "Principals granted roles/pubsub.publisher on the topic, keyed by a stable member name, so a principal created in the same apply can be granted. Each is an additive binding. Nobody can publish by default. Public principals are rejected."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = length(setintersection(values(var.publishers), ["allUsers", "allAuthenticatedUsers"])) == 0
    error_message = "publishers must not name allUsers or allAuthenticatedUsers (module-standard MS-6.4)."
  }
}

variable "dead_letter" {
  description = "Dead lettering for every subscription. When enabled and at least one subscription exists, the module creates <topic>-dead-letter (or name_override, when adopting an existing one: ADR-0013), a pull subscription of the same name that keeps undeliverable messages for retention_days (1-31), and the grants the Pub/Sub service agent needs to move messages there. topic_retention_days also keeps them on the dead-letter topic; null keeps them on the subscription only."
  type = object({
    enabled              = optional(bool, true)
    retention_days       = optional(number, 7)
    topic_retention_days = optional(number)
    name_override        = optional(string)
  })
  default  = {}
  nullable = false

  validation {
    condition     = try(var.dead_letter.retention_days >= 1 && var.dead_letter.retention_days <= 31 && floor(var.dead_letter.retention_days) == var.dead_letter.retention_days, false)
    error_message = "dead_letter.retention_days must be a whole number from 1 to 31 (module-standard MS-14.3)."
  }

  validation {
    condition     = var.dead_letter.topic_retention_days == null || try(var.dead_letter.topic_retention_days >= 1 && var.dead_letter.topic_retention_days <= 31 && floor(var.dead_letter.topic_retention_days) == var.dead_letter.topic_retention_days, false)
    error_message = "dead_letter.topic_retention_days must be a whole number from 1 to 31, or null (module-standard MS-14.3)."
  }

  validation {
    condition     = var.dead_letter.name_override == null || can(regex("^[A-Za-z][A-Za-z0-9._~+%-]{2,254}$", coalesce(var.dead_letter.name_override, "x")))
    error_message = "dead_letter.name_override must be a valid topic name: 3-255 characters of letters, digits and . _ ~ + % -, starting with a letter."
  }
}

variable "encryption" {
  description = "Customer-managed encryption for the topic and the dead-letter topic. Null kms_key_name uses Google-managed keys. The Pub/Sub service agent needs encrypt and decrypt on the key."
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

variable "deletion_protection" {
  description = "When enabled, Terraform refuses to destroy the topic, its subscriptions and the dead-letter topic (deletion_policy PREVENT). Destroying a subscription drops its backlog."
  type = object({
    enabled = optional(bool, true)
  })
  default  = {}
  nullable = false
}
