# The smallest correct call: one task, started by hand or by a pipeline.
# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/cloud-run-job?ref=gcp-cloud-run-job-v0.2.0" # x-release-please-version
module "migrate" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name            = "migrate"
  project_id      = "acme-uat"
  region          = "us-east1"
  image           = "us-east1-docker.pkg.dev/acme-uat/apps/orders:1.0.0"
  service_account = "acme-uat-orders-migrate@acme-uat.iam.gserviceaccount.com"
}
