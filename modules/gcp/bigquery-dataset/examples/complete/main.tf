# Every input group exercised: a billing export dataset. In a root, these values live in
# envs/<env>.tfvars, not here.
module "billing" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "billing"
    repo        = "orders-service"
    labels      = { team = "finance" }
  }
  name          = "export"
  name_override = null
  project_id    = "acme-prod"
  location      = "US" # the billing export backfills history only into US or EU
  description   = "Cloud Billing export"

  # Keep the export table (the default); drop daily partitions after two years.
  retention = { partition_expiration_days = 730, table_expiration_days = 0 }

  time_travel_hours     = 168
  storage_billing_model = "PHYSICAL"

  access = {
    read = { role = "roles/bigquery.dataViewer", members = { finance = "group:finance@example.com" } }
  }

  encryption          = { kms_key_name = null }
  deletion_protection = { enabled = true }
}
