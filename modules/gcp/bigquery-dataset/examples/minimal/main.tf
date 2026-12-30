# The smallest correct call: a deletion-protected dataset in one region whose partitions expire
# after 400 days (tables are kept), with nobody granted access.
# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/bigquery-dataset?ref=gcp-bigquery-dataset-v0.1.0" # x-release-please-version
module "dataset" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "analytics"
  project_id = "acme-uat"
  location   = "us-east1"
}
