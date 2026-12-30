# Keys come from the environment (DD_API_KEY and DD_APP_KEY), never from a variable or a file in git.
# Outside the US1 site, set api_url to your site's API address.
provider "datadog" {}

# The smallest useful call: a dashboard and the failed-request alert for one Cloud Run service.
# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/datadog/service?ref=datadog-service-v0.1.0" # x-release-please-version
module "api_monitoring" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name        = "api"
  runbook_url = "https://docs.example.com/orders/runbook"
  requests    = { source = "cloud-run", resource = "acme-uat-orders-api", project_id = "acme-uat" }
  handles     = { notify = "@slack-orders" }
  routing     = { reach = "post" } # nobody is paged for uat
}
