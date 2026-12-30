# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "postgres" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "orders"
    repo        = "orders-service"
    labels      = { team = "platform" }
  }
  name          = "main"
  name_override = null
  project_id    = "acme-prod"
  region        = "us-east1"

  network = {
    id                             = "projects/acme-prod/global/networks/acme-prod-orders-main"
    private_services_connection_id = "projects/acme-prod/global/networks/acme-prod-orders-main:servicenetworking.googleapis.com"
    allocated_ip_range             = "acme-prod-orders-main-psa"
  }

  database_version  = "POSTGRES_17"
  edition           = "ENTERPRISE"
  tier              = "db-custom-2-7680"
  availability_type = "REGIONAL"
  running           = true
  require_connector = true

  disk = { type = "PD_SSD", size_gb = 20, autoresize = true, autoresize_limit_gb = 500 }

  backup = {
    enabled                        = true
    start_time                     = "03:00"
    retained_backups               = 30
    point_in_time_recovery         = true
    transaction_log_retention_days = 7
    location                       = "us"
  }

  final_backup = { enabled = true, retention_days = 30 }

  maintenance_window = { day = 7, hour = 4, update_track = "stable" }
  query_insights     = { enabled = true, query_string_length = 2048, record_application_tags = true, record_client_address = false }
  database_flags     = { log_min_duration_statement = "500", "pgaudit.log" = "ddl,role" }

  databases = { orders = {} }

  iam_users = {
    app      = { member = "serviceAccount:orders-app@acme-prod.iam.gserviceaccount.com" }
    migrator = { member = "serviceAccount:orders-migrate@acme-prod.iam.gserviceaccount.com", database_roles = ["cloudsqlsuperuser"] }
  }

  encryption          = { kms_key_name = null }
  deletion_protection = { enabled = true }
}
