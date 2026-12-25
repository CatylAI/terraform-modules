# A root that creates the reading principal in the same apply as the container. Its member is
# unknown at plan time, so the module must not key a for_each on it. Planned by
# tests/same_apply.tftest.hcl with a mock provider, which leaves computed values unknown.
resource "google_service_account" "api" {
  project    = "acme-uat"
  account_id = "acme-uat-orders-api"
}

module "dsn" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "db-dsn"
  project_id = "acme-uat"

  access = {
    read = { role = "roles/secretmanager.secretAccessor", members = { api = google_service_account.api.member } }
  }
}
