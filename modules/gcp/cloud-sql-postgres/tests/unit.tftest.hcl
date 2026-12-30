# The outputs are read at plan time, so computed values get realistic values during plan rather than
# the mock's random strings (or unknowns).
mock_provider "google" {
  mock_resource "google_sql_database_instance" {
    override_during = plan
    defaults = {
      connection_name    = "acme-uat:us-east1:acme-uat-orders-main"
      private_ip_address = "10.40.0.3"
      self_link          = "https://sqladmin.googleapis.com/sql/v1beta4/projects/acme-uat/instances/acme-uat-orders-main"
    }
  }
}

variables {
  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "main"
  project_id = "acme-uat"
  region     = "us-east1"
  network = {
    id                             = "projects/acme-uat/global/networks/acme-uat-orders-main"
    private_services_connection_id = "projects/acme-uat/global/networks/acme-uat-orders-main:servicenetworking.googleapis.com"
  }
}

run "instance_secure_defaults" {
  command = plan

  assert {
    condition     = google_sql_database_instance.this[0].name == "acme-uat-orders-main" && google_sql_database_instance.this[0].project == "acme-uat" && google_sql_database_instance.this[0].region == "us-east1"
    error_message = "instance name must follow <tenant>-<environment>-<component>-<name>, in project_id and region."
  }
  assert {
    condition     = google_sql_database_instance.this[0].database_version == "POSTGRES_17" && google_sql_database_instance.this[0].settings[0].edition == "ENTERPRISE" && google_sql_database_instance.this[0].settings[0].tier == "db-custom-1-3840"
    error_message = "the default is PostgreSQL 17 on ENTERPRISE with one dedicated vCPU."
  }
  assert {
    condition     = google_sql_database_instance.this[0].root_password == null
    error_message = "the built-in postgres user must get no password."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].availability_type == "REGIONAL"
    error_message = "availability spans two zones by default (MS-5.5, ADR-0021)."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].user_labels["module"] == "gcp-cloud-sql-postgres" && google_sql_database_instance.this[0].settings[0].user_labels["managed-by"] == "terraform"
    error_message = "labels must be applied to the instance (MS-3.4)."
  }
}

run "network_is_private_only" {
  command = plan

  assert {
    condition     = google_sql_database_instance.this[0].settings[0].ip_configuration[0].ipv4_enabled == false
    error_message = "the instance must have no public address."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].ip_configuration[0].private_network == "projects/acme-uat/global/networks/acme-uat-orders-main"
    error_message = "the instance must take its private address in var.network."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].ip_configuration[0].ssl_mode == "ENCRYPTED_ONLY"
    error_message = "connections must be encrypted."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].connector_enforcement == "REQUIRED"
    error_message = "connections must go through the Auth Proxy or a connector by default."
  }
}

run "iam_authentication_always_on" {
  command = plan
  variables {
    database_flags = { "log_min_duration_statement" = "500" }
  }

  assert {
    condition     = length([for f in google_sql_database_instance.this[0].settings[0].database_flags : f if f.name == "cloudsql.iam_authentication" && f.value == "on"]) == 1
    error_message = "cloudsql.iam_authentication must be on."
  }
  assert {
    condition     = length([for f in google_sql_database_instance.this[0].settings[0].database_flags : f if f.name == "log_min_duration_statement" && f.value == "500"]) == 1
    error_message = "extra flags must be passed through."
  }
}

run "break_glass_password_is_write_only" {
  command = plan
  variables {
    break_glass_root_password = "example-only-not-a-secret"
    break_glass_version       = 1
  }

  assert {
    condition     = tostring(google_sql_database_instance.this[0].root_password_wo_version) == "1" && google_sql_database_instance.this[0].root_password == null
    error_message = "the break-glass password must go through root_password_wo, versioned, never root_password."
  }
}

