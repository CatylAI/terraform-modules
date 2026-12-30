mock_provider "google" {}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name             = "ledger"
  project_id       = "acme-uat"
  location         = "us-east1"
  backup_schedules = {}
}

run "secure_defaults" {
  command = plan

  assert {
    condition     = google_firestore_database.this[0].name == "acme-uat-orders-ledger"
    error_message = "the database id must follow <tenant>-<environment>-<component>-<name>."
  }
  assert {
    condition     = google_firestore_database.this[0].project == "acme-uat" && google_firestore_database.this[0].location_id == "us-east1"
    error_message = "project and location must come from the inputs."
  }
  assert {
    condition     = google_firestore_database.this[0].type == "FIRESTORE_NATIVE"
    error_message = "the database must be in native mode."
  }
  assert {
    condition     = google_firestore_database.this[0].delete_protection_state == "DELETE_PROTECTION_ENABLED"
    error_message = "the API must refuse to delete the database by default."
  }
  assert {
    condition     = google_firestore_database.this[0].deletion_policy == "PREVENT"
    error_message = "Terraform must refuse to destroy the database by default."
  }
  assert {
    condition     = google_firestore_database.this[0].point_in_time_recovery_enablement == "POINT_IN_TIME_RECOVERY_ENABLED"
    error_message = "point-in-time recovery must be on by default."
  }
  assert {
    condition     = length(google_firestore_database.this[0].cmek_config) == 0
    error_message = "customer-managed encryption must be absent by default."
  }
  assert {
    condition     = length(google_firestore_backup_schedule.daily) == 0 && length(google_firestore_backup_schedule.weekly) == 0
    error_message = "backup_schedules = {} must take no backups."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled          = false
    backup_schedules = { daily = { retention_days = 7 }, weekly = { day = "SUNDAY", retention_days = 98 } }
  }

  assert {
    condition     = length(google_firestore_database.this) == 0 && length(google_firestore_backup_schedule.daily) == 0 && length(google_firestore_backup_schedule.weekly) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = output.name == null && output.id == null && output.location == null
    error_message = "outputs must be null when disabled."
  }
}

run "name_prefix_replaces_the_convention_prefix" {
  command = plan
  variables {
    context = { tenant = "acme", environment = "uat", component = "orders", repo = "orders-service", name_prefix = "acme-shop" }
  }

  assert {
    condition     = google_firestore_database.this[0].name == "acme-shop-ledger"
    error_message = "context.name_prefix must replace the computed prefix."
  }
}

# The provider's defaults for a raw default database, attribute by attribute: these inputs plan a
# move and nothing else (README, "Adopting an existing database").
run "adopts_the_default_database_unchanged" {
  command = plan
  variables {
    name_override          = "(default)"
    point_in_time_recovery = { enabled = false }
    deletion_protection    = { abandon_on_destroy = true }
  }

  assert {
    condition     = google_firestore_database.this[0].name == "(default)" && output.name == "(default)"
    error_message = "name_override must be used verbatim."
  }
  assert {
    condition     = google_firestore_database.this[0].point_in_time_recovery_enablement == "POINT_IN_TIME_RECOVERY_DISABLED"
    error_message = "point-in-time recovery must be switchable off."
  }
  assert {
    condition     = google_firestore_database.this[0].deletion_policy == "ABANDON" && google_firestore_database.this[0].delete_protection_state == "DELETE_PROTECTION_ENABLED"
    error_message = "abandon_on_destroy must set ABANDON and leave the API's delete protection on."
  }
}

run "protection_can_be_switched_off" {
  command = plan
  variables { deletion_protection = { enabled = false } }

  assert {
    condition     = google_firestore_database.this[0].deletion_policy == "DELETE" && google_firestore_database.this[0].delete_protection_state == "DELETE_PROTECTION_DISABLED"
    error_message = "with protection off, both locks must open, so a scratch database can be destroyed."
  }
  assert {
    condition     = google_firestore_database.this[0].point_in_time_recovery_enablement == "POINT_IN_TIME_RECOVERY_ENABLED"
    error_message = "unrelated defaults must survive another override."
  }
}

run "complete_configuration" {
  command = plan
  variables {
    backup_schedules = { daily = { retention_days = 7 }, weekly = { day = "SUNDAY", retention_days = 98 } }
    encryption       = { kms_key_name = "projects/acme-uat/locations/us-east1/keyRings/data/cryptoKeys/firestore" }
  }

  assert {
    condition     = google_firestore_backup_schedule.daily[0].retention == "604800s" && length(google_firestore_backup_schedule.daily[0].daily_recurrence) == 1
    error_message = "the daily schedule must keep each backup for its retention_days."
  }
  assert {
    condition     = google_firestore_backup_schedule.weekly[0].retention == "8467200s" && google_firestore_backup_schedule.weekly[0].weekly_recurrence[0].day == "SUNDAY"
    error_message = "the weekly schedule must run on its day and keep each backup for its retention_days."
  }
  assert {
    condition     = google_firestore_backup_schedule.daily[0].database == "acme-uat-orders-ledger" && google_firestore_backup_schedule.weekly[0].database == "acme-uat-orders-ledger"
    error_message = "schedules must back up this database, not the provider's default one."
  }
  assert {
    condition     = google_firestore_database.this[0].cmek_config[0].kms_key_name == "projects/acme-uat/locations/us-east1/keyRings/data/cryptoKeys/firestore"
    error_message = "CMEK must be set when kms_key_name is given."
  }
}

run "rejects_zero_backup_retention" {
  command = plan
  variables { backup_schedules = { daily = { retention_days = 0 } } }
  expect_failures = [var.backup_schedules]
}

run "rejects_backup_retention_over_14_weeks" {
  command = plan
  variables { backup_schedules = { weekly = { day = "SUNDAY", retention_days = 99 } } }
  expect_failures = [var.backup_schedules]
}

run "rejects_unknown_backup_day" {
  command = plan
  variables { backup_schedules = { weekly = { day = "Sunday", retention_days = 7 } } }
  expect_failures = [var.backup_schedules]
}

run "rejects_abandon_while_unprotected" {
  command = plan
  variables { deletion_protection = { enabled = false, abandon_on_destroy = true } }
  expect_failures = [var.deletion_protection]
}

run "rejects_uppercase_location" {
  command = plan
  variables { location = "US-EAST1" }
  expect_failures = [var.location]
}

run "rejects_bad_project_id" {
  command = plan
  variables { project_id = "Acme_UAT" }
  expect_failures = [var.project_id]
}

run "rejects_short_kms_key_name" {
  command = plan
  variables { encryption = { kms_key_name = "firestore" } }
  expect_failures = [var.encryption]
}

run "rejects_overlong_name" {
  command = plan
  variables { name = "a-database-name-that-runs-well-past-the-sixty-three-character-limit" }
  expect_failures = [google_firestore_database.this]
}
