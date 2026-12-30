# A root that creates the schedule's identity and an invoker in the same apply as the job. Their
# emails are unknown at plan time, so the module must not key a for_each or count on them. Planned
# by tests/same_apply.tftest.hcl with a mock provider, which leaves computed values unknown.
resource "google_service_account" "scheduler" {
  project    = "acme-uat"
  account_id = "acme-uat-orders-scheduler"
}

module "job" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name            = "cleanup"
  project_id      = "acme-uat"
  region          = "us-east1"
  image           = "us-east1-docker.pkg.dev/acme-uat/apps/orders:1.0.0"
  service_account = "acme-uat-orders-cleanup@acme-uat.iam.gserviceaccount.com"

  schedule = { cron = "0 3 * * *", service_account = google_service_account.scheduler.email }

  # Unknown too: a trigger may hash something this apply creates.
  run_on_apply = { trigger = google_service_account.scheduler.unique_id, wait_minutes = 45 }

  invokers = { scheduler = google_service_account.scheduler.member }
}