run "logging_flags_default" {
  command = plan

  assert {
    condition     = length([for f in google_sql_database_instance.this[0].settings[0].database_flags : f if contains(["log_checkpoints", "log_connections", "log_disconnections", "log_lock_waits"], f.name) && f.value == "on"]) == 4
    error_message = "checkpoint, connection, disconnection and lock-wait logging must be on by default."
  }
  assert {
    condition     = length([for f in google_sql_database_instance.this[0].settings[0].database_flags : f if f.name == "log_temp_files" && f.value == "0"]) == 1
    error_message = "every temporary file must be logged by default."
  }
}

run "logging_flags_overridable" {
  command = plan
  variables {
    database_flags = { log_connections = "off" }
  }

  assert {
    condition     = length([for f in google_sql_database_instance.this[0].settings[0].database_flags : f if f.name == "log_connections" && f.value == "off"]) == 1 && length(google_sql_database_instance.this[0].settings[0].database_flags) == 8
    error_message = "database_flags must override a default flag without duplicating it."
  }
}

run "pgaudit_default" {
  command = plan

  assert {
    condition     = length([for f in google_sql_database_instance.this[0].settings[0].database_flags : f if f.name == "cloudsql.enable_pgaudit" && f.value == "on"]) == 1
    error_message = "pgAudit must be on by default."
  }
  assert {
    condition     = length([for f in google_sql_database_instance.this[0].settings[0].database_flags : f if f.name == "pgaudit.log" && f.value == "ddl,role"]) == 1
    error_message = "pgAudit must log schema and role changes by default."
  }
}

run "pgaudit_log_overridable" {
  command = plan
  variables {
    database_flags = { "pgaudit.log" = "ddl,role,write" }
  }

  assert {
    condition     = length([for f in google_sql_database_instance.this[0].settings[0].database_flags : f if f.name == "pgaudit.log"]) == 1 && length([for f in google_sql_database_instance.this[0].settings[0].database_flags : f if f.name == "pgaudit.log" && f.value == "ddl,role,write"]) == 1
    error_message = "database_flags must override pgaudit.log without duplicating it."
  }
}

run "pgaudit_can_be_turned_off" {
  command = plan
  variables {
    database_flags = { "cloudsql.enable_pgaudit" = "off" }
  }

  assert {
    condition     = length([for f in google_sql_database_instance.this[0].settings[0].database_flags : f if f.name == "cloudsql.enable_pgaudit" && f.value == "off"]) == 1 && length([for f in google_sql_database_instance.this[0].settings[0].database_flags : f if f.name == "pgaudit.log"]) == 0
    error_message = "cloudsql.enable_pgaudit = off must turn pgAudit off and drop pgaudit.log."
  }
}

run "backup_defaults" {
  command = plan

  assert {
    condition     = google_sql_database_instance.this[0].settings[0].backup_configuration[0].enabled == true && google_sql_database_instance.this[0].settings[0].backup_configuration[0].start_time == "03:00"
    error_message = "daily backups at 03:00 UTC are on by default."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].backup_configuration[0].point_in_time_recovery_enabled == true && google_sql_database_instance.this[0].settings[0].backup_configuration[0].transaction_log_retention_days == 7
    error_message = "point-in-time recovery with 7 days of logs is on by default."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].backup_configuration[0].backup_retention_settings[0].retained_backups == 14 && google_sql_database_instance.this[0].settings[0].backup_configuration[0].backup_retention_settings[0].retention_unit == "COUNT"
    error_message = "14 daily backups are retained by default."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].retain_backups_on_delete == true
    error_message = "backups must outlive the instance."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].final_backup_config[0].enabled == true && google_sql_database_instance.this[0].settings[0].final_backup_config[0].retention_days == 30
    error_message = "a final backup is taken on deletion and kept 30 days by default."
  }
}

run "running_by_default" {
  command = plan

  assert {
    condition     = google_sql_database_instance.this[0].settings[0].activation_policy == "ALWAYS"
    error_message = "the instance runs by default."
  }
}

run "can_be_stopped" {
  command = plan
  variables { running = false }

  assert {
    condition     = google_sql_database_instance.this[0].settings[0].activation_policy == "NEVER"
    error_message = "running = false must stop the instance."
  }
}

