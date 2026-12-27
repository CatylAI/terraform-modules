# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "database" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "storefront"
    repo        = "storefront"
  }
  name          = "catalog"
  name_override = null
  project_id    = "acme-uat"
  location      = "us-east1"

  backup_schedules = {
    daily  = { retention_days = 7 }
    weekly = { day = "SUNDAY", retention_days = 98 }
  }

  point_in_time_recovery = { enabled = true }
  deletion_protection    = { enabled = true, abandon_on_destroy = false }
  encryption             = { kms_key_name = "projects/acme-uat/locations/us-east1/keyRings/data/cryptoKeys/firestore" }
}

# Expiry is per collection and belongs with the application that writes the field.
resource "google_firestore_field" "session_expiry" {
  project    = "acme-uat"
  database   = module.database.name
  collection = "sessions"
  field      = "expire_at"

  ttl_config {}
  index_config {}
}
