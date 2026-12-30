# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/service-dashboard?ref=gcp-service-dashboard-v0.1.1" # x-release-please-version
module "api_dashboard" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name        = "api"
  project_id  = "acme-monitoring"
  runbook_url = "https://docs.example.com/orders/runbook"
  requests    = { source = "cloud-run", resource = "acme-uat-orders-api", project_id = "acme-uat" }
}