run "zonal_override" {
  command = plan
  variables {
    availability_type = "ZONAL"
    backup            = { enabled = false, point_in_time_recovery = false }
    final_backup      = { enabled = false }
  }

  assert {
    condition     = google_sql_database_instance.this[0].settings[0].availability_type == "ZONAL" && google_sql_database_instance.this[0].settings[0].backup_configuration[0].enabled == false
    error_message = "a non-production root can set ZONAL, and only then turn backups off."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].final_backup_config[0].enabled == false && google_sql_database_instance.this[0].settings[0].final_backup_config[0].retention_days == null
    error_message = "final_backup.enabled = false must turn the final backup off."
  }
}

run "operations_defaults" {
  command = plan

  assert {
    condition     = google_sql_database_instance.this[0].settings[0].maintenance_window[0].day == 7 && google_sql_database_instance.this[0].settings[0].maintenance_window[0].hour == 4 && google_sql_database_instance.this[0].settings[0].maintenance_window[0].update_track == "stable"
    error_message = "maintenance is Sunday 04:00 UTC on the stable track by default."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].insights_config[0].query_insights_enabled == true && google_sql_database_instance.this[0].settings[0].insights_config[0].record_client_address == false && google_sql_database_instance.this[0].settings[0].insights_config[0].query_string_length == 1024
    error_message = "Query Insights is on without client addresses by default."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].disk_type == "PD_SSD" && google_sql_database_instance.this[0].settings[0].disk_size == 10 && google_sql_database_instance.this[0].settings[0].disk_autoresize == true && google_sql_database_instance.this[0].settings[0].disk_autoresize_limit == 0
    error_message = "the disk starts at 10 GB SSD and autoresizes without limit by default."
  }
}

run "deletion_protection_default" {
  command = plan
  variables {
    databases = { orders = {} }
  }

  assert {
    condition     = google_sql_database_instance.this[0].deletion_protection == true && google_sql_database_instance.this[0].deletion_policy == "PREVENT" && google_sql_database_instance.this[0].settings[0].deletion_protection_enabled == true
    error_message = "the instance must be deletion-protected in Terraform and in Google Cloud by default."
  }
  assert {
    condition     = google_sql_database.this["orders"].deletion_policy == "PREVENT"
    error_message = "databases must be deletion-protected by default."
  }
}

run "databases" {
  command = plan
  variables {
    databases = { orders = {}, audit = { collation = "C" } }
  }

  assert {
    condition     = google_sql_database.this["orders"].name == "orders" && google_sql_database.this["orders"].instance == "acme-uat-orders-main" && google_sql_database.this["orders"].charset == "UTF8" && google_sql_database.this["orders"].collation == "en_US.UTF8"
    error_message = "a database is created by name on the instance, UTF8 with en_US.UTF8 collation by default."
  }
  assert {
    condition     = google_sql_database.this["audit"].collation == "C"
    error_message = "collation must be passed through."
  }
  assert {
    condition     = output.database_names == tolist(["audit", "orders"])
    error_message = "database_names must list the databases, sorted."
  }
}

