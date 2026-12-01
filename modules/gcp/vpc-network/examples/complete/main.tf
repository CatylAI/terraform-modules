# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "network" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "uat"
    component   = "orders"
    repo        = "orders-service"
    labels      = { team = "platform" }
  }
  name          = "main"
  name_override = null
  project_id    = "acme-uat"
  routing_mode  = "REGIONAL"

  subnets = {
    # A GKE subnet with pod and service ranges.
    gke = {
      region             = "us-east1"
      cidr               = "10.10.0.0/20"
      secondary_ranges   = { pods = "10.20.0.0/16", services = "10.30.0.0/20" }
      flow_logs_sampling = 0.1
    }
  }

  # Private nodes reach the internet through one reserved address.
  nat = { enabled = true, region = "us-east1", static_address = true }

  # Cloud SQL with a private address only.
  private_services_access = { enabled = true, prefix_length = 20 }

  deletion_protection = { enabled = true }
}
