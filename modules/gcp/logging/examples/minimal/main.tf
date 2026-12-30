# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/logging?ref=gcp-logging-v0.1.1" # x-release-please-version
module "logging" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "logs"
  project_id = "acme-uat"
}