run "iam_users" {
  command = plan
  variables {
    iam_users = {
      app      = { member = "serviceAccount:orders-app@acme-uat.iam.gserviceaccount.com" }
      migrator = { member = "serviceAccount:orders-migrate@acme-uat.iam.gserviceaccount.com", database_roles = ["cloudsqlsuperuser"] }
      oncall   = { member = "user:oncall@example.com" }
      dbas     = { member = "group:dbas@example.com" }
    }
  }

  assert {
    condition     = google_sql_user.iam["app"].name == "orders-app@acme-uat.iam" && google_sql_user.iam["app"].type == "CLOUD_IAM_SERVICE_ACCOUNT" && google_sql_user.iam["app"].instance == "acme-uat-orders-main"
    error_message = "a service account user drops .gserviceaccount.com and has type CLOUD_IAM_SERVICE_ACCOUNT."
  }
  assert {
    condition     = google_sql_user.iam["oncall"].name == "oncall@example.com" && google_sql_user.iam["oncall"].type == "CLOUD_IAM_USER"
    error_message = "a user keeps the full email and has type CLOUD_IAM_USER."
  }
  assert {
    condition     = google_sql_user.iam["dbas"].name == "dbas@example.com" && google_sql_user.iam["dbas"].type == "CLOUD_IAM_GROUP"
    error_message = "a group keeps the full email and has type CLOUD_IAM_GROUP."
  }
  assert {
    condition     = alltrue([for u in google_sql_user.iam : u.password == null])
    error_message = "IAM users must carry no password."
  }
  assert {
    condition     = output.iam_user_names == { app = "orders-app@acme-uat.iam", dbas = "dbas@example.com", migrator = "orders-migrate@acme-uat.iam", oncall = "oncall@example.com" }
    error_message = "iam_user_names must map each key to its Postgres user name."
  }
  assert {
    condition     = output.iam_members == tolist(["group:dbas@example.com", "serviceAccount:orders-app@acme-uat.iam.gserviceaccount.com", "serviceAccount:orders-migrate@acme-uat.iam.gserviceaccount.com", "user:oncall@example.com"])
    error_message = "iam_members must list the members, sorted."
  }
}

run "no_users_by_default" {
  command = plan

  assert {
    condition     = length(google_sql_user.iam) == 0 && length(google_sql_database.this) == 0
    error_message = "no users and no databases by default."
  }
}

run "outputs" {
  command = plan

  assert {
    condition     = output.instance_name == "acme-uat-orders-main" && output.connection_name == "acme-uat:us-east1:acme-uat-orders-main" && output.private_ip_address == "10.40.0.3"
    error_message = "instance outputs must be its name, connection name and private address."
  }
  assert {
    condition     = endswith(output.self_link, "/instances/acme-uat-orders-main")
    error_message = "self_link output must be the instance's self link."
  }
}

run "disabled_creates_nothing" {
  command = plan
  variables {
    enabled   = false
    databases = { orders = {} }
    iam_users = { app = { member = "serviceAccount:orders-app@acme-uat.iam.gserviceaccount.com" } }
  }

  assert {
    condition     = length(google_sql_database_instance.this) == 0 && length(google_sql_database.this) == 0 && length(google_sql_user.iam) == 0
    error_message = "enabled = false must create nothing."
  }
  assert {
    condition     = output.instance_name == null && output.connection_name == null && output.private_ip_address == null && output.self_link == null && length(output.database_names) == 0 && length(output.iam_user_names) == 0 && length(output.iam_members) == 0
    error_message = "every output must be null or empty when disabled."
  }
}

run "adopts_existing_name" {
  command = plan
  variables { name_override = "legacy-postgres" }

  assert {
    condition     = google_sql_database_instance.this[0].name == "legacy-postgres"
    error_message = "name_override must be used verbatim."
  }
}

