# One root, every environment. Differences live in envs/<env>.tfvars, never in this file
# (ADR-0003). Replace this example with the component's own module calls.
module "uploads" {
  source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/gcs-bucket?ref=gcp-gcs-bucket-v0.3.0"

  context    = local.context
  name       = "uploads"
  project_id = var.project_id
  location   = var.uploads_bucket.location

  soft_delete         = { retention_days = var.uploads_bucket.soft_delete_days }
  deletion_protection = { enabled = var.uploads_bucket.deletion_protection_on }
}

# For a service that answers requests: a dashboard, with an objective for the share that must succeed.
# Choose the target with the guide, uncomment this, name the service, and set vX.Y.Z to the current release:
# https://github.com/CatylAI/terraform-modules/blob/main/docs/guides/slo-and-error-budgets.md
#
# This module draws and does not alert. Add the guide's burn-rate alerts with gcp/monitoring, or use
# grafana/service or datadog/service, which create them from the same `slo` and also need `low_traffic`.
#
# module "api_dashboard" {
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/service-dashboard?ref=gcp-service-dashboard-vX.Y.Z"
#
#   context     = local.context
#   name        = "api"
#   project_id  = var.project_id
#   runbook_url = "https://docs.example.com/orders/runbook"
#
#   requests = { source = "cloud-run", resource = "acme-uat-orders-api" }
#   slo      = { target_pct = 99.5 }
# }
