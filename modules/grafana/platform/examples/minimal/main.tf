# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/grafana/platform?ref=grafana-platform-v0.2.0" # x-release-please-version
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
