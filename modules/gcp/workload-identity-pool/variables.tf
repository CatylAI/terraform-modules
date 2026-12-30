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
  description = "Logical name of this pool, unique within the component. Kebab-case. The pool id is <prefix>-<name>, where prefix is context.name_prefix or <tenant>-<environment>-<component>; the API limits it to 4-32 characters."
  type        = string
}

variable "enabled" {
  description = "Set false to create nothing. Every output is then null."
  type        = bool
  default     = true
  nullable    = false
}

variable "name_override" {
  description = "Verbatim pool id, only for adopting a pool that predates the naming convention (ADR-0013). Leave null for new pools."
  type        = string
  default     = null
}

variable "project_id" {
  description = "Project that owns the pool."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a GCP project id: 6-30 characters, lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "display_name" {
  description = "Human-readable name shown in the console. Null leaves it unset. At most 32 characters."
  type        = string
  default     = null

  validation {
    condition     = var.display_name == null || length(coalesce(var.display_name, "x")) <= 32
    error_message = "display_name must be at most 32 characters."
  }
}

variable "description" {
  description = "What the pool is for. Null leaves it unset. At most 256 characters."
  type        = string
  default     = null

  validation {
    condition     = var.description == null || length(coalesce(var.description, "x")) <= 256
    error_message = "description must be at most 256 characters."
  }
}

variable "oidc_providers" {
  description = <<-EOT
    OIDC providers in the pool, keyed by provider id (4-32 characters of [a-z0-9-], not starting
    with gcp-). Each provider takes:
      issuer_uri           https URL of the token issuer
      attribute_mapping    Google attribute => CEL expression; must map google.subject
      attribute_condition  CEL expression every token must satisfy; required and non-empty
      allowed_audiences    accepted aud values (at most 10); empty means the provider's own resource name
      jwks_json            the issuer's public JWKS, for an issuer Google cannot reach (a private cluster)
      disabled             stops new token exchanges without deleting the provider
      display_name         name shown in the console, at most 32 characters
    A GitHub Actions issuer (https://token.actions.githubusercontent.com, or an enterprise issuer
    under it) must map attribute.repository_id to assertion.repository_id, and its condition must
    have assertion.repository_owner_id == '<numeric id>', or assertion.repository_owner_id in
    ['<numeric id>', ...] for several owners, as a top-level conjunct: no top-level || or ?:, so no
    other clause can widen it. attribute.repository_owner_id is optional, and maps to
    assertion.repository_owner_id when present. Trust is then pinned to immutable numeric ids, and
    IAM grants name a repository as attribute.repository_id/<id>, which survives a rename.
  EOT
  type = map(object({
    issuer_uri          = string
    attribute_mapping   = map(string)
    attribute_condition = string
    allowed_audiences   = optional(list(string), [])
    jwks_json           = optional(string)
    disabled            = optional(bool, false)
    display_name        = optional(string)
  }))
  nullable = false

  validation {
    condition     = alltrue([for p in values(var.oidc_providers) : can(regex("^https://[A-Za-z0-9.-]+(:[0-9]+)?(/[^\\s?#]*)?$", p.issuer_uri))])
    error_message = "oidc_providers issuer_uri must be an https URL with no query or fragment."
  }

  validation {
    condition     = alltrue([for p in values(var.oidc_providers) : try(length(trimspace(p.attribute_condition)) > 0 && length(p.attribute_condition) <= 4096, false)])
    error_message = "oidc_providers attribute_condition is required and must be non-empty (at most 4096 characters); a provider without one trusts every subject on its issuer."
  }

  validation {
    condition     = alltrue([for p in values(var.oidc_providers) : contains(keys(p.attribute_mapping), "google.subject")])
    error_message = "oidc_providers attribute_mapping must map google.subject; the API requires it for OIDC providers."
  }

  validation {
    condition     = alltrue([for p in values(var.oidc_providers) : alltrue([for k in keys(p.attribute_mapping) : can(regex("^(google\\.[a-z_]+|attribute\\.[a-z0-9_]{1,100})$", k))])])
    error_message = "oidc_providers attribute_mapping keys must be google.<name> or attribute.<name>, where a custom name is 1-100 characters of [a-z0-9_]."
  }

  # The GitHub guards. They match the public issuer and any enterprise issuer under it
  # (https://token.actions.githubusercontent.com/<enterprise>), which carry the same claims.
  validation {
    condition = alltrue([for p in values(var.oidc_providers) :
      !can(regex("^https://token\\.actions\\.githubusercontent\\.com(/|$)", lower(p.issuer_uri))) || (
        can(regex("^\\s*assertion\\.repository_owner_id\\s*$", lookup(p.attribute_mapping, "attribute.repository_owner_id", "assertion.repository_owner_id"))) &&
        can(regex("^\\s*assertion\\.repository_id\\s*$", lookup(p.attribute_mapping, "attribute.repository_id", "")))
      )
    ])
    error_message = "oidc_providers on the GitHub Actions issuer must map attribute.repository_id = assertion.repository_id, and attribute.repository_owner_id, if mapped, = assertion.repository_owner_id; numeric ids survive a rename, owner and repository names do not."
  }

  # A textual check of the condition's shape: the owner-id comparison is a top-level conjunct, and
  # nothing at top level (||, ?:, a comment, a list or map around it) can widen it. The condition is reduced to
  # its top level first: digit-only string literals become <numN>, every other literal <str>, a list
  # of only <numN> becomes <ids>, any other list of literals (or index by one) <list>, and
  # parenthesised groups (innermost first, eight levels) <grp>. It proves the shape, not that the
  # rest of the expression is sound.
  validation {
    condition = alltrue([for p in values(var.oidc_providers) :
      !can(regex("^https://token\\.actions\\.githubusercontent\\.com(/|$)", lower(p.issuer_uri))) || try(
        # Each one-element for binds the condition, reduced so far, to a name.
        alltrue(flatten([for quoted in [
          replace(replace(p.attribute_condition, "/'([0-9]+)'|\"([0-9]+)\"/", "<num$1$2>"), "/'[^']*'|\"[^\"]*\"/", "<str>")
          ] : [for listed in [
            replace(replace(quoted, "/\\[\\s*<num[0-9]+>(\\s*,\\s*<num[0-9]+>)*\\s*\\]/", "<ids>"), "/\\[\\s*<(str|num[0-9]+)>(\\s*,\\s*<(str|num[0-9]+)>)*\\s*\\]/", "<list>")
            ] : [for top in [
              replace(replace(replace(replace(replace(replace(replace(replace(listed,
                "/\\([^()]*\\)/", "<grp>"), "/\\([^()]*\\)/", "<grp>"), "/\\([^()]*\\)/", "<grp>"), "/\\([^()]*\\)/", "<grp>"),
              "/\\([^()]*\\)/", "<grp>"), "/\\([^()]*\\)/", "<grp>"), "/\\([^()]*\\)/", "<grp>"), "/\\([^()]*\\)/", "<grp>")
            ] : can(regex("^(.*&&)?\\s*assertion\\.repository_owner_id\\s*(==\\s*<num[0-9]+>|in\\s*<ids>)\\s*(&&.*)?$", top)) &&
            !can(regex("\\|\\||[?(\\[{]", top)) &&
            # Before groups are reduced: a comment inside one can hide its closing parenthesis.
            !strcontains(quoted, "//")
        ]]])) &&
        # No escaped or triple quote, which would misplace where a literal ends, and no text that
        # already looks like a reduction marker.
        !can(regex("\\\\['\"]|'''|\"\"\"|<(num[0-9]+|ids|list|str|grp)>", p.attribute_condition)),
        false
      )
    ])
    error_message = "oidc_providers on the GitHub Actions issuer must have assertion.repository_owner_id == '<numeric id>', or assertion.repository_owner_id in ['<numeric id>', ...], in attribute_condition as a top-level conjunct (joined by && only), with no top-level || or ?:, no comment, no escaped or triple quote, no list or map other than a list of literals, and at most 8 levels of parentheses."
  }

  validation {
    condition     = alltrue([for p in values(var.oidc_providers) : p.display_name == null || length(coalesce(p.display_name, "x")) <= 32])
    error_message = "oidc_providers display_name must be at most 32 characters."
  }

  validation {
    condition     = alltrue([for p in values(var.oidc_providers) : length(p.allowed_audiences) <= 10 && alltrue([for a in p.allowed_audiences : length(a) > 0 && length(a) <= 256])])
    error_message = "oidc_providers allowed_audiences takes at most 10 audiences of 1-256 characters each."
  }

  validation {
    condition     = alltrue([for p in values(var.oidc_providers) : p.jwks_json == null || try(length(jsondecode(coalesce(p.jwks_json, "{}")).keys) > 0, false)])
    error_message = "oidc_providers jwks_json must be a JWKS document: JSON with a non-empty keys array."
  }
}

variable "deletion_protection" {
  description = "When enabled, Terraform refuses to destroy the pool (deletion_policy PREVENT). Providers are not protected unless providers is true, so by default removing one from oidc_providers revokes its trust in one apply. Set providers = true where losing a provider by mistake would lock out CI. A provider's disabled is the immediate stop either way."
  type = object({
    enabled   = optional(bool, true)
    providers = optional(bool, false)
  })
  default  = {}
  nullable = false

  validation {
    condition     = var.deletion_protection.enabled || !var.deletion_protection.providers
    error_message = "deletion_protection.providers needs deletion_protection.enabled: a protected provider also blocks deleting its pool."
  }
}
