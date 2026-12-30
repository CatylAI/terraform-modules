module "platform" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "monitoring"
    repo        = "infrastructure"
  }
  name               = "platform"
  metrics_project_id = "acme-monitoring"
  runbook_url        = "https://docs.example.com/monitoring/runbook"
  delivery           = { post = { emails = ["oncall@example.com"] } }
}
