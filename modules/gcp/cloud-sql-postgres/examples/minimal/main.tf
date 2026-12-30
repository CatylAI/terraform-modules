# The smallest correct call: a private-address PostgreSQL 17 instance with a standby in a second
# zone, backups, point-in-time recovery, pgAudit and IAM authentication on, no public address and no
# password users. A non-production root adds availability_type = "ZONAL".
# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/cloud-sql-postgres?ref=gcp-cloud-sql-postgres-v0.1.1" # x-release-please-version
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
