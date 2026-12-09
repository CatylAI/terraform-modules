module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-secret"
  name_override = var.name_override
}

# The module creates the container and its access bindings, never a version: no payload ever
# enters plan or state (ADR-0006, MS-6.2). Seeding a value is a separate step outside Terraform.

locals {
  access_members = var.enabled ? { for pair in flatten([
    for key, binding in var.access : [
      # Keyed by the caller's member name, never the member string: a principal created in the
      # same apply is unknown at plan time (MS-2.6). tests/same_apply.tftest.hcl holds this.
      for member_key, member in binding.members : { key = "${key}/${member_key}", role = binding.role, member = member }
    ]
  ]) : pair.key => { role = pair.role, member = pair.member } } : {}
}

resource "google_secret_manager_secret" "this" {
  count = var.enabled ? 1 : 0

  project             = var.project_id
  secret_id           = module.context.name
  labels              = module.context.labels
  version_destroy_ttl = var.version_destroy_ttl
  deletion_policy     = var.deletion_protection.enabled ? "PREVENT" : "DELETE"

  # Rotation sends a reminder to the topic; a rotator subscribed to it adds the new version.
  dynamic "rotation" {
    for_each = var.rotation.enabled ? [var.rotation] : []
    content {
      rotation_period    = rotation.value.period
      next_rotation_time = rotation.value.next_rotation_time
    }
  }

  dynamic "topics" {
    for_each = var.rotation.enabled ? [var.rotation.topic_id] : []
    content {
      name = topics.value
    }
  }

  replication {
    dynamic "auto" {
      for_each = length(var.replication.locations) == 0 ? [var.encryption] : []
      content {
        dynamic "customer_managed_encryption" {
          for_each = auto.value.kms_key_name == null ? [] : [auto.value.kms_key_name]
          content {
            kms_key_name = customer_managed_encryption.value
          }
        }
      }
    }

    dynamic "user_managed" {
      for_each = length(var.replication.locations) == 0 ? [] : [var.replication.locations]
      content {
        dynamic "replicas" {
          for_each = user_managed.value
          content {
            location = replicas.key
            dynamic "customer_managed_encryption" {
              for_each = replicas.value.kms_key_name == null ? [] : [replicas.value.kms_key_name]
              content {
                kms_key_name = customer_managed_encryption.value
              }
            }
          }
        }
      }
    }
  }

  lifecycle {
    # Secret Manager advances next_rotation_time after every reminder; a plan must not set it back.
    ignore_changes = [rotation[0].next_rotation_time]

    precondition {
      condition     = can(regex("^[A-Za-z0-9_-]{1,255}$", module.context.name))
      error_message = "The secret id must be 1-255 characters of letters, digits, '-' and '_'. When adopting an existing container, set name_override to its id (ADR-0013)."
    }
  }
}

# Every binding is a single IAM member, so the module adds grants and never takes over (or
# removes) a binding it did not create.
resource "google_secret_manager_secret_iam_member" "access" {
  for_each = local.access_members

  project   = var.project_id
  secret_id = google_secret_manager_secret.this[0].secret_id
  role      = each.value.role
  member    = each.value.member
}
