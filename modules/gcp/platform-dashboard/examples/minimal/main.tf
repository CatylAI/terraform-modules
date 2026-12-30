# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/platform-dashboard?ref=gcp-platform-dashboard-v0.1.1" # x-release-please-version
module "overview" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "monitoring"
    repo        = "infrastructure"
  }
  name       = "overview"
  project_id = "acme-monitoring"
}
