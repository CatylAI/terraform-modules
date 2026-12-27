# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "platform" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "monitoring"
    repo        = "infrastructure"
    labels      = { team = "platform" }
  }
  name          = "platform"
  name_override = null

  metrics_project_id     = "acme-monitoring"
  metrics_datasource_uid = "google-metrics"
  logs_datasource_uid    = "google-logs"
  runbook_url            = "https://docs.example.com/monitoring/runbook"

  delivery = {
    post                   = { contact_point = "team-chat" } # added once in Grafana, with its token
    page                   = { emails = ["oncall@example.com"] }
    watchdog_contact_point = "dead-mans-switch"
    repeat_hours           = 24
    page_repeat_hours      = 4
  }
  routing                  = { reach = "page", page_up_to = 1, notify_up_to = 2 }
  evaluation_delay_seconds = 240
  canary_query             = "sum(increase(logging_googleapis_com:log_entry_count{monitored_resource=\"cloud_run_revision\"}[30m]))"

  cloud_run_projects = ["acme-prod", "acme-uat"]
  log_sinks          = { audit = "org-audit" }
  nat_gateways       = { main = "acme-prod-nat" }
  collector          = { selector = "job=\"otel-collector\"", prometheus_suffixes = false, failed_pct = 5, queue_pct = 80 }
}
