module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-artifact-registry-repo"
  name_override = var.name_override
}

locals {
  day = 86400

  # Cleanup policies, keyed by the API's policy id. KEEP wins over DELETE, so the newest versions of
  # each image survive whatever the DELETE policies match.
  cleanup_policies = var.cleanup.enabled ? merge(
    {
      delete-untagged = {
        action     = "DELETE"
        tag_state  = "UNTAGGED"
        older_than = "${var.cleanup.untagged_older_than_days * local.day}s"
        keep_count = null
      }
    },
    var.cleanup.keep_most_recent == 0 ? {} : {
      keep-most-recent = {
        action     = "KEEP"
        tag_state  = null
        older_than = null
        keep_count = var.cleanup.keep_most_recent
      }
    },
    !var.cleanup.delete_old_tagged ? {} : {
      delete-old-tagged = {
        action     = "DELETE"
        tag_state  = "TAGGED"
        older_than = "${var.cleanup.tagged_older_than_days * local.day}s"
        keep_count = null
      }
    },
  ) : {}

  access_members = var.enabled ? { for pair in flatten([
    for key, binding in var.access : [
      # Keyed by the caller's member name, never the member string: a principal created in the
      # same apply is unknown at plan time (MS-2.6). tests/same_apply.tftest.hcl holds this.
      for member_key, member in binding.members : { key = "${key}/${member_key}", role = binding.role, member = member }
    ]
  ]) : pair.key => { role = pair.role, member = pair.member } } : {}

  # The name each public registry goes by in the API.
  remote_presets = { docker-hub = "DOCKER_HUB" }
}

# Container images only: one Docker-format repository, standard or (remote.enabled) a pull-through
# cache of one upstream registry.
resource "google_artifact_registry_repository" "this" {
  count = var.enabled ? 1 : 0

  project                = var.project_id
  location               = var.location
  repository_id          = module.context.name
  description            = var.description
  format                 = "DOCKER"
  mode                   = var.remote.enabled ? "REMOTE_REPOSITORY" : "STANDARD_REPOSITORY"
  labels                 = module.context.labels
  kms_key_name           = var.encryption.kms_key_name
  cleanup_policy_dry_run = var.cleanup.dry_run
  deletion_policy        = var.deletion_protection.enabled ? "PREVENT" : "DELETE"

  # Tag immutability is a push setting; nobody pushes to a cache, and its tags follow the upstream.
  dynamic "docker_config" {
    for_each = var.remote.enabled ? [] : [var.immutable_tags]
    content {
      immutable_tags = docker_config.value
    }
  }

  dynamic "remote_repository_config" {
    for_each = var.remote.enabled ? [var.remote] : []
    content {
      description = "Pull-through cache of ${coalesce(remote_repository_config.value.uri, remote_repository_config.value.preset)}"

      docker_repository {
        public_repository = remote_repository_config.value.uri == null ? local.remote_presets[remote_repository_config.value.preset] : null

        dynamic "custom_repository" {
          for_each = remote_repository_config.value.uri == null ? [] : [remote_repository_config.value.uri]
          content {
            uri = custom_repository.value
          }
        }
      }

      dynamic "upstream_credentials" {
        for_each = remote_repository_config.value.credentials == null ? [] : [remote_repository_config.value.credentials]
        content {
          username_password_credentials {
            username                = upstream_credentials.value.username
            password_secret_version = upstream_credentials.value.password_secret_version
          }
        }
      }
    }
  }

  # INHERITED follows the project's scanning setting; scanning runs once the root enables
  # containerscanning.googleapis.com. DISABLED opts this repository out. Without the block the
  # provider keeps whatever the live repository has.
  dynamic "vulnerability_scanning_config" {
    for_each = var.vulnerability_scanning.managed ? [var.vulnerability_scanning.enabled ? "INHERITED" : "DISABLED"] : []
    content {
      enablement_config = vulnerability_scanning_config.value
    }
  }

  dynamic "cleanup_policies" {
    for_each = local.cleanup_policies
    content {
      id     = cleanup_policies.key
      action = cleanup_policies.value.action

      dynamic "condition" {
        for_each = cleanup_policies.value.action == "DELETE" ? [cleanup_policies.value] : []
        content {
          tag_state  = condition.value.tag_state
          older_than = condition.value.older_than
        }
      }

      dynamic "most_recent_versions" {
        for_each = cleanup_policies.value.action == "KEEP" ? [cleanup_policies.value] : []
        content {
          keep_count = most_recent_versions.value.keep_count
        }
      }
    }
  }

  lifecycle {
    precondition {
      condition     = can(regex("^[a-z]([a-z0-9-]{0,61}[a-z0-9])?$", module.context.name))
      error_message = "The repository id must be at most 63 characters of lowercase letters, digits and hyphens, starting with a letter and not ending with a hyphen. Shorten name or context.component, or set a shorter context.name_prefix. When adopting an existing repository, set name_override to its id (ADR-0013)."
    }
  }
}

# Every binding is a single IAM member, so the module adds grants and never takes over (or
# removes) a binding it did not create.
resource "google_artifact_registry_repository_iam_member" "access" {
  for_each = local.access_members

  project    = var.project_id
  location   = var.location
  repository = google_artifact_registry_repository.this[0].name
  role       = each.value.role
  member     = each.value.member
}