run "complete_configuration" {
  command = plan
  variables {
    database_version    = "POSTGRES_16"
    edition             = "ENTERPRISE_PLUS"
    tier                = "db-perf-optimized-N-2"
    availability_type   = "REGIONAL"
    require_connector   = false
    deletion_protection = { enabled = false }
    network = {
      id                 = "projects/acme-uat/global/networks/acme-uat-orders-main"
      allocated_ip_range = "acme-uat-orders-main-psa"
    }
    disk               = { type = "HYPERDISK_BALANCED", size_gb = 50, autoresize = false, autoresize_limit_gb = 200 }
    backup             = { start_time = "01:30", retained_backups = 30, transaction_log_retention_days = 14, location = "us" }
    final_backup       = { retention_days = 90 }
    maintenance_window = { day = 2, hour = 6, update_track = "canary" }
    query_insights     = { query_string_length = 4500, record_client_address = true }
    encryption         = { kms_key_name = "projects/acme-uat/locations/us-east1/keyRings/sql/cryptoKeys/orders" }
    databases          = { orders = {} }
  }

  assert {
    condition     = google_sql_database_instance.this[0].database_version == "POSTGRES_16" && google_sql_database_instance.this[0].settings[0].edition == "ENTERPRISE_PLUS" && google_sql_database_instance.this[0].settings[0].tier == "db-perf-optimized-N-2" && google_sql_database_instance.this[0].settings[0].availability_type == "REGIONAL"
    error_message = "version, edition, tier and availability must be passed through."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].connector_enforcement == "NOT_REQUIRED" && google_sql_database_instance.this[0].settings[0].ip_configuration[0].allocated_ip_range == "acme-uat-orders-main-psa"
    error_message = "require_connector and allocated_ip_range must be passed through."
  }
  assert {
    condition     = google_sql_database_instance.this[0].deletion_protection == false && google_sql_database_instance.this[0].deletion_policy == "DELETE" && google_sql_database_instance.this[0].settings[0].deletion_protection_enabled == false && google_sql_database.this["orders"].deletion_policy == "DELETE"
    error_message = "deletion protection must be switchable off for scratch environments."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].disk_type == "HYPERDISK_BALANCED" && google_sql_database_instance.this[0].settings[0].disk_size == 50 && google_sql_database_instance.this[0].settings[0].disk_autoresize == false && google_sql_database_instance.this[0].settings[0].disk_autoresize_limit == 200
    error_message = "disk settings must be passed through."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].backup_configuration[0].start_time == "01:30" && google_sql_database_instance.this[0].settings[0].backup_configuration[0].backup_retention_settings[0].retained_backups == 30 && google_sql_database_instance.this[0].settings[0].backup_configuration[0].transaction_log_retention_days == 14 && google_sql_database_instance.this[0].settings[0].backup_configuration[0].location == "us"
    error_message = "backup settings must be passed through."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].maintenance_window[0].day == 2 && google_sql_database_instance.this[0].settings[0].maintenance_window[0].update_track == "canary" && google_sql_database_instance.this[0].settings[0].insights_config[0].query_string_length == 4500 && google_sql_database_instance.this[0].settings[0].insights_config[0].record_client_address == true
    error_message = "maintenance and insights settings must be passed through."
  }
  assert {
    condition     = google_sql_database_instance.this[0].settings[0].final_backup_config[0].retention_days == 90
    error_message = "final_backup.retention_days must be passed through."
  }
  assert {
    condition     = google_sql_database_instance.this[0].encryption_key_name == "projects/acme-uat/locations/us-east1/keyRings/sql/cryptoKeys/orders"
    error_message = "encryption.kms_key_name must be passed through."
  }
}

run "rejects_invalid_project_id" {
  command = plan
  variables { project_id = "Bad_Project" }
  expect_failures = [var.project_id]
}

run "rejects_invalid_region" {
  command = plan
  variables { region = "US-EAST1" }
  expect_failures = [var.region]
}

run "rejects_invalid_network_id" {
  command = plan
  variables { network = { id = "acme-uat-orders-main" } }
  expect_failures = [var.network]
}

run "rejects_unsupported_version" {
  command = plan
  variables { database_version = "MYSQL_8_0" }
  expect_failures = [var.database_version]
}

run "rejects_invalid_edition" {
  command = plan
  variables { edition = "STANDARD" }
  expect_failures = [var.edition]
}

run "rejects_invalid_tier" {
  command = plan
  variables { tier = "n2-standard-2" }
  expect_failures = [var.tier]
}

run "rejects_tier_edition_mismatch" {
  command = plan
  variables { edition = "ENTERPRISE_PLUS" }
  expect_failures = [var.tier]
}

run "rejects_invalid_availability_type" {
  command = plan
  variables { availability_type = "regional" }
  expect_failures = [var.availability_type]
}

run "rejects_invalid_disk_type" {
  command = plan
  variables { disk = { type = "SSD" } }
  expect_failures = [var.disk]
}

