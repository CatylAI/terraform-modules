# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/grafana/service?ref=grafana-service-v0.2.0" # x-release-please-version
module "api_dashboard" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name        = "api"
  datasource  = { uid = "google-metrics", project_id = "acme-monitoring" }
  runbook_url = "https://docs.example.com/orders/runbook"
  requests    = { source = "cloud-run", resource = "acme-uat-orders-api", project_id = "acme-uat" }
  routing     = { reach = "post" } # nobody is paged for uat
}
