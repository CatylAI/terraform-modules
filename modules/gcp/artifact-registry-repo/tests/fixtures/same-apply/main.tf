# A root that creates the pushing principal in the same apply as the repository. Its member is
# unknown at plan time, so the module must not key a for_each on it. Planned by
# tests/same_apply.tftest.hcl with a mock provider, which leaves computed values unknown.
resource "google_service_account" "ci" {
  project    = "acme-uat"
  account_id = "acme-uat-orders-ci"
}

module "images" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "images"
  project_id = "acme-uat"
  location   = "us-east1"

  access = {
    push = { role = "roles/artifactregistry.writer", members = { ci = google_service_account.ci.member } }
  }
}
