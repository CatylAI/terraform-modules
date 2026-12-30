# The smallest correct call: a Docker repository with immutable tags, bounded retention, deletion
# protection, and nobody granted pull or push.
# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/artifact-registry-repo?ref=gcp-artifact-registry-repo-v0.4.0" # x-release-please-version
module "images" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "images"
  project_id = "acme-uat"
  location   = "us-east1"
}
