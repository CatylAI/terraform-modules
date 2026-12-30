module "overview" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "monitoring"
    repo        = "infrastructure"
  }
  name       = "overview"
  project_id = "acme-monitoring"
}
