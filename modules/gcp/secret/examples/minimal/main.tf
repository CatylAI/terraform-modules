# The smallest correct call: automatic replication, Google-managed keys, deletion protection, and
# nobody granted access. No value is ever written; seed it outside Terraform.
# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/secret?ref=gcp-secret-v0.1.2" # x-release-please-version
module "secret" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "db-dsn"
  project_id = "acme-uat"
}