run "rejects_small_disk" {
  command = plan
  variables { disk = { size_gb = 5 } }
  expect_failures = [var.disk]
}

run "rejects_invalid_backup_start_time" {
  command = plan
  variables { backup = { start_time = "25:00" } }
  expect_failures = [var.backup]
}

run "rejects_invalid_retained_backups" {
  command = plan
  variables { backup = { retained_backups = 0 } }
  expect_failures = [var.backup]
}

run "rejects_invalid_log_retention" {
  command = plan
  variables { backup = { transaction_log_retention_days = 40 } }
  expect_failures = [var.backup]
}

run "rejects_long_log_retention_on_enterprise" {
  command = plan
  variables { backup = { transaction_log_retention_days = 14 } }
  expect_failures = [var.backup]
}

run "rejects_pitr_without_backups" {
  command = plan
  variables {
    availability_type = "ZONAL"
    backup            = { enabled = false }
  }
  expect_failures = [var.backup]
}

run "rejects_regional_without_backups" {
  command = plan
  variables { backup = { enabled = false, point_in_time_recovery = false } }
  expect_failures = [var.availability_type]
}

run "rejects_regional_without_pitr" {
  command = plan
  variables { backup = { point_in_time_recovery = false } }
  expect_failures = [var.availability_type]
}

run "rejects_invalid_final_backup_retention" {
  command = plan
  variables { final_backup = { retention_days = 400 } }
  expect_failures = [var.final_backup]
}

run "rejects_invalid_pgaudit_switch" {
  command = plan
  variables { database_flags = { "cloudsql.enable_pgaudit" = "true" } }
  expect_failures = [var.database_flags]
}

run "rejects_pgaudit_log_with_pgaudit_off" {
  command = plan
  variables { database_flags = { "cloudsql.enable_pgaudit" = "off", "pgaudit.log" = "all" } }
  expect_failures = [var.database_flags]
}

run "rejects_invalid_backup_location" {
  command = plan
  variables { backup = { location = "US East" } }
  expect_failures = [var.backup]
}

run "rejects_invalid_maintenance_day" {
  command = plan
  variables { maintenance_window = { day = 0 } }
  expect_failures = [var.maintenance_window]
}

run "rejects_invalid_update_track" {
  command = plan
  variables { maintenance_window = { update_track = "fast" } }
  expect_failures = [var.maintenance_window]
}

run "rejects_invalid_query_string_length" {
  command = plan
  variables { query_insights = { query_string_length = 100 } }
  expect_failures = [var.query_insights]
}

run "rejects_iam_authentication_flag" {
  command = plan
  variables { database_flags = { "cloudsql.iam_authentication" = "off" } }
  expect_failures = [var.database_flags]
}

run "rejects_invalid_database_name" {
  command = plan
  variables { databases = { "Orders-DB" = {} } }
  expect_failures = [var.databases]
}

run "rejects_invalid_iam_member" {
  command = plan
  variables { iam_users = { app = { member = "orders-app@acme-uat.iam.gserviceaccount.com" } } }
  expect_failures = [var.iam_users]
}

run "rejects_member_string_key" {
  command = plan
  variables { iam_users = { "user:oncall@example.com" = { member = "user:oncall@example.com" } } }
  expect_failures = [var.iam_users]
}

run "rejects_invalid_break_glass_version" {
  command = plan
  variables { break_glass_version = 0 }
  expect_failures = [var.break_glass_version]
}

run "rejects_invalid_kms_key" {
  command = plan
  variables { encryption = { kms_key_name = "orders-key" } }
  expect_failures = [var.encryption]
}

run "rejects_empty_connection_id" {
  command = plan
  variables { network = { id = "projects/acme-uat/global/networks/acme-uat-orders-main", private_services_connection_id = "" } }
  expect_failures = [google_sql_database_instance.this[0]]
}

run "rejects_instance_name_too_long" {
  command = plan
  variables { name = "an-instance-name-that-runs-far-too-long-for-cloud-sql-names" }
  expect_failures = [google_sql_database_instance.this[0]]
}
