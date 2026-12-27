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
