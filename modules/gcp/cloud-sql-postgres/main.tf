module "context" {
  source = "../../_internal/context"

  context       = var.context
  name          = var.name
  module        = "gcp-cloud-sql-postgres"
  name_override = var.name_override
}

locals {
  protected       = var.deletion_protection.enabled
  deletion_policy = local.protected ? "PREVENT" : "DELETE"

  # CIS PostgreSQL logging and pgAudit flags are written as blocks below so scanners can see them;
  # database_flags overrides their values, and its other flags are added after them.
  logged_flags = ["log_checkpoints", "log_connections", "log_disconnections", "log_lock_waits", "log_temp_files", "cloudsql.enable_pgaudit", "pgaudit.log"]
  extra_flags  = { for k, v in var.database_flags : k => v if !contains(local.logged_flags, k) }
  pgaudit_on   = lookup(var.database_flags, "cloudsql.enable_pgaudit", "on") == "on"

  # Postgres IAM user names: a service account drops the .gserviceaccount.com suffix; users and
  # groups use the full email.
  iam_users = var.enabled ? {
    for key, u in var.iam_users : key => {
      email          = split(":", u.member)[1]
      kind           = split(":", u.member)[0]
      database_roles = u.database_roles
      name           = trimsuffix(split(":", u.member)[1], ".gserviceaccount.com")
    }
  } : {}

  user_type = {
    serviceAccount = "CLOUD_IAM_SERVICE_ACCOUNT"
    user           = "CLOUD_IAM_USER"
    group          = "CLOUD_IAM_GROUP"
  }
}

resource "google_sql_database_instance" "this" {
  count = var.enabled ? 1 : 0

  project             = var.project_id
  name                = module.context.name
  region              = var.region
  database_version    = var.database_version
  encryption_key_name = var.encryption.kms_key_name
  deletion_protection = local.protected
  deletion_policy     = local.deletion_policy

  # No root_password: the built-in postgres user has none and cannot log in with a password.
  # The break-glass path sets one through the write-only argument, never stored (ADR-0006).
  root_password_wo         = var.break_glass_root_password
  root_password_wo_version = var.break_glass_version

  settings {
    tier                        = var.tier
    edition                     = var.edition
    availability_type           = var.availability_type
    activation_policy           = var.running ? "ALWAYS" : "NEVER"
    disk_type                   = var.disk.type
    disk_size                   = var.disk.size_gb
    disk_autoresize             = var.disk.autoresize
    disk_autoresize_limit       = var.disk.autoresize_limit_gb
    deletion_protection_enabled = local.protected
    retain_backups_on_delete    = true
    connector_enforcement       = var.require_connector ? "REQUIRED" : "NOT_REQUIRED"
    user_labels                 = module.context.labels

    ip_configuration {
      ipv4_enabled       = false
      private_network    = var.network.id
      allocated_ip_range = var.network.allocated_ip_range
      ssl_mode           = "ENCRYPTED_ONLY"
    }

    backup_configuration {
      enabled                        = var.backup.enabled
      start_time                     = var.backup.start_time
      point_in_time_recovery_enabled = var.backup.point_in_time_recovery
      transaction_log_retention_days = var.backup.transaction_log_retention_days
      location                       = var.backup.location

      backup_retention_settings {
        retained_backups = var.backup.retained_backups
        retention_unit   = "COUNT"
      }
    }

    # A last backup when the instance is deleted, kept for retention_days after the deletion.
    final_backup_config {
      enabled        = var.final_backup.enabled
      retention_days = var.final_backup.enabled ? var.final_backup.retention_days : null
    }

    maintenance_window {
      day          = var.maintenance_window.day
      hour         = var.maintenance_window.hour
      update_track = var.maintenance_window.update_track
    }

    insights_config {
      query_insights_enabled  = var.query_insights.enabled
      query_string_length     = var.query_insights.query_string_length
      record_application_tags = var.query_insights.record_application_tags
      record_client_address   = var.query_insights.record_client_address
    }

    database_flags {
      name  = "cloudsql.iam_authentication"
      value = "on"
    }
    database_flags {
      name  = "log_checkpoints"
      value = lookup(var.database_flags, "log_checkpoints", "on")
    }
    database_flags {
      name  = "log_connections"
      value = lookup(var.database_flags, "log_connections", "on")
    }
    database_flags {
      name  = "log_disconnections"
      value = lookup(var.database_flags, "log_disconnections", "on")
    }
    database_flags {
      name  = "log_lock_waits"
      value = lookup(var.database_flags, "log_lock_waits", "on")
    }
    database_flags {
      name  = "log_temp_files"
      value = lookup(var.database_flags, "log_temp_files", "0")
    }

    # pgAudit writes Data Access audit logs: schema (DDL) and role changes by default.
    database_flags {
      name  = "cloudsql.enable_pgaudit"
      value = local.pgaudit_on ? "on" : "off"
    }
    dynamic "database_flags" {
      for_each = local.pgaudit_on ? [lookup(var.database_flags, "pgaudit.log", "ddl,role")] : []
      content {
        name  = "pgaudit.log"
        value = database_flags.value
      }
    }

    dynamic "database_flags" {
      for_each = local.extra_flags
      content {
        name  = database_flags.key
        value = database_flags.value
      }
    }
  }

  lifecycle {
    # Autoresize grows the disk; a later plan must not try to shrink it back to size_gb.
    ignore_changes = [settings[0].disk_size]

    precondition {
      condition     = can(regex("^[a-z]([-a-z0-9]{0,60}[a-z0-9])?$", module.context.name))
      error_message = "The instance name must be at most 62 characters of lowercase letters, digits and hyphens, starting with a letter and not ending with a hyphen. Shorten name or context.component, or set a shorter context.name_prefix. When adopting an existing instance, set name_override to its name (ADR-0013)."
    }

    # Referencing the connection orders creation after the private services peering exists.
    precondition {
      condition     = var.network.private_services_connection_id == null || try(length(var.network.private_services_connection_id) > 0, true)
      error_message = "network.private_services_connection_id must be null or the id of the private services connection."
    }
  }
}

resource "google_sql_database" "this" {
  for_each = var.enabled ? var.databases : {}

  project         = var.project_id
  instance        = google_sql_database_instance.this[0].name
  name            = each.key
  charset         = each.value.charset
  collation       = each.value.collation
  deletion_policy = local.deletion_policy
}

resource "google_sql_user" "iam" {
  for_each = local.iam_users

  project        = var.project_id
  instance       = google_sql_database_instance.this[0].name
  name           = each.value.name
  type           = local.user_type[each.value.kind]
  database_roles = each.value.database_roles
}
