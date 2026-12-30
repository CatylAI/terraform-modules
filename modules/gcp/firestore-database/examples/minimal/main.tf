# The smallest correct call: every secure default applies. backup_schedules has no default, because
# how long deleted documents live on in backups is your decision.
# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/firestore-database?ref=gcp-firestore-database-v0.1.0" # x-release-please-version
module "database" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name             = "ledger"
  project_id       = "acme-uat"
  location         = "us-east1"
  backup_schedules = { daily = { retention_days = 7 } }
}
