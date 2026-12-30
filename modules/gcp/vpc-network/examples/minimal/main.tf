# The smallest correct call: a custom-mode network with one subnet, Private Google Access and flow
# logs on, no NAT and no ingress firewall rules.
# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/vpc-network?ref=gcp-vpc-network-v0.1.0" # x-release-please-version
module "network" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "main"
  project_id = "acme-uat"

  subnets = { app = { region = "us-east1", cidr = "10.10.0.0/20" } }
}
