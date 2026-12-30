variable "context" {
  description = "Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). Neither resource takes a label or a computed name, so it identifies the module instance only."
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
  description = "Logical name of this web app, unique within the component. Kebab-case. The sign-in configuration is one per project and the key is named by Firebase, so it identifies the module instance only."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null."
  type        = bool
  default     = true
  nullable    = false
}

variable "project_id" {
  description = "Firebase project that signs people in. It must already have Firebase added and the Identity Toolkit and API Keys APIs enabled."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "authorized_domains" {
  description = "Every domain a sign-in may start from or return to, in order, as bare host names. The list is complete: include the project's own <project>.firebaseapp.com, which serves the sign-in handler unless authDomain is another host. Leave localhost out of production."
  type        = list(string)
  nullable    = false

  validation {
    condition     = length(var.authorized_domains) > 0
    error_message = "authorized_domains must name at least one domain."
  }

  validation {
    condition     = alltrue([for d in var.authorized_domains : can(regex("^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$", d))])
    error_message = "authorized_domains entries must be bare lower-case host names: no scheme, port, path or wildcard."
  }
}

variable "browser_key" {
  description = "Restrictions on the API key the page's Firebase config carries. key_id is the id of the key Firebase created with the project (gcloud services api-keys list), adopted by import. allowed_referrers are the pages that may use it, e.g. https://www.example.com/*. allowed_apis are the APIs it may call: sign-in and token refresh by default; add Firestore, Storage or App Check when the page calls them. Required: null leaves the key unmanaged, which means unrestricted unless something else restricts it."
  type = object({
    key_id            = string
    allowed_referrers = list(string)
    allowed_apis      = optional(set(string), ["identitytoolkit.googleapis.com", "securetoken.googleapis.com"])
    display_name      = optional(string, "Browser key (auto created by Firebase)")
  })

  validation {
    condition     = var.browser_key == null || can(regex("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$", var.browser_key.key_id))
    error_message = "browser_key.key_id must be the key's id alone (its UID), not its full resource name and never the key string."
  }

  # The API reads an empty list as "no restriction", so it must never reach the provider.
  validation {
    condition     = var.browser_key == null || try(length(var.browser_key.allowed_referrers) > 0 && length(var.browser_key.allowed_apis) > 0, false)
    error_message = "browser_key.allowed_referrers and allowed_apis must each have an entry; an empty list would leave the key unrestricted."
  }

  validation {
    condition = var.browser_key == null || alltrue([
      for r in try(var.browser_key.allowed_referrers, []) : can(regex("^(https://(\\*\\.)?[a-z0-9-]+(\\.[a-z0-9-]+)+|https?://localhost)(:[0-9]+)?(/.*)?$", r))
    ])
    error_message = "browser_key.allowed_referrers entries must be https:// patterns on a named domain, e.g. https://www.example.com/*. Plain http is accepted for localhost only."
  }

  validation {
    condition = var.browser_key == null || alltrue([
      for a in try(var.browser_key.allowed_apis, []) : can(regex("^[a-z][a-z0-9.-]*\\.googleapis\\.com$", a))
    ])
    error_message = "browser_key.allowed_apis entries must be full API names ending in .googleapis.com (e.g. firestore.googleapis.com)."
  }
}

variable "deletion_protection" {
  description = "When enabled, Terraform refuses to destroy the browser key (deletion_policy PREVENT); without it the page cannot sign anyone in. The sign-in configuration needs no setting: Google cannot delete it, so a destroy only forgets it."
  type = object({
    enabled = optional(bool, true)
  })
  default  = {}
  nullable = false
}
