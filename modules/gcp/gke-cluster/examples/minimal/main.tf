# The smallest correct call: a private Autopilot cluster on the STABLE channel, reachable only
# through its DNS endpoint: from any network, by callers IAM allows (ADR-0024).
# A consumer sources the module by tag:
#   source = "git::https://github.com/CatylAI/terraform-modules.git//modules/gcp/gke-cluster?ref=gcp-gke-cluster-v0.1.0" # x-release-please-version
module "cluster" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
  }
  name       = "main"
  project_id = "acme-uat"
  region     = "us-east1"

  # In a root: module.network.network_id, subnet_ids["gke"] and secondary_range_names["gke"].
  network = {
    id                  = "projects/acme-uat/global/networks/acme-uat-orders-main"
    subnet_id           = "projects/acme-uat/regions/us-east1/subnetworks/acme-uat-orders-main-gke"
    pods_range_name     = "pods"
    services_range_name = "services"
  }

  node_service_account = "acme-uat-orders-nodes@acme-uat.iam.gserviceaccount.com"
}
