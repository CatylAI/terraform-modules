variable "context" {
  description = "Who and where, supplied by the calling root: tenant, environment, component, repo, optional labels, allowed_environments and name_prefix (module-standard MS-3). Validated, but not applied: GitHub resources carry no labels and no prefix (ADR-0016)."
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
  description = "Logical name of this instance, unique within the component. Kebab-case. It identifies the module call (for example release-app) and is not sent to GitHub: repositories are named by repositories, verbatim (ADR-0016)."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null."
  type        = bool
  default     = true
  nullable    = false
}

variable "installation_id" {
  description = "Numeric id of the GitHub App installation, the number at the end of the installation's settings URL (.../settings/installations/<id>). The App must already be installed on the provider's owner with access to selected repositories. Required; null is accepted only when enabled = false, so a root can drive both from one optional variable."
  type        = number

  validation {
    condition     = var.installation_id == null ? !var.enabled : try(var.installation_id >= 1 && floor(var.installation_id) == var.installation_id, false)
    error_message = "installation_id must be a positive whole number (the installation's numeric id). It may be null only when enabled = false."
  }
}

variable "repositories" {
  description = "Repositories to attach to the installation, keyed by a stable name you choose (for example { orders = \"orders-service\" }). Each value is a repository name without the owner (orders-service, not acme/orders-service); the owner is the provider's. The key, never the repository name, drives for_each, so a repository created in the same apply can be attached, and renaming a repository is an in-place change of its value (MS-2.6). Additive by default: repositories attached outside this module are left alone. With authoritative.enabled, this map is the installation's whole repository list."
  type        = map(string)
  nullable    = false

  validation {
    condition     = !var.enabled || length(var.repositories) > 0
    error_message = "repositories must name at least one repository while enabled; set enabled = false to attach none."
  }

  validation {
    condition     = alltrue([for k in keys(var.repositories) : length(trimspace(k)) > 0 && trimspace(k) == k])
    error_message = "repositories keys are the stable names you choose and must be non-empty with no leading or trailing whitespace."
  }

  # Values may be unknown at plan time (a repository created in the same apply); each check below
  # then waits for the value rather than failing the plan.
  validation {
    condition     = alltrue([for r in values(var.repositories) : can(regex("^[A-Za-z0-9._-]{1,100}$", r)) && !contains([".", ".."], r)])
    error_message = "repositories values must be repository names without the owner: 1-100 letters, digits, '.', '_' or '-', and not '.' or '..'."
  }

  validation {
    condition     = length(distinct([for r in values(var.repositories) : lower(r)])) == length(var.repositories)
    error_message = "repositories must not name the same repository twice, in any case (GitHub compares names case-insensitively)."
  }
}

variable "authoritative" {
  description = "Opt-in authoritative mode. Off (the default): one additive attachment per repository, and repositories attached elsewhere are left alone. On: one github_app_installation_repositories resource makes repositories the installation's whole list, so every repository attached in the GitHub UI or by another root is removed on the next apply. Use it only where this module call is the installation's single owner. Switching modes in place is a remove-and-add (README)."
  type = object({
    enabled = optional(bool, false)
  })
  default  = {}
  nullable = false
}
