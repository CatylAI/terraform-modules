# A root that creates the reading principal in the same apply as the dataset. Its member is unknown
# at plan time, so the module must not key a for_each on it. Planned by
# tests/same_apply.tftest.hcl with a mock provider, which leaves computed values unknown.
resource "google_service_account" "reader" {
  project    = "acme-uat"
  account_id = "acme-uat-orders-reader"
}

module "billing" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "billing"
  project_id = "acme-uat"
  location   = "US"

  access = {
    read = { role = "roles/bigquery.dataViewer", members = { reader = google_service_account.reader.member } }
  }
}
