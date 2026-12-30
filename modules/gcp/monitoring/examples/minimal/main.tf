# The smallest useful call: one site watched from several regions, one address told about it.
# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/monitoring?ref=gcp-monitoring-v0.1.1" # x-release-please-version
module "alerts" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "alerts"
  project_id = "acme-uat"

  notify_emails = { oncall = "oncall@example.com" }
  uptime_checks = { site = { host = "www.example.com" } }
}
