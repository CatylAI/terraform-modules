# A root that creates the deploying principal in the same apply as the network. Its member is
# unknown at plan time, so the module must not key a for_each on it. Planned by
# tests/same_apply.tftest.hcl with a mock provider, which leaves computed values unknown.
resource "google_service_account" "deployer" {
  project    = "acme-uat"
  account_id = "acme-uat-orders-deployer"
}

module "network" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "main"
  project_id = "acme-uat"

  subnets = {
    app = {
      region        = "us-east1"
      cidr          = "10.10.0.0/24"
      network_users = { deployer = google_service_account.deployer.member }
    }
  }
}
