# A root that creates the invoking principal in the same apply as the service. Its member is unknown
# at plan time, so the module must not key a for_each on it. Planned by
# tests/same_apply.tftest.hcl with a mock provider, which leaves computed values unknown.
resource "google_service_account" "scheduler" {
  project    = "acme-uat"
  account_id = "acme-uat-orders-scheduler"
}

module "api" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name            = "api"
  project_id      = "acme-uat"
  region          = "us-east1"
  image           = "us-east1-docker.pkg.dev/acme-uat/apps/orders:1.0.0"
  service_account = "acme-uat-orders-api@acme-uat.iam.gserviceaccount.com"

  invokers = { scheduler = google_service_account.scheduler.member }
}
