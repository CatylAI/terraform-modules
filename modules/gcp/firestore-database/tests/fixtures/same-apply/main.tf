# A root that creates the encryption key in the same apply as the database. The key's id is unknown
# at plan time, as in a first real apply.
resource "google_kms_key_ring" "data" {
  project  = "acme-uat"
  name     = "data"
  location = "us-east1"
}

resource "google_kms_crypto_key" "firestore" {
  name     = "firestore"
  key_ring = google_kms_key_ring.data.id
}

module "database" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name             = "ledger"
  project_id       = "acme-uat"
  location         = "us-east1"
  backup_schedules = { daily = { retention_days = 7 } }
  encryption       = { kms_key_name = google_kms_crypto_key.firestore.id }
}
