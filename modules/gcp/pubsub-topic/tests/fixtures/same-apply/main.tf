# A root that creates the publishing and subscribing principals in the same apply as the topic.
# Their members are unknown at plan time, so the module must not key a for_each on them. Planned by
# tests/same_apply.tftest.hcl with a mock provider, which leaves computed values unknown.
resource "google_service_account" "api" {
  project    = "acme-uat"
  account_id = "acme-uat-orders-api"
}

resource "google_service_account" "worker" {
  project    = "acme-uat"
  account_id = "acme-uat-orders-worker"
}

module "tasks" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "tasks"
  project_id = "acme-uat"

  publishers    = { api = google_service_account.api.member }
  subscriptions = { workers = { subscribers = { worker = google_service_account.worker.member } } }
}
