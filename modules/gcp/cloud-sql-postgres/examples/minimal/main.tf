# The smallest correct call: a private-address PostgreSQL 17 instance with backups, point-in-time
# recovery and IAM authentication on, no public address and no password users.
# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/cloud-sql-postgres?ref=gcp-cloud-sql-postgres-v0.1.0"
module "postgres" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "main"
  project_id = "acme-uat"
  region     = "us-east1"

  # In a root: module.network.network_id and module.network.private_services_connection_id.
  network = {
    id                             = "projects/acme-uat/global/networks/acme-uat-orders-main"
    private_services_connection_id = "projects/acme-uat/global/networks/acme-uat-orders-main:servicenetworking.googleapis.com"
  }
}
