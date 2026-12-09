# A root that creates the repository in the same apply as the attachment. Its name is read back
# from the repository's computed full_name, so it is unknown at plan time and the module must not
# key a for_each on it. Planned by tests/same_apply.tftest.hcl with a mock provider, which leaves
# computed values unknown.
resource "github_repository" "orders" {
  name                 = "orders-service"
  visibility           = "private"
  vulnerability_alerts = true
}

module "release_app" {
  source = "../../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "github"
    repo        = "platform-github"
  }
  name            = "release-app"
  installation_id = 12345678

  repositories = {
    orders = split("/", github_repository.orders.full_name)[1]
    legacy = "billing-api"
  }
}
