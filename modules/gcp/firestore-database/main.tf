# A Firestore database takes no labels (google 8.x), so only the context's name is used.
module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-firestore-database"
  name_override = var.name_override
}

resource "google_firestore_database" "this" {
  count = var.enabled ? 1 : 0

  project     = var.project_id
  name        = module.context.name
  location_id = var.location
  type        = "FIRESTORE_NATIVE"

  point_in_time_recovery_enablement = var.point_in_time_recovery.enabled ? "POINT_IN_TIME_RECOVERY_ENABLED" : "POINT_IN_TIME_RECOVERY_DISABLED"

  # Two locks: the API refuses a delete from anyone, and Terraform refuses a destroy. Unset,
  # deletion_policy is ABANDON for this resource: removing the call would quietly drop the database
  # from state and leave it unmanaged.
  delete_protection_state = var.deletion_protection.enabled ? "DELETE_PROTECTION_ENABLED" : "DELETE_PROTECTION_DISABLED"
  deletion_policy         = var.deletion_protection.enabled ? (var.deletion_protection.abandon_on_destroy ? "ABANDON" : "PREVENT") : "DELETE"

  dynamic "cmek_config" {
    for_each = var.encryption.kms_key_name == null ? [] : [var.encryption]
    content {
      kms_key_name = cmek_config.value.kms_key_name
    }
  }

  lifecycle {
    precondition {
      condition     = module.context.name == "(default)" || can(regex("^[a-z][a-z0-9-]{2,61}[a-z0-9]$", module.context.name))
      error_message = "The database id must be 4-63 characters of lowercase letters, digits and hyphens, starting with a letter and not ending with a hyphen. Shorten name or component."
    }
  }
}

resource "google_firestore_backup_schedule" "daily" {
  count = var.enabled && var.backup_schedules.daily != null ? 1 : 0

  project   = var.project_id
  database  = google_firestore_database.this[0].name
  retention = "${var.backup_schedules.daily.retention_days * 86400}s"

  daily_recurrence {}
}

resource "google_firestore_backup_schedule" "weekly" {
  count = var.enabled && var.backup_schedules.weekly != null ? 1 : 0

  project   = var.project_id
  database  = google_firestore_database.this[0].name
  retention = "${var.backup_schedules.weekly.retention_days * 86400}s"

  weekly_recurrence {
    day = var.backup_schedules.weekly.day
  }
}
