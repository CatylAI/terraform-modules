# Every input group exercised. In a root, these values live in envs/<env>.tfvars, not here.
module "cluster" {
  source = "../.."

  context = {
    tenant      = "acme"
    environment = "prod"
    component   = "orders"
    repo        = "orders-service"
    labels      = { team = "platform" }
  }
  name          = "main"
  name_override = null
  project_id    = "acme-prod"
  region        = "us-east1"

  network = {
    id                  = "projects/acme-prod/global/networks/acme-prod-orders-main"
    subnet_id           = "projects/acme-prod/regions/us-east1/subnetworks/acme-prod-orders-main-gke"
    pods_range_name     = "pods"
    services_range_name = "services"
  }

  node_service_account = "acme-prod-orders-nodes@acme-prod.iam.gserviceaccount.com"
  release_channel      = "STABLE"
  maintenance_window   = { start_time = "2026-01-03T04:00:00Z", end_time = "2026-01-03T12:00:00Z", recurrence = "FREQ=WEEKLY;BYDAY=SA,SU" }

  # The deploy job runs on GitHub-hosted runners, so the DNS endpoint takes external traffic.
  control_plane = {
    external_access = {
      enabled       = true
      justification = "Deploy job runs on GitHub-hosted runners; every call is IAM-authenticated."
    }
  }

  # Application-layer encryption of Kubernetes Secrets.
  encryption          = { kms_key_name = "projects/acme-prod/locations/us-east1/keyRings/gke/cryptoKeys/secrets" }
  deletion_protection = { enabled = true }
}
