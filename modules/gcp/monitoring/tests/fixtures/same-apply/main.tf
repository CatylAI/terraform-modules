# A root that creates a notification channel in the same apply as the alerts. Its id is unknown at plan
# time, so the module must not key a for_each on it. Planned by tests/same_apply.tftest.hcl with a
# mock provider, which leaves computed values unknown.
resource "google_monitoring_notification_channel" "pager" {
  project = "acme-uat"
  type    = "email"
  labels  = { email_address = "pager@example.com" }
}

module "alerts" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "alerts"
  project_id = "acme-uat"

  notify_channels = { pager = google_monitoring_notification_channel.pager.id }
  uptime_checks   = { site = { host = "www.example.com" } }
}
