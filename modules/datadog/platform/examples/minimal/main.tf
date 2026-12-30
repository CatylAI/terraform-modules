# Keys come from the environment (DD_API_KEY and DD_APP_KEY), never from a variable or a file in git.
# Outside the US1 site, set api_url to your site's API address.
provider "datadog" {}

# The smallest useful call: Google's metrics in Datadog, and an alert when they stop.
# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/datadog/platform?ref=datadog-platform-v0.1.0" # x-release-please-version
module "platform" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "monitoring"
    repo        = "infrastructure"
  }
  name        = "platform"
  runbook_url = "https://docs.example.com/monitoring/runbook"
  handles     = { notify = "@slack-platform" }
  routing     = { reach = "post" } # nobody is paged for uat

  google_integration = {
    service_account_email = "datadog@acme-uat.iam.gserviceaccount.com"
    projects              = ["acme-uat"]
  }
}
