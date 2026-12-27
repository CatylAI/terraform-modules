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
  description   = "Orders workloads."
  routing_mode  = "REGIONAL"

  delete_default_routes = false

  subnets = {
    # A GKE subnet whose ranges Google allocates from the pool.
    gke = {
      region             = "us-east1"
      cidr               = "/20"
      secondary_ranges   = { pods = "/16", services = "/20" }
      flow_logs_sampling = 0.1
    }
    # A fixed block, excluded from allocation automatically.
    edge = {
      region                = "us-east1"
      cidr                  = "10.200.0.0/24"
      private_google_access = true
      # The deployer attaches Cloud Run services to this subnet.
      network_users = { deployer = "serviceAccount:deployer@acme-uat.iam.gserviceaccount.com" }
    }
  }

  ip_allocation = { pool = "10.0.0.0/12", exclude = ["10.15.0.0/16"] }

  # Private nodes reach the internet through one reserved address, with ports allocated per VM
  # on demand.
  nat = {
    enabled                 = true
    region                  = "us-east1"
    subnets                 = ["gke", "edge"]
    static_address          = { enabled = true, description = "Partners allowlist this address." }
    dynamic_port_allocation = true
    min_ports_per_vm        = 64
    max_ports_per_vm        = 4096
  }

  # Cloud SQL with a private address only.
  private_services_access = { enabled = true, prefix_length = 20 }

  deletion_protection = { enabled = true }
}
