# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "overview" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "monitoring"
    repo        = "infrastructure"
    labels      = { team = "platform" }
  }
  name          = "overview"
  name_override = null
  project_id    = "acme-monitoring"
  projects      = ["acme-prod"]
  canary_query  = "sum(increase(logging_googleapis_com:log_entry_count{monitored_resource=\"cloud_run_revision\"}[30m]))"
  log_sinks     = { audit = "acme-org-audit" }
  nat_gateways  = { main = "acme-prod-nat" }
  collector     = { selector = "job=\"otel-collector\"", queue_pct = 80 }
}
